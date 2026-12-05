# Phase 15A Report — Build Hardening (2026-12-05)

Response to Claude's external review of the Phase 14 package
(shared by Mohamed on 2026-12-05). Point-by-point verdicts with
evidence: `CLAUDE_REVIEW_RESPONSE.md`. This report covers what
changed, the verified numbers, what Mohamed must do by hand, and
the gates that remain.

## Versions after Phase 15A

| Line | Before | After |
|---|---|---|
| App (Flutter) | 1.2.0+4 | **1.2.1+5** |
| Engine (Python + Dart mirror) | 1.13.0 | **1.13.1** |
| API (FastAPI) | 0.14.0 | **0.14.1** |

The engine/API bump is metadata-only: the verification gate now
emits `review_by` dates. No calculation formula, table value, or
sign-off status changed. `CHANGELOG.md` is the single version
ledger; README numbers now match it.

## Verified numbers (fresh local runs, 2026-12-05)

- Python: **527 passed**, 0 skipped (venv with backend deps
  installed; Claude's 13 skips were missing fastapi/httpx).
  Engine + knowledge-core line coverage **89%**
  (6,990 statements, 758 missed).
- Dart: **349 passed** (339 before + 9 badge/date tests + 1 AI
  subtitle test), `flutter analyze` **0 errors** (133 pre-existing
  info-level lints). Line coverage **65.2%** (16,795/25,750).
- Seed parity: `knowledge_core/seed.json` and
  `mobile/assets/data/codes_seed.json` byte-identical,
  SHA-256 `d3d56b2f…`, 103,091 bytes; parity test green.
- Locked UI packages confirmed real and hosted:
  `material_ui 1.12.0`, `cupertino_ui 1.1.7` (Flutter 3.50 split).

## What changed

1. **Fonts vendored.** `mobile/assets/fonts/` now carries the
   TTFs' license file `OFL-NotoSansArabic.txt` (full OFL 1.1
   text + Noto Project copyright) and a README recording sizes
   and SHA-256 hashes (Regular `504d7407…`, Bold `ded6fc73…`)
   with a deliberate-update procedure. The TTF binaries
   themselves travel by Mohamed's web upload (see below) because
   Muse's snapshot push is text-only.
2. **Seed automation.** `tools/check_seed_parity.py` checks (or
   `--fix` regenerates) the app seed asset against
   `knowledge_core/seed.json`; regeneration command documented
   in README; the v2 CI workflow gates on it. Verified:
   `python -m knowledge_core.export_seed` reproduces the asset
   byte-identically.
3. **Sign-off review-by dates.** `calculation_engine/verification.py`
   gained `_REVIEW_BY` targets for all 10 blocking + 17 high
   rows, following the burn-down order: row 11 (Egyptian Code
   edition) 2026-12-21; rows 1–2 + 53 on 2026-12-28; safety rows
   18/24 on 2027-01-04; rows 6–7, 16, 32, 47–49 on 2027-01-11;
   rows 8–10, 34, 35 and the edition batch on 2027-01-18; row 57
   on 2027-01-25. `docs/SIGNOFF_DASHBOARD.md` is now generated
   by `tools/generate_signoff_dashboard.py` (Review-by column +
   next-targets table) and `verification_data.dart` is
   regenerated with the new `reviewBy` field; the in-app
   Verification screen shows each date. New tests lock the
   coverage of dates (Python + Dart).
4. **Per-result verification badges.** New shared widget
   (`verification_badge.dart`): aggregates the gate over the
   modules behind a result and shows approved / partially
   approved / pending with signed-row counts (AR/EN), tapping
   through to the Verification screen. Wired into the shared
   result header for the cable family (`cable_sizing` →
   Elsewedy signed + IEC pending = "partial, 8/18, 10 blocking
   open") and the lighting family (lumen, point-grid, layout,
   emergency → "pending, 0/9"). Other calculators light up by
   adding one map entry.
