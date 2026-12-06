# health-app

An Android health app, built with Flutter, that syncs data from an
**HONOR CHOICE Haylou Watch (BOT-WB01)** over Bluetooth, without the official
Honor Health app. It shows live heart rate, plus SpO2, stress, steps, battery and sleep
(with a sleep score) synced from the watch.

## Screenshot

<img src="docs/sample-images/draft-1.png" alt="Watch Health dashboard" width="300">
<img src="docs/sample-images/draft-2.png" alt="Watch Health neon dashboard" width="300">

## Repository structure

Everything lives under `flutter-app/`:

```
flutter-app/
  README.md           this file
  docs/               project documentation
    watch-protocol.md     Bluetooth protocol spec for the watch
    huawei-sleep-score.md Sleep score algorithm and how it was verified
    huawei-metrics-logic.md HR, SpO2, stress, steps, exercise logic from Huawei Health
    sample-images/        app screenshots
  ai/                 files for AI coding agents
    AGENTS.md             handoff context: status, safety rules, how to continue
  tools/sleep-score/  scripts that check the sleep score against Huawei's code
  watch-health-app/   the Android app (all code and tests)
```

## Quick start

Requirements: Flutter 3.47+, Android SDK (platform 37), `adb`, an Android phone
with the watch already paired. From the repository root:

```sh
cd flutter-app/watch-health-app
flutter pub get
flutter test
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

The watch accepts only one connection, so force-stop Honor Health first
(`adb shell am force-stop com.hihonor.health`). Then open the app and tap
**Connect**.

## Status

This is a minimal app. Readings are kept in memory and syncing only runs while
the app is open. See [ai/AGENTS.md](ai/AGENTS.md) for what is verified on the
real watch, known limits and next steps.

## For AI agents

Start with [ai/AGENTS.md](ai/AGENTS.md) and follow its safety rules before
sending anything to the watch.
