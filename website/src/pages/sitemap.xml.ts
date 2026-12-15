import type { APIRoute } from 'astro';

const FALLBACK_SITE = 'https://crenel.ayhan.fyi';
const PAGES = ['/', '/releases'];

export const GET: APIRoute = ({ site }) => {
  const origin = (site?.href ?? FALLBACK_SITE).replace(/\/$/, '');
  const urls = PAGES.map((page) => `  <url><loc>${origin}${page}</loc></url>`).join('\n');
  const body = `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls}\n</urlset>\n`;
  return new Response(body, {
    headers: { 'Content-Type': 'application/xml; charset=utf-8' },
  });
};
