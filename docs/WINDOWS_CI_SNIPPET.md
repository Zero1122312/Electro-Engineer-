# Windows CI job — paste-ready snippet

Electro Engineer's desktop platforms (`mobile/windows/` and `mobile/linux/`)
were generated on 2026-12-04. Muse cannot write files under
`.github/workflows/`, so the Windows build job below must be pasted into the
workflow **by Mohamed**. Once pasted and pushed, every push builds the Windows
app on GitHub's Windows runner and publishes the result as a downloadable
artifact — no Windows machine needed locally.

---

## تعليمات اللصق (بالعربي)

1. افتح ملف الـ workflow الحالي في الريبو:
   **`.github/workflows/build.yml`**
   (هو نفس الملف اللي فيه حاليًا شغلانتين: `flutter` لبناء الـ APK و
   `python` لاختبارات محرك الحسابات).
2. انسخ كتلة الـ YAML اللي تحت عنوان **«The job to paste»** بالكامل
   (من أول سطر `windows-build:` لحد آخر سطر في الكتلة).
3. الصقها داخل قسم `jobs:` في نفس الملف، **بنفس مسافة البادئة (indentation)**
   بتاعة الشغلانتين الموجودين `flutter:` و `python:` — يعني كلمة
   `windows-build:` تبدأ بعد مسافتين بالظبط من أول السطر، زيهم تمامًا.
   الصقها بعد شغلانة `python:` (في آخر الملف) وسيب سطر فاضي قبلها.
4. اعمل commit للملف، واتأكد إن الـ push اللي بعده شامل كمان مجلدات
   الديسكتوب الجديدة:
   - `mobile/windows/` و `mobile/linux/` (ملفات النصوص والـ CMake —
     الملفات المؤقتة المولّدة `flutter/ephemeral/` مستثناة تلقائيًا
     بملفات `.gitignore` بتاعة Flutter، فمش لازم ولا ينفع ترفعها يدويًا)
   - `mobile/.gitignore` و `mobile/.metadata` (اتولّدوا مع تفعيل الديسكتوب)
   - التعديل اللي حصل على `mobile/analysis_options.yaml` (استثناء مجلدات
     المنصات من التحليل)
5. بعد الـ push، افتح تبويب **Actions** في GitHub: هتلاقي شغلانة جديدة اسمها
   **«Windows analyze, test and build EXE»** شغالة جنب الشغلانتين القدام.
   لما تخلص بنجاح (علامة خضرا)، افتح صفحة الـ run وانزل لتحت عند
   **Artifacts**: هتلاقي ملف مضغوط اسمه **`electro-engineer-windows`** —
   نزّله وفك ضغطه، هتلاقي جواه `electro_engineer.exe` مع ملفات الـ DLL
   ومجلد `data/`. شغّل الـ exe من جوه المجلد نفسه (لازم المجلد كله يفضل
   مع بعضه؛ الـ exe لوحده مش هيشتغل).

> ملحوظة: عنوان نافذة البرنامج هيظهر «Electro Engineer» وحجمها الافتراضي
> 1440×900، لكن اسم ملف الـ exe نفسه `electro_engineer.exe` (من إعداد
> `BINARY_NAME` في `mobile/windows/CMakeLists.txt`). تغيير اسم الـ exe
> خطوة تجميلية لاحقة — راجع `DESKTOP_BUILD.md`.

---

## Paste instructions (English)

1. Open the existing workflow file in the repo:
   **`.github/workflows/build.yml`**
   (it currently defines two jobs: `flutter` — analyze/test/APK, and
   `python` — calculation-engine tests).
2. Copy the whole YAML block under **“The job to paste”** below
   (from the `windows-build:` line to the end of the block).
3. Paste it inside the `jobs:` section of that file, at **exactly the same
   indentation** as the existing `flutter:` and `python:` jobs — i.e.
   `windows-build:` starts after two spaces. Paste it after the `python:`
   job, at the end of the file, with a blank line before it.
