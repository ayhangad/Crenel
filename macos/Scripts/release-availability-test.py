#!/usr/bin/env python3
"""Read-only acceptance test for the public download and Sparkle feed after publication."""

import json
import os
import re
import subprocess
import sys
from xml.etree import ElementTree


def fetch(url, *, headers_only=False):
    # macOS curl uses the system trust store on the build and acceptance machines.
    args = ["/usr/bin/curl", "--fail", "--silent", "--show-error", "--location", "--max-time", "25"]
    if headers_only:
        args.append("--head")
    return subprocess.check_output([*args, url])


def fetch_status_and_url(url):
    args = [
        "/usr/bin/curl",
        "--silent",
        "--show-error",
        "--location",
        "--head",
        "--max-time",
        "25",
        "--output",
        "/dev/null",
        "--write-out",
        "%{http_code} %{url_effective}",
        url,
    ]
    out = subprocess.check_output(args, text=True).strip()
    status_str, _, effective_url = out.partition(" ")
    return int(status_str), effective_url


def check_public_release(version):
    repo = os.environ.get("CRENEL_GITHUB_REPO", "ayhangad/Crenel")
    name = f"Crenel-{version}.dmg"
    download = f"https://github.com/{repo}/releases/download/v{version}/{name}"
    latest_url = f"https://github.com/{repo}/releases/latest"
    latest_dmg = f"https://github.com/{repo}/releases/latest/download/Crenel.dmg"
    feed_url = "https://ayhangad.github.io/Crenel/appcast.xml"
    namespace = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
    release = json.loads(fetch(f"https://api.github.com/repos/{repo}/releases/tags/v{version}"))
    assets = {asset["name"]: asset for asset in release["assets"]}
    if release["draft"] or release["prerelease"] or assets.get(name, {}).get("browser_download_url") != download:
        raise ValueError("Public stable DMG missing")
    if f"{name}.sha256" not in assets:
        raise ValueError("Published checksum missing")
    if "Crenel.dmg" not in assets:
        raise ValueError("Stable Crenel.dmg asset missing")
    fetch(download, headers_only=True)

    latest_status, latest_effective = fetch_status_and_url(latest_url)
    if latest_status != 200 or not latest_effective.rstrip("/").endswith(f"/releases/tag/v{version}"):
        raise ValueError(f"/releases/latest did not resolve to v{version} (status={latest_status}, url={latest_effective})")

    latest_dmg_status, _ = fetch_status_and_url(latest_dmg)
    if latest_dmg_status != 200:
        raise ValueError(f"/releases/latest/download/Crenel.dmg returned HTTP {latest_dmg_status}")

    items = ElementTree.fromstring(fetch(feed_url)).findall("./channel/item")
    for item in items:
        enclosure = item.find("enclosure")
        if enclosure is None or enclosure.get("url") != download:
            continue
        short_version = item.findtext(namespace + "shortVersionString") or enclosure.get(namespace + "shortVersionString")
        if short_version == version and enclosure.get(namespace + "edSignature") and assets[name]["size"] == int(enclosure.get("length", "0")) > 0:
            return
    raise ValueError("Matching signed Sparkle feed entry missing")


if __name__ == "__main__":
    if len(sys.argv) != 2 or not re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,2}", sys.argv[1]):
        sys.exit("Usage: release-availability-test.py <version>")
    try:
        check_public_release(sys.argv[1])
    except (subprocess.CalledProcessError, ValueError, KeyError, ElementTree.ParseError) as error:
        sys.exit(f"Public release acceptance pending: {error}")
    print("Public release assets and feed entry are available.")
