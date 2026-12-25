import { expect, test } from "@playwright/test";

test("release notes disclose where recordings and transcript text are processed", async ({ page }) => {
  await page.goto("/releases");
  const notes = page.locator("article[id='v1.0'] .prose");
  await expect(notes).toContainText("Apple Speech transcribes meeting audio on your Mac by default");
  await expect(notes).toContainText("Choosing ElevenLabs sends it the combined recording");
  await expect(notes).toContainText("Choosing OpenAI or Anthropic sends transcript text to that provider");
  await expect(notes).toContainText("Claude Code sends text to Anthropic");
});

test("site previews describe the on-device defaults", async ({ page }) => {
  await page.goto("/");
  for (const selector of ["meta[name=description]", 'meta[property="og:description"]']) {
    await expect(page.locator(selector)).toHaveAttribute("content", /On-device transcription and notes by default/);
  }
});

test("FAQ and privacy panel accurately disclose dictation, Codex, and Agent screenshot handling", async ({ page }) => {
  await page.goto("/");
  const body = page.locator("body");
  await expect(body).toContainText("If dictation clean-up uses an OpenAI or Anthropic API key, the dictated text goes to that provider; Claude Code and Codex are not used for dictation clean-up.");
  await expect(body).not.toContainText("If dictation clean-up uses OpenAI, Anthropic or Claude Code");
  await expect(body).toContainText("Choosing OpenAI or Codex sends transcript text (and any meeting screenshots you share in Agent chat) to OpenAI.");
  await expect(body).toContainText("Claude Code sends meeting text and shared screenshots to Anthropic, and Codex sends them to OpenAI");
});

test("Download buttons fetch the newest DMG directly, GitHub stays a separate link", async ({ page }) => {
  await page.goto("/");
  const downloads = page.locator('a:has-text("Download")');
  const count = await downloads.count();
  expect(count).toBeGreaterThan(0);
  for (let index = 0; index < count; index += 1) {
    await expect(downloads.nth(index)).toHaveAttribute("href", "https://github.com/ayhangad/Crenel/releases/latest/download/Crenel.dmg");
  }
  const github = page.locator(".hero .cta-row").getByRole("link", { name: "GitHub" });
  await expect(github).toBeVisible();
  await expect(github).toHaveAttribute("href", "https://github.com/ayhangad/Crenel");
  await expect(github).toHaveAttribute("target", "_blank");
  await expect(github).toHaveAttribute("rel", /noopener/);
  await expect(github.locator("svg")).toHaveCount(1);
});

test("Meet recording disclosures cover the system mix and manual mute", async ({ page }) => {
  await page.goto("/");
  await expect(page.locator("body")).toContainText("Meet recordings can include sounds from other apps");
  await expect(page.locator("body")).toContainText("turn off your mic in Crenel too");
  await expect(page.locator("body")).not.toContainText("Muted, nothing of yours is kept");
});
