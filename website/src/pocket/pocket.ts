// Crenel Pocket on this site: languages, links and the check that keeps unfinished legal
// pages off the public site.
import { readdirSync } from 'node:fs';
import owner from './owner.json';

export const LANGS = ['tr', 'en', 'de'] as const;
export type Lang = (typeof LANGS)[number];
export const DOCS = ['privacy', 'support', 'terms'] as const;
export type Doc = (typeof DOCS)[number];

export const APP_STORE = 'https://apps.apple.com/app/id6851200676';
/** Set to true once that page is public. Until then the site says the app is coming soon. */
export const STORE_OPEN = false;

type Field = keyof typeof owner;
/** A field the owner has to fill in; empty until then. */
export function ownerField(name: string, lang: Lang): string {
  const value = owner[name as Field];
  if (value === undefined) throw new Error(`Unknown Pocket field {{${name}}}`);
  if (typeof value !== 'string') return value[lang].trim();
  return value && new Date(`${value}T12:00:00Z`).toLocaleDateString({ tr: 'tr-TR', en: 'en-GB', de: 'de-DE' }[lang], { dateStyle: 'long', timeZone: 'UTC' });
}
export const missingFields = (Object.keys(owner) as Field[])
  .flatMap((name) => LANGS.filter((lang) => !ownerField(name, lang)).map((lang) => (name === 'effectiveDate' ? name : `${name}.${lang}`)))
  .filter((name, i, all) => all.indexOf(name) === i);

const preview = process.env.POCKET_PREVIEW === '1';
if (preview && process.env.SITE_URL) throw new Error('POCKET_PREVIEW shows unfinished legal pages and must not be used with SITE_URL.');
/** Pages, links and sitemap entries exist only when every field is filled in, or in a local preview. */
export const pocketPublished = missingFields.length === 0 || preview;

export const pocketHref = (page: Doc | 'home', lang: Lang) => `/pocket${page === 'home' ? '' : `/${page}`}?lang=${lang}`;

/** The one address search engines keep: English has no ?lang=. */
export const pocketCanonical = (page: Doc | 'home', lang: Lang) => pocketHref(page, lang).replace('?lang=en', '');

/** Earlier versions of the policy and terms: content/archive/<date>/<page>.<lang>.md, newest first. */
export const archive = (() => {
  try {
    return readdirSync('src/pocket/content/archive').filter((name) => /^\d{4}-\d{2}-\d{2}$/.test(name)).sort().reverse();
  } catch {
    return [];
  }
})();
