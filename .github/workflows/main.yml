# CI Workflow v2 — ready to paste (Phase 15A)

Muse's GitHub permissions cannot write `.github/workflows/`, so
this file carries the **complete replacement** for
`.github/workflows/main.yml`. Mohamed pastes it once; everything
else in Phase 15A is already pushed.

## What changes vs the current workflow

1. **Fonts are vendored** (`mobile/assets/fonts/`, with the OFL
   license file and recorded SHA-256 hashes). The unpinned
   `raw.githubusercontent.com/.../main` download steps are gone;
   each job now only *verifies* the fonts exist and prints their
   hashes, so a build can never silently pick up changed upstream
   bytes.
2. **Explicit pub cache** (`~/.pub-cache`, keyed on
   `mobile/pubspec.lock`) on top of flutter-action's SDK cache.
3. **Python job**: installs `backend/requirements.txt` +
   `pytest-cov`, runs the seed-parity gate
   (`tools/check_seed_parity.py`), runs the suite with coverage,
   writes the coverage total to the job summary, and uploads
   `coverage.xml` as an artifact. (Before: bare `pytest`, no
   backend deps, 13 API tests silently skipped.)
4. **Flutter job**: `flutter test --coverage`, uploads
   `coverage/lcov.info` as the `flutter-coverage` artifact and
   prints the line-coverage percentage to the job summary.
5. **Signing job skeleton** (`signed-apk`): runs **only when the
   keystore secrets exist**; until Mohamed adds them it is
   skipped and the existing debug-signed APK flow is untouched.

The three existing jobs (flutter, python, windows-build) keep
their behavior otherwise: same triggers, same artifact names
(`electro-engineer-release-apk`, `electro-engineer-windows`).

## Paste instructions (Mohamed, one time)

**Order matters — fonts first, workflow second.** The v2
workflow *verifies* the vendored fonts instead of downloading
them, so the two `.ttf` files must exist in the repo before the
paste, or the flutter/windows jobs will fail at the verify step.
(Muse's snapshot push is text-only, so the binary fonts cannot
ride along — same as `app_icon.ico`, they go up through the web
UI. Until you paste, the current workflow keeps working: it
downloads the fonts only when they are absent.)

1. **Upload the fonts:** GitHub repo → `mobile/assets/fonts/` →
   *Add file → Upload files* → drop in
   `NotoSansArabic-Regular.ttf` and `NotoSansArabic-Bold.ttf`
   (exact bytes: Regular SHA-256
   `504d7407d86875acf7d04dfaa0fd7524d0b8797723bc4aa18022f29db25b0b6e`,
   Bold SHA-256
   `ded6fc7359ca36d15d7aab9ef0c066e21ce48b26a069994d6602fa2cb9a1b952`;
   Muse sends you the two files). Commit:
   `Vendor Noto Sans Arabic fonts (Phase 15A)`.
2. **Paste the workflow:** open `.github/workflows/main.yml` →
   edit (pencil icon) → select all, delete, paste the YAML from
   the code block below.
3. Commit with message: `CI v2: vendored fonts, caches, coverage, signing skeleton (Phase 15A)`.
4. The push triggers a run: expect 3 green jobs (flutter, python,
   windows-build) and `signed-apk` shown as **skipped** until
   secrets exist. New artifacts: `python-coverage`,
   `flutter-coverage`; coverage totals appear in each job's
   summary.

## Signing setup (only when ready for a real release)

Do this on your own machine — the keystore is your publishing
identity and must never be committed or sent to anyone:

```bash
keytool -genkeypair -v -keystore electro-engineer-release.jks \
  -alias electro-engineer -keyalg RSA -keysize 2048 -validity 10000
base64 -w0 electro-engineer-release.jks > keystore.b64   # Linux
# Windows PowerShell: [Convert]::ToBase64String([IO.File]::ReadAllBytes("electro-engineer-release.jks")) | Set-Content keystore.b64
```

GitHub repo → Settings → Secrets and variables → Actions → add:

| Secret | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | contents of `keystore.b64` |
| `ANDROID_KEYSTORE_PASSWORD` | keystore password you chose |
| `ANDROID_KEY_ALIAS` | `electro-engineer` |
| `ANDROID_KEY_PASSWORD` | key password you chose |

Also switch the release signing config in
`mobile/android/app/build.gradle.kts` (replace the debug
signingConfig TODO block) so Gradle reads `key.properties` when
present and falls back to debug otherwise:

