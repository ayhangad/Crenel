// Structured data (schema.org JSON-LD). Every value here is also written on the page it describes.
import { copy } from '../pocket/copy';
import { APP_STORE, LANGS, STORE_OPEN, pocketCanonical, type Doc, type Lang } from '../pocket/pocket';
import { faqs } from './faqs';
import type { Release } from './releases';
import { DESCRIPTION, LATEST_DMG, ORIGIN, REPO, X_URL } from './site';

const at = (path: string) => `${ORIGIN}${path}`;
const print = (...graph: object[]) => JSON.stringify({ '@context': 'https://schema.org', '@graph': graph }).replaceAll('<', '\\u003c');

const author = { '@type': 'Person', '@id': at('/#author'), name: 'Ayhan Gad', url: X_URL, sameAs: [X_URL, 'https://github.com/ayhangad'] };
const website = { '@type': 'WebSite', '@id': at('/#website'), name: 'Crenel', url: at('/'), publisher: { '@id': author['@id'] } };
const free = { '@type': 'Offer', price: '0', priceCurrency: 'USD' };
const questions = (items: readonly (readonly string[])[], id: string, inLanguage: string) => ({
  '@type': 'FAQPage', '@id': id, inLanguage,
  mainEntity: items.map(([name, text]) => ({ '@type': 'Question', name, acceptedAnswer: { '@type': 'Answer', text } })),
});
const trail = (...steps: [string, string][]) => ({
  '@type': 'BreadcrumbList', itemListElement: steps.map(([name, path], i) => ({ '@type': 'ListItem', position: i + 1, name, item: at(path) })),
});

export const macGraph = (current?: Release) => print({
  '@type': 'SoftwareApplication', '@id': at('/#app'), name: 'Crenel', url: at('/'), description: DESCRIPTION,
  applicationCategory: 'ProductivityApplication', operatingSystem: 'macOS 26 or later', processorRequirements: 'Apple silicon or Intel',
  ...(current && { softwareVersion: current.version, releaseNotes: at(`/releases#v${current.version}`), dateModified: current.date?.toISOString() }),
  downloadUrl: LATEST_DMG, sameAs: REPO, license: 'https://opensource.org/licenses/MIT', isAccessibleForFree: true, offers: free,
  image: at('/media/app-icon.png'), screenshot: ['today', 'record', 'meetings', 'tasks', 'desktopWindow'].map((name) => at(`/media/${name}.webp`)),
  featureList: [
    'Calendar and a countdown to the next meeting in the MacBook notch', 'Meeting recording with a live transcript and speaker names',
    'Meeting summaries, decisions and action items', 'Questions across all meetings', 'Dictation in any app by holding fn', 'Tasks by voice, connected to Apple Reminders',
  ],
  author: { '@id': author['@id'] },
}, website, author, questions(faqs, at('/#faq'), 'en'));

export const releasesGraph = (releases: Release[]) => print({
  '@type': 'ItemList', name: 'Crenel releases', numberOfItems: releases.length,
  itemListElement: releases.map((r, i) => ({ '@type': 'ListItem', position: i + 1, name: `Crenel ${r.version}`, url: at(`/releases#v${r.version}`) })),
}, trail(['Crenel', '/'], ['Releases', '/releases']));

export function pocketGraph(page: Doc | 'home', lang: Lang) {
  const t = copy[lang], home = pocketCanonical('home', lang);
  if (page !== 'home') return print(trail(['Crenel Pocket', home], [t[page], pocketCanonical(page, lang)]));
  return print({
    '@type': 'MobileApplication', '@id': at('/pocket#app'), name: 'Crenel Pocket', url: at(home), description: t.lede, inLanguage: LANGS,
    applicationCategory: 'ProductivityApplication', operatingSystem: 'iOS 26 or later',
    ...(STORE_OPEN && { downloadUrl: APP_STORE, installUrl: APP_STORE, sameAs: APP_STORE, offers: { ...free, description: t.plans.title } }), featureList: [...t.plans.free[1], ...t.plans.paid[1]],
    image: at(`/media/pocket/og-${lang}.jpg`), author: { '@id': author['@id'] },
  }, website, author, questions(t.faq, `${at(home)}#faq`, lang), trail(['Crenel', '/'], ['Crenel Pocket', home]));
}
