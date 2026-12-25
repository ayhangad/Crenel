#!/usr/bin/env node
// Tıklanan öğelerin yerini ölçer (src/films/main/targets.json) ve istenen anların görüntüsünü alır.
//   node scripts/probe.mjs [--shots 3.2,9,...]
import { createRequire } from 'node:module';
import fs from 'node:fs';
import { pathToFileURL } from 'node:url';
const { chromium } = createRequire(new URL('../../../website/package.json', import.meta.url))('playwright');
const { SCORE, PRESSES } = await import('../src/films/main/timeline.ts');
const i = process.argv.indexOf('--shots');
const shots = i > 0 ? process.argv[i + 1].split(',').map((x) => Math.round(+x * 60)) : [];
const b = await chromium.launch({ args: ['--use-angle=metal', '--enable-gpu'] });
const p = await b.newPage({ viewport: { width: 1000, height: 940 } });
p.on('console', (m) => ['error', 'warning'].includes(m.type()) && console.log('konsol:', m.text()));
p.on('pageerror', (e) => console.log('hata:', e.message));
await p.goto(pathToFileURL('public/prototype.html').href);
await p.evaluate((x) => window.__film.load(x), SCORE);
const out = {}, stops = [...PRESSES.map((x) => ({ f: x.f - 15, x })), ...shots.map((f) => ({ f }))].sort((a, c) => a.f - c.f);
fs.mkdirSync('out/probe', { recursive: true });
for (const { f, x } of stops) {
  await p.evaluate((n) => window.__film.seek(n), f);
  if (x) { const [l, t, w, h] = await p.evaluate((q) => window.__film.rect(q), x.on); out[x.id] = { x: +(l + w / 2).toFixed(1), y: +(t + h / 2).toFixed(1), w: +w.toFixed(1), h: +h.toFixed(1) }; }
  else await p.screenshot({ path: `out/probe/${String(f).padStart(4, '0')}.png` });
}
fs.writeFileSync('src/films/main/targets.json', JSON.stringify(out, null, 1));
console.log(JSON.stringify(out));
await b.close();
