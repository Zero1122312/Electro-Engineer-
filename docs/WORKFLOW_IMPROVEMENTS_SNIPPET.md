# Workflow improvements — paste-ready snippet (Mohamed pastes this)

> **Superseded 2026-12-05 (Phase 15A):** use
> `docs/CI_WORKFLOW_V2.md` instead — it vendors the fonts in-repo
> (no download at all), adds coverage artifacts and a
> secrets-gated signing job on top of everything below. This file
> is kept for the record of the pinned-commit fallback.

Muse's GitHub app cannot write `.github/workflows/*`, so this file is
for Mohamed to paste himself: open
`.github/workflows/main.yml` on GitHub → select all → delete → paste
the YAML below → commit. It is the current workflow (CI #23) plus
four improvements:

1. **Pub cache** — `actions/cache` for `~/.pub-cache` keyed on
   `mobile/pubspec.lock` (the flutter-action `cache: true` only caches
   the SDK; this caches package downloads too).
2. **Font pinning** — NotoSansArabic now downloads from a pinned
   commit (`ffebf8c1ee449e544955a7e813c54f9b73848eac`, the current
   HEAD of notofonts/noto-fonts) instead of floating `main`, so a
   font change upstream can never silently change the APK.
3. **Python coverage summary** — pytest runs with coverage and writes
   a summary table to the job summary page; backend requirements are
   installed so the FastAPI tests run in CI too.
4. **Flutter test results artifact** — `flutter test --machine`
   output is uploaded as the `flutter-test-results` artifact so
   failures can be inspected without re-running.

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

      - name: Cache pub packages
        uses: actions/cache@v4
        with:
          path: ~/.pub-cache
          key: pub-${{ runner.os }}-${{ hashFiles('mobile/pubspec.lock') }}
          restore-keys: pub-${{ runner.os }}-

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

      - name: Download Arabic fonts (pinned commit, not stored in git)
        shell: bash
        run: |
          mkdir -p mobile/assets/fonts
          # Pinned to notofonts/noto-fonts commit ffebf8c (2023-01-25).
          base="https://raw.githubusercontent.com/notofonts/noto-fonts/ffebf8c1ee449e544955a7e813c54f9b73848eac/hinted/ttf/NotoSansArabic"
          for f in NotoSansArabic-Regular.ttf NotoSansArabic-Bold.ttf; do
            if [ ! -s "mobile/assets/fonts/$f" ]; then
              curl -fL "$base/$f" -o "mobile/assets/fonts/$f"
            fi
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
        run: flutter test --machine > flutter-test-results.json

      - name: Upload Flutter test results
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: flutter-test-results
          path: mobile/flutter-test-results.json
          if-no-files-found: ignore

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

      - name: Run engine tests with coverage
        shell: bash
        run: |
          if [ -d tests ]; then
            pip install pytest pytest-cov
            if [ -f backend/requirements.txt ]; then
              pip install -r backend/requirements.txt
            fi
            pytest tests -q --cov=calculation_engine --cov=knowledge_core --cov-report=term-missing --cov-report=json:coverage.json
            python - <<'PY'
            import json, os
            d = json.load(open("coverage.json"))
            t = d["totals"]
            with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f:
                f.write("## Python test coverage\n\n")
                f.write(f"- Lines covered: {t['covered_lines']}/{t['num_statements']}\n")
                f.write(f"- Coverage: {t['percent_covered']:.1f}%\n")
            PY
          else
            echo "tests/ not present in this checkout, skipping."
          fi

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

      - name: Cache pub packages
        uses: actions/cache@v4
        with:
          path: ~\AppData\Local\Pub\Cache
          key: pub-${{ runner.os }}-${{ hashFiles('mobile/pubspec.lock') }}
          restore-keys: pub-${{ runner.os }}-

      - name: Enable Windows desktop
        run: flutter config --enable-windows-desktop

      - name: Download Arabic fonts (pinned commit, not stored in git)
        shell: bash
        run: |
          mkdir -p mobile/assets/fonts
          base="https://raw.githubusercontent.com/notofonts/noto-fonts/ffebf8c1ee449e544955a7e813c54f9b73848eac/hinted/ttf/NotoSansArabic"
          for f in NotoSansArabic-Regular.ttf NotoSansArabic-Bold.ttf; do
            if [ ! -s "mobile/assets/fonts/$f" ]; then
              curl -fL "$base/$f" -o "mobile/assets/fonts/$f"
            fi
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
        run: flutter test --machine > flutter-test-results.json

      - name: Upload Flutter test results
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: flutter-test-results-windows
          path: mobile/flutter-test-results.json
          if-no-files-found: ignore

      - name: Build Windows release
        working-directory: mobile
        run: flutter build windows --release

      - name: Upload Windows build
        uses: actions/upload-artifact@v4
        with:
          name: electro-engineer-windows
          path: mobile/build/windows/x64/runner/Release
          if-no-files-found: error
```

Alternative to font pinning: vendor the two TTF files in the repo
under `mobile/assets/fonts/` and delete the download step. Pinning
was chosen because the fonts are ~200 KB of binaries that never
change; either approach is reproducible.
