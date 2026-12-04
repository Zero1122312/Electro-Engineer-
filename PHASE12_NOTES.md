# Phase 12 Notes — Launch Prep (for the push/merge agent)

Delivered 2026-12-04. Engine 1.10.0 → **1.11.0** (sync points:
`calculation_engine/result.py`, `reference_vectors.json`,
`mobile/lib/core/calc/calc_result.dart`,
`mobile/lib/features/power/power_pdf.dart` `engineVersionNote`,
version assertions across `tests/*.py` + `mobile/test/*.dart` —
all swept; the one remaining "1.10.0" in
`tests/test_project_manager_api.py` is a stored-result fixture,
intentionally historical). API 0.11.0 → **0.12.0**. App version
`1.0.0+1` in pubspec. **Do not run flutter build from this
workstream; do not push** — merge additively. No signing keys
were created; nothing was submitted to any store.

## Files added
- `calculation_engine/verification.py` — sign-off rows 1-60 +
  `verification_status`/`verification_rows`;
  `calculation_engine/export_verification_dart.py` — Dart data
  generator.
- `mobile/lib/core/calc/verification.dart` +
  `verification_data.dart` (GENERATED — regenerate, never edit).
- `mobile/lib/core/launch/onboarding_provider.dart`,
  `error_log.dart`, `sample_project.dart`;
  `mobile/lib/core/storage/migration.dart`.
- `mobile/lib/features/launch/onboarding_screen.dart`,
  `verification_screen.dart`, `error_screen.dart`,
  `empty_state.dart`, `sample_loader.dart`.
- `tools/make_brand_assets.py`, `tools/make_store_mockups.py`;
  `mobile/assets/brand/` (icon-1024.png, icon.svg,
  icon-foreground-432.png, splash-1024.png);
  `docs/store-assets/` (8 mockups + feature graphic, all badged
  MOCKUP).
- Android: adaptive icon (`mipmap-anydpi-v26/ic_launcher.xml`,
  `values/ic_launcher_background.xml`,
  `drawable-nodpi/ic_launcher_foreground.png` + `splash_image.png`),
  regenerated `mipmap-*/ic_launcher.png`, splash
  `drawable/launch_background.xml`, `key.properties.example`
  (real `key.properties` git-ignored).
- Docs: `RELEASE_CHECKLIST.md`, `docs/STORE_LISTING.md`,
  `docs/SIGNOFF_DASHBOARD.md`, `docs/PERSISTENCE_MIGRATION.md`,
  `PHASE12_REPORT.md`, `PHASE12_NOTES.md`.
- Tests: `tests/test_verification.py` (9),
  `tests/test_launch_api.py` (6), `mobile/test/launch_test.dart`
  (20).

## Files edited (additive)
- `calculation_engine/__init__.py` — verification exports;
  `reference_vectors.json` — BF/BG appended (55 cases);
  `tests/test_reference_vectors.py` — dispatch.
- `backend/app/main.py` — JSON logging + request-id middleware +
  exception handler + `GET /meta/verification`, version 0.12.0;
  `backend/app/routers/calculations.py` + `schemas.py` —
  `verification_status` dispatch; backend README §Phase 12.
- `mobile/lib/main.dart` — global error handlers, navigator key,
  launch gate (splash → onboarding → shell), pending-error merge.
- `mobile/lib/features/profile/profile_screen.dart` — Launch &
  support card (verification, sample, tour replay, error log),
  app-version line. `projects_screen.dart` + `dashboard_screen.dart`
  — illustrated empty states.
- `mobile/lib/core/l10n/app_strings.dart` — Phase 12 `ob_*`/
  `ver_*`/`err_*`/`val_*`/`warn_verification_*` strings AR+EN;
  `calc_result.dart` warning texts; `result_view.dart` valueMeta.
- `mobile/pubspec.yaml` — version 1.0.0+1 + scheme comment.
- Docs: roadmap §19 (blueprint closure), ENGINEERING_RULES §15,
  TABLE_VERIFICATION §2.36, root README (Phase 10/11 order fixed,
  Phase 12 line, vectors A-BG).

## Verification (all green, 2026-12-04)
- Python: **484 passed** (at reconciliation; includes the
  concurrent photometry suite). Dart: **200 passed**, analyze **0
  errors/warnings** (115 pre-existing info lints).
- Parity: BF (60/8/52, blocking 10, high 17, 13.3333 %) and BG
  (cables 10/0/10) identical both engines.
- **Reconciliation note:** during Phase 12, a concurrent
  photometry workstream bumped the engine to 1.12.0, appended
  gate rows 57-60 (lighting: UGR/daylight/LENI/IES-LDT) and the
  codes dataset to phase13-seed-1. Phase 12 artifacts were
  reconciled to the 60-row gate (vectors, tests, dashboard,
  mockups regenerated; my TABLE_VERIFICATION section renumbered
  §2.36 → §2.40 to avoid colliding with their §2.36-2.39).
  Version-assertion sweeps to 1.12.0 / phase13-seed-1 were
  completed across Python + Dart tests.
- Sample project determinism: two builds byte-identical JSON;
  BOQ 48,680.89 EGP / demand 4.9022 kW match Phase 10 AZ.
- Migration dry-run round-trips the sample project (17
  calculations, 3 tasks) with stable checksum; flag off.
- Mockups visually inspected (Arabic shaping correct after
  raqm fix; tofu glyphs ×/²/…/✓ replaced).

## Merge guidance
- Everything is additive over Phases 1-11; no calculator
  behaviour changed. Shared files: version sync points, strings,
  result_view metadata, main.dart, profile/projects/dashboard
  screens, backend main/routers/schemas, docs — conflicts resolve
  by keeping both sides (Phase 12 additions are append-only
  except `main.dart`, whose Phase 12 gate wraps the existing
  shell, and `pubspec.yaml` version).
- The concurrent Phases 1-11 APK snapshot does not include
  Phase 12; the next APK should be built after this merge and
  will show onboarding on fresh installs (existing installs with
  data keep `onboarding_seen_v1` unset → tour shows once;
  harmless, skippable).
- `mobile/assets/brand/` is not in pubspec assets (brand masters
  only; runtime uses mipmap/drawable). Add to pubspec only if a
  future feature loads them at runtime.
- Regenerate the sign-off dashboard after any sign-off:
  re-run the generator snippet in PHASE12_REPORT §4 /
  SIGNOFF_DASHBOARD header, plus
  `calculation_engine/export_verification_dart.py`.

## Remaining for Mohamed (not code)
Sign-off rows 1-10 (release gate) + burn-down; upload keystore
(RELEASE_CHECKLIST §2); Play Console account + submission;
privacy-policy URL; real screenshots replacing mockups; phone
smoke test; crash-SDK decision. Post-launch backlog in
PHASE12_REPORT §8.
