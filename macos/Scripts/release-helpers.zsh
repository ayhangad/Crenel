# Shared by release-candidate.sh and its offline regression tests.
release_version_is_valid() {
    local pattern='^[0-9]+(\.[0-9]+){1,2}$'
    [[ "$1" =~ ${pattern} ]]
}

checked_artifact_directory() {
    local project_root="${1:A}" version="$2"
    release_version_is_valid "${version}" || return 1
    local base="${project_root}/artifacts/release"
    local candidate="${base}/${version}"
    [[ "${base:A}" == "${base}" && ! -L "${candidate}" && "${candidate:A:h}" == "${base}" ]] || return 1
    print -r -- "${candidate}"
}

verify_sparkle_archive() {
    local archive="$1" expected="$2"
    local result
    result="$(shasum -a 256 < "${archive}")" || return 1
    [[ "${result%% *}" == "${expected}" ]]
}

# A new release stays a draft until its files are uploaded, so a run that stops halfway
# can be resumed. A public release is never given different files: a rerun with the same
# build only continues to the feed, and a different build needs a new version.
upload_release_assets() {
    local version="$1" dmg="$2" notes="$3" revision="$4" repo="${CRENEL_GITHUB_REPO:-ayhangad/Crenel}" state published
    if state="$(gh release view "v${version}" --repo "${repo}" --json isDraft --jq .isDraft 2>&1)"; then
        if [[ "${state}" != true ]]; then
            published="$(gh release download "v${version}" --repo "${repo}" --pattern "${dmg:t}.sha256" --output - 2>/dev/null)" || published=""
            [[ -n "${published}" && "${published}" == "$(<"${dmg}.sha256")" ]] && return 0
            print -u2 "v${version} is already public with a different build. Release a new version instead."
            return 1
        fi
    elif [[ "${state}" == *"release not found"* ]]; then
        gh release create "v${version}" --repo "${repo}" --target "${revision}" --title "Crenel ${version}" \
            --notes-file "${notes}" --draft || return 1
    else
        print -u2 "Couldn't check v${version} on GitHub: ${state}"
        return 1
    fi
    # The same DMG under a fixed name, so releases/latest/download/Crenel.dmg (the site's
    # Download button) always fetches the newest version.
    local stable_dir
    stable_dir="$(mktemp -d)" || return 1
    cp "${dmg}" "${stable_dir}/Crenel.dmg" || { rm -rf -- "${stable_dir}"; return 1; }
    gh release upload "v${version}" "${dmg}" "${dmg}.sha256" "${stable_dir}/Crenel.dmg" --repo "${repo}" --clobber \
        || { rm -rf -- "${stable_dir}"; return 1; }
    rm -rf -- "${stable_dir}"
    gh release edit "v${version}" --repo "${repo}" --draft=false
}

# Only the newest release keeps its files. Earlier releases stay on GitHub with their notes,
# but their DMGs and checksums are deleted: Sparkle and the site only ever fetch the newest.
prune_earlier_release_assets() {
    local version="$1" repo="${CRENEL_GITHUB_REPO:-ayhangad/Crenel}" tag asset failed=0
    local -a tags assets
    local raw_tags raw_assets
    raw_tags="$(gh release list --repo "${repo}" --limit 100 --json tagName --jq '.[].tagName')" || return 1
    tags=("${(f)raw_tags}")
    for tag in "${tags[@]}"; do
        [[ -z "${tag}" || "${tag}" == "v${version}" ]] && continue
        raw_assets="$(gh release view "${tag}" --repo "${repo}" --json assets --jq '.assets[].name')" || { failed=1; continue; }
        assets=("${(f)raw_assets}")
        for asset in "${assets[@]}"; do
            [[ -z "${asset}" ]] && continue
            gh release delete-asset "${tag}" "${asset}" --repo "${repo}" --yes || failed=1
        done
    done
    return ${failed}
}

