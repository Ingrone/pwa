# pwa

PPC TODA

## Seasonal landing page

`/home` selects its illustrations in Philippine time. Overlapping holidays share the page, with an illustration for each. The artwork stays still when the visitor requests reduced motion. To preview a single design, open `/home?holiday=christmas` and substitute any preview key below.

| Holiday | Display window | Preview key |
| --- | --- | --- |
| New Year | December 31 through January 6 | `new-year` |
| Lunar New Year | First two days of the Chinese lunar year | `lunar-new-year` |
| Valentine’s Day | February 14 | `valentines` |
| Holi | Two days starting on Holika Dahan | `holi` |
| Holy Week & Easter | Palm Sunday through Easter Sunday | `holy-week` |
| Ramadan | The full fasting month | `ramadan` |
| Eid al-Fitr | First three days of Shawwal | `eid-al-fitr` |
| Eid al-Adha | Four days starting on 10 Dhu al-Hijjah | `eid-al-adha` |
| Mid-Autumn Festival | Fifteenth day of the eighth Chinese lunar month | `mid-autumn` |
| Diwali | Five days starting on Dhanteras | `diwali` |
| Halloween & Undas | October 31 through November 2 | `halloween-undas` |
| Thanksgiving | Second Monday in October (Canada) and fourth Thursday in November (U.S.), one day each | `thanksgiving` |
| Hanukkah | Eight nights starting on the eve of 25 Kislev, with an 18:00 Philippine display cutoff | `hanukkah` |
| Christmas | December 1 through December 30 | `christmas` |

Edit the artwork and palette in `web/seasonal/`. A Flutter web build copies the page and its module into `build/web/`. To preview either directory on its own, run `python3 -m http.server 4186 --bind 127.0.0.1 --directory web` (or use `--directory build/web`) and open `http://127.0.0.1:4186/home.html?holiday=christmas`.

Run the browser tests with `npm ci`, `npx playwright install chromium`, and `npm run test:web -- seasonal.spec.ts`. Set `CHROMIUM_PATH` to use an existing Chromium executable.

`web/seasonal/dates.js` holds Chinese and Hindu festival dates for 2024–2099. It also accepts Philippine moon-sighting announcements by Hijri year. Until a local date is entered, Ramadan and the two Eids follow the browser’s Umm al-Qura calendar. [Hong Kong Observatory conversion tables](https://www.hko.gov.hk/en/gts/time/conversion.htm) · [Philippine Eid announcement](https://pco.gov.ph/news_releases/palace-declares-march-20-regular-holiday-nationwide-for-eidl-fitr/)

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
