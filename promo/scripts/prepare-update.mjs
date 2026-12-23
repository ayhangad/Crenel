// Reuse the site's approved Drive artwork and sample the prototype for the
// additional states that only occur in this film. No running site is required.
import { createRequire } from 'node:module';
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

const site = createRequire(new URL('../../website/package.json', import.meta.url));
const { chromium } = site('playwright');
const sharp = site('sharp');
const output = 'public/update/';
mkdirSync(output, { recursive: true });
for (const name of ['forest', 'record']) {
  copyFileSync(`../website/public/media/${name}.webp`, output + name + '.webp');
}
const browser = await chromium.launch({ args: ['--enable-unsafe-swiftshader'] });
try {
  // Render once, offline, so parallel Remotion tabs get identical light frames.
  const lights = await browser.newPage();
  await lights.setContent('<canvas class="light" width="992" height="344"></canvas><canvas class="emblem" width="992" height="344"></canvas>');
  const fragment = readFileSync('../website/src/lib/notch-light.frag', 'utf8');
  const source = readFileSync('../website/src/lib/crenelLight.ts', 'utf8')
    .replace("import fragment from './notch-light.frag?raw';", () => 'const fragment = ' + JSON.stringify(fragment) + ';')
    .replaceAll('export ', '');
  await lights.addScriptTag({ content: stripTypeScriptTypes(source) + '\nwindow.paint = createLight(document.body);' });
  for (let frame = 0; frame <= 40; frame++) {
    const data = await lights.evaluate(i => {
      window.paint(i / 40);
      const light = document.querySelector('.light');
      if (light.hidden) throw new Error('WebGL is required for the light pass');
      const buffer = document.createElement('canvas');
      buffer.width = light.width;
      buffer.height = light.height;
      const ctx = buffer.getContext('2d');
      ctx.drawImage(light, 0, 0);
      ctx.drawImage(document.querySelector('.emblem'), 0, 0);
      return buffer.toDataURL().split(',')[1];
    }, frame);
    writeFileSync(output + 'light-' + frame + '.png', Buffer.from(data, 'base64'));
  }
  const page = await browser.newPage({ viewport: {width: 1440, height: 940}, deviceScaleFactor: 2, reducedMotion: 'reduce' });
  await page.goto(new URL('../../docs/design/crenel-next.html', import.meta.url).href);
  await page.addStyleTag({content: `
    #notch, #glass { border-radius: 0 !important }
    #wall, #mac, #rail, #deck, #drawer, #returnLab { visibility: hidden !important }
  `});
  const notch = page.locator('#notch');
  // Capture the segmented timer separately so it ticks over the live VU meters.
  for (let clock = 744; clock <= 748; clock++) {
    await page.evaluate(value => {
      perms.fill(1);
      seconds = value;
      go('record');
      clearLater();
    }, clock);
    await page.waitForTimeout(350);
    const image = sharp(await notch.screenshot());
    await image.extract({left:36,top:174,width:232,height:94}).png().toFile(output + 'time-' + clock + '.png');
  }
} finally {
  await browser.close();
}
