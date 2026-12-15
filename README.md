# Baseline

A personal recovery, strain and sleep app in the style of WHOOP, built on Apple Watch data from Apple Health. Free, no account, and your data stays on your iPhone.

**Open it:** https://adikeshavareddymamilla.github.io/Baseline/ in Safari on your iPhone, then Share › **Add to Home Screen**.

- **Recovery** 0–100% each morning (green 67+, yellow 34–66, red 0–33), from overnight HRV, resting heart rate, sleep performance and respiratory rate against your own 30-day baseline
- **Strain** 0–21 from every heart-rate sample, with a daily target set by recovery and per-workout strain
- **Sleep** need (baseline + strain + debt − naps), performance, consistency, efficiency, stages and disturbances
- **Trends** from 1 week to your whole history, and a day-by-day **History**
- Everything is stored in the browser on your device. Nothing is uploaded

WHOOP's own formulas are not public, so the scores follow the same inputs, scales and bands using published methods (Banister TRIMP, z-scores against a rolling baseline). How each score works is in the app under Settings › How scores work.

## Getting your data in

1. **Sync shortcut, once (about 10 minutes).** Apple Health can only be read by a native app or a Shortcut. In the app, Settings › Sync shortcut setup walks through building the `Baseline Sync` shortcut. After that, tap **Sync** on Overview: the shortcut reads the last three days from Apple Health and copies them; back in Baseline, tap **Paste data**.
2. **History, once.** Health app › your picture › Export All Health Data, save it to Files, then Settings › Import history in Baseline. Every past day is read on the phone.
3. **Sample data.** To look around first, choose "Look around with sample data" on the first screen.

## Two versions

| | Web app (`web/`) | iPhone app (`Baseline/`) |
| --- | --- | --- |
| Install | Add to Home Screen, free | Sideload with a free Apple ID or $99 developer account |
| Data | Sync shortcut when you tap Sync, plus full history import | Live from Apple Health, also in the background |
| Scores | Same engine (`web/js/engine.js`, a port of `Packages/BaselineCore`) | Same engine |

## Preview

Mockups drawn from the app's design tokens with sample data (`docs/preview`).

![iPhone screens](docs/preview/iphone.png)
![iPad overview](docs/preview/ipad.png)

## Native iPhone app: install (free, with a Windows PC)

Everything here is free: a free Apple ID, GitHub's free build minutes and SideStore.

**How it works.** Every push to `main` builds the app on GitHub's Macs and publishes `Baseline.ipa` under Releases › latest. SideStore, a free app on your iPhone, signs that file with your own Apple ID and installs it. A free Apple ID signature lasts 7 days, and SideStore renews it from the phone over Wi-Fi, so the PC is only needed for the first setup.

1. **On the PC, once:** set up SideStore on your iPhone by following the official guide at docs.sidestore.io. It walks you through installing it with your Apple ID and creating the pairing file it needs.
2. **On the iPhone:** open this repo's Releases page in Safari (signed in to GitHub), download `Baseline.ipa` from the latest release, then open it with SideStore (or in SideStore tap + and choose the file).
3. Open Baseline, tap Connect Apple Health and allow everything.
4. Open SideStore about once a week and refresh, or let its background refresh do it.

Repeat steps 1 to 3 on the iPad with the same Apple ID. On iPad, Apple Health data arrives through iCloud from your iPhone (Settings › your name › iCloud › Health must be on for both), so it lands a little later than on the phone.

Free Apple ID limits: up to 3 sideloaded apps per device and 10 new app IDs per week. If Apple Health access does not show up after install, the free account did not grant the HealthKit capability; open an issue in this repo with what SideStore showed.

**Build minutes.** A private repo gets 2,000 free GitHub Actions minutes a month, and macOS minutes count ten times, so roughly 15 to 20 builds a month. Builds run only on pushes to `main` or when started by hand under Actions › Build › Run workflow. A public repo has unlimited free minutes; your health data is never in the repo either way.

**With a Mac instead:** `brew install xcodegen`, `xcodegen generate`, open `Baseline.xcodeproj`, choose your team and a unique bundle identifier under Signing & Capabilities, and run on your device.

## Native iPhone app: how sync works

| Part | When | What |
| --- | --- | --- |
| Backfill | First launch | Reads every day from your first heart-rate or sleep sample to today, newest first |
| Live | Whenever Apple Health changes | Observer queries with background delivery wake the app. An anchored query finds the new samples and only the days they touch are re-read |
| Catch-up | App comes to the foreground | Re-reads the last three days, plus anything deferred while the phone was locked |

The app can only be as fast as Apple Health itself: Apple Watch data reaches the iPhone when the watch syncs, usually within minutes, and iOS may batch background wake-ups when battery is low.

## Project layout

```
web/                    The web app: engine, sync, history import, screens (node --test web/test)
Packages/BaselineCore   Scoring engine, plain Swift, unit-tested (swift test)
Baseline/Health         HealthKit types and queries
Baseline/Store          Stored days (SwiftData), sync engine
Baseline/UI             Theme, components, screens
project.yml             XcodeGen project definition
```

CI tests and deploys the web app to GitHub Pages on changes to `web/`, and tests, builds and publishes the iPhone app IPA on other changes to `main`.

Not a medical device.