5. **AI transparency confirmed.** The rule-based subtitle
   (`ai_mode_subtitle`) is displayed in the AI screen AppBar in
   both languages; a widget test now locks it.
6. **Docs truth pass.** README test counts, coverage, versions,
   workflow name, and seed-regeneration docs corrected from the
   fresh runs above; Phase 15A scope entry added.
7. **CI v2 prepared.** `docs/CI_WORKFLOW_V2.md` carries the
   complete replacement `main.yml`: font verification instead
   of unpinned download, explicit pub cache, Python job with
   backend deps + seed gate + coverage summary/artifact, Flutter
   coverage artifact + summary, and a secrets-gated `signed-apk`
   job with keystore/gradle setup instructions. The earlier
   `WORKFLOW_IMPROVEMENTS_SNIPPET.md` is marked superseded.
8. **Claude follow-up pack.** Clean review zip (includes
   `.github/workflows/main.yml` and `mobile/assets/`, excludes
   build/ephemeral artifacts) + Arabic prompt asking only the
   unanswered questions: Drawing Studio vs CAD/DIALux critique,
   zoom-fix robustness, desktop evaluation, and critique of the
   chosen parametric-3D-library plan with glTF-hybrid watchouts.

## GitHub state

- Phase 15A snapshot pushed to `main`:
  commit `72ebcdc98cc3540f6e80aa19b58f69828bb2ba6d`
  (327 text files; sync metadata excluded by design). Verified
  via `list_commits` (head) and `get_file_contents` spot checks
  (OFL license, CI v2 doc, badge widget). Mohamed's intervening
  commits touched only `main.yml` and `app_icon.ico`, so no
  divergence on pushed paths.
- CI for this commit runs under the **current** (pre-v2)
  workflow. The GitHub connector exposes no Actions read tools,
  and the public commit page does not render check status as
  text, so CI green is **not claimed here without evidence**:
  Mohamed (or a later check) should confirm the run at
  https://github.com/Zero1122312/Electro-Engineer-/actions —
  expect the flutter, python and windows-build jobs green with
  artifacts `electro-engineer-release-apk` and
  `electro-engineer-windows`. Local verification (same commands
  CI runs: pub get, analyze, flutter test, pytest) is green as
  recorded above.

## What Mohamed must do (two manual steps)

1. **Upload the two font TTFs** to `mobile/assets/fonts/` via
   GitHub web UI (*Add file → Upload files*), verifying the
   SHA-256 hashes in the fonts README. Muse's push cannot carry
   binaries. Until the v2 workflow is pasted, the current
   workflow keeps working (it downloads fonts only when absent).
2. **Paste the v2 workflow** from `docs/CI_WORKFLOW_V2.md` into
   `.github/workflows/main.yml` (after step 1), commit, and
   confirm the run: 3 green jobs, `signed-apk` skipped, new
   `python-coverage` / `flutter-coverage` artifacts.

Then send Claude the follow-up pack
(`claude-followup-pack-2026-12-05.zip` +
`claude-followup-prompt-2026-12-05.md`).

## Remaining gates (unchanged by Phase 15A)

- Sign-off rows 1–10 still block a professional release; the new
  review-by dates schedule Mohamed's licensed-source sessions
  (first: row 11 on 2026-12-21, IEC cable session 2026-12-28).
- BOQ seed rates (row 53) still need current market quotations.
- Release signing: Mohamed's own keystore + Play Console
  (`RELEASE_CHECKLIST.md`); the CI signing job activates when
  the four `ANDROID_*` secrets exist.
- Crash reporting (Sentry/Crashlytics) decision before any
  public beta — Mohamed's call (account + privacy).
- Pre-commit `flutter analyze` hook: optional local step, not
  enforced; CI remains the gate.

## Next step

Phase 15B1 (parametric 3D library core) starts from this pushed
main, per Mohamed's 2026-12-05 decision («بعد التثبيت: مكتبة
3D البارامترية»). Claude's follow-up critique lands in parallel
and can steer 15B2+.
