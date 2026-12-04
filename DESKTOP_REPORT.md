# Desktop Release Report — Electro Engineer 1.2.0+4 (Windows / Linux)

Mohamed approved a computer version («اعمل نسخة الكمبيوتر»,
2026-12-04). The desktop build reuses the exact same Dart
codebase and calculation engine (1.13.0) as the phone app;
only platform folders and responsive/input adaptations were
added. The drawing-canvas zoom bugfix (1.1.1+3,
`BUGFIX_ZOOM_NOTES.md`) landed first and is fully preserved —
`cad_canvas.dart` transform math was not touched by the
desktop work, and its 18 regression tests pass unchanged.

## What was built

### Platforms
- `flutter create --platforms=windows,linux` in `mobile/`;
  all 118 `lib/**/*.dart` checksums verified identical after
  creation (no code overwritten), `pubspec.yaml` unchanged.
- Window defaults without new dependencies: title
  «Electro Engineer», default size 1440×900
  (`windows/runner/main.cpp`, `linux/runner/my_application.cc`).
  Minimum window size is a documented future note
  (`window_manager` package) in `docs/DESKTOP_BUILD.md` §5 —
  the responsive layouts already degrade cleanly to phone
  sizes, so no min-size hack was risked in native code.

### Desktop UX (`lib/core/ui/responsive.dart` + shell/editor)
- Breakpoints: medium ≥600, wide ≥1024, extended ≥1280.
- App shell: persistent side `NavigationRail` on wide screens
  (extended labels ≥1280, follows RTL), bottom
  `NavigationBar` below wide — mobile behavior unchanged.
- Drawing Studio: ≥1024 always three panes (layers 250px,
  canvas full remaining width, inspector 280px), no bottom
  sheets; 600–1023 keeps the two-pane overlay mode; <600
  keeps mobile behavior incl. bottom sheets.
- Mouse: wheel zoom around the pointer (incl. Ctrl+wheel,
  verified — no gap), right-drag and middle-drag pan clamped
  by the existing `cadClampMatrix` (workspace can never leave
  the screen), hover states on toolbar/rail buttons,
  tooltips with shortcut hints.
- Keyboard (editor scope, guarded while text fields have
  focus): Ctrl+Z undo · Ctrl+Y / Ctrl+Shift+Z redo · Ctrl+S
  save-to-project · Delete/Backspace delete · Ctrl+D
  duplicate · arrows nudge by grid step (Shift = 1 m,
  undoable) · Esc cancel/clear · +/− zoom · F fit-to-view.
  Cmd works as a Ctrl alias. A keyboard-icon button opens an
  AR/EN shortcuts dialog listing shortcuts + mouse gestures.
- Photometry import stays paste-text (works identically on
  desktop); native file dialogs (`file_picker`) are noted as
  a future improvement in `docs/DESKTOP_BUILD.md` — no new
  dependencies were added.

### Build proof
- **Linux release build succeeded in this VM** and the app
  launches (Xvfb smoke test, Impeller initialized):
  `mobile/build/linux/x64/release/bundle/electro_engineer`,
  38 MB bundle. This compile-proves all desktop Dart code,
  plugins (printing/pdfium, shared_preferences) and the Linux
  runner edits. (VM-only quirk: a custom libzstd build needed
  a repacked `libzstd-dev`; a normal Ubuntu machine needs
  none of that — details in `docs/DESKTOP_BUILD.md`.)
- **Windows** binaries cannot be built on Linux; they build
  on GitHub Actions (`windows-latest`). The ready-to-paste
  `windows-build` job is in `docs/WINDOWS_CI_SNIPPET.md`
  (validated by parsing the merged workflow: all 3 jobs
  parse cleanly). The Windows runner edit is a minimal
  2-line change; its compile validation happens on the first
  CI run.

## Verification
- `flutter analyze`: 0 errors, 0 warnings (pre-existing
  info-level lints only).
- Dart tests: **339/339 passed** (321 baseline incl. 18 zoom
  regressions + 18 new desktop tests in
  `test/desktop_ux_test.dart`: breakpoints, rail/bar at
  desktop/phone sizes, RTL rail side, editor panes per
  breakpoint, every shortcut, text-field guard, right/middle
  pan + clamp, Ctrl+wheel focal zoom).
- Python engine untouched (1.13.0); no Python changes.
- Version: app **1.2.0+4** (`mobile/pubspec.yaml`,
  `appVersionLabel` refreshed — it had been stale at 1.0.0+1
  in About/error exports).

## What Mohamed must do (delivery steps)
1. Paste the `windows-build` job from
   `docs/WINDOWS_CI_SNIPPET.md` into
   `.github/workflows/build.yml` (under `jobs:`, after the
   `python:` job, same 2-space indentation) and commit.
   (Muse's GitHub app cannot write workflow files.)
2. Push — the push must include `mobile/windows/` and
   `mobile/linux/`.
3. After CI runs, download the **`electro-engineer-windows`**
   artifact from the Actions tab, unzip, and run
   `electro_engineer.exe` from inside the folder (ship the
   whole folder — the .exe needs its DLLs). First-run QA
   checklist is in `docs/DESKTOP_BUILD.md`.

Until step 1–2 happen, there is no Windows .exe yet — the
Linux build in this VM is the compile proof, and the same
code produces the Windows build in CI.

## Future / backlog
- Installer: Inno Setup script skeleton and MSIX options in
  `docs/DESKTOP_BUILD.md`; code-signing (OV/EV/Azure Trusted
  Signing) before public distribution; Microsoft Store via
  Partner Center (MSIX).
- `window_manager` for minimum window size + remembered
  window position; `file_picker` for native photometry/DXF
  file dialogs; macOS platform folder if ever needed
  (needs a Mac/CI macos runner to build).
- Sign-off gate unchanged: 61 rows, 8 signed, 10 blocking
  (rows 1–10) before professional release on any platform.
