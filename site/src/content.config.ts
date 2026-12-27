import { defineCollection, z } from 'astro:content';
import { file } from 'astro/loaders';

// One source for the website and the App Store ("What's New", written by the release pipeline)
const releases = defineCollection({
  loader: file('../release-notes.json', {
    parser: (text) => (JSON.parse(text) as Array<{ version: string }>).map((r) => ({ id: r.version, ...r })),
  }),
  schema: z.object({
    version: z.string().regex(/^\d+\.\d+\.\d+$/),
    date: z.string(),
    highlights: z.array(z.object({ en: z.string() })),
  }),
});

export const collections = { releases };
