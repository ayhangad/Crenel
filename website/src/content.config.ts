// Release notes live in the monorepo's docs/releases/<version>.md: the same files the
// release script embeds into Sparkle's appcast. Adding a file there adds it here.
import { defineCollection } from 'astro:content';
import { glob } from 'astro/loaders';
import { z } from 'astro/zod';
import { pocketLoader } from './pocket/loader';

const releases = defineCollection({
  loader: glob({
    pattern: '*.md',
    base: '../docs/releases',
    // Keep the version as the id ("1.0", not the slug "10").
    generateId: ({ entry }) => entry.replace(/\.md$/, ''),
  }),
});

const pocket = defineCollection({
  loader: pocketLoader,
  schema: z.object({ title: z.string(), description: z.string() }),
});

export const collections = { releases, pocket };
