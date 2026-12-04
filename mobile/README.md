# Electro Engineer — Mobile (Phase 1)

Flutter app for Mohamed's «Electro Engineer»: an electrical-engineering
assistant for Egypt and Saudi Arabia. Phase 1 delivers the Engineering Hub,
four working calculators, Arabic/English localization with RTL, saved
results, and PDF report export.

## Phase 1 scope

- **Dashboard (Engineering Hub):** 12 blueprint modules; Phase 1 active:
  Lighting Design, Power Distribution, Cable & Protection, Engineering Tools.
- **Calculators:** cable sizing (with voltage-drop + short-circuit checks),
  voltage drop, load schedule (phase balance, breaker, transformer),
  lighting by the lumen method. Each result shows values, steps,
  assumptions, warnings and references, and can be saved or exported as PDF.
- **Settings:** Arabic (default) / English, light / dark / system theme,
  persisted with shared_preferences.
- **Placeholders:** Projects (Phase 2 data model → Phase 7 suite) and the
  AI Engineer (Phase 6, RAG-grounded, never approves designs).

## Setup

Requires Flutter stable (Dart ^3.5.0):

```bash
cd mobile
# First time only: generate platform folders
flutter create --platforms=android,ios --project-name electro_engineer --org com.electroengineer .
flutter pub get
flutter analyze
flutter test
flutter run
```

## Fonts

`assets/fonts/NotoSansArabic-Regular.ttf` and `-Bold.ttf` (Noto Sans Arabic,
OFL-licensed) are bundled and registered as the `NotoSansArabic` family for
both the UI and PDF export.

## CI

`.github/workflows/build.yml` (repo root) generates the Android scaffold if
missing, then runs `flutter analyze`, `flutter test` and
`flutter build apk --release`, uploading the APK as an artifact. A second
job runs the Python calculation-engine tests when `calculation_engine/`
is present.

## Disclaimer

Results are for preliminary design and checking. Every design must be
reviewed by a responsible engineer and verified against the adopted
licensed codes and official manufacturer tables before construction.
Ampacity tables in Phase 1 are typical method-C values at 30 °C.
