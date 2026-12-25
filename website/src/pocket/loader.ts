// Reads the visitor texts, puts the owner's details in and keeps the language in links.
import { readdirSync, readFileSync } from 'node:fs';
import type { Loader } from 'astro/loaders';
import { EMAIL } from '../lib/site';
import { LANGS, missingFields, ownerField, pocketPublished, type Lang } from './pocket';

const base = 'src/pocket/content/';

export const pocketLoader: Loader = {
  name: 'pocket',
  async load({ store, renderMarkdown, logger }) {
    store.clear();
    if (missingFields.length) logger.warn(`${pocketPublished ? 'Preview with' : 'Not published,'} empty owner fields: ${missingFields.join(', ')}`);
    const files = (readdirSync(base, { recursive: true }) as string[]).filter((file) => file.endsWith('.md'));
    for (const file of files) {
      const lang = file.split('.').at(-2) as Lang;
      if (!LANGS.includes(lang)) throw new Error(`Unexpected Pocket text ${file}`);
      const body = readFileSync(base + file, 'utf8')
        .replace(/\{\{(\w+)\}\}/g, (_, name) => (name === 'email' ? EMAIL : ownerField(name, lang) || `<mark>${name}</mark>`))
        .replace(/\]\((\/pocket[\w/]*)(#[\w-]+)?\)/g, (_, path, hash = '') => `](${path}?lang=${lang}${hash})`);
      // The first paragraph without the owner's details describes the page to search engines,
      // after the question it answers if there is one.
      const parts = body.split('\n\n'), i = parts.findIndex((p) => !p.startsWith('#') && !/·|<mark>/.test(p.split('. ')[0]));
      const question = parts[i - 1]?.startsWith('## ') ? `${parts[i - 1].slice(3)} ` : '';
      const sentences = (parts[i] ?? '').replace(/\[([^\]]+)\]\([^)]+\)/g, '$1').split(' · ')[0].split(/(?<=[.])\s/);
      const description = question + sentences.filter((sentence) => sentence.endsWith('.')).slice(0, 2).join(' ');
      store.set({
        id: file.replace(/\.md$/, ''),
        data: { title: body.match(/^# (.+)$/m)?.[1] ?? '', description },
        rendered: await renderMarkdown(body),
      });
    }
  },
};