```kotlin
val keystoreProperties = java.util.Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(java.io.FileInputStream(keystorePropertiesFile))
}

android {
    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }
    buildTypes {
        release {
            signingConfig = if (keystorePropertiesFile.exists())
                signingConfigs.getByName("release")
            else
                signingConfigs.getByName("debug")
        }
    }
}
```

Add `key.properties` and `*.jks` to `mobile/android/.gitignore`.
With secrets + this gradle change in place, the `signed-apk` job
produces the `electro-engineer-signed-apk` artifact on every push
to `main` and on manual dispatch.

## The complete workflow (paste this)

```yaml
name: Build

on:
  push:
  pull_request:
  workflow_dispatch:

jobs:
  flutter:
    name: Flutter analyze, test and build APK
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Set up Flutter
        uses: subosito/flutter-action@v2
        with:
          channel: stable
          cache: true

      - name: Cache pub dependencies
        uses: actions/cache@v4
        with:
          path: ~/.pub-cache
          key: pub-${{ runner.os }}-${{ hashFiles('mobile/pubspec.lock') }}
          restore-keys: |
            pub-${{ runner.os }}-

      - name: Generate Android scaffold if missing
        shell: bash
        run: |
          if [ ! -f mobile/android/app/build.gradle ] && [ ! -f mobile/android/app/build.gradle.kts ]; then
            echo "Generating Android platform scaffold..."
            flutter create --platforms=android --project-name electro_engineer --org com.electroengineer /tmp/scaffold
            cp -r /tmp/scaffold/android/. mobile/android/
            cp -n /tmp/scaffold/.gitignore mobile/.gitignore 2>/dev/null || true
            cp -n /tmp/scaffold/.metadata mobile/.metadata 2>/dev/null || true
            echo "Scaffold copied."
          else
            echo "Android scaffold already present."
          fi
          ls mobile/android

      - name: Verify vendored Arabic fonts
        shell: bash
        run: |
          # Fonts are vendored in the repo (Phase 15A) with the OFL
          # license; fail loudly instead of downloading unpinned bytes.
          for f in NotoSansArabic-Regular.ttf NotoSansArabic-Bold.ttf OFL-NotoSansArabic.txt; do
            test -s "mobile/assets/fonts/$f" || { echo "Missing vendored font file: $f"; exit 1; }
          done
          sha256sum mobile/assets/fonts/*.ttf

      - name: Install dependencies
        working-directory: mobile
        run: flutter pub get

      - name: Analyze
        working-directory: mobile
        run: flutter analyze --no-fatal-infos --no-fatal-warnings

      - name: Test with coverage
        working-directory: mobile
        run: flutter test --coverage

      - name: Coverage summary
        if: always()
        shell: bash
        run: |
          python3 - <<'PY'
          import os
          lf = lh = 0
          try:
              for line in open("mobile/coverage/lcov.info"):
                  if line.startswith("LF:"):
                      lf += int(line[3:])
                  elif line.startswith("LH:"):
                      lh += int(line[3:])
              pct = 100.0 * lh / lf if lf else 0.0
              text = f"Flutter line coverage: {lh}/{lf} = {pct:.1f}%"
          except FileNotFoundError:
              text = "Flutter coverage file not found (tests may have failed earlier)."
          print(text)
          with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as fh:
              fh.write(f"### Flutter tests\n\n{text}\n")
          PY

      - name: Upload Flutter coverage
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: flutter-coverage
          path: mobile/coverage/lcov.info
          if-no-files-found: warn

      - name: Build release APK
        working-directory: mobile
        run: flutter build apk --release

      - name: Upload APK
        uses: actions/upload-artifact@v4
        with:
          name: electro-engineer-release-apk
          path: mobile/build/app/outputs/flutter-apk/app-release.apk
          if-no-files-found: error

  python:
    name: Python calculation engine tests
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Set up Python
        uses: actions/setup-python@v5
        with:
          python-version: "3.12"
          cache: pip
          cache-dependency-path: backend/requirements.txt

      - name: Install test dependencies
        run: |
          pip install -r backend/requirements.txt pytest pytest-cov

      - name: Seed parity gate
        run: python tools/check_seed_parity.py

      - name: Run engine tests with coverage
        shell: bash
        run: |
          pytest tests -q \
            --cov=calculation_engine --cov=knowledge_core \
            --cov-report=term --cov-report=xml:coverage.xml \
            | tee pytest-output.txt
          total=$(grep -E "^TOTAL" pytest-output.txt | tail -1 || true)
          {
            echo "### Python tests"
            echo ""
            echo "Engine + knowledge-core coverage:"
            echo ""
            echo '```'
            echo "${total:-TOTAL line not found}"
            echo '```'
          } >> "$GITHUB_STEP_SUMMARY"

      - name: Upload Python coverage
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: python-coverage
          path: coverage.xml
          if-no-files-found: warn

  windows-build:
    name: Windows analyze, test and build EXE
    runs-on: windows-latest
    steps:
      - uses: actions/checkout@v4

      - name: Set up Flutter
        uses: subosito/flutter-action@v2
        with:
          channel: stable
          cache: true

      - name: Cache pub dependencies
        uses: actions/cache@v4
        with:
          path: ~\AppData\Local\Pub\Cache
          key: pub-${{ runner.os }}-${{ hashFiles('mobile/pubspec.lock') }}
          restore-keys: |
            pub-${{ runner.os }}-

      - name: Enable Windows desktop
        run: flutter config --enable-windows-desktop

      - name: Verify vendored Arabic fonts
        shell: bash
        run: |
          for f in NotoSansArabic-Regular.ttf NotoSansArabic-Bold.ttf OFL-NotoSansArabic.txt; do
            test -s "mobile/assets/fonts/$f" || { echo "Missing vendored font file: $f"; exit 1; }
          done
          ls -lh mobile/assets/fonts

      - name: Install dependencies
        working-directory: mobile
        run: flutter pub get

      - name: Analyze
        working-directory: mobile
        run: flutter analyze --no-fatal-infos --no-fatal-warnings

      - name: Test
        working-directory: mobile
        run: flutter test

      - name: Build Windows release
        working-directory: mobile
        run: flutter build windows --release

      - name: Upload Windows build
        uses: actions/upload-artifact@v4
        with:
          name: electro-engineer-windows
          path: mobile/build/windows/x64/runner/Release
          if-no-files-found: error

  signed-apk:
    name: Signed release APK (secrets-gated)
    runs-on: ubuntu-latest
    # Skipped until Mohamed adds the ANDROID_* secrets (see
    # docs/CI_WORKFLOW_V2.md signing setup). Never runs on PRs.
    if: ${{ github.event_name != 'pull_request' && secrets.ANDROID_KEYSTORE_BASE64 != '' }}
    steps:
      - uses: actions/checkout@v4

      - name: Set up Flutter
        uses: subosito/flutter-action@v2
        with:
          channel: stable
          cache: true

      - name: Cache pub dependencies
        uses: actions/cache@v4
        with:
          path: ~/.pub-cache
          key: pub-${{ runner.os }}-${{ hashFiles('mobile/pubspec.lock') }}
          restore-keys: |
            pub-${{ runner.os }}-

      - name: Decode keystore and write key.properties
        shell: bash
        env:
          KEYSTORE_B64: ${{ secrets.ANDROID_KEYSTORE_BASE64 }}
          KEYSTORE_PASSWORD: ${{ secrets.ANDROID_KEYSTORE_PASSWORD }}
          KEY_ALIAS: ${{ secrets.ANDROID_KEY_ALIAS }}
          KEY_PASSWORD: ${{ secrets.ANDROID_KEY_PASSWORD }}
        run: |
          echo "$KEYSTORE_B64" | base64 -d > mobile/android/app/release-keystore.jks
          cat > mobile/android/key.properties <<EOF
          storePassword=$KEYSTORE_PASSWORD
          keyPassword=$KEY_PASSWORD
          keyAlias=$KEY_ALIAS
          storeFile=release-keystore.jks
          EOF
          echo "Keystore decoded (size only):"
          wc -c < mobile/android/app/release-keystore.jks

      - name: Install dependencies
        working-directory: mobile
        run: flutter pub get

      - name: Build signed release APK
        working-directory: mobile
        run: flutter build apk --release

      - name: Upload signed APK
        uses: actions/upload-artifact@v4
        with:
          name: electro-engineer-signed-apk
          path: mobile/build/app/outputs/flutter-apk/app-release.apk
          if-no-files-found: error

      - name: Clean up signing material
        if: always()
        shell: bash
        run: |
          rm -f mobile/android/app/release-keystore.jks mobile/android/key.properties
```

## Notes

- The Python coverage number to beat: **89%** (2026-12-05 local
  run, 527 tests). Flutter line coverage baseline: **65.2%**
  (349 tests).
- The seed-parity gate fails the Python job if
  `mobile/assets/data/codes_seed.json` drifts from
  `knowledge_core/seed.json`; fix locally with
  `python tools/check_seed_parity.py --fix` and commit.
- Windows pub-cache path uses the runner's default
  `~\AppData\Local\Pub\Cache`; if the cache step ever reports a
  miss forever, check `PUB_CACHE` on the runner image.
