// One place for the links and facts the pages repeat.
/** Structured data, the sitemap and llms.txt need full addresses even when SITE_URL is not set. */
export const ORIGIN = (process.env.SITE_URL || 'https://crenel.ayhan.fyi').replace(/\/$/, '');
export const DESCRIPTION = 'Crenel is a free, open-source Mac app for the MacBook notch: calendar, meeting notes, dictation and tasks. On-device transcription and notes by default.';
export const REPO = 'https://github.com/ayhangad/Crenel';
export const LATEST = `${REPO}/releases/latest`;
/** Downloads the newest DMG straight away. Every release also carries it as Crenel.dmg. */
export const LATEST_DMG = `${REPO}/releases/latest/download/Crenel.dmg`;
export const X_URL = 'https://x.com/ayhangad';
export const X_HANDLE = '@ayhangad';
export const EMAIL = 'crenel@ayhan.fyi';
export const REQUIREMENTS = 'macOS 26 or later · Apple silicon and Intel';
export const releaseUrl = (version: string) => `${REPO}/releases/tag/v${version}`;
