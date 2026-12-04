# Default switch: Elsewedy is now the default cable reference

**Decision:** Mohamed approved on 2026-12-04 («اعتمد السويدي مرجع
افتراضي»). For the push agent: include these changes in the next
push/APK; no workflow changes needed.

## What changed

- **Python engine** (`calculation_engine/cables.py`): `size_cable`
  default `reference="elsewedy_eg"`, `installation="free_air"`.
  `iec_typical` remains selectable. Elsewedy results cite
  "Elsewedy Power Cables Catalogue (PDF 2024), p.X — approved
  reference (Mohamed, 2026-12-04)"; the pending-sign-off assumption
  and duct-fallback wording are updated to the approved status.
- **Anomaly A1 warning** (Python + Dart): selecting Cu/PVC 10 mm² in
  free air adds an in-result warning — catalog p.63 single-core
  rating prints "9", treated as 69 A (print error; disposition
  approved 2026-12-04). Dataset `elsewedy_cables.json` now stores
  69 with `air_flat_touched_printed: 9` retained; dataset status =
  approved. The multicore engine path never used that single-core
  row.
- **Dart mirror + UI**: `calculateCableSizing` default reference
  `elsewedy_eg`; cable screen selector defaults to Elsewedy;
  `warn_elsewedy_pending` removed everywhere (replaced by
  `warn_elsewedy_a1` strings AR/EN + `warningTextsEn`); references
  carry the approved citation.
- **Docs**: `docs/TABLE_VERIFICATION.md` §2.26 rewritten as
  APPROVED with checklist rows 39–46 filled (source, 2026-12-04,
  tests green); `docs/ELSEWEDY_EXTRACTION.md` status + §8 sign-off
  record; header status in `calculation_engine/elsewedy.py` and
  `mobile/lib/core/calc/elsewedy_data.dart`.
- **Tests/vectors**: IEC hand-case tests now pass
  `reference="iec_typical"` explicitly (test_cables.py, test_codes.py,
  reference vectors B/E/F/H, Dart vector B); default tests flipped
  to Elsewedy expectations (50 mm² for the 100 A case) with the IEC
  path asserted selectable (70 mm²); new A1 tests (Python + Dart).

## Caveat kept

Manufacturer data ≠ Egyptian Code compliance. The Egyptian Code
edition/clause sign-off remains a separate future item
(TABLE_VERIFICATION rows 1–12); Elsewedy results still carry the
"verify current edition" code reference line.
