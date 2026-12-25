import { expect, test } from "@playwright/test";

test("skip link targets #main on every page", async ({ page }) => {
  for (const path of ["/", "/releases", "/404"]) {
    await page.goto(path);
    const skip = page.locator('a.skip-link[href="#main"]');
    await expect(skip).toHaveCount(1);
    await expect(page.locator("main#main")).toHaveCount(1);
  }
});

test("LiveNotch keeps #notch-today outside the button with lazy descriptive image", async ({ page }) => {
  await page.goto("/");
  const trigger = page.getByRole("button", { name: /Notch preview/ });
  await expect(trigger.locator("#notch-today")).toHaveCount(0);
  const panelImg = page.locator("#notch-today img:visible");
  await expect(panelImg).toHaveAttribute("loading", "lazy");
  await expect(panelImg).toHaveAttribute("decoding", "async");
  await expect(panelImg).toHaveAttribute("alt", /Today panel/);
});

test("narrow viewports keep Features, Privacy, and Releases accessible via Menu", async ({ page }) => {
  await page.setViewportSize({ width: 900, height: 720 });
  await page.goto("/");
  const summary = page.locator("#nav-menu > summary");
  await expect(summary).toBeVisible();
  await summary.click();
  await expect(page.locator("#nav-menu a", { hasText: "Features" })).toBeVisible();
  await expect(page.locator("#nav-menu a", { hasText: "Privacy" })).toBeVisible();
  await expect(page.locator("#nav-menu a", { hasText: "Releases" })).toBeVisible();
});

test("SEO metadata: 404 is noindex without canonical, home emits SoftwareApplication JSON-LD", async ({ page }) => {
  await page.goto("/404");
  await expect(page.locator('meta[name="robots"]')).toHaveAttribute("content", "noindex");
  await expect(page.locator('link[rel="canonical"]')).toHaveCount(0);

  await page.goto("/");
  const { "@graph": graph } = JSON.parse(await page.locator('script[type="application/ld+json"]').textContent());
  const app = graph.find((item) => item["@type"] === "SoftwareApplication");
  expect(app.name).toBe("Crenel");
  expect(app.offers.price).toBe("0");
  // The answers in the structured data are the ones on the page.
  const { mainEntity } = graph.find((item) => item["@type"] === "FAQPage");
  expect(mainEntity.map((q) => [q.name, q.acceptedAnswer.text])).toEqual(await page.locator("#faq details").evaluateAll((all) => all.map((d) => [d.querySelector("summary").textContent.trim(), d.querySelector("p").textContent])));
});

test.describe("without JavaScript", () => {
  test.use({ javaScriptEnabled: false });

  test("reveal sections remain visible when JS is disabled", async ({ page }) => {
    await page.goto("/");
    const opacity = await page.locator(".reveal").first().evaluate((el) => getComputedStyle(el).opacity);
    expect(opacity).toBe("1");
  });
});

test("every page has one h1, a title and a description of a readable length", async ({ page }) => {
  for (const path of ["/", "/releases"]) {
    await page.goto(path);
    await expect(page.locator("h1")).toHaveCount(1);
    expect((await page.title()).length).toBeLessThanOrEqual(65);
    expect((await page.locator("meta[name=description]").getAttribute("content")).length).toBeLessThanOrEqual(165);
  }
});

test("llms.txt and the sitemap describe every page", async ({ request }) => {
  const llms = await (await request.get("/llms.txt")).text();
  expect(llms).toMatch(/^# Crenel\n\n> Crenel is a free, open-source Mac app/);
  expect(llms).toContain("## Crenel Pocket for iPhone");
  const sitemap = await (await request.get("/sitemap.xml")).text();
  expect(sitemap.match(/<loc>/g)).toHaveLength(14);
  expect(sitemap.match(/<lastmod>/g)).toHaveLength(8);
});
