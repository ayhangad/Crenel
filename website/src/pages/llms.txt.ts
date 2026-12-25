// A plain summary for AI assistants (llmstxt.org), built from the same facts as the pages.
import type { APIRoute } from 'astro';
import { faqs } from '../lib/faqs';
import { getReleases, formatDate } from '../lib/releases';
import { DESCRIPTION, EMAIL, LATEST_DMG, ORIGIN, REPO, REQUIREMENTS, X_URL } from '../lib/site';
import { copy } from '../pocket/copy';
import { APP_STORE, DOCS, STORE_OPEN, pocketCanonical, pocketPublished } from '../pocket/pocket';

export const GET: APIRoute = async () => {
  const releases = await getReleases(), current = releases.find((r) => r.latest) ?? releases[0], t = copy.en;
  const answers = (items: readonly (readonly string[])[]) => items.map(([q, a]) => `### ${q}\n\n${a}`).join('\n\n');
  const parts = [
    `# Crenel\n\n> ${DESCRIPTION}`,
    [`- Requirements: ${REQUIREMENTS}`, '- Price: free, MIT license', ...(current ? [`- Latest version: ${current.version}${current.date ? ` (${formatDate(current.date)})` : ''}`] : []), '- Developer: Ayhan Gad', `- Contact: ${EMAIL}`].join('\n'),
    `## Links\n\n- [Crenel for Mac](${ORIGIN}/): what the app does\n- [Download](${LATEST_DMG}): the newest signed and notarized DMG\n- [Releases](${ORIGIN}/releases): what changed in every version\n- [Source code](${REPO}): GitHub repository\n- [X](${X_URL}): news and questions`,
    `## Questions about Crenel\n\n${answers(faqs)}`,
    ...(pocketPublished ? [
      `## Crenel Pocket for iPhone\n\n${t.lede} ${t.plans.title} It is a separate app and does not sync with Crenel for Mac.\n\n- [Product page](${ORIGIN}/pocket): English, German and Turkish\n${STORE_OPEN ? `- [App Store](${APP_STORE})` : '- Coming soon to the App Store'}\n${DOCS.map((doc) => `- [${t[doc]}](${ORIGIN}${pocketCanonical(doc, 'en')})`).join('\n')}`,
      `## Questions about Crenel Pocket\n\n${answers(t.faq)}`,
    ] : []),
  ];
  return new Response(`${parts.join('\n\n')}\n`, { headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
};
