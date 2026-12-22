# Crenel website

The home page, release timeline and 404 page use Astro static output. The Mac preview
follows the approved [Drive v2 prototype](../docs/design/crenel-next.html). The preview
works locally in the browser with sample data. It never requests device permissions.

```sh
cd website
npm install
npm run dev        # http://localhost:4321
npm run build      # static site in dist/
npm run test:keyboard  # Playwright against dist/
```

Needs Node 22.23 or later (see `.nvmrc`).

## Content

- **Releases** come from `../docs/releases/<version>.md`, the same notes the release
  script puts into Sparkle's appcast. Adding a file adds a release to `/releases`. The date
  and the "Latest" mark come from GitHub Releases at build time (git is the fallback).
  `macos/Scripts/release-candidate.sh <version> --publish` redeploys the site through the
  Dokploy API once the release is public and waits until the home page shows the version. A version without a GitHub release shows
  as "Coming soon".
- **Contact** is X only (`src/lib/site.ts`). No email on the site.

## Updating the artwork

From `website/`, install Playwright Chromium (`npx playwright install chromium`) and
the WebP CLI (`cwebp`). Run `node scripts/render-previews.mjs` after the prototype
or app icon changes. The script renders the panels at 2×, extracts the wallpaper
([Roberto Shumski](https://unsplash.com/photos/oYEGPZebzGw)), and builds the brand
assets and social preview from the Mac icon and Today panel. Check the English labels,
panel sizes and button positions in `LiveNotch.astro` against the new renders.

The generated assets live in `public/` and ship with the site. The Docker build does
not need the prototype, macOS sources or a browser.

## Deploy (Dokploy)

- Build type: Dockerfile. Dockerfile path `website/Dockerfile`, build context `.` (the repo
  root, so `docs/releases` is included).
- Build argument `SITE_URL`, for example `https://crenel.ayhan.fyi`. It sets canonical and
  Open Graph URLs; the domain is not written anywhere else in the code.
- The container serves on port 80 (nginx).
