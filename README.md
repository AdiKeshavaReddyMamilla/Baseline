# Baseline

A personal recovery, strain and sleep app for iPhone and iPad, in the style of WHOOP, built on Apple Watch data from Apple Health.

- **Recovery** 0–100% each morning (green 67+, yellow 34–66, red 0–33), from overnight HRV, resting heart rate, sleep performance and respiratory rate against your own 30-day baseline
- **Strain** 0–21 from every heart-rate sample, with a daily target set by recovery and per-workout strain
- **Sleep** need (baseline + strain + debt − naps), performance, consistency, efficiency, stages and disturbances
- **Trends** from 1 week to your whole history, and a day-by-day **History**
- **Live sync**: updates the moment Apple Health receives new data, including in the background
- Everything stays on the device. No account, no server

How each score is calculated is in the app under Settings › How scores work, and in the code in `Packages/BaselineCore`. WHOOP's own formulas are not public, so the scores follow the same inputs, scales and bands using published methods (Banister TRIMP, z-scores against a rolling baseline), not WHOOP's exact numbers.

## Install on your iPhone and iPad

You need a Mac with Xcode 16 or later.

1. `brew install xcodegen`
2. `git clone` this repo, then run `xcodegen generate` in it
3. Open `Baseline.xcodeproj`
4. Select the Baseline target › Signing & Capabilities, choose your team, and change the bundle identifier from `com.yourname.baseline` to something unique
5. Plug in your iPhone, pick it as the run destination, press Run
6. Tap Connect Apple Health and allow everything on the next screen

Repeat step 5 with your iPad. On iPad, Apple Health data arrives through iCloud from your iPhone (Settings › your name › iCloud › Health must be on for both), so it lands a little later than on the phone.

With a free Apple ID the app has to be reinstalled from Xcode every 7 days. A paid developer account ($99/year) lasts a year and allows TestFlight.

## How sync works

| Part | When | What |
| --- | --- | --- |
| Backfill | First launch | Reads every day from your first heart-rate or sleep sample to today, newest first |
| Live | Whenever Apple Health changes | Observer queries with background delivery wake the app. An anchored query finds the new samples and only the days they touch are re-read |
| Catch-up | App comes to the foreground | Re-reads the last three days, plus anything deferred while the phone was locked |

The app can only be as fast as Apple Health itself: Apple Watch data reaches the iPhone when the watch syncs, usually within minutes, and iOS may batch background wake-ups when battery is low.

## Project layout

```
Packages/BaselineCore   Scoring engine, plain Swift, unit-tested (swift test)
Baseline/Health         HealthKit types and queries
Baseline/Store          Stored days (SwiftData), sync engine
Baseline/UI             Theme, components, screens
project.yml             XcodeGen project definition
```

CI builds the app and runs the engine tests on every push.

Not a medical device.
