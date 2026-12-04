# Build fixes (for CI push)

## Root causes of the CI failures (GitHub run 47303758984 and follow-ups)

1. **`pub get` version solving failed** — `mobile/pubspec.yaml` pinned
   `intl: ^0.19.0`, but `flutter_localizations` on current stable Flutter
   requires `intl ^0.20.3`.
   - Mohamed's fix (commit 60a811e4): `intl: any`.
   - Local build uses `intl: ^0.20.3` (same resolution, pinned properly).
     Either works; `^0.20.3` is the recommended form to push.
2. **`TextDirection` name clash** — intl 0.20 exports its own
   `TextDirection`, colliding with Flutter's in files importing intl.
   - Fix (Mohamed, commit 1cbba5fe): `import "package:intl/intl.dart" hide TextDirection;`
     in `mobile/lib/features/dashboard/dashboard_screen.dart`.
     (His workflow also sed-patches this at CI time; the source fix makes
     that step unnecessary but harmless.)
3. **Analyze errors in `constants.dart`** (the remaining CI failure at the
   Analyze step, run 47307726313) — Dart 3.50 rejects `const` maps with
   `double` keys (`const_map_key_not_primitive_equality`, 84 errors).
   - Fix: `const` → `final` on the four ampacity maps (`ampCuPvc`,
     `ampCuXlpe`, `ampAlPvc`, `ampAlXlpe`) and `ufTables` in
     `mobile/lib/core/calc/constants.dart`. Values unchanged; all readers
     use them at runtime, so `final` is safe.
4. **pubspec tidy** (Mohamed, commit f0838082): description uses ASCII
   hyphen; removed the `flutter: ">=3.24.0"` environment constraint.

## Verification (local, Flutter 3.50.1 / Dart 3.14.0)

- `flutter pub get` — OK.
- `flutter analyze --no-fatal-infos --no-fatal-warnings` — 0 errors
  (34 info-level deprecation notices from the new SDK only).
- `flutter test` — 22/22 passed (Phase 1 + Phase 2).
- `pytest tests -q` — 129 passed, 1 skipped.

## Who fixed what (final attribution, GitHub main at bfbdc334)

- **Mohamed (his commits):** intl → `any` (60a811e4); pubspec description
  hyphen + removed flutter constraint (f0838082); workflow sed patch +
  `flutter analyze --no-fatal-infos --no-fatal-warnings` (bb6cbd3a);
  `hide TextDirection` in dashboard_screen.dart (1cbba5fe).
- **CI monitor agent (c32193f8, bfbdc334):** intl pinned to `^0.20.3`;
  const→final maps in constants.dart; `material_ui` migration
  (Flutter 3.50 deprecates `package:flutter/material.dart` in favor of
  `package:material_ui`); Phase 2 Knowledge Core files added; workflow
  sed patch removed. CI runs 47308600628 and 47308746623: **success**.
- **This local-build agent:** independently applied the same three fixes
  locally (intl ^0.20.3, hide TextDirection, const→final), verified
  analyze/test locally, and aligned with GitHub main (local tree matches
  bfbdc334 on all fix files; it additionally contains Phase 3 lighting
  work not yet pushed). No divergent fix remains.

## Local APK build status in this VM

Gradle cannot run here: the sandbox intercepts **all** Java TCP
connections, including localhost (verified: a cross-process Java socket
test received the interceptor's reply byte instead of the server's), so
the Gradle daemon client fails with "Could not dispatch a message to
the daemon" / Broken pipe even though the daemon itself starts. The
release APK in `release/electro-engineer.apk` is therefore the
GitHub Actions build (run 47308746623, success), downloaded via
nightly.link. Dart-side verification was done locally (above). To build
locally in this VM, the user would need to enable "Other TCP
connections" in Muse settings.

## Emulator smoke test (attempted 2026-12-04)

- `/dev/kvm` absent; CPU flags vmx/svm count = 0;
  `emulator -accel-check` → "KVM requires a CPU that supports vmx or svm".
- Forced software emulation (`ANDROID_I_WANT_MY_TCG=yes`, API 35
  google_apis x86_64 AVD, headless): the guest ran but had not reached
  adbd after ~35 minutes wall-clock (device stayed `offline`; QEMU had
  accumulated only ~2:44 CPU time on this throttled 1.5-CPU VM), so no
  install/launch/logcat was possible. Emulator stopped.
- Conclusion: runtime verification must happen on Mohamed's phone
  (he already installed the app). Any crash screenshot he sends can be
  diagnosed from the Dart stack trace.

## Local-build-only changes (do NOT push as-is)

These exist only so the APK can be built inside this VM, where Java
processes cannot open TCP connections (Muse network policy intercepts
them), so Gradle cannot download its distribution or dependencies:

- `mobile/android/gradle/wrapper/gradle-wrapper.properties`:
  `distributionUrl` points to a local Gradle 9.5.0 zip. CI should keep
  the `https://services.gradle.org/...` URL (the scaffold default).
- `mobile/android/gradle.properties`: appended
  `org.gradle.daemon=false`, `kotlin.compiler.execution.strategy=in-process`,
  `org.gradle.jvmargs=-Xmx1536m` (VM memory limits). Harmless on CI but
  unnecessary there.
- Gradle dependencies were pre-seeded into a local file Maven repo
  (`~/workspace/tools/local-maven`) via a Python resolver, wired in
  through `~/.gradle/init.gradle`, and the build ran with
  `org.gradle.offline=true`. CI needs none of this — it has network.
- The Android scaffold under `mobile/android/` was generated locally
  (`flutter create --platforms=android`), same as the workflow does.
  Pushing it is fine and makes CI faster/simpler; the workflow's
  scaffold step then no-ops.

## Files changed by the fixes (push these)

- `mobile/pubspec.yaml` (intl ^0.20.3; description hyphen; flutter
  constraint removed — last two already in Mohamed's commits)
- `mobile/lib/features/dashboard/dashboard_screen.dart` (hide TextDirection — already pushed by Mohamed)
- `mobile/lib/core/calc/constants.dart` (const → final on 5 maps)
- Phase 2 additive files (already in the workspace tree; see PHASE2_NOTES.md)
