# Phase 12 Report — Launch Prep (blueprint complete)

**Delivered:** 2026-12-04 · Engine 1.10.0 → **1.11.0** (concurrent photometry workstream then bumped to 1.12.0 and appended gate rows 57-60; Phase 12 artifacts reconciled) · API
0.11.0 → **0.12.0** · App version **1.0.0+1**
**Tests:** Python **484 passed** at reconciliation (434 + 9 verification + 6 launch
API + 2 vectors BF/BG + concurrent photometry suite) · Dart **200 passed** (180 + 20 launch) ·
`flutter analyze` **0 errors, 0 warnings** (115 pre-existing info
lints).

Phase 12 closes the blueprint: all 12 modules are delivered and
the product is store-ready except for the steps only Mohamed can
perform (signing identity, Play account, licensed-table
sign-offs, device screenshots + phone test). No signing keys
were created and nothing was submitted anywhere.

## 1. App polish

- **Onboarding tour** (`features/launch/onboarding_screen.dart`):
  5 pages AR/EN — what the app does, Elsewedy reference, AI
  Engineer, Drawing Studio, and the design-assistance disclaimer
  with a link into the Verification screen. First-run gate in
  `main.dart` (branded splash while the flag loads); replay from
  Profile. Pages scroll on small screens (widget test caught a
  48 px overflow, fixed).
- **Sample project** (`core/launch/sample_project.dart`): one tap
  builds the Phase 10 hand-verified office (6×4, 2×1.5 hp AC,
  6 sockets, 2000 W heater) through the real AI pipeline — 16
  traced results + design package (BOQ 48,680.89 EGP, demand
  4.9022 kW) — plus PM seed (3 tasks, 2 milestones, 1 site
  entry, suggested sign-offs). Loadable from onboarding, the
  Projects empty state and Profile; idempotent by name.
- **Empty states** (`features/launch/empty_state.dart`): Projects
  and Dashboard-recent now use visuals-library illustrations
  with a sample-project action.
- **Brand assets** (`tools/make_brand_assets.py`): panel-glyph +
  amber-bolt icon on the app's deep teal — master 1024, adaptive
  foreground, all mipmap densities, splash art + launch
  background wiring, SVG source in `mobile/assets/brand/`.
- **Version scheme:** app `1.0.0+1` (semver + build), engine
  1.11.0 and API 0.12.0 independent — documented in
  RELEASE_CHECKLIST.md §0; About shows both versions.

## 2. Release readiness docs

- `RELEASE_CHECKLIST.md` — ordered Mohamed-side steps: gate
  burn-down, keytool command + `key.properties` template
  (`mobile/android/key.properties.example`, real file git-ignored)
  + build.gradle wiring snippet, AAB build + smoke test, Play
  Console flow, data-safety draft answers (no collection/sharing;
  offline-first; optional self-hosted backend; server-side AI
  key), crash-SDK options, pre-submission checklist.
- `docs/STORE_LISTING.md` — AR/EN title/short/full descriptions
  within Play limits, keywords, 8-shot screenshot plan with
  bilingual captions, asset inventory, privacy-policy template.
- **Screenshot mockups** (`tools/make_store_mockups.py` →
  `docs/store-assets/`): 8 phone mockups + feature graphic,
  clearly badged MOCKUP, to be replaced by device captures in the
  same order.

## 3. Crash/error hooks

- App: `FlutterError.onError` + `PlatformDispatcher.onError` +
  `runZonedGuarded` feed a bounded on-device log (50 entries,
  truncated stacks, SharedPreferences); `ErrorWidget.builder`
  shows a friendly bilingual error screen (copy details / back
  home via global navigator key); Profile → Error log
  (view/copy/clear). No third-party SDK; nothing leaves the
  device.
- Backend: structured JSON logging with per-request ids
  (`x-request-id` echoed/generated), one log line per request,
  unhandled errors → `{detail, request_id}` 500 + traceback log.

## 4. Licensed-table gate

- `calculation_engine/verification.py` consolidates
  TABLE_VERIFICATION rows 1–60 (module, priority, §-ref,
  bilingual titles, what-to-check, data location). Priorities:
  rows 1–10 release-blocking, 17 high, 25 normal, 39–46 signed
  (Elsewedy, 2026-12-04). `verification_status` (vectors BF:
  60/8/52, blocking 10, 13.3333 % signed, gate closed; BG cables
  filter) mirrors exactly in Dart via generated
  `verification_data.dart` (`export_verification_dart.py`).
- `docs/SIGNOFF_DASHBOARD.md`: per-module table, all 60 rows in
  detail, suggested burn-down order, signing procedure.
- In-app **Verification screen** (Profile → Verification &
  sign-off status): progress bar, signed/open/blocking chips,
  gate note, per-module expandable rows with check/where/§.
- Backend: `GET /meta/verification` + `verification_status` on
  `/calculations/run`.

## 5. Persistence migration (flag off)

`mobile/lib/core/storage/migration.dart`: SQLite schema contract
(9 tables), pure transform from the legacy SharedPreferences
blobs to normalized rows, reconstruction + checksum verifier,
dry-run runner. `sqliteMigrationEnabled = false` — the live
store is unchanged. Switch procedure (drift deps, codegen,
repository swap, backup retention) in
`docs/PERSISTENCE_MIGRATION.md`.

## 6. Tests

- Python: `tests/test_verification.py` (9),
  `tests/test_launch_api.py` (6), vectors BF/BG in the shared
  reference suite.
- Dart: `mobile/test/launch_test.dart` (20) — BF/BG parity,
  sample-project values + determinism, error-log
  append/encode/export/truncate, migration round-trip +
  checksum + flag-off, onboarding/verification/loader widgets.

## 7. What remains for Mohamed

1. **Sign-off rows 1–10** (release gate) then the burn-down in
   SIGNOFF_DASHBOARD.md — his licensed review as engineer.
2. **Upload keystore** (keytool command in RELEASE_CHECKLIST §2),
   `key.properties`, Play App Signing enrolment, backups.
3. **Play Console account** + listing submission (copy ready),
   privacy-policy URL, data-safety form confirmation.
4. **Real screenshots** from his phone replacing the mockups;
   phone runtime smoke test of the 1.0.0 build (onboarding,
   sample project, one calc per module, PDF export).
5. **Crash SDK decision** (stay local / Sentry / Crashlytics).

## 8. Post-launch backlog

Multi-space AI briefs, Gantt view, DXF CAD blocks, live price
feeds for BOQ rates, drift switch (flag flip), tablet
screenshots, iOS build/signing, promo video, backend PostgreSQL
deployment.
