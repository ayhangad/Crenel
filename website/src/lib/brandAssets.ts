import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';

// Public files keep their names and are cached for 30 days by the CDN.
function versioned(path: string) {
  const version = createHash('sha256').update(readFileSync(`public${path}`)).digest('hex').slice(0, 12);
  return `${path}?v=${version}`;
}

export const favicon = versioned('/favicon.svg');
export const touchIcon = versioned('/apple-touch-icon.png');
export const appIcon = versioned('/media/app-icon.png');
export const socialImage = versioned('/og.jpg');
