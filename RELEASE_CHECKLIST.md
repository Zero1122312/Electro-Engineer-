# Release Checklist — Electro Engineer 1.2.0

Phase 12 launch prep; versions refreshed at Phase 14 (Drawing
Studio Pro) and the Desktop release (Windows/Linux, app
1.2.0+4). Everything code-side is done; the steps
below are the ones only Mohamed can perform (signing identity,
store account, licensed-table sign-offs). Work top to bottom.

## 0. Version scheme (documented, Phase 12)

- **App version** (`mobile/pubspec.yaml`): `1.2.0+4` — semver
  `MAJOR.MINOR.PATCH` + build number. Bump PATCH for fixes,
  MINOR for features; increment `+N` on every store upload.
- **Engine version** (`calculation_engine/result.py`
  `ENGINE_VERSION`, currently **1.13.0**) is independent: it
  versions the calculation data/formulas and appears in About,
  PDFs and API responses. Bump it whenever engine data changes
  (e.g. after a sign-off row lands).
- **API version** (`backend/app/main.py`, currently **0.14.0**)
  versions the HTTP surface only.

## 1. Licensed-table gate (do this first)

The release stays labeled **preliminary/educational** until
TABLE_VERIFICATION rows 1–10 are signed (see
`docs/SIGNOFF_DASHBOARD.md` for the burn-down order). For each
row Mohamed checks: compare engine values against the licensed
source named in the row, record edition/date/differences in
`docs/TABLE_VERIFICATION.md` §4, update engine data if needed,
re-run tests, and flip the row in
`calculation_engine/verification.py` (+ regenerate the Dart data
with `calculation_engine/export_verification_dart.py`).

Rows 39–46 (Elsewedy) are already signed (2026-12-04).

## 2. Create the upload keystore (Mohamed, once)

Never commit the keystore or its passwords (`.gitignore` already
covers `*.jks`/`*.keystore`; keep the file outside the repo and
back it up — losing it means losing the ability to update the
app under the same listing).

```bash
keytool -genkey -v \
  -keystore ~/electro-engineer-upload.jks \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -alias upload
```

Then create `mobile/android/key.properties` (template:
`mobile/android/key.properties.example` — copy it, fill in your
passwords; the real file is git-ignored):

```properties
storePassword=<your store password>
keyPassword=<your key password>
keyAlias=upload
storeFile=/home/<you>/electro-engineer-upload.jks
```

Wire it in `mobile/android/app/build.gradle.kts`:

```kotlin
import java.util.Properties
import java.io.FileInputStream

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = file(keystoreProperties["storeFile"] as String)
            storePassword = keystoreProperties["storePassword"] as String
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}
```

(Replace the current debug signingConfig in the release build
type.) In Play Console, enrol in **Play App Signing** (Google
holds the app signing key; your upload key only signs uploads —
recoverable if lost).

## 3. Build the release bundle

```bash
cd mobile
flutter pub get
flutter analyze          # must be 0 errors
flutter test             # all green
flutter build appbundle --release
# output: build/app/outputs/bundle/release/app-release.aab
```

Sanity-check the AAB: install a release APK build on your phone
(`flutter build apk --release`), run the onboarding tour, load
the sample project, run one calculation per module, export a
PDF, and confirm the error log (Profile → Error log) stays empty.

## 4. Play Console listing

1. Create the app (default language Arabic; add English listing).
2. Copy title/short/full descriptions from `docs/STORE_LISTING.md`.
3. Upload: app icon `mobile/assets/brand/icon-1024.png` (512×512
   export), feature graphic + screenshots — **replace the
   `docs/store-assets/*-mockup.png` files with real device
   captures** following the shot list in STORE_LISTING.md
   (same order/captions; remove the MOCKUP badge).
4. Category: Tools (or Productivity). Tags: engineering,
   electrical, calculator.
5. Content rating questionnaire: utility app, no user-generated
   content, no ads → expect Everyone/3+.
6. Target audience: 18+ professionals (engineering tool).
7. Release track: start with **internal testing**, then closed
   testing with a few engineers, then production.

## 5. Data-safety form (draft answers, Phase 12)

Based on actual app behaviour (offline-first; verify before
submitting):

- **Data collected:** none. The app stores projects, results and
  settings only on the device (SharedPreferences). No analytics,
  no ads SDK, no crash SDK (local error log only, user-exported).
- **Data shared:** none.
- **Optional backend:** the FastAPI backend is self-hosted by the
  user/organisation; the shipped app does not contact it by
  default. If a hosted backend is ever offered, re-answer this
  section (account data, transmitted calculation inputs).
- **AI chat:** the optional LLM layer runs server-side behind
  `ELECTRO_AI_API_KEY`; the key never ships in the app. Without a
  configured backend the AI Engineer is fully offline/rule-based.
- **Encryption in transit:** N/A by default (no network traffic);
  backend deployments should sit behind HTTPS.
- **Data deletion:** uninstalling removes all on-device data;
  in-app deletion exists for projects/results.

Privacy policy URL: required by Play even for no-data apps —
publish a one-page policy stating the above (template text in
STORE_LISTING.md §5) and paste its URL.

## 6. Crash reporting (decision pending)

Phase 12 ships a **local** error log (Profile → Error log:
view/copy/clear; friendly error screen). No third-party SDK is
bundled. Options when Mohamed chooses:

- **Sentry** (self-hostable, Flutter SDK) — best fit for the
  privacy posture; needs a DSN + data-safety update.
- **Firebase Crashlytics** — free, but adds Google data
  collection declarations.
- **Stay local-only** — users paste logs from the error screen.

## 7. Pre-submission checklist

- [ ] Rows 1–10 signed (or listing text keeps the preliminary
      disclaimer — see STORE_LISTING.md)
- [ ] `flutter analyze` 0 errors, `flutter test` green,
      `pytest` green
- [ ] Release AAB built with the upload key; installed + smoke
      tested on a real device
- [ ] Real screenshots replace mockups; feature graphic final
- [ ] Data-safety form + privacy policy URL submitted
- [ ] Internal-testing track green for ≥ 3 days
- [ ] `version` bumped for the upload; changelog written
- [ ] Keystore backed up in two places

## 8. Desktop (Windows/Linux) — added at 1.2.0

Desktop code is complete and the Linux release build is proven
(see `DESKTOP_REPORT.md`). Windows binaries build on GitHub
Actions. Mohamed's steps:

- [ ] Paste the `windows-build` job from
      `docs/WINDOWS_CI_SNIPPET.md` into
      `.github/workflows/build.yml` (under `jobs:`, after the
      `python:` job, same 2-space indentation) and commit.
- [ ] Push including `mobile/windows/` and `mobile/linux/`.
- [ ] Download the `electro-engineer-windows` artifact from the
      Actions run; unzip and run `electro_engineer.exe` from
      inside the folder (ship the whole folder, not the .exe
      alone). First-run QA checklist: `docs/DESKTOP_BUILD.md`.
- [ ] Decide distribution: zip download → Inno Setup installer
      → MSIX/Microsoft Store (options + signing notes in
      `docs/DESKTOP_BUILD.md`).
