# Cue — action items

## Tip jar (free app, optional support) — ACTION ITEM
Goal: Cue stays free and open source; people who want to support it can.
- [ ] App Store Connect: create the app record (one bundle id `com.demireli.cue` for Mac + iPhone = universal purchase).
- [ ] Enrol in the App Store Small Business Program (15% commission instead of 30%).
- [ ] Create **consumable** in-app purchases "Tip" at a few price points, e.g. $0.99 / $4.99 / $19.99 / $99.99
      (Apple has no $0 tier; "free" is the app itself).
- [ ] Optionally add **auto-renewable "Supporter" subscriptions** (monthly $1.99 / $4.99) — nothing locked behind them.
- [ ] StoreKit 2 "Support Cue" screen in Settings on Mac + iPhone: thank-you message, no nagging, no features locked.
- [ ] StoreKit configuration file for local testing; App Review note: tips unlock nothing (guideline 3.1.1 allows this).
- [ ] Mention GitHub Sponsors / donation link only outside the app (App Store rules: no external payment links in-app).

## Release
- [x] App Store name: **Cue by Demireli** (ASC app 6848945894, SKU cue-demireli, iOS + macOS, bundle com.demireli.cue).
- [x] iPhone + Watch build 1 on TestFlight (Internal group, owner invited) — 12-17. Next builds: `tools/release.sh`.
- [ ] Mac build to TestFlight (needs a Mac variant of release.sh: scheme Cue, platform macOS).
- [ ] Publish the repo on GitHub (MIT).
- [x] Privacy policy written: PRIVACY.md, and docs/privacy.html for GitHub Pages.
- [x] Published: https://ilkerdemireli10.github.io/Cue/privacy.html (GitHub Pages, /docs).
- [ ] Paste that URL into App Store Connect › App Privacy.
- [ ] Mac: notarised build + App Store build; iPhone/iPad + Watch: TestFlight first.
- [ ] Screenshots incl. iPhone Duo half-folded layout and the Watch remote.

## Before inviting outside testers / publishing
- [ ] External TestFlight needs Beta App Review: add "What to test", a contact email, and a privacy policy URL.
- [ ] App Store Connect › App Privacy: "Data Not Collected" is accurate (nothing leaves the device to us),
      but mention speech recognition may use Apple's servers for some languages on Mac.
- [ ] Mac: the new remote-control approval (Settings › Remote control, Allow prompt) was not tested on screen
      (display was locked during the 12-18 review) — try it once.
- [ ] First git commit + push to GitHub (no commits yet).

## Test on real hardware (simulators can't)
- [ ] iPhone: front-camera recording + voice scroll at the same time (shared audio session).
- [ ] iPhone Duo: half-folded layout on the real hinge (tested in the DeviceHub simulator only).
- [ ] Apple Watch remote end to end. Status 12-17: Watch app runs, sees the iPhone as reachable and sends
      commands (confirmed in logs, iOS 27.3 + watchOS 27.3 sims), but the iPhone simulator's wcd fails
      `fetchInstalledApplicationsForPairedDevice … NSXPCConnectionInvalid` and drops them. Cause: system
      CoreSimulator 1174 is older than Xcode 27.3 expects (1215). Fix: `sudo xcodebuild -runFirstLaunch`
      (needs admin), then rerun: phone `-cueAutoStart`, watch `-cueSendToggle`. Or test on real devices.
- [ ] Voice scroll with your own voice in English and Turkish.

## Onboarding (build 3, 12-18) — assumptions to revisit
- First launch asks the voice-reading language (pre-selects the device language) and an optional second one;
  the interface stays English. Revisit: translate the UI (Turkish) too?
- Two languages: one-tap EN ⇄ TR button in Voice mode (also Watch, Mac key L). Revisit: per-script language?
- Hands-on tour on iPhone/iPad only (8 steps, skippable, "Replay the tour" in Settings). Revisit: Mac tour.
- Tour/onboarding copy is placeholder wording — reword freely in Sources/iOS/Tour.swift and Onboarding.swift.

## Ideas
- [ ] Mac: AirPlay / iPad as the external display.
- [ ] iPhone: external display (USB-C monitor) mirror copy, like the Mac.
- [ ] Script folders, cloud sync (iCloud) between Mac and iPhone.
- [ ] Watch: complication / Smart Stack widget to jump straight into the remote.

- [x] UI translated (tr, es, fr, de, ar, it, pt-BR) — ask a native speaker of each to skim it.
