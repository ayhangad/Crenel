<div align="center">

<img src="docs/media/crenel-promo.gif" alt="Crenel in the MacBook notch" width="100%">

# Crenel

**Your Mac's notch, at work.**

Calendar, dictation, tasks and meeting notes, right beside the camera.
Open source. On-device transcription and notes by default.

[**Download for macOS**](https://github.com/ayhangad/Crenel/releases/latest/download/Crenel.dmg) · [Website](https://crenel.ayhan.fyi) · [Watch the video](docs/media/crenel-promo.mp4) · [How it's built](docs/DEVELOPMENT.md)

<sub>macOS 26 or later · Apple silicon and Intel · signed and notarized by Apple</sub>

</div>

---

## What it does

The notch has three sizes. Closed, it shows one thing on each side of the camera: the
next meeting and how long until it starts. When something needs you, a single line drops
under it. Hover, and it opens into a panel.

<p align="center">
  <img src="docs/media/ill-meeting.jpg" alt="Closed notch with a meeting countdown" width="100%">
</p>

<p align="center">
  <img src="docs/media/ill-ready.jpg" alt="A strip under the notch: notes and 3 action items are ready" width="100%">
</p>

### Calendar

Your next event and the time to it, or how long is left in the one you're in. Calls get a
**Join** key when they start, and invites still waiting for your answer are marked. Crenel
reads Apple Calendar, so iCloud, Google and Exchange accounts all work.

<p align="center">
  <img src="docs/media/ill-today.jpg" alt="Today in the open notch: next meeting gauge, Record and Join, timeline and agenda" width="100%">
</p>

### Dictation

Hold **fn** and talk. The words go wherever your cursor is. Speech is turned into text on
your Mac and the audio is never saved. Long dictation grows into a live view, and **Undo**
takes it back. Say "add task…" and it becomes a task instead.

<p align="center">
  <img src="docs/media/ill-dictation.jpg" alt="Holding fn: the notch listens and shows the words live" width="100%">
</p>

<p align="center">
  <img src="docs/media/ill-inserted.jpg" alt="The words were inserted where the cursor was" width="100%">
</p>

### Meeting notes

Crenel can offer to record a detected Zoom or Google Meet call. Meet captures your
Mac's full audio output, including other apps, plus your microphone. Afterwards you get a transcript with
speakers, a summary, what was decided, and what's on you. Export it as Markdown, PDF or
plain text.

**Pause** silences both tracks while the clock runs. Resume
keeps your mic choice. The live meters show sound levels. A separate stream check warns
when either input stops delivering frames. Quiet audio can still have a healthy stream.

Open a recording and choose **Timeline** to review pauses and detected interruptions.
**Edit recording** lets you rename it, link a calendar event or combine recordings in
time order. Combining requires the original audio and creates a new recording using
your current transcription, summary and audio deletion settings.

In **Settings → Recording → Report a problem**, preview the app version, macOS version,
chip, permissions and up to 12 recent event codes. Crenel shares the report only when
you choose to share it. Meeting content, device names and raw logs are excluded.

<p align="center">
  <img src="docs/media/ill-call.jpg" alt="A Zoom call starts and Crenel asks whether to record it" width="100%">
</p>

<p align="center">
  <img src="docs/media/ill-recording.jpg" alt="Recording a call: elapsed time, waveform and levels for your mic and the call" width="100%">
</p>

### Tasks

Type one line: "call mom tomorrow 3pm", "every Monday", "urgent". Crenel understands it as
you write. Tasks live in a **Crenel** list in Apple Reminders, so they follow you to your
iPhone and Watch.

<p align="center">
  <img src="docs/media/ill-tasks.jpg" alt="Tasks in the open notch" width="100%">
</p>

### And a window when you want one

Everything in the notch also opens in a full desktop window: your day at a glance, every
meeting, tasks, dictation history and settings.

<p align="center">
  <img src="docs/media/ill-window.jpg" alt="The Crenel desktop window, Today page, under the notch" width="100%">
</p>

## Private by design

- **On your Mac.** Recordings, transcripts, notes, meeting screenshots, Agent chats and tasks
  are stored locally. Dictation runs on Apple's on-device speech model and never saves audio.
- **A local tool.** Crenel can follow a detected call's mute button when its controls are
  accessible. Detection can lag or be unavailable. For private conversations, turn off the
  microphone in Crenel too. What you record, and who you tell, is up to you.
- **Your keys, your choice.** Apple Speech transcribes combined meeting audio locally by
  default. Selecting ElevenLabs or Deepgram sends that provider the audio. Apple's on-device
  model processes transcript text locally by default. Selecting an OpenAI or Anthropic API key
  sends transcript text (and dictation text if enabled for dictation clean-up) to that
  provider. Selecting Claude Code or Codex uses your existing local sign-in for meeting
  summaries and the Agent chat window (including meeting screenshots you share in Agent chat);
  Claude Code and Codex are not used for dictation clean-up.
- **No account, no analytics.** There is nothing to sign up for and no tracking SDK.
- **Open source.** Every line is in this repository, under the MIT license.

## Install

1. Download [**Crenel.dmg**](https://github.com/ayhangad/Crenel/releases/latest/download/Crenel.dmg). Every version is also on the [releases page](https://github.com/ayhangad/Crenel/releases).
2. Drag Crenel to Applications and open it.
3. Setup opens in the notch. It connects your calendar, call sound and dictation one at a
   time, and any step can wait.

Crenel updates itself. Updates wait until you're not on a call.

| Permission | Why | Without it |
|---|---|---|
| Calendar | Show events and the countdown | No calendar |
| Reminders | Keep tasks in sync | Tasks stay on this Mac |
| Microphone | Dictation and recording | No dictation or recording |
| Input Monitoring | Listen for the fn key | No dictation shortcut |
| Accessibility | Type at your cursor, read the call's mute state | Dictation goes to the clipboard |
| Audio capture | Record the call's sound | Only your mic is recorded |
| Screen Recording | Capture meeting screenshots during a call | No meeting screenshots |
| Notifications | Remind you before meetings start | No macOS reminder banners |

## Build from source

You need macOS 26, a current Xcode with the Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`), and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
cp macos/Config/Signing.local.xcconfig.example macos/Config/Signing.local.xcconfig
# Set DEVELOPMENT_TEAM in macos/Config/Signing.local.xcconfig (or use CODE_SIGNING_ALLOWED=NO for unsigned tests)
cd macos
xcodegen generate
open Crenel.xcodeproj
```

`macos/project.yml` is the single source of the Xcode project. The full developer guide
(build, tests and the release pipeline) is in
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) and [ARCHITECTURE.md](ARCHITECTURE.md).

The repository is a monorepo:

| Folder | What's inside |
|---|---|
| `macos/` | The Mac app: project, sources, tests, scripts |
| `docs/` | Product, roadmap, design language, developer guide, release notes |
| `promo/` | The Remotion source of the video above |
| `website/` | The Astro site, with the release timeline built from `docs/releases` |

## Contributing

Issues and pull requests are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE)
