import { readFileSync } from "node:fs";
import { expect, test } from "@playwright/test";

for (const width of [390, 1280]) {
  test(`notch preview and desktop appearance at ${width}px`, async ({ page }) => {
    await page.setViewportSize({ width, height: 850 });
    await page.goto("/");
    const notch = page.locator("#notch");
    const current = notch.locator("img:visible");
    for (const name of ["Meetings", "Tasks", "Today"]) {
      const button = notch.getByRole("button", { name, exact: true });
      await button.click();
      await expect(button).toHaveAttribute("aria-pressed", "true");
      await expect(current).toHaveAttribute("alt", new RegExp(name));
    }
    await notch.getByRole("button", { name: "Preview recording" }).click();
    await expect(current).toHaveAttribute("alt", /Recording panel/);
    await notch.getByRole("button", { name: "Stop recording preview" }).click();
    await expect(notch).toHaveAttribute("data-state", "ready");
    await notch.getByRole("button", { name: /Notch preview/ }).click();
    await notch.getByRole("button", { name: "Preview dictation" }).click();
    await expect(notch).toHaveAttribute("data-state", "dictation");
    await expect(notch.getByText("Let’s meet on Friday.")).toBeVisible();
    for (const theme of ["Light", "Dark"]) {
      await page.getByRole("button", { name: theme, exact: true }).click();
      await expect(page.locator(".window img:visible")).toHaveAttribute("alt", new RegExp(theme, "i"));
    }
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(width);
    await page.evaluate(() => Promise.all([...document.images].filter(i => i.offsetWidth).map(i => i.decode())));
  });
}

test("opening shows the lamps and light paths even without WebGL, then reveals Today", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "no-preference" });
  await page.addInitScript(() => {
    const getContext = HTMLCanvasElement.prototype.getContext;
    HTMLCanvasElement.prototype.getContext = function (type, ...options) {
      return type === "webgl" ? null : getContext.call(this, type, ...options);
    };
  });
  await page.goto("/");
  await page.waitForFunction(() => {
    const canvas = document.querySelector("#notch .emblem");
    if (!canvas) return false;
    const ctx = canvas.getContext("2d");
    const hasLight = (x, y, w, h) =>
      ctx.getImageData(x, y, w, h).data.some((v, i) => i % 4 === 3 && v > 12);
    // Check the outer paths separately from the six bright cells.
    return hasLight(240, 80, 100, 80) && hasLight(480, 180, 32, 36);
  }, null, { timeout: 5000 });
  await expect(page.locator("#notch .intro")).toHaveCount(0);
  await expect(page.locator("#notch [data-panel=today]")).toBeVisible();
});

test("reduced motion skips the welcome animation", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "reduce" });
  await page.goto("/");
  expect(await page.locator("#notch .intro").count()).toBe(0);
  await expect(page.locator("#notch [data-panel=today]")).toBeVisible();
});

test("standalone logo lights up, replays on click and respects reduced motion", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "no-preference" });
  await page.goto("/#crenel-light");
  const logo = page.locator("#crenel-light .standalone");
  const replay = logo.getByRole("button", { name: "Replay Crenel animation" });
  await expect(replay).toBeVisible();
  const lit = () => logo.locator(".emblem").evaluate(canvas => {
    // Sample a lamp in the lower row, away from the light guides.
    return canvas.getContext("2d").getImageData(516, 202, 1, 1).data[3] > 120;
  });
  await expect.poll(lit).toBe(true);
  await replay.click();
  await expect.poll(lit).toBe(false);
  await expect.poll(lit).toBe(true);
  await page.emulateMedia({ reducedMotion: "reduce" });
  await expect(replay).toBeHidden();
  await expect.poll(lit).toBe(true);
  await expect(page.locator("#crenel-light a").first()).toBeVisible();
});

test("FAQ smoothly expands and collapses, with instant keyboard toggles under reduced motion", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "no-preference" });
  await page.goto("/#faq");
  const item = page.locator("#faq details").first();
  const [opening, closing] = await item.evaluate(async details => {
    const height = () => details.getBoundingClientRect().height;
    const toggle = async () => {
      const samples = [height()];
      details.querySelector("summary").click();
      const start = performance.now();
      do {
        await new Promise(requestAnimationFrame);
        samples.push(height());
      } while (performance.now() - start < 420);
      return samples;
    };
    return [await toggle(), await toggle()];
  });
  const closed = opening[0], open = opening.at(-1);
  expect(closing.at(-1)).toBe(closed);
  for (const samples of [opening, closing]) {
    expect(samples.some(h => h > closed && h < open)).toBe(true);
  }
  await page.emulateMedia({ reducedMotion: "reduce" });
  await item.locator("summary").press("Enter");
  await expect(item.locator("p")).toBeVisible();
  expect(await item.evaluate(el => el.getAnimations({ subtree: true }).length)).toBe(0);
  await item.locator("summary").press("Space");
  await expect(item.locator("p")).toBeHidden();
});

test("the setup story follows the scroll, its pips and the fn key", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "no-preference" });
  await page.goto("/#tour");
  const current = page.locator(".story-line .pips [aria-current]");
  const caption = page.locator(".story-line .story[data-on] h3");
  await expect(current).toHaveCount(0);
  await page.getByRole("button", { name: "Notes when it ends" }).click();
  await expect(caption).toHaveText("Notes when it ends");
  await expect(current).toHaveAttribute("data-scene", "notes");
  const lit = () => page.locator(".story-line canvas").evaluate((canvas) => new Promise((done) => requestAnimationFrame(() => {
    const copy = Object.assign(document.createElement("canvas"), { width: 100, height: 40 }).getContext("2d");
    copy.drawImage(canvas, 0, 0, 100, 40);
    done(copy.getImageData(0, 0, 100, 40).data.some((v, i) => i % 4 === 1 && v > 60));
  })));
  await expect.poll(lit).toBe(true);
  await page.getByRole("button", { name: "Hold fn and speak" }).last().click();
  await expect(caption).toHaveText("Hold fn and speak");
  await expect(page.locator(".story-line .fn")).toBeVisible();
});

test("the light scenes stand apart from the app's panels", async ({ page }) => {
  await page.goto("/");
  await expect(page.locator("#tour img")).toHaveCount(0);
  await expect(page.locator("#features canvas")).toHaveCount(0);
  await expect(page.locator("#features .card img")).toHaveCount(5);
});

test("without WebGL 2 the steps stand under each other", async ({ page }) => {
  await page.addInitScript(() => {
    const getContext = HTMLCanvasElement.prototype.getContext;
    HTMLCanvasElement.prototype.getContext = function (type, ...options) {
      return type === "webgl2" ? null : getContext.call(this, type, ...options);
    };
  });
  await page.goto("/#tour");
  await expect(page.locator(".story-line .story")).toHaveCount(6);
  for (const step of await page.locator(".story-line .story").all()) await expect(step).toBeVisible();
  await expect(page.locator(".story-line .stage")).toBeHidden();
});

test("the live build has the Pocket pages with every owner field filled in", async ({ page }) => {
  await page.goto("/");
  await expect(page.locator('.hero a[href="/pocket"]').first()).toBeVisible();
  for (const lang of ["tr", "en", "de"]) for (const name of ["home", "privacy", "support", "terms"]) {
    const html = readFileSync(`dist/pocket/${lang}/${name}.html`, "utf8");
    expect(html).not.toMatch(/<mark>|\{\{/);
  }
});
