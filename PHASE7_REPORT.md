# Electro Engineer — Phase 7 Report: Site & Testing

**Date:** 2026-12-04 · **Engine:** 1.5.0 (Phase 7) → **1.6.0** (includes
the concurrent Elsewedy Egyptian-reference integration) · **API:** 0.7.0 ·
**Codes dataset:** `phase7-seed-1` (20 standards / 45 clauses)

Phase 7 delivers blueprint module 11 (Site & Testing): verification
evaluators that judge **measured** site values against the design
limits computed in Phases 4–5, structured test records with session
summaries, IEC 60364-6 commissioning checklists, and a printable
Arabic/English test certificate.

## 1. Engine (Python + Dart mirror)

New module `calculation_engine/site_testing.py` mirrored in
`mobile/lib/core/calc/site_testing.dart`; reference vectors **AF–AL**
(hand-computed) lock parity in both test suites.

| Calculator | What it does |
|---|---|
| `insulation_test` | Measured MΩ vs IEC 60364-6 Table 6.1-style bands (SELV/PELV 0.5 MΩ @ 250 V; ≤500 V 0.5 MΩ @ 500 V; >500 V 1.0 MΩ @ 1000 V); recommended test voltage, low-voltage warning, optional temperature correction to 20 °C (halving per 10 °C), margin ratio, <2× margin warning |
| `loop_impedance_test` | Measured Zs vs Zs_max = U0/Ia (MCB curve B/C/D upper magnetic threshold, Phase 4 basis) or 50 V/IΔn for RCD fault protection; prospective fault current; required disconnection time (TN/TT/IT); 80 % ambient-reading rule band with marginal warning |
| `rcd_test` | Trip times at 1×IΔn (≤300 ms general; S-type 130–500 ms) and 5×IΔn (≤40 ms; S-type ≤150 ms); ramp test must trip in (0.5×IΔn, 1×IΔn]; per-measurement verdicts |
| `earth_electrode_test` | Fall-of-potential guidance (current probe ≥5× electrode length, voltage probe at 62 %); measured Ra vs explicit target or TT limit Ra×IΔn ≤ 50 V (Phase 5 reuse); touch voltage; seasonal correction factor |
| `continuity_test` | Expected R1+R2 from conductor length/sizes (temperature-corrected resistivity, Phase 1 constants); hot R1+R2 at insulation Tmax; measured verdict with tolerance (default +10 %); optional Ze → estimated Zs vs Zs_max |
| `test_session` | Structured records (type, verdict, project/panel/circuit, instrument, tester, date, readings, notes) → totals, pass rate, per-type counts, failure list; session passes only if every record passes |
| `commissioning_checklist` | IEC 60364-6 sequence generator: visual-inspection bank + test bank (continuity → insulation → polarity → earth → Zs → RCD → functional), panel-type additions (main/distribution/final), RCD items dropped when no RCD, phase-sequence on 3-phase only; structured items via `commissioning_checklist_items` |

Every result carries inputs, steps, assumptions, warnings, clause
refs and the engine version, per the standing contract.

**Codes Library:** IEC 60364-6 added with eight metadata clauses
(continuity, insulation, loop impedance, RCD, polarity, earth
electrode, reporting + Egyptian testing topic), each linked to its
calculator; all flagged `needs_licensed_verification`.

## 2. App (Flutter)

Site & Testing module activated on the dashboard (Phase 7 badge):

- Five evaluator screens with **PASS/FAIL badges**, shared form
  pattern, full result view (values, steps, warnings, clauses),
  save-to-project.
- **Test session recorder:** add/edit/delete records with readings,
  local persistence (SharedPreferences JSON, Phase 2 pattern),
  live session summary, save summary to a project.
- **Checklist runner:** panel type / earthing / RCD / phases
  selectors, grouped checkboxes with completion counter, save
  progress to a project.
- **Test certificate PDF:** A4, project/panel/tester header,
  records table with verdicts, overall verdict, signature lines,
  Arabic (RTL, NotoSansArabic) and English, share/print.
- Full AR/EN strings for all Phase 7 UI, values and warnings.

## 3. Backend

API 0.7.0: `POST /testing/insulation`, `/testing/loop-impedance`,
`/testing/rcd`, `/testing/earth-electrode`, `/testing/continuity`,
`/testing/session`, `/testing/checklist`, and
`GET /testing/checklist-items`; the seven calculators are also on
`/calculations/run`.

## 4. Verification

- **Python: 331 tests pass** (277 Phase 6 + 21 Phase 7 + 7 new
  vectors + Elsewedy suite from the concurrent integration).
- **Dart: 92 tests pass** (73 + 19 new: vectors AF–AL, behaviour,
  records round-trip).
- **Analyzer:** Phase 7 files — 0 issues. (At report time the tree
  also carries a concurrent visuals workstream mid-edit in
  `lib/core/visuals/`; those files are not Phase 7 and were left
  untouched.)
- Hand-computed anchors: C16 Zs_max = 230/160 = 1.4375 Ω;
  R1+R2 (30 m, 2.5/1.5 mm² Cu) = 0.56 Ω cold / 0.670 Ω hot;
  insulation 2 MΩ @ 30 °C → 4 MΩ corrected (margin 8×).

## 5. Limitations (read before professional use)

1. **All test limits are guidance values** pending licensed
   sign-off: Table 6.1 minima/test voltages, RCD break times, the
   80 % Zs rule, probe-placement rules, continuity tolerance —
   `docs/TABLE_VERIFICATION.md` §2.27–2.31, sign-off rows 47–52.
   Mohamed is the engineering reviewer.
2. Zs_max uses the MCB **upper magnetic threshold** for Ia; where
   instantaneous trip is not assured, manufacturer time-current
   curves govern (same basis as Phase 4, flagged there).
3. Temperature correction of insulation resistance uses the
   halving-per-10 °C rule of thumb; material-specific data governs.
4. Not modelled: ring-final cross-connection continuity, PI/DAR
   insulation trends, RCD type F/B waveforms, multi-point electrode
   plateau analysis, partial discharge.
5. Test records persist **locally only** (no cloud sync, no
   multi-user sign-off workflow); the certificate is a summary
   document, not an authority-issued form.
6. Checklist item texts are English in the engine (UI chrome is
   localised); Arabic item wording needs a translation review pass.

## 6. Phase 8 proposal — BOQ & Reports depth

Recommended next phase (blueprint module 8):

- **Quantity takeoff** from saved projects: panel schedules →
  breakers, enclosures, cable lengths by size; lighting layouts →
  luminaire counts by type; detector plans → devices; ELV budgets
  → cameras/doors/cable; test sessions → certificate references.
- **Priced BOQ:** editable unit-rate table (EGP), waste/contingency
  factors, section subtotals and grand total, PDF + Excel (CSV)
  export in Arabic/English.
- **Project report pack:** one export combining SLD, panel
  schedules, calculation summaries and test certificates.
- Backend `/boq/*` endpoints; takeoff vectors locked by tests.

Alternatives: Drawing Studio (module 9) or AI Engineer (module 7).
