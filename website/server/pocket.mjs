// Serves /pocket, /pocket/privacy, /pocket/support and /pocket/terms behind nginx in the
// visitor's language.
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';

export const LANGS = ['tr', 'en', 'de'];
const PATHS = { '/pocket': 'home', '/pocket/privacy': 'privacy', '/pocket/support': 'support', '/pocket/terms': 'terms' };

/** An explicit choice first, then the browser's preference, then English. */
export function pickLanguage(chosen, accepted = '') {
  if (LANGS.includes(chosen)) return chosen;
  const wanted = accepted.split(',').map((part, i) => {
    const [tag, ...rest] = part.trim().toLowerCase().split(';');
    const q = rest.map((p) => p.trim()).find((p) => p.startsWith('q='));
    return { lang: tag.split('-')[0], q: q ? Number(q.slice(2)) || 0 : 1, i };
  });
  return wanted.filter((w) => w.q > 0 && LANGS.includes(w.lang)).sort((a, b) => b.q - a.q || a.i - b.i)[0]?.lang ?? 'en';
}

export function createPocket({ dist }) {
  const pages = new Map();
  for (const lang of LANGS) {
    const folder = `${dist}/pocket/${lang}`;
    if (!existsSync(folder)) continue;
    for (const file of readdirSync(folder)) pages.set(`${lang}/${file.replace(/\.html$/, '')}`, readFileSync(`${folder}/${file}`, 'utf8'));
  }
  const missing = readFileSync(`${dist}/404.html`, 'utf8');

  return function handle(request, response) {
    const url = new URL(request.url, 'http://pocket');
    const reply = (status, html, headers = {}) => {
      response.writeHead(status, { 'Content-Type': 'text/html; charset=utf-8', 'Content-Length': Buffer.byteLength(html), ...headers });
      response.end(request.method === 'HEAD' ? undefined : html);
    };
    const path = url.pathname.replace(/(.)\/+$/, '$1');
    const name = PATHS[path];
    const lang = pickLanguage(url.searchParams.get('lang'), request.headers['accept-language']);
    const version = url.searchParams.get('version');
    const page = name && pages.get(`${lang}/${name}${version ? `@${version}` : ''}`);
    if (!page) return reply(404, missing);
    if (request.method !== 'GET' && request.method !== 'HEAD') return reply(405, '', { Allow: 'GET, HEAD' });
    if (path !== url.pathname) return reply(308, '', { Location: path + url.search });
    // One address, three languages: shared caches must not mix them up.
    return reply(200, page, { 'Content-Language': lang, Vary: 'Accept-Language', 'Cache-Control': 'private, no-cache' });
  };
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const handle = createPocket({ dist: process.env.DIST ?? new URL('../dist', import.meta.url).pathname });
  createServer(handle).listen(Number(process.env.POCKET_PORT ?? 8080), '127.0.0.1');
}
