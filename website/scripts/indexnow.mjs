// Tells Bing, Yandex and the other IndexNow engines about every address in the live sitemap.
// Run it after a deploy: node scripts/indexnow.mjs
import { readdirSync } from 'node:fs';

const key = readdirSync('public').find((name) => /^[0-9a-f]{32}\.txt$/.test(name)).slice(0, -4);
const site = 'https://crenel.ayhan.fyi';
const live = await fetch(`${site}/${key}.txt`);
if (!live.ok || (await live.text()).trim() !== key) throw new Error('The key file is not live yet. Deploy first.');
const urlList = [...(await (await fetch(`${site}/sitemap.xml`)).text()).matchAll(/<loc>([^<]+)<\/loc>/g)].map(([, url]) => url.replaceAll('&amp;', '&'));
const response = await fetch('https://api.indexnow.org/indexnow', {
  method: 'POST', headers: { 'Content-Type': 'application/json; charset=utf-8' },
  body: JSON.stringify({ host: new URL(site).host, key, keyLocation: `${site}/${key}.txt`, urlList }),
});
console.log(response.status, response.statusText, urlList);
if (!response.ok) process.exitCode = 1;