# The website reads "Latest" from GitHub Releases at build time, so it is rebuilt once the
# release is public. Configure CRENEL_DOKPLOY_URL, CRENEL_DOKPLOY_API_KEY, and
# CRENEL_DOKPLOY_APP_ID via environment variables or a local env file
# (CRENEL_RELEASE_ENV, default ~/.config/crenel/release.env; falls back to
# ~/.config/dokploy/.env matched by CRENEL_DOKPLOY_HOST). Without overrides, the
# host.gad.works instance and the Crenel website app are used.
crenel_default_dokploy_host="host.gad.works"
crenel_default_dokploy_app_id="GaZUfqz9xrA_0kQ06yb1z"

dokploy_config() {
    local url="${CRENEL_DOKPLOY_URL:-}" key="${CRENEL_DOKPLOY_API_KEY:-}" app_id="${CRENEL_DOKPLOY_APP_ID:-}" host="${CRENEL_DOKPLOY_HOST:-}"
    local release_env="${CRENEL_RELEASE_ENV:-${HOME}/.config/crenel/release.env}"
    local dokploy_env="${HOME}/.config/dokploy/.env"
    local line candidate=""

    if [[ -f "${release_env}" ]]; then
        while IFS= read -r line; do
            case "${line}" in
                CRENEL_DOKPLOY_URL=*) [[ -z "${url}" ]] && url="${line#CRENEL_DOKPLOY_URL=}" ;;
                CRENEL_DOKPLOY_API_KEY=*) [[ -z "${key}" ]] && key="${line#CRENEL_DOKPLOY_API_KEY=}" ;;
                CRENEL_DOKPLOY_APP_ID=*) [[ -z "${app_id}" ]] && app_id="${line#CRENEL_DOKPLOY_APP_ID=}" ;;
                CRENEL_DOKPLOY_HOST=*) [[ -z "${host}" ]] && host="${line#CRENEL_DOKPLOY_HOST=}" ;;
            esac
        done < "${release_env}"
    fi

    # Defaults for the live site: the Dokploy instance on host.gad.works and its app.
    [[ -z "${host}" ]] && host="${crenel_default_dokploy_host}"
    [[ -z "${app_id}" ]] && app_id="${crenel_default_dokploy_app_id}"

    if [[ ( -z "${url}" || -z "${key}" ) && -f "${dokploy_env}" ]]; then
        local matched_url="" matched_key=""
        while IFS= read -r line; do
            case "${line}" in
                DOKPLOY_URL=*) candidate="${line#DOKPLOY_URL=}" ;;
                DOKPLOY_API_KEY=*)
                    if [[ -z "${host}" || "${candidate}" == *"${host}"* ]]; then
                        matched_url="${candidate}"
                        matched_key="${line#DOKPLOY_API_KEY=}"
                    fi
                    ;;
            esac
        done < "${dokploy_env}"
        [[ -z "${url}" ]] && url="${matched_url}"
        [[ -z "${key}" ]] && key="${matched_key}"
    fi

    [[ -n "${url}" && -n "${key}" && -n "${app_id}" ]] || return 1
    [[ "${app_id}" =~ ^[A-Za-z0-9_-]+$ ]] || return 1
    print -r -- "${url%/}"
    print -r -- "${key}"
    print -r -- "${app_id}"
}

redeploy_website() {
    local config url key app_id
    local -a parts
    config="$(dokploy_config)" || { print -u2 "WARN: no Dokploy credentials or CRENEL_DOKPLOY_APP_ID; redeploy the website by hand."; return 1; }
    parts=("${(f)config}")
    url="${parts[1]}"
    key="${parts[2]}"
    app_id="${parts[3]}"
    curl -sf -X POST "${url}/api/application.redeploy" \
        -H "x-api-key: ${key}" -H 'Content-Type: application/json' \
        -d "{\"applicationId\":\"${app_id}\"}" >/dev/null \
        || { print -u2 "WARN: website redeploy request failed; redeploy it by hand."; return 1; }
}

# Waits (up to ~5 min) until the live home page names this version.
wait_for_website_version() {
    local version="$1" site_url="${CRENEL_SITE_URL:-https://crenel.ayhan.fyi/}" attempt html
    for attempt in {1..30}; do
        html="$(curl -sf "${site_url}")" || html=""
        [[ "${html}" == *"Crenel ${version} is here"* ]] && return 0
        sleep 10
    done
    return 1
}
