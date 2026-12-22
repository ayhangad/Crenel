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
  const jsonLdText = await page.locator('script[type="application/ld+json"]').textContent();
  expect(jsonLdText).toBeTruthy();
  const parsed = JSON.parse(jsonLdText);
  expect(parsed["@type"]).toBe("SoftwareApplication");
  expect(parsed.name).toBe("Crenel");
});

test.describe("without JavaScript", () => {
  test.use({ javaScriptEnabled: false });

  test("reveal sections remain visible when JS is disabled", async ({ page }) => {
    await page.goto("/");
    const opacity = await page.locator(".reveal").first().evaluate((el) => getComputedStyle(el).opacity);
    expect(opacity).toBe("1");
  });
});
