# Cue — a free, open-source teleprompter for Mac, iPhone, iPad and Apple Watch

Scroll or voice-follow your script, read it over your camera, record without watermarks.

| Target | What it is |
|---|---|
| `Cue` (macOS 14+) | Script library, floating/see-through prompter window, external display, camera recording to ~/Movies/Cue |
| `CueMobile` (iOS/iPadOS 17+) | Same prompter on iPhone/iPad, front-camera recording to Photos, **iPhone Duo** fold layout, remote for a Mac |
| `CueWatch` (watchOS 10+) | Wrist remote: play/pause, jump, Digital Crown speed, record, start over, switch mode |

Shared code lives in `Sources/Shared` (model, layout, scroll engine, voice tracking, camera) and
`Sources/Remote` (remote protocol + Mac↔iPhone link).

### iPhone Duo
Stand the phone half-open: the script goes on the upright half and big controls on the other half
(left/right for a book-style fold). Flat or closed, the script fills the screen. The split comes from
SwiftUI `GeometryProxy.reservedRegions(kind: .division)` (iOS 27.1), as Apple recommends for fold
layout — not from raw hinge angles. Settings › iPhone Duo can force it on or off.

### Remote control
- **Apple Watch → iPhone** over WatchConnectivity; the Watch controls whatever the iPhone controls.
- **iPhone → Mac** over the local network (MultipeerConnectivity, encrypted). On the iPhone tap the laptop
  button, pick your Mac. While connected, the Watch controls the Mac too.
- "Start" from a remote opens the selected script in the prompter and plays it.

### Voice scroll engine
On macOS/iOS 26+ Cue uses Apple's on-device **SpeechAnalyzer** (private, no time limits). Older systems
fall back to SFSpeechRecognizer. The first use of a language downloads its speech model.

## Features
- **Script library**: write, search, duplicate; import text, Word, RTF, PDF.
- **Scroll mode**: steady speed, 3/5/10 s countdown, time left, jump back/forward, mouse-wheel scrolling.
- **Voice mode**: follows your reading with Apple speech recognition; tolerates ad-libs and skipped lines.
  Spoken words dim. Languages: English, Turkish, Spanish, French, German, Arabic, Italian, Portuguese.
- **Look**: text size, font, bold, line spacing, margins, alignment, named colour presets, reading guide arrow, fade-away edges.
- **Window**: see-through background, keep above all windows (also over full-screen apps).
- **Mirroring**: flip horizontally/vertically, separately for this window and the external display.
- **External display**: synced copy that jumps to a second screen in full screen.
- **Camera & recording**: camera behind the text, 1080p H.264 + AAC to `~/Movies/Cue`, no watermark.

## Keyboard (prompter window)
Space play/pause · ↑↓ speed · ←→ jump · + − text size · R restart · M mirror · V voice mode ·
T always on top · O see-through · C camera · F full screen · S settings · ⌘↩ start prompting

## Build
```
xcodegen generate
xcodebuild -project Cue.xcodeproj -scheme Cue -derivedDataPath build build          # Mac
open build/Build/Products/Debug/Cue.app
xcodebuild -project Cue.xcodeproj -scheme CueMobile -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build build                                                     # iPhone/iPad + Watch
```
Debug-only launch flags for simulator screenshots: `-cueAutoStart`, `-cueAutoPlay`, `-cueConnectMac`
(iPhone) and `-cueSendToggle` (Watch).
Icon: `swift tools/make_icon.swift Resources/Assets.xcassets/AppIcon.appiconset`

## Tests
`Tests/VoiceFollow/run.sh` speaks the sample script (with an ad-lib and a skipped sentence), runs it
through **both** engines (on-device SpeechAnalyzer and SFSpeechRecognizer) and checks the voice tracker
reaches ≥90% of the script with no back-jumps.

## Costs, privacy and efficiency

Full privacy policy: [PRIVACY.md](PRIVACY.md).
- **No servers, no accounts, no analytics.** Scripts stay on the device. Nothing to host or pay for.
- **Speech is recognised on the device** where the language allows (SpeechAnalyzer; on iPhone also the
  fallback recogniser). Languages SpeechAnalyzer doesn't cover yet (e.g. Turkish) use Apple's speech
  recogniser, which on the Mac may send audio to Apple. Nothing is sent to us — there is no "us".
- **Remote control is local only and opt-in**: Watch↔iPhone over WatchConnectivity; iPhone↔Mac over the local
  network only after you turn it on in the Mac's Settings and click Allow for that iPhone (remembered).
- **GPU scrolling.** Text is rendered once into image tiles and Core Animation slides them; measured on an
  M-series MacBook: 0.6% CPU paused, ~5% while scrolling (was 36% with per-frame CPU drawing).
  Voice scroll costs more (~35%) while listening: that is Apple's speech model.
- Your only costs: the Apple Developer Program ($99/year) and your time.

## Building it yourself
Set your own team in `project.yml` (`DEVELOPMENT_TEAM`) and bundle ids. Release tooling reads App Store
Connect credentials from the environment (`ASC_KEY_ID`, `ASC_ISSUER_ID`, key at
`~/.appstoreconnect/private_keys/AuthKey_<id>.p8`); none are stored in the repo.

## Notes
- On macOS 27 betas the *legacy* recogniser's on-device streaming stalls; the fallback path lets the
  system choose. The SpeechAnalyzer path is on-device.
- See `TODO.md` for action items (tip jar, release, real-hardware tests).
- Data: scripts in `~/Library/Containers/com.demireli.cue/Data/Library/Application Support/Cue/scripts.json`.

MIT licensed.
