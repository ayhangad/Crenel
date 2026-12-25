// Renders every share image from one layout: public/og.jpg (Mac), public/og-devices.jpg (Mac and
// iPhone, used once the Pocket pages are published) and public/media/pocket/og-<lang>.jpg.
// Start `npm run preview:pocket` first, then run `node scripts/render-share.mjs`.
import { chromium } from '@playwright/test';
import { readFileSync } from 'node:fs';

const data = (type, path) => `data:${type};base64,${readFileSync(path).toString('base64')}`;
const font = (set) => data('font/woff2', `node_modules/@fontsource-variable/geist/files/geist-${set}-wght-normal.woff2`);
const lamps = readFileSync('public/media/lamps.svg', 'utf8');
const mac = (shift = 0) => `<div class="mac" style="translate:${shift}px"><img src="${data('image/webp', 'public/media/today.webp')}"></div>`;

const card = ({ brand, title: [first, second], size, body }) => `<!doctype html><style>
  @font-face { font-family: Geist; src: url(${font('latin')}); font-weight: 100 900; }
  @font-face { font-family: Geist; src: url(${font('latin-ext')}); font-weight: 100 900; unicode-range: U+0100-02BA, U+1E00-1E9F; }
  * { box-sizing: border-box; margin: 0; }
  body { position: relative; width: 1200px; height: 630px; overflow: hidden; text-align: center; color: #f5f5f5; background: radial-gradient(ellipse at 50% 80%, #1a343b, #090a0b 70%); font-family: Geist; }
  header { display: flex; align-items: center; justify-content: center; gap: 13px; padding-top: 44px; font-size: 34px; line-height: 40px; font-weight: 600; letter-spacing: -.04em; }
  header svg { width: 46px; height: auto; }
  h1 { margin-top: 20px; font-size: ${size}px; line-height: 1.08; font-weight: 560; letter-spacing: -.055em; white-space: nowrap; }
  h1 span { color: #9fa5a9; }
  .mac { position: absolute; left: 80px; top: 262px; width: 1040px; height: 650px; background: url(${data('image/webp', 'public/media/forest.webp')}) center bottom / cover; border: 12px solid #030303; border-radius: 36px; box-shadow: 0 0 0 2px #909396; }
  .mac img { width: 526px; border-radius: 0 0 26px 26px; box-shadow: 0 14px 32px #0005; }
  .phone { position: absolute; filter: drop-shadow(0 24px 40px #000a); }
  .wave { position: absolute; left: 0; width: 1200px; height: 200px; }
</style><header>${lamps}${brand}</header><h1>${first}${second}</h1>${body}`;

const browser = await chromium.launch({ args: ['--use-angle=metal', '--enable-gpu'] });
try {
  const context = await browser.newContext({ viewport: { width: 1200, height: 1100 }, deviceScaleFactor: 2, reducedMotion: 'reduce' });
  /** The recording phone of the product page on its own, with the wave that runs behind it. */
  async function phoneOf(lang) {
    const page = await context.newPage();
    await page.goto(`http://127.0.0.1:4391/pocket?lang=${lang}`);
    await page.addStyleTag({ content: '.hero-phone { --phone: 312px !important }' });
    await page.waitForTimeout(1500);
    const title = await page.locator('h1').evaluate((h1) => [h1.firstChild.textContent.trim(), h1.querySelector('span').textContent]);
    const { wave, rise } = await page.evaluate(() => {
      const canvas = document.querySelector('.open > .light');
      return { wave: canvas.toDataURL(), rise: canvas.getBoundingClientRect().top - document.querySelector('.hero-phone .live-phone').getBoundingClientRect().top };
    });
    await page.addStyleTag({ content: 'html, body { background: none !important } body * { visibility: hidden } .hero-phone::before { display: none } .hero-phone .live-phone, .hero-phone .live-phone * { visibility: visible }' });
    // The frame is a shadow around the phone, so keep a margin of 8 px.
    const box = await page.locator('.hero-phone .live-phone').boundingBox();
    const shot = await page.screenshot({ omitBackground: true, fullPage: true, clip: { x: box.x - 8, y: box.y - 8, width: box.width + 16, height: box.height + 16 } });
    await page.close();
    return { title, wave, rise, image: `data:image/png;base64,${shot.toString('base64')}` };
  }
  const [tr, en, de] = await Promise.all(['tr', 'en', 'de'].map(phoneOf));
  const pocket = (phone, size) => ({
    brand: 'Crenel Pocket', title: [phone.title[0], `<br><span>${phone.title[1]}</span>`], size,
    body: `<img class="wave" style="top:${276 + phone.rise}px" src="${phone.wave}"><img class="phone" style="left:436px;top:268px;width:328px" src="${phone.image}">`,
  });
  const cards = {
    'og.jpg': { brand: 'Crenel', title: ['Your Mac’s notch, ', '<span>at work.</span>'], size: 82, body: mac() },
    'og-devices.jpg': { brand: 'Crenel', title: ['Crenel for your Mac ', '<span>and your iPhone.</span>'], size: 66, body: `${mac(-32)}<img class="phone" style="left:889px;top:229px;width:270px" src="${en.image}">` },
    'media/pocket/og-tr.jpg': pocket(tr, 60), 'media/pocket/og-en.jpg': pocket(en, 60), 'media/pocket/og-de.jpg': pocket(de, 60),
  };
  const page = await browser.newPage({ viewport: { width: 1200, height: 630 } });
  for (const [file, content] of Object.entries(cards)) {
    await page.setContent(card(content));
    await page.evaluate(() => Promise.all([document.fonts.ready, ...[...document.images].map((image) => image.decode())]));
    const wide = await page.locator('h1').evaluate((h1) => { const r = document.createRange(); r.selectNodeContents(h1); return r.getBoundingClientRect().width; });
    if (wide > 1080) throw new Error(`The title of ${file} is ${Math.round(wide)} px wide`);
    await page.screenshot({ path: `public/${file}`, type: 'jpeg', quality: 90 });
  }
} finally {
  await browser.close();
}
