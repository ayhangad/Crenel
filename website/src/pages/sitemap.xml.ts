import type { APIRoute } from 'astro';
import { getReleases } from '../lib/releases';
import { ORIGIN } from '../lib/site';
import owner from '../pocket/owner.json';
import { DOCS, LANGS, pocketCanonical, pocketPublished } from '../pocket/pocket';

const entry = (path: string, changed?: string, extra = '') => `  <url><loc>${ORIGIN}${path}</loc>${changed ? `<lastmod>${changed}</lastmod>` : ''}${extra}</url>`;

export const GET: APIRoute = async () => {
  const [newest] = await getReleases();
  const released = newest?.date?.toISOString();
  const urls = [entry('/', released), entry('/releases', released)];
  if (pocketPublished) for (const page of ['home', ...DOCS] as const) {
    const links = [...LANGS.map((lang) => [lang, pocketCanonical(page, lang)]), ['x-default', pocketCanonical(page, 'en')]]
      .map(([lang, path]) => `<xhtml:link rel="alternate" hreflang="${lang}" href="${ORIGIN}${path}"/>`).join('');
    for (const lang of LANGS) urls.push(entry(pocketCanonical(page, lang), page === 'privacy' || page === 'terms' ? owner.effectiveDate : undefined, links));
  }
  return new Response(`<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">\n${urls.join('\n')}\n</urlset>\n`, {
    headers: { 'Content-Type': 'application/xml; charset=utf-8' },
  });
};
