// The questions on the Mac page. Its structured data and llms.txt use the same answers.
import { STORE_OPEN, pocketPublished } from '../pocket/pocket';

export const faqs: [string, string][] = [
  ['What is Crenel?', 'Crenel is a free, open-source Mac app that works from the MacBook notch. It shows your next meeting and your calendar, records meetings and turns them into notes and action items, types what you say in any app, and keeps your tasks. Transcription and notes are made on your Mac by default.'],
  ['Is Crenel free?', 'Yes. Crenel is free and open source under the MIT license. Every line is on GitHub.'],
  ['Which Macs does it run on?', 'Any Mac on macOS 26 or later, Apple silicon or Intel. It is signed and notarized by Apple.'],
  ['How do I install Crenel?', 'Download the DMG, drag Crenel to Applications and open it. Setup runs in the notch and asks for each permission when you need it. Updates arrive in the app.'],
  ['Which calendars does it work with?', 'The ones in Apple Calendar, including iCloud, Google and Exchange accounts. Crenel reads them through macOS, so there is no separate Google sign-in.'],
  ['My Mac has no notch. Does it work?', 'Yes. On a display without a notch, Crenel draws its own at the top of the screen, external displays included.'],
  ['Does anything leave my Mac?', "Not unless you choose a provider. Apple Speech transcribes recordings on your Mac by default. You can also download Whisper for local transcription. Choosing ElevenLabs or Deepgram sends that provider the audio. Apple’s model summarizes transcripts locally by default. Choosing OpenAI or Codex sends transcript text (and any meeting screenshots you share in Agent chat) to OpenAI. Choosing Anthropic or Claude Code sends them to Anthropic, including when Claude Code or Codex uses your existing sign-in. Dictation is transcribed on your Mac. If dictation clean-up uses an OpenAI or Anthropic API key, the dictated text goes to that provider; Claude Code and Codex are not used for dictation clean-up."],
  ['Do I need an account?', 'No. There is nothing to sign up for, and there are no analytics.'],
  ['Which calls can it record?', 'Anything your Mac plays. Zoom and Google Meet calls are noticed on their own; for Slack, Teams, FaceTime or anything else, press Record. Nothing to install in the browser.'],
  ['Who is responsible for recording a call?', 'You are. Meet recordings include all audio playing on your Mac. Crenel also records your microphone unless you turn it off in Crenel. It does not notify anyone on the call. Whether you may record, and asking the others, is up to you and the law where you are.'],
  ...(pocketPublished ? [['Is there an iPhone app?', `Yes, Crenel Pocket.${STORE_OPEN ? '' : ' It is coming soon to the App Store.'} It records conversations on your iPhone and turns them into text, decisions and action items. It is a separate app and does not sync with the Mac app. Transcription, summaries and Q&A require an in-app purchase.`] as [string, string]] : []),
];
