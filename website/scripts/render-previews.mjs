// Run from website/ with Playwright Chromium and cwebp installed.
import { chromium } from '@playwright/test';
import { readFileSync, writeFileSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { execFileSync } from 'node:child_process';

const prototype = new URL('../../docs/design/crenel-next.html', import.meta.url);
const html = readFileSync(prototype, 'utf8');
// Desktop photo by Roberto Shumski, https://unsplash.com/photos/oYEGPZebzGw
const [, wallpaper] = html.match(/#wall\{.*?data:image\/webp;base64,([\w+/=]+)/);
execFileSync('cwebp', ['-quiet', '-m', '6', '-sharp_yuv', '-q', '60', '-o', 'public/media/forest.webp', '--', '-'], { input: Buffer.from(wallpaper, 'base64') });

// Localize the rendered text nodes only, leaving the prototype's state machine intact.
const labels = {
  'Bugün': 'Today', 'Toplantılar': 'Meetings', 'Görevler': 'Tasks', 'Dikte': 'Dictation',
  'Sırada': 'Up next', 'Tasarım turu': 'Design review', 'dk': 'min', 'Katıl': 'Join',
  'Araştırma planı': 'Research planning', '15.00 · Yanıt bekliyor': '15:00 · Awaiting response',
  'Reddet': 'Decline', 'Kabul et': 'Accept', 'Günün devamı': 'Later today',
  'Ürün planlaması': 'Product planning', 'Deniz’le öğle yemeği': 'Lunch with Deniz',
  'Lansman hazırlığı': 'Launch prep', 'Dikte et': 'Dictate', 'Kaydet': 'Record',
  'İlk kurulum değerlendirmesi': 'Onboarding review', 'Dün': 'Yesterday', 'Pazartesi': 'Monday',
  'Mobil ekip': 'Mobile team', 'İşleniyor': 'Processing', 'Yol haritası': 'Roadmap',
  'Mira ile bire bir': '1:1 with Mira', 'Müşteri görüşmeleri': 'Customer interviews',
  'Metne çevrilemedi': 'Transcription failed', 'Arşiv': 'Archive',
  'Güncel takvimi Ece’ye gönder': 'Send the updated schedule to Ece',
  'Kurulum metnini gözden geçir': 'Review onboarding copy', 'Ekip sunumunu hazırla': 'Prepare the team slides',
  'Ekip buluşması için yer ayır': 'Book a venue for the team offsite',
  'Araştırma notlarını Deniz’le paylaş': 'Share research notes with Deniz',
  'Lansman tarihini kesinleştir': 'Confirm the launch date', 'Yarın': 'Tomorrow', 'Cuma': 'Friday',
  'Ara': 'Search', 'Son toplantılar': 'Recent meetings', 'Ayarlar': 'Settings',
  '13 Mayıs Çarşamba': 'Wednesday, May 13', 'Toplantıya katıl': 'Join meeting', 'Görevleri gör': 'View tasks',
  'Kayıt sürüyor': 'Recording', 'Mikrofon': 'Microphone', 'Sistem': 'System', 'Duraklat': 'Pause',
  'Bitir': 'Stop', 'Canlı transkript': 'Live transcript', 'İlk denemeye kaç kişi katılacak?': 'How many people will test the prototype?',
  'Altı kişiyle başlayabiliriz.': 'Let’s start with six.', 'Vazgeç': 'Cancel', 'Yaz': 'Insert',
};

// Icon Composer uses the six-lamp glyph at 1.5× on a 1024 pt canvas.
const lamps = readFileSync(new URL('../../macos/Crenel/AppIcon.icon/Assets/lamps.svg', import.meta.url), 'utf8');
writeFileSync('public/media/lamps.svg', lamps);
const icon = (radius = 220) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="bg" x1="15%" y1="0%" x2="85%" y2="100%">
      <stop stop-color="#131313"/><stop offset="1" stop-color="#030303"/>
    </linearGradient>
  </defs>
  <rect width="1024" height="1024" rx="${radius}" fill="url(#bg)"/>
  <g transform="translate(158 290) scale(1.5)">${lamps}</g>
</svg>`;
writeFileSync('public/favicon.svg', icon());

async function renderBrand(browser) {
  const page = await browser.newPage({ viewport: {width: 1200, height: 630} });
  for (const [file, size, radius] of [['media/app-icon', 256, 220], ['apple-touch-icon', 180, 0]]) {
    await page.setContent(`<style>body { margin: 0; } body > svg { width: ${size}px; }</style>${icon(radius)}`);
    await page.locator('body > svg').screenshot({path: `public/${file}.png`, omitBackground: true});
  }
}

const temp = mkdtempSync(tmpdir() + '/crenel-');
const browser = await chromium.launch();
try {
  const page = await browser.newPage({
    viewport: { width: 1440, height: 940 }, deviceScaleFactor: 2, reducedMotion: 'reduce',
  });
  await page.goto(prototype.href);
  await page.addStyleTag({ content: `
    #notch, #notch #glass, #app { border-radius: 0 !important }
    #wall, #mac, #rail, #deck, #drawer, #returnLab { visibility: hidden !important }
    body.light #side { background: #eef0f2 !important }
    body:not(.light) #side { background: #212226 !important }
  ` });
  for (const scene of ['today', 'meetings', 'tasks', 'record', 'listen', 'desktopWindow', 'desktopLight']) {
    const selector = scene.startsWith('desktop') ? '#app' : '#notch';
    await page.evaluate(id => {
      perms.fill(1);
      seconds = 754;
      document.body.classList.toggle('light', id === 'desktopLight');
      go(id === 'desktopLight' ? 'desktopWindow' : id);
      clearLater();
    }, scene);
    await page.waitForTimeout(400);
    const panel = page.locator(selector);
    await panel.evaluate((el, labels) => {
      const words = el.querySelector('#words');
      if (words) words.textContent = 'Let’s meet on Friday.';
      el.querySelectorAll('input').forEach(field => { field.placeholder = el.querySelector('.taskEntry') ? 'Add a task…' : 'Search meetings'; });
      const tree = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
      while (tree.nextNode()) {
        const node = tree.currentNode;
        const key = node.data.trim();
        if (Object.hasOwn(labels, key)) node.data = node.data.replace(key, labels[key]);
      }
    }, labels);
    const {width, height} = await panel.boundingBox();
    console.log(scene, width, height, (await panel.innerText()).replaceAll('\n', ' / '));
    await panel.screenshot({ path: temp + '/panel.png' });
    execFileSync('cwebp', ['-quiet', '-lossless', temp + '/panel.png', '-o', 'public/media/' + scene + '.webp']);
  }
  await renderBrand(browser);
} finally {
  await browser.close();
  rmSync(temp, { recursive: true });
}
