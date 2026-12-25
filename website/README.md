# Crenel website

The home page, release timeline and 404 page use Astro static output. The Mac preview
follows the approved [Drive v2 prototype](../docs/design/crenel-next.html). The preview
works locally in the browser with sample data. It never requests device permissions.

```sh
cd website
npm install
npm run dev        # http://localhost:4321
npm run build      # static site in dist/
npm test           # Playwright, builds the Pocket preview itself (run `npm run build` first)
npm run preview:pocket # the site with the Pocket pages on http://127.0.0.1:4391
```

Needs Node 22.23 or later (see `.nvmrc`).

## Content

- **Releases** come from `../docs/releases/<version>.md`, the same notes the release
  script puts into Sparkle's appcast. Adding a file adds a release to `/releases`. The date
  and the "Latest" mark come from GitHub Releases at build time (git is the fallback).
  `macos/Scripts/release-candidate.sh <version> --publish` redeploys the site through the
  Dokploy API once the release is public and waits until the home page shows the version. A version without a GitHub release shows
  as "Coming soon".
- **Contact** is `crenel@ayhan.fyi` and X (`src/lib/site.ts`). Cloudflare Email Routing forwards the
  address. `Base.astro` turns off Cloudflare's email obfuscation so it also works without JavaScript.

## Page layout

The Mac page (`src/pages/index.astro`) and the iPhone page (`src/pages/pocket/[lang]/home.astro`)
share one skeleton, and `tests/pocket.spec.mjs` compares their order and styles:

1. hero with the product and two buttons (`MacLinks.astro`, `pocket/StoreLinks.astro`)
2. one animation on its own (`SetupStory.astro`, `pocket/Import.astro`)
3. features: one wide card and four half cards (`Card.astro` in a `.cards` grid)
4. a showcase (the desktop window, the Lock Screen)
5. the other device (`pocket/PocketBridge.astro`, `pocket/MacBridge.astro`)
6. privacy, questions, closing mark (`Privacy.astro`, `Faq.astro`, `Final.astro`)

The iPhone page adds its plans before the other device. `Section.astro` gives a section its label,
heading and text; `Nav.astro` and `Footer.astro` serve every page. Type, spacing, colours and the card
frame are in `src/styles/global.css`; a page has no background or heading size of its own.

Animations and app panels never share a section. `src/lib/light/` draws the setup's light scenes with
WebGL 2; without it the six steps are a plain list. The app's panels are in the feature cards.

## Crenel Pocket pages

`/pocket`, `/pocket/privacy`, `/pocket/support` and `/pocket/terms` are permanent addresses used by
the App Store listing. Each answers in Turkish, English or German: `?lang=` first, then the
browser's language, then English.

- **The product page** uses one sample recording (`src/pocket/recording.ts`, the one in the app's
  store captures). `Hero.astro` holds `LivePhone.astro`, the app's recording screen as HTML measured
  in the app's points, and its wave across the page. `Import.astro` keeps the sound on the left of the
  line and the text on the right. `Lock.astro` is the Live Activity from the app's `PocketWidgets`.
  Nothing on this page is tied to scrolling. On the home page `PocketBridge.astro` turns the Mac's
  notch into the phone.
- **Texts** live in `src/pocket/content/<page>.<lang>.md` and `src/pocket/copy.ts`. They are written
  in the Pocket repository; copy changes over without rewording them. That copy still describes a
  support form: keep the email address in `support` and in the support sentence of `privacy`.
- **Owner fields** (`{{operator}}`, `{{effectiveDate}}` and so on) are filled per language in
  `src/pocket/owner.json`. While one is empty, the Pocket pages, their links and their sitemap entries
  are left out of the build and the Mac site ships as usual. `POCKET_PREVIEW=1` builds them with the
  empty fields marked; it refuses to run together with `SITE_URL`.
- **Earlier versions** of the privacy text and terms stay readable: before a change, copy the old
  files to `src/pocket/content/archive/<date>/` under the same names.
- **Server.** `server/pocket.mjs` runs next to nginx in the same container and picks the language. It
  has no dependencies and needs no environment variables.
- **The App Store link** is `APP_STORE` in `src/pocket/pocket.ts`. While `STORE_OPEN` is `false`, the
  pages say the app is coming soon and nothing links to the store. Set it to `true` once the page is
  public.

## Search and AI assistants

- `src/lib/schema.ts` holds the structured data: the app, its author and the FAQ on the Mac page, the
  version list on `/releases`, the iPhone app and breadcrumbs on the Pocket pages. It repeats only what
  the page says. There are no ratings, because there are none to show.
- `src/lib/faqs.ts` feeds the FAQ, its structured data and `/llms.txt`.
- `/sitemap.xml` dates the pages by the newest release and lists the languages of the Pocket pages.
  English is `/pocket` without `?lang=`; Turkish and German keep theirs (`pocketCanonical`).
- After a deploy, `npm run indexnow` reports the addresses to Bing and the other IndexNow engines. The
  key is the 32-character `.txt` file in `public/`.
- Cloudflare adds its managed rules above `public/robots.txt` for the whole `ayhan.fyi` zone. They stop
  AI training crawlers (GPTBot, ClaudeBot) and let search crawlers in.

## Updating the artwork

From `website/`, install Playwright Chromium (`npx playwright install chromium`) and
the WebP CLI (`cwebp`). Run `node scripts/render-previews.mjs` after the prototype
or app icon changes. The script renders the panels at 2×, extracts the wallpaper
([Roberto Shumski](https://unsplash.com/photos/oYEGPZebzGw)), and builds the brand
assets from the Mac icon. Check the English labels,
panel sizes and button positions in `LiveNotch.astro` against the new renders.

The images shown for shared links share one layout. With `npm run preview:pocket` running, render all
of them with `node scripts/render-share.mjs`: `og.jpg`, `og-devices.jpg` (used once the Pocket pages
are published) and `media/pocket/og-<lang>.jpg`.

The generated assets live in `public/` and ship with the site. The Docker build does
not need the prototype, macOS sources or a browser.

## Deploy (Dokploy)

- Build type: Dockerfile. Dockerfile path `website/Dockerfile`, build context `.` (the repo
  root, so `docs/releases` is included).
- Build argument `SITE_URL`, for example `https://crenel.ayhan.fyi`. It sets canonical and
  Open Graph URLs; the domain is not written anywhere else in the code.
- The container serves on port 80 (nginx). Node runs beside it for `/pocket` only.
