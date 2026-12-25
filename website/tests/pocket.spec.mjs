import { expect, test } from "@playwright/test";
import { pickLanguage } from "../server/pocket.mjs";

test.use({ baseURL: "http://127.0.0.1:4391" });
const pages = ["", "/privacy", "/support", "/terms"];
const headings = {
  tr: ["Konuşmayı kaydet. Aradığın cümleyi yeniden dinle.", "Crenel Pocket gizlilik politikası", "Crenel Pocket desteği", "Crenel Pocket kullanım koşulları"],
  en: ["Record a conversation. Play back the line you need.", "Crenel Pocket privacy policy", "Crenel Pocket support", "Crenel Pocket terms of use"],
  de: ["Nimm das Gespräch auf. Hör die entscheidende Stelle noch einmal.", "Datenschutzerklärung für Crenel Pocket", "Hilfe zu Crenel Pocket", "Nutzungsbedingungen für Crenel Pocket"],
};

test("an explicit language wins, then Accept-Language by weight, then English", () => {
  expect(pickLanguage("de", "tr")).toBe("de");
  expect(pickLanguage(null, "fr-FR,de;q=0.5,tr-TR;q=0.8")).toBe("tr");
  expect(pickLanguage("xx", "en-GB")).toBe("en");
  expect(pickLanguage(null, "tr;q=0, fr")).toBe("en");
  expect(pickLanguage(null, undefined)).toBe("en");
});

test("the bare address answers in the browser's language and tells caches", async ({ request }) => {
  for (const path of pages) for (const lang of ["tr", "en", "de"]) {
    const response = await request.get(`/pocket${path}`, { headers: { "Accept-Language": `${lang};q=0.9,fr;q=0.5` }, maxRedirects: 0 });
    expect(response.status()).toBe(200);
    expect(response.headers()).toMatchObject({ "content-language": lang, vary: "Accept-Language", "cache-control": "private, no-cache" });
    expect(await response.text()).toContain(`<html lang="${lang}"`);
  }
  expect((await request.get("/pocket/nothing")).status()).toBe(404);
  expect((await request.get("/pocket/tr/privacy")).status()).toBe(404);
  for (const path of pages) expect((await request.post(`/pocket${path}`, { form: {} })).status()).toBe(405);
});

