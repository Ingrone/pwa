# pwa

PPC TODA

## Mobile updates

ClientUpdates checks Shorebird at startup, when returning from the background,
and on Home refresh. Keep `auto_update: false` in shorebird.yaml so the Dart
code can wait for the download and request an Android restart.

Android restarts in the foreground, including during an active booking.
Unsaved input can be lost. On launch the signed-in client fetches its ongoing
booking again. A background download waits for the app to return to the
foreground. iOS applies the patch on the next cold start. Web uses its
existing release workflow.

The Android restart helper requires a new Shorebird base release. Use
`npm run release:apk` with an unused build number for direct APK distribution.
Keep the original APK for that release. Use `npm run patch:android` for
compatible Dart changes against the same version in pubspec.yaml.

## Commands

### Kill Stuck Dev Runs

Use this when Flutter/Xcode/Android/Web debug runs overlap, logs stop showing,
or Xcode reports concurrent builds.

```bash
npm run kill:all
```

Alias:

```bash
npm run kill-all
```

This stops Flutter dev/build processes, Flutter web Chrome debug sessions,
Android Gradle builds, iOS/Xcode debug/build processes, and force-stops the
Android app on connected Android devices.

Dry run:

```bash
node scripts/kill-all.cjs --dry-run
```

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
# pwa
