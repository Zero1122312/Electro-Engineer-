# Electro Engineer — Desktop build guide (Windows & Linux)

Desktop platforms were enabled on 2026-12-04 with
`flutter create --platforms=windows,linux .` in `mobile/`. The Dart code in
`lib/` was checksum-verified untouched by that step, `pubspec.yaml` is
unchanged (app **1.1.1+3**, engine 1.13.0), and both runners open a window
titled **“Electro Engineer”** at a default size of **1440×900**:

- Windows: `mobile/windows/runner/main.cpp` (`Win32Window::Size(1440, 900)`,
  `L"Electro Engineer"`)
- Linux: `mobile/linux/runner/my_application.cc`
  (`gtk_window_set_default_size(window, 1440, 900)`,
  `gtk_window_set_title(window, "Electro Engineer")`)

The executable/binary name on both platforms is `electro_engineer`
(`BINARY_NAME` in `mobile/windows/CMakeLists.txt` and
`mobile/linux/CMakeLists.txt`). The only desktop plugin in the build is
**printing** (PDF print/share dialogs), plus the `jni` FFI helper.

For CI builds on GitHub, see `WINDOWS_CI_SNIPPET.md` in this folder.

---

## 1. Build & run on a real Windows machine

### Prerequisites

- Windows 10 or 11, 64-bit.
- [Flutter SDK](https://docs.flutter.dev/get-started/install/windows)
  (stable channel), `flutter` on `PATH`.
- **Visual Studio 2022** with the **“Desktop development with C++”**
  workload (includes MSVC, CMake, and the Windows 10/11 SDK). The free
  Community edition is fine.
- **Git for Windows**.
- **Developer Mode** enabled (Flutter desktop builds need symlink support):
  Settings → Privacy & security → For developers → Developer Mode, or run
  `start ms-settings:developers`.

### Commands

```bat
flutter config --enable-windows-desktop
flutter doctor
cd mobile
flutter pub get
flutter run -d windows          :: debug run with hot reload
flutter build windows --release :: release build
```

### Where the .exe lands

```
mobile\build\windows\x64\runner\Release\
├── electro_engineer.exe
├── flutter_windows.dll
├── <plugin DLLs, e.g. printing>
└── data\
    ├── flutter_assets\   (fonts, data files, asset manifest)
    ├── icudtl.dat
    └── app.so            (AOT-compiled Dart code)
```

**Ship the whole `Release` folder, never the `.exe` alone.** The executable
loads `flutter_windows.dll`, the plugin DLLs, and everything under `data\`
relative to its own location; copying only the `.exe` produces a program
that fails to start.

**Runtime note:** Flutter Windows release builds link the Microsoft Visual
C++ runtime. Most end-user PCs already have it, but a clean machine may
not. Test on a clean Windows VM, and have the installer (below) bundle the
**Visual C++ 2015–2022 x64 Redistributable** (`vc_redist.x64.exe`) so first
launch never depends on luck.

### Cosmetic knobs (optional, not yet applied)

- **Executable name:** change `BINARY_NAME` in
  `mobile/windows/CMakeLists.txt` (e.g. `"ElectroEngineer"`) to rename the
  output `.exe`. The window title is already “Electro Engineer”.
- **App icon:** replace `mobile/windows/runner/resources/app_icon.ico`
  with a branded multi-resolution `.ico` (16/32/48/256 px). The current
  file is the Flutter default.
- **File properties:** the version strings shown in Explorer
  (File description, Product name) come from
  `mobile/windows/runner/Runner.rc`; the file version follows the pubspec
  version (1.1.1+3).

---

## 2. Installer options (next steps)

### Option A — Inno Setup (classic .exe installer)

Free, scriptable, produces a familiar `Setup.exe` with Start-menu/desktop
shortcuts and an uninstaller. Skeleton script (`installer.iss`), compiled
with `ISCC.exe installer.iss` after a release build:

```ini
[Setup]
AppName=Electro Engineer
AppVersion=1.1.1
AppPublisher=<publisher name>
DefaultDirName={autopf}\Electro Engineer
DefaultGroupName=Electro Engineer
OutputBaseFilename=ElectroEngineer-Setup
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional shortcuts:"

[Files]
; The entire Flutter Release folder:
Source: "mobile\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion
; Bundled VC++ runtime (download vc_redist.x64.exe into installer\ first):
Source: "installer\vc_redist.x64.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall

[Icons]
Name: "{group}\Electro Engineer"; Filename: "{app}\electro_engineer.exe"
Name: "{autodesktop}\Electro Engineer"; Filename: "{app}\electro_engineer.exe"; Tasks: desktopicon

[Run]
Filename: "{tmp}\vc_redist.x64.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Installing Microsoft Visual C++ Runtime..."; Flags: waituntilterminated
Filename: "{app}\electro_engineer.exe"; Description: "Launch Electro Engineer"; Flags: nowait postinstall skipifsilent
```

Notes: keep `AppVersion` in sync with `pubspec.yaml`; consider gating the
VC++ step with a version check so it only runs when the runtime is missing
or older. The GitHub artifact folder can feed this script unchanged.

### Option B — MSIX

MSIX is Microsoft's modern package format (clean install/uninstall,
automatic updates via Store or App Installer). Two routes:

1. **`msix` pub package** (recommended for Flutter): add `msix` as a
   *dev* dependency, configure `msix_config` in `pubspec.yaml`
   (`display_name`, `publisher_display_name`, `identity_name`,
   `publisher`, `logo_path`, `capabilities`, `languages` — Arabic/English),
   then:

   ```bat
   flutter build windows --release
   dart run msix:create
   ```

   This is a future step: it adds a dev dependency, which this desktop
   enablement deliberately avoided.
2. **MSIX Packaging Tool** (free, from the Microsoft Store): converts an
   existing installer or executable into an MSIX on a Windows machine,
   typically inside a clean VM snapshot. Useful if an Inno Setup installer
   already exists.

For direct (non-Store) MSIX distribution the package must be signed with a
certificate the user's machine trusts; a self-signed certificate works for
internal testing only (each tester must install/trust it manually).

### Code signing (applies to .exe installers and sideloaded MSIX)

Unsigned downloads trigger **SmartScreen** (“Windows protected your PC” →
*More info → Run anyway*) and can draw antivirus false positives. Options,
in increasing order of cost/trust:

- **OV certificate** (organization validation): signs fine, but SmartScreen
  reputation builds gradually with clean download history.
- **EV certificate**: immediate SmartScreen reputation; keys live on a
  hardware token or cloud HSM.
- **Azure Trusted Signing**: Microsoft's managed signing service (lower
  cost, no token); eligibility and region availability are limited —
  verify current terms before planning around it.

Sign both the app `.exe` (before packaging) and the installer, always with
SHA-256 and an RFC 3161 timestamp (`signtool sign /fd SHA256 /tr <timestamp
URL> /td SHA256 ...`) so signatures stay valid after the certificate
expires. Inno Setup can invoke `signtool` via its `SignTool` directive.
**Microsoft Store MSIX packages are re-signed by Microsoft**, so no local
certificate is needed for the Store route.

---

## 3. Microsoft Store submission notes

- **MSIX is the packaged route**: submit an `.msix`/`.msixbundle` (the
  `msix` package route above). The Store also accepts EXE/MSI installers
  for Win32 apps, but they must meet strict requirements (silent
  install/uninstall, no interactive prompts, correct uninstall
  registration); MSIX remains the recommended path for a Flutter app.
- **Partner Center account**: register as a Windows developer (one-time
  registration fee for individuals — check the current amount). Reserve
  the app name **“Electro Engineer”** early; names must be unique in the
  Store, so have a fallback (e.g. a qualifier) ready.
- **Identity values**: Partner Center issues the package identity
  (`Package/Identity/Name` and the publisher `CN=...`). Copy them exactly
  into `msix_config` (`identity_name`, `publisher`); a mismatch is the
  most common submission rejection. The Store re-signs the package, so do
  not sign the Store upload with a local certificate.
- **Versioning**: the MSIX version derives from the pubspec version
  (1.1.1+3 today). Every Store submission needs a higher version than the
  previous one.
- **Submission checklist**: age-rating questionnaire; a **privacy policy
  URL** (required — host a simple page describing the app's offline,
  on-device data handling honestly); store listing in Arabic and English
  (description, screenshots at desktop sizes, 300×300 store logo);
  declare capabilities accurately (this app works offline — keep the
  capability list minimal); test the exact submitted package on a clean
  Windows machine before submitting.
- **Certification**: Microsoft runs automated + human checks (install,
  launch, content). Budget a few days for first submission; keep the
  GitHub-built artifact as the fallback distribution channel meanwhile.

---

## 4. Linux build notes

### Toolchain

```bash
sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev
flutter config --enable-linux-desktop
flutter doctor   # "Linux toolchain" should be green
```

### Build & output

```bash
cd mobile
flutter pub get
flutter build linux --release
```

Output bundle: `mobile/build/linux/x64/release/bundle/` containing the
`electro_engineer` binary, `lib/` (`libapp.so` — the AOT-compiled Dart
code — plus the Flutter GTK engine and plugin libraries), and `data/`
(assets + `icudtl.dat`). Run it with `./electro_engineer` from inside the
bundle. The target machine needs the GTK 3 runtime libraries
(`libgtk-3-0` and friends, present on any mainstream desktop distro).
Packaging for end users (tarball, `.deb`, AppImage, Flatpak, Snap) is a
later step; a `.desktop` file + icon are added at packaging time.

### Proof build in this VM (2026-12-04)

**Result: success.** `flutter build linux --release` completed with
“✓ Built build/linux/x64/release/bundle/electro_engineer” (Flutter 3.50.1
stable, Dart 3.14.0, Ubuntu 24.04). The bundle is **38 MB** total:
`libapp.so` 14 MB, `libflutter_linux_gtk.so` 17 MB, `libpdfium.so` 5.4 MB
(bundled by the printing plugin), `libprinting_plugin.so`, and the Arabic
fonts + `codes_seed.json` under `data/flutter_assets/`. `ldd` resolves
every library, and a headless smoke test (`xvfb-run ./electro_engineer`)
launched the app — the Flutter engine initialized (Impeller backend) and
the process stayed up until the test timeout killed it. This also
compile-validates the Linux window-title/size edits in
`my_application.cc`. (The Windows runner edits are syntactically minimal
but can only be compile-validated on a Windows machine or by the CI job
in `WINDOWS_CI_SNIPPET.md`.)

One VM-specific wrinkle worth recording: this VM's `libzstd1` is a custom
build (`1.5.5+dfsg2-2build1.1+hatch2`), while Ubuntu's `libzstd-dev`
requires exactly `1.5.5+dfsg2-2build1.1`, so `apt install libgtk-3-dev`
initially failed with “held broken packages”. The fix applied here (VM
only — a normal Ubuntu install needs none of this) was to repack
`libzstd-dev` with its dependency relaxed to
`libzstd1 (>= 1.5.5+dfsg2-2build1.1)` and install that, leaving the VM's
runtime library untouched. After that, `clang` 18.1.3, `ninja` 1.11.1,
`cmake` 3.28.3, GTK 3.24.41 and liblzma 5.4.5 were in place and
`flutter doctor` reported the Linux toolchain green.

---

## 5. Window minimum size — future note

Today both runners set only a **default** size (1440×900); the user can
shrink the window without limit, and no minimum size is enforced. That is
deliberate for this step (no new dependencies, no native window-procedure
surgery). When Mohamed approves a small dependency, the clean route is the
**`window_manager`** pub package:

- In `main()`: `WidgetsFlutterBinding.ensureInitialized()`, then
  `windowManager.ensureInitialized()` and `waitUntilReadyToShow(...)` to
  set title, default size, **minimum size** (e.g. 1024×700 — below that
  the CAD ribbon/inspector layout should be re-checked), centering, and
  maximize/restore behavior from Dart, uniformly on Windows and Linux.
- Native alternatives exist (Windows: handle `WM_GETMINMAXINFO` in
  `win32_window.cpp`; Linux: `gtk_window_set_geometry_hints`), but they
  split the logic across two codebases — `window_manager` keeps it in one
  place and also unlocks saved window position/size later.

Until then, include small-window checks in desktop QA: drawing studio at
~800×600, panel editor dialogs, and Arabic RTL layouts at wide sizes.

## 6. Desktop QA checklist (first Windows run)

- [ ] App launches from the unzipped artifact folder; window title
      “Electro Engineer”, opens at 1440×900.
- [ ] Drawing Studio: mouse-wheel zoom, drag pan, hover feedback,
      right-click behavior, keyboard shortcuts (undo/redo/delete).
- [ ] Resize the window small and large; check ribbon, layers panel and
      properties inspector at both extremes.
- [ ] PDF export/print preview opens the Windows print dialog (printing
      plugin) and produces a correct Arabic PDF.
- [ ] Save/reopen a project; confirm data persists across restarts
      (shared_preferences desktop storage).
- [ ] Arabic (RTL) and English (LTR) layouts at desktop width.
- [ ] Test on a machine without Visual Studio installed (catches missing
      VC++ runtime issues before users do).