test.describe("without JavaScript", () => {
  test.use({ javaScriptEnabled: false });

  for (const lang of ["tr", "en", "de"]) test(`all four pages read, link and keep ${lang}`, async ({ page }) => {
    for (const [i, path] of pages.entries()) {
      await page.goto(`/pocket${path}?lang=${lang}`);
      await expect(page.locator("h1")).toHaveText(headings[lang][i]);
      await expect(page.locator("h1")).toBeVisible();
      const links = await page.locator('main a[href^="/pocket"], footer a[href^="/pocket"]').evaluateAll((all) => all.map((a) => a.getAttribute("href")));
      expect(links.every((href) => href.includes(`lang=${lang}`))).toBe(true);
      for (const doc of pages) expect(links.some((href) => href.startsWith(`/pocket${doc}?`))).toBe(true);
      await expect(page.locator("body")).not.toContainText(/\{\{/);
    }
  });

  test("privacy requests lead to the email address, and no page has a form", async ({ page }) => {
    for (const [lang, link] of [["tr", "Özel başvuru gönder"], ["en", "Send a private request"], ["de", "Vertrauliche Anfrage senden"]]) {
      await page.goto(`/pocket/privacy?lang=${lang}`);
      await page.getByRole("link", { name: link }).click();
      await expect(page).toHaveURL(`/pocket/support?lang=${lang}#privacy-request`);
      await expect(page.locator("#privacy-request")).toBeInViewport();
      const mail = page.locator("main").getByRole("link", { name: "crenel@ayhan.fyi" });
      await expect(mail).toHaveAttribute("href", "mailto:crenel@ayhan.fyi?subject=Crenel%20Pocket");
      await expect(mail).toBeInViewport();
      await expect(page.locator("form")).toHaveCount(0);
    }
  });
});

test("shared links show an image in the page's language", async ({ request }) => {
  const images = new Set();
  for (const [path, locale] of [["/", "en_US"], ["/pocket?lang=tr", "tr_TR"], ["/pocket?lang=en", "en_US"], ["/pocket?lang=de", "de_DE"]]) {
    const html = await (await request.get(path)).text();
    const image = html.match(/property="og:image" content="([^"]+)"/)[1];
    expect(html).toContain(`property="og:locale" content="${locale}"`);
    expect(image).toMatch(/\?v=\w{12}$/);
    expect((await request.get(image)).headers()["content-type"]).toBe("image/jpeg");
    images.add(image);
  }
  expect(images.size).toBe(4);
});

test("search engines get one address per language that agrees everywhere", async ({ request }) => {
  const site = "https://crenel.ayhan.fyi";
  const sitemap = await (await request.get("/sitemap.xml")).text();
  for (const path of pages) for (const lang of ["tr", "en", "de"]) {
    const own = `/pocket${path}${lang === "en" ? "" : `?lang=${lang}`}`;
    expect(sitemap).toContain(`<loc>${site}${own}</loc>`);
    const html = await (await request.get(own)).text();
    expect(html).toContain(`<html lang="${lang}"`);
    expect(html.match(/<h1/g)).toHaveLength(1);
    const { "@graph": graph } = JSON.parse(html.match(/<script type="application\/ld\+json">(.*?)<\/script>/s)[1]);
    const trail = graph.find((item) => item["@type"] === "BreadcrumbList").itemListElement;
    expect(trail.at(-1).item).toBe(site + own);
  }
});

test("the page does not jump while it loads on a phone", async ({ page }) => {
  await page.addInitScript(() => { window.moved = 0; new PerformanceObserver((list) => list.getEntries().forEach((entry) => { window.moved += entry.value; })).observe({ type: "layout-shift", buffered: true }); });
  await page.setViewportSize({ width: 390, height: 844 });
  for (const path of ["/", "/pocket?lang=en", "/pocket?lang=tr"]) {
    await page.goto(path);
    await page.waitForTimeout(2600);
    expect(await page.evaluate(() => window.moved), path).toBeLessThan(.1);
  }
});

for (const scheme of ["light", "dark"]) test(`nothing overflows at 320px or with 200% text in ${scheme}`, async ({ page }) => {
  await page.emulateMedia({ colorScheme: scheme, reducedMotion: "reduce" });
  for (const [width, zoom] of [[320, 1], [390, 1], [430, 1], [390, 2], [1280, 2]]) {
    await page.setViewportSize({ width, height: 800 });
    for (const path of pages) for (const lang of ["tr", "de"]) {
      await page.goto(`/pocket${path}?lang=${lang}`);
      if (zoom > 1) await page.addStyleTag({ content: `main :is(h1,h2,p,li,a,button):not(.live-phone *){ font-size: ${17 * zoom}px !important }` });
      expect(await page.evaluate(() => document.documentElement.scrollWidth), `${path} ${lang} ${width}`).toBeLessThanOrEqual(width);
      // The hero clips what leaves the screen, so the page width alone does not show it.
      const cut = await page.evaluate(() => [...document.querySelectorAll(".cta-row .key")].filter((a) => { const r = a.getBoundingClientRect(); return r.left < 0 || r.right > innerWidth; }).length);
      if (zoom === 1) expect(cut, `${path} ${lang} ${width}`).toBe(0);
    }
  }
});

test("reading pages keep enough contrast in both appearances", async ({ page }) => {
  for (const scheme of ["light", "dark"]) {
    await page.emulateMedia({ colorScheme: scheme });
    await page.goto("/pocket/support?lang=en");
    const ratios = await page.evaluate(() => {
      const ctx = document.createElement("canvas").getContext("2d", { willReadFrequently: true });
      const light = (colour) => {
        ctx.fillStyle = colour; ctx.fillRect(0, 0, 1, 1);
        const [r, g, b] = [...ctx.getImageData(0, 0, 1, 1).data].map((v) => (v /= 255) <= .04045 ? v / 12.92 : ((v + .055) / 1.055) ** 2.4);
        return .2126 * r + .7152 * g + .0722 * b;
      };
      const paper = light(getComputedStyle(document.body).backgroundColor);
      return [...document.querySelectorAll("main :is(h1,h2,p,a), footer :is(a,span), header a")].map((el) => {
        const ink = light(getComputedStyle(el).color);
        return (Math.max(ink, paper) + .05) / (Math.min(ink, paper) + .05);
      });
    });
    expect(Math.min(...ratios)).toBeGreaterThan(4.5);
  }
});

test("one menu holds the languages and keeps the page", async ({ page }) => {
  await page.goto("/pocket/terms?lang=en");
  const menu = page.locator(".langs summary");
  await expect(menu).toHaveText("English");
  await expect(page.getByRole("link", { name: "Deutsch" })).toBeHidden();
  await menu.focus();
  await page.keyboard.press("Enter");
  await expect(page.getByRole("link", { name: "Deutsch" })).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(page.getByRole("link", { name: "Deutsch" })).toBeHidden();
  await expect(menu).toBeFocused();
  await menu.click();
  await page.getByRole("link", { name: "Deutsch" }).click();
  await expect(page).toHaveURL("/pocket/terms?lang=de");
  await expect(menu).toHaveText("Deutsch");
});

test.describe("the recording on the product page", () => {
  test("starts by itself, can be paused and finished", async ({ page }) => {
    await page.goto("/pocket?lang=en");
    const phone = page.locator(".hero-phone .live-phone");
    await expect(phone).toHaveAttribute("data-state", "recording", { timeout: 8000 });
    await phone.getByRole("button", { name: "Pause" }).click();
    await expect(phone).toHaveAttribute("data-state", "paused");
    await phone.getByRole("button", { name: "Finish" }).click();
    await expect(phone).toHaveAttribute("data-state", "ready");
  });

  test("can be played from a word and with the keyboard", async ({ page }) => {
    await page.goto("/pocket?lang=en");
    const panel = page.locator(".panel"), time = panel.locator("output");
    await panel.locator("[data-at]").filter({ hasText: "prints" }).click();
    await expect(time).toHaveText(/00:1[6-9]/);
    await expect(panel.locator(".now")).toHaveCount(1);
    await panel.getByRole("button", { name: "Pause" }).click();
    await panel.getByRole("slider").focus();
    await page.keyboard.press("Home");
    await expect(time).toHaveText("00:00");
    await panel.getByRole("button", { name: "Play recording" }).click();
    await expect(time).toHaveText("00:01");
  });

  test("the features are plain sections that scroll normally", async ({ page }) => {
    await page.goto("/pocket?lang=de");
    expect(await page.evaluate(() => [...document.querySelectorAll("main *")].filter((el) => ["sticky", "fixed"].includes(getComputedStyle(el).position)).length)).toBe(0);
  });

  test("stands still with reduced motion", async ({ page }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    await page.goto("/pocket?lang=de");
    await expect(page.locator(".hero-phone .live-phone")).toHaveAttribute("data-state", "recording");
    await expect(page.locator(".turn .wait")).toHaveCount(0);
  });
});

test("both product pages have the same sections in the same order", async ({ page }) => {
  const parts = () => page.evaluate(() => ["hero", "tour", "features", "cards", "window", "device", "bridge", "other", "privacy", "faq", "final"]
    .flatMap((name) => { const el = document.querySelector(`main :is(.${name}, #${name})`); return el ? [[name, el.getBoundingClientRect().top + scrollY]] : []; })
    .sort((a, b) => a[1] - b[1]).map(([name]) => ({ window: "showcase", device: "showcase", bridge: "device", other: "device" })[name] ?? name));
  const style = () => page.evaluate(() => ["h1", "#features h2", ".card", "#features .card h3", "#faq h2", ".nav"].map((s) => {
    const c = getComputedStyle(document.querySelector(s));
    return [c.fontSize, c.fontWeight, c.color, c.backgroundImage, c.borderRadius, c.textAlign].join();
  }).concat(getComputedStyle(document.body).backgroundColor));
  await page.goto("/");
  const mac = [[...new Set(await parts())], await style()];
  await page.goto("/pocket?lang=en");
  const iphone = [[...new Set(await parts())], await style()];
  expect(iphone).toEqual(mac);
});

test("the Mac page leads to the iPhone and back", async ({ page }) => {
  await page.goto("/");
  await expect(page.locator("h1")).toHaveText("Crenel for your Mac and your iPhone.");
  await expect(page.locator(".bridge")).toHaveAttribute("data-run", "");
  await page.evaluate(() => { const r = document.querySelector(".bridge").getBoundingClientRect(); scrollTo({ top: r.bottom + scrollY - innerHeight, behavior: "instant" }); });
  await expect(page.locator(".bridge .live-phone")).toHaveAttribute("data-state", "recording");
  await expect(page.locator(".bridge .say")).toHaveCSS("opacity", "1");
  await page.getByRole("link", { name: "See Crenel Pocket" }).click();
  await expect(page).toHaveURL("/pocket");
  // The App Store page is not public yet, so nothing links to it.
  await expect(page.locator('a[href*="apps.apple.com/app/"]')).toHaveCount(0);
  await expect(page.locator("main").getByText("Coming soon to the App Store")).toHaveCount(2);
  await page.locator(".open").getByRole("link", { name: "Crenel for macOS" }).click();
  await expect(page).toHaveURL("/");
  await page.locator(".hero").getByRole("link", { name: "Crenel for iPhone", exact: true }).click();
  await expect(page).toHaveURL("/pocket");
  // An ordinary page change: the phone does not travel between the pages.
  expect(await page.evaluate(() => [...document.querySelectorAll("*")].filter((el) => !["none", "root"].includes(getComputedStyle(el).viewTransitionName)).length)).toBe(0);
  expect(await page.evaluate(() => [...document.styleSheets].some((sheet) => [...sheet.cssRules].some((rule) => rule.cssText.includes("@view-transition"))))).toBe(false);
  await page.goto("/");
  for (const width of [320, 390, 768, 1024]) {
    await page.setViewportSize({ width, height: 800 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(width);
  }
});

test("the Lock Screen pauses and finishes, then records again", async ({ page }) => {
  await page.goto("/pocket?lang=en");
  const lock = page.locator(".lock");
  await lock.scrollIntoViewIfNeeded();
  await expect(lock).toHaveAttribute("data-state", "recording");
  await lock.getByRole("button", { name: "Pause" }).click();
  await expect(lock).toHaveAttribute("data-state", "paused");
  await lock.getByRole("button", { name: "Finish" }).click();
  await expect(lock).toHaveAttribute("data-state", "ready");
  await expect(lock).toHaveAttribute("data-state", "recording");
});

test("a voice memo is on the left of the line and its text on the right", async ({ page }) => {
  await page.goto("/pocket?lang=en");
  await page.locator(".turn").scrollIntoViewIfNeeded();
  await page.locator(".turn").evaluate((el) => el.scrollIntoView({ block: "center", behavior: "instant" }));
  await expect(page.locator(".turn .wait")).toHaveCount(0, { timeout: 9000 });
  for (const width of [320, 1280]) {
    await page.setViewportSize({ width, height: 800 });
    for (const row of await page.locator(".turn .row").all()) {
      const [sound, text] = [await row.locator("svg").boundingBox(), await row.locator("p").boundingBox()];
      expect(sound.x + sound.width).toBeLessThanOrEqual(text.x + 1);
    }
  }
});