4. Commit the file, and make sure the next push also includes the new
   desktop folders:
   - `mobile/windows/` and `mobile/linux/` (text/CMake sources; the
     generated `flutter/ephemeral/` files are already excluded by Flutter's
     default `.gitignore` files, so they neither need nor accept manual
     uploading)
   - `mobile/.gitignore` and `mobile/.metadata` (generated when desktop
     was enabled)
   - the `mobile/analysis_options.yaml` update (platform folders excluded
     from analysis)
5. After the push, open the **Actions** tab on GitHub: a new job named
   **“Windows analyze, test and build EXE”** runs alongside the existing
   two. When it finishes green, open the run page and scroll to
   **Artifacts**: download **`electro-engineer-windows`**, unzip it, and run
   `electro_engineer.exe` from inside the unzipped folder (keep the whole
   folder together — the `.exe` needs its sibling DLLs and the `data/`
   folder).

> Note: the window title reads “Electro Engineer” at a 1440×900 default
> size, while the executable file itself is named `electro_engineer.exe`
> (from `BINARY_NAME` in `mobile/windows/CMakeLists.txt`). Renaming the
> `.exe` is a later cosmetic step — see `DESKTOP_BUILD.md`.

---

## The job to paste

```yaml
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

      - name: Enable Windows desktop
        run: flutter config --enable-windows-desktop

      - name: Download Arabic fonts (not stored in git)
        shell: bash
        run: |
          mkdir -p mobile/assets/fonts
          base="https://raw.githubusercontent.com/notofonts/noto-fonts/main/hinted/ttf/NotoSansArabic"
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
        run: flutter analyze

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
```

---

## Why the job looks like this

- **Same conventions as the existing `flutter` job** in `build.yml`:
  `actions/checkout@v4`, `subosito/flutter-action@v2` on the `stable`
  channel with caching, `working-directory: mobile` for every Flutter
  command, and `actions/upload-artifact@v4` with `if-no-files-found: error`
  so a missing build fails loudly instead of uploading nothing.
- **`flutter config --enable-windows-desktop`** is included explicitly even
  though current stable Flutter enables Windows desktop by default; it makes
  the job robust if defaults ever change.
- **The Arabic-fonts download step is required.** The two NotoSansArabic
  `.ttf` files are declared as assets in `mobile/pubspec.yaml` but are not
  stored in git (the existing `flutter` job downloads them the same way).
  Without this step the Windows build fails while bundling assets. The step
  uses `shell: bash` + `curl`, which works on `windows-latest` runners
  (Git Bash is preinstalled) and mirrors the Ubuntu job byte-for-byte.
- **Analyze + test run before the build**, so a red Windows job tells you
  whether the failure is a code problem (analyze/test) or a Windows
  packaging problem (build) — the same Dart test suite that passes locally
  runs here.
- **The artifact is the whole `Release` folder**, not just the `.exe`:
  a Flutter Windows release needs `flutter_windows.dll`, the plugin DLLs
  (e.g. `printing`), and the `data/` folder (`flutter_assets`, `icudtl.dat`,
  `app.so`) next to the executable.

## Troubleshooting

- **`flutter analyze` step fails but the log shows only `info •` lines:**
  locally (2026-12-04) analyze reports **0 errors, 0 warnings, 133
  info-level lints** (mostly deprecation/style hints). Newer Flutter treats
  infos as fatal by default, so the step can exit non-zero on infos alone.
  If that happens, change that one step to `flutter analyze --no-fatal-infos`
  (errors and warnings still fail the job). The existing Ubuntu `flutter`
  job resolves the same stable Flutter, so both jobs behave identically —
  if the Ubuntu analyze step is green, this one will be too.
- **Build fails with “No Windows desktop project configured”:**
  `mobile/windows/` was not included in the push. Add the folder (and
  `mobile/linux/`, `mobile/.gitignore`, `mobile/.metadata`) and push again.
- **Artifact missing / `if-no-files-found: error`:** the build step failed
  earlier in the same run; fix the first red step, not the upload step.
- **Windows SmartScreen warns on first run:** expected for an unsigned
  build downloaded from the internet. Code-signing options are covered in
  `DESKTOP_BUILD.md`.
