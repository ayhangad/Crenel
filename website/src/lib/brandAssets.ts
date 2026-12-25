import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { pocketPublished } from '../pocket/pocket';

// Public files keep their names and are cached for 30 days by the CDN.
export function versioned(path: string) {
  const version = createHash('sha256').update(readFileSync(`public${path}`)).digest('hex').slice(0, 12);
  return `${path}?v=${version}`;
}

export const favicon = versioned('/favicon.svg');
export const touchIcon = versioned('/apple-touch-icon.png');
export const appIcon = versioned('/media/app-icon.png');

/** The image a shared link shows (scripts/render-share.mjs). */
export const socialImage = pocketPublished
  ? { path: versioned('/og-devices.jpg'), alt: 'Crenel in the MacBook notch showing the next meeting, beside an iPhone recording in Crenel Pocket' }
  : { path: versioned('/og.jpg'), alt: 'Crenel in the MacBook notch showing the next meeting and today’s agenda' };
