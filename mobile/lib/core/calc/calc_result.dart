/// Result of a calculation. Steps are English engineering notation;
/// warnings are stored as keys (localized in UI) with English defaults
/// kept in [warningTextsEn] for PDF/tests fallback.
library;

import "../codes/standard_models.dart";

class CalcResult {
  final String calculator;
  final Map<String, String> inputs; // label -> "value unit"
  final Map<String, double> values;
  final List<String> steps;
  final List<String> assumptions;
  final List<String> warningKeys;
  final List<String> references;

  /// Codes Library clause references linked to this calculator (Phase 2).
  final List<ClauseRef> clauseRefs;
  final bool ok;

  /// Structured non-scalar payload (Phase 3): e.g. lighting lux grids,
  /// luminaire positions, route profiles. JSON-safe values only.
  final Map<String, dynamic> details;

  const CalcResult({
    required this.calculator,
    required this.inputs,
    required this.values,
    required this.steps,
    required this.assumptions,
    required this.warningKeys,
    required this.references,
    this.clauseRefs = const [],
    required this.ok,
    this.details = const {},
  });

  Map<String, dynamic> toJson() => {
        "calculator": calculator,
        "inputs": inputs,
        "values": values,
        "steps": steps,
        "assumptions": assumptions,
        "warningKeys": warningKeys,
        "references": references,
        "clauseRefs": clauseRefs.map((c) => c.toJson()).toList(),
        "ok": ok,
        "details": details,
      };

  factory CalcResult.fromJson(Map<String, dynamic> j) => CalcResult(
        calculator: j["calculator"] as String? ?? "",
        inputs: Map<String, String>.from(
            (j["inputs"] as Map?)?.map((k, v) => MapEntry("$k", "$v")) ?? {}),
        values: Map<String, double>.from((j["values"] as Map?)
                ?.map((k, v) => MapEntry("$k", (v as num).toDouble())) ??
            {}),
        steps: List<String>.from(j["steps"] as List? ?? []),
        assumptions: List<String>.from(j["assumptions"] as List? ?? []),
        warningKeys: List<String>.from(j["warningKeys"] as List? ?? []),
        references: List<String>.from(j["references"] as List? ?? []),
        clauseRefs: (j["clauseRefs"] as List? ?? [])
            .map((e) =>
                ClauseRef.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        ok: j["ok"] as bool? ?? true,
        details: Map<String, dynamic>.from(j["details"] as Map? ?? {}),
      );
}

class CalcValidationException implements Exception {
  final String field;
  final String messageKey;
  final String message;
  const CalcValidationException(this.field, this.messageKey, this.message);
  @override
  String toString() => "CalcValidationException($field): $message";
}

const String engineVersion = "1.16.0";

const Map<String, String> warningTextsEn = {
  "warn_low_pf": "Low power factor (< 0.8) — consider power-factor correction.",
  "warn_elsewedy_a1":
      "Elsewedy catalog anomaly A1 (p.63): the single-core Cu/PVC 10 mm2 free-air rating prints '9' — treated as 69 A (print error; disposition approved by Mohamed, 2026-12-04). This result uses the p.70 multicore table.",
  "warn_kt_clamped":
      "Temperature is outside the Elsewedy derating table range (15-55 C); kt clamped — verify the installation temperature.",
  "warn_kg_clamped":
      "Grouped circuits exceed the Elsewedy grouping table range; kg clamped to the last tabulated value.",
  "warn_vd_exceeded":
      "Voltage drop exceeds the limit even at the largest size — review the route length or limit.",
  "warn_coordination":
      "Coordination Ib <= In <= Iz is not satisfied — review the selection.",
  "warn_no_size":
      "No standard size is sufficient — required current exceeds Phase 1 tables.",
  "warn_imbalance":
      "Phase imbalance exceeds 15% — redistribute single-phase loads.",
  "warn_spacing":
      "Luminaire spacing exceeds the maximum ratio — add luminaires or reduce spacing.",
  "warn_uf_clamped": "Room index outside the table range — nearest value used.",
  "warn_mf": "Maintenance factor outside the usual range (0.6-0.9).",
  "warn_sc_upsize": "Size increased to pass the short-circuit thermal check.",
  // Phase 3 — lighting depth
  "warn_below_target_lux":
      "Average illuminance is below the target — add luminaires or choose a higher-output luminaire.",
  "warn_u0_below_target":
      "Uniformity U0 is below the target — reduce spacing or use a wider distribution.",
  "warn_direct_only":
      "Direct component only: interreflected light is excluded, so values are conservative.",
  "warn_photometry_typical":
      "Seed luminaire photometry is typical (analytic distributions, not manufacturer data) — use manufacturer IES/LDT photometry for detailed design.",
  "warn_space_guidance":
      "Target illuminance/uniformity are EN 12464-1 guidance at metadata level — verify against the licensed standard and governing code.",
  "warn_layout_not_converged":
      "The layout could not meet all targets within the luminaire cap — see steps for the failing check.",
  "warn_emergency_min_lux":
      "Centre-line minimum illuminance is below the escape-route guidance — reduce spacing or use a higher-output emergency luminaire.",
  "warn_emergency_ratio":
      "Max:min illuminance ratio exceeds the guidance — closer spacing evens out the route illuminance.",
  "warn_emergency_spacing":
      "Spacing exceeds the estimated maximum for the minimum illuminance at this mounting height.",
  "warn_emergency_wide_route":
      "Route wider than 2 m: verify the central band and anti-panic/open-area lighting in detailed design.",
  "warn_emergency_guidance":
      "Emergency criteria are EN 1838 guidance at metadata level — verify against the licensed standard and governing fire/building code; final design needs a risk assessment.",
  // Phase 4 — panel design
  "warn_icu":
      "Breaking capacity: a device Icu is below the prospective fault current — select a higher-Icu device or verify backup protection.",
  "warn_disconnection":
      "Disconnection within the required time is not guaranteed for a circuit — increase cable/PE size, use a faster curve, or provide RCD fault protection; verify with manufacturer curves.",
  "warn_selectivity":
      "Selectivity ratio vs the incoming device is low — full selectivity is unlikely; verify with manufacturer selectivity tables.",
  "warn_busbar":
      "Busbar rating (derated) is below the incoming device rating — increase the busbar size.",
  "warn_incoming":
      "Incoming device rating is below the panel demand current — increase the incoming rating or split the panel.",
  "warn_rcd_tt":
      "RCD guidance: TT systems require RCD fault protection (Ra x Idn <= 50 V); final circuits need 30 mA for additional personnel protection.",
  "warn_sc_thermal":
      "Cable is below the short-circuit thermal minimum size — increase the size or verify against manufacturer let-through I2t data.",
  "warn_panel_guidance":
      "Panel guidance values (disconnection times, Icu series, busbar ratings, selectivity ratios, enclosure space) are typical — verify against licensed IEC 60364-4-41/-4-43/-5-53, the Egyptian Code and manufacturer data.",  // Phase 5 — power distribution depth
  "warn_power_guidance":
      "Power guidance values (transformer losses/uk, generator starting multiples/Xd''/fuel, UPS battery factors, capacitor steps, rod factors, MCCB/ACB Icu) are typical — verify against manufacturer data and licensed IEC 60364-1/-4-41/-5-53/-5-54 and the Egyptian Code.",
  "warn_overload": "Loading exceeds 100% of the selected rating — select a larger unit.",
  "warn_high_loading":
      "Loading above 90% leaves little margin — consider the next size up.",
  "warn_low_loading":
      "Loading below 30%: no-load losses / wet-stacking risk dominate — confirm the sizing case.",
  "warn_parallel_transformer":
      "Parallel transformers must match ratio, vector group and uk (within ~±10%); load shares by rating/uk.",
  "warn_voltage_dip":
      "Estimated starting voltage dip exceeds 20% — consider soft-start/VSD or a larger set.",
  "warn_dol_starting":
      "Direct-on-line starting dominates the sizing — star-delta/soft-start/VSD would reduce the set size.",
  "warn_long_autonomy":
      "Autonomy above 60 min: confirm a generator changeover is not the intended backup.",
  "warn_battery_discharge":
      "Low discharge factor: verify against manufacturer constant-power discharge tables.",
  "warn_leading_pf":
      "Bank over-compensates at this load (leading pf) — the controller must switch steps out at light load.",
  "warn_resonance":
      "Resonance order is close to the 5th/7th harmonic — use detuned (reactor) steps: 7% ~189 Hz, 5.67% ~210 Hz.",
  "warn_detuned_harmonics":
      "Harmonics present: use detuned capacitor steps (5.67% or 7% reactors) and verify harmonic current rating.",
  "warn_high_pf_target":
      "Target pf above 0.98 risks leading pf at light load — confirm the tariff requirement.",
  "warn_earth_target":
      "Earth resistance exceeds the target — add rods (see required count) or use a grid/ring.",
  "warn_earth_tt_rcd":
      "TT with RCD requires Ra <= 50/Idn — add rods or use a more sensitive RCD.",
  "warn_rod_spacing":
      "Rod spacing below the rod length reduces utilisation — space rods at least one length apart.",
  "warn_sld_failed_feeders":
      "Some feeders failed Phase 4 checks (shown red on the SLD) — resolve before issuing for construction.",
  "warn_extended_frame":
      "Incoming device is an MCCB/ACB frame (Phase 5 extended data, typical Icu) — verify frame/trip/Icu against manufacturer data.",
  // Phase 6 — fire & ELV
  "warn_fire_guidance":
      "Fire/ELV guidance values (detector areas/spacings, loop currents/capacities, battery series, sounder criteria, PoE powers, cable resistances) are typical — verify against manufacturer data and licensed EN 54-3/-4/-14/-23, EN 60839-11, EN 62676, TIA-568, IEEE 802.3 and the Egyptian fire/electrical codes.",
  "warn_detector_height":
      "Ceiling height exceeds the point-detector guidance limit — consider beam or aspirating detection; layout uses the top band and needs specialist design.",
  "warn_detector_beams":
      "Beam depth exceeds 10% of ceiling height — beam pockets can delay detection; provide detectors in each bay and verify EN 54-14 beam rules.",
  "warn_detector_corridor_wide":
      "Corridor wider than 2 m — extended corridor spacing does not apply; room spacing rules used.",
  "warn_detector_coverage":
      "Guidance limits could not all be met within the detector cap — increase the cap or review the geometry.",
  "warn_detector_wall_close":
      "A detector is closer than 0.5 m to a wall — reposition to keep the minimum wall clearance.",
  "warn_loop_voltage":
      "End-of-line voltage is below the device minimum in the single-break case — increase cable size or split the loop.",
  "warn_loop_current":
      "Alarm current exceeds the loop limit — move sounders to a sounder circuit or split the loop.",
  "warn_loop_spare":
      "Busiest loop uses over 90% of device addresses — leave spare capacity for future devices.",
  "warn_loop_length":
      "Loop cable exceeds 1000 m — verify cable capacitance and protocol limits with the manufacturer.",
  "warn_loop_cable_size":
      "Cable size is not a typical fire-loop size (1.0/1.5/2.5/4/6 mm2) — confirm availability and terminal limits.",
  "warn_battery_strings":
      "Battery requirement needs more than 4 parallel strings — split across panels/PSUs or reduce the standby load.",
  "warn_charger":
      "Charger is below the required rating (quiescent load + 80% recharge in 24 h) — increase the charger.",
  "warn_standby_short":
      "Standby time is below the usual 24 h EN 54-4 basis — confirm the governing fire code permits it.",
  "warn_sounder_count":
      "Required sound level could not be met within the sounder cap — higher-output sounders or more circuits needed.",
  "warn_sounder_output":
      "Required level exceeds the sounder output at 1 m after room losses — select a higher-output sounder.",
  "warn_sounder_max":
      "Sounder output exceeds the 120 dB(A) guidance maximum — check hearing-damage limits near the device.",
  "warn_sounder_vad":
      "Ambient noise >= 85 dB(A): audible alarm may not be perceived — provide visual alarm devices (EN 54-23).",
  "warn_sounder_sleeping":
      "Sleeping area: 75 dB(A) required at the bedhead; consider VADs for hearing-impaired occupants.",
  "warn_poe_budget":
      "PoE demand exceeds the switch budget — higher-budget switch or split cameras across switches.",
  "warn_poe_spare":
      "PoE utilisation above 80% — allow 25% spare capacity for future cameras.",
  "warn_nvr_channels":
      "Camera count exceeds the NVR channels — larger NVR or a second recorder needed.",
  "warn_ups_series":
      "UPS requirement exceeds the standard series — use the Phase 5 UPS calculator for modular selection.",
  "warn_bitrate_low":
      "Camera bitrate below 1 Mbps — verify recorded image quality meets the operational requirement.",
  "warn_psu_overload":
      "Peak current exceeds the PSU rating — select a larger PSU.",
  "warn_psu_margin":
      "PSU loading above 80% — allow 25% spare for inrush and future doors.",
  "warn_fire_release":
      "Fire interface: fail-safe locks must release on fire alarm per the fire strategy — battery backup keeps doors locked on mains failure; coordinate release logic with cause-and-effect.",
  "warn_channel_horizontal":
      "Horizontal link exceeds 90 m — add an intermediate distributor or relocate the outlet.",
  "warn_channel_patch":
      "Patch cords exceed 10 m total — shorten patch cords or the horizontal run.",
  "warn_channel_total":
      "Channel length exceeds 100 m — transmission performance is not guaranteed.",
  "warn_pd_voltage":
      "PD voltage is below the standard minimum — shorten the channel, use a higher category, raise PSE voltage, or use 4-pair powering.",
  "warn_pd_power":
      "PD power exceeds the PoE class limit — select a higher PoE class.",
  "warn_poe_bundle":
      "4-pair PoE over a long channel: bundle temperature rise can force length derating — verify per TIA TSB-184 / ISO 11801 guidance.",
  // Phase 7 — site & testing
  "warn_testing_guidance":
      "Testing limits (insulation minima/test voltages, RCD trip times, the 80 % Zs rule, probe rules, continuity tolerance) are guidance values — verify against licensed IEC 60364-6, IEC 61008, IEC 61557 and the Egyptian Code.",
  "warn_test_voltage_low":
      "Test voltage is below the recommended DC voltage for this circuit band — retest at the correct voltage.",
  "warn_insulation_fail":
      "Insulation resistance below the minimum: investigate moisture, damage or connected equipment and retest before energising.",
  "warn_insulation_margin":
      "Reading passes but with less than 2x margin — record and monitor; insulation may be deteriorating.",
  "warn_zs_fail":
      "Measured Zs exceeds Zs_max: the device may not disconnect within the required time — shorten the circuit, increase the CPC size, change the curve, or provide RCD fault protection.",
  "warn_zs_marginal":
      "Zs passes but exceeds 80 % of Zs_max: at fault temperature the loop resistance rises, so disconnection is not assured — treat as marginal and improve.",
  "warn_it_second_fault":
      "IT systems: first-fault alarm philosophy — verify second-fault disconnection conditions separately.",
  "warn_rcd_time_1x":
      "Trip time at 1xI_dn outside limits — replace the RCD and retest.",
  "warn_rcd_time_5x":
      "Trip time at 5xI_dn exceeds the limit — the RCD does not provide the required fast disconnection.",
  "warn_rcd_ramp_low":
      "RCD trips at or below 0.5xI_dn: over-sensitive — check for standing leakage or a faulty device.",
  "warn_rcd_ramp_high":
      "RCD needs more than 1xI_dn to trip — it does not meet its rated residual operating current.",
  "warn_earth_fail":
      "Electrode resistance above target — add rods/electrodes or improve the arrangement (Phase 5 earthing calculator) and retest.",
  "warn_earth_seasonal":
      "No seasonal correction applied: dry or frozen soil raises Ra — retest in the driest season or apply a seasonal factor.",
  "warn_continuity_high":
      "Measured R1+R2 well above the expected value — check for loose/high-resistance joints, a longer route than assumed, or a smaller CPC than designed.",
  "warn_continuity_low":
      "Measured value well below expected — verify the route length and conductor sizes used for the expectation.",
  "warn_zs_estimate_fail":
      "Estimated Zs exceeds Zs_max — automatic disconnection is not assured for this circuit.",
  "warn_session_failures":
      "The session contains failed records — rectify and retest them before certification.",
  // Phase 8 — BOQ & reports
  "warn_rates_estimate":
      "Seed unit rates are typical Egyptian market estimates for budgeting only — update every rate with current supplier/contractor prices before tender or purchase.",
  "warn_boq_missing_rate":
      "An item has no seed rate and is priced at 0 EGP — enter a rate for it.",
  "warn_boq_failed_source":
      "A source calculation has failed checks — quantities reflect the calculated selection; resolve the failed checks before ordering.",
  "warn_boq_skipped":
      "Some calculations have no takeoff mapping (or no panel/cable results were found) — add those quantities manually.",
  // Phase 9 — Drawing Studio
  "warn_drawing_assist":
      "Drawing Studio plans are design-assist layouts, not issued-for-construction drawings — verify dimensions, positions, routed lengths and criteria against the architectural drawings and licensed codes before installation or ordering.",
  "warn_drawing_unrouted":
      "Some devices have no circuit assignment and were not routed — assign them to circuits before using the lengths.",
  "warn_drawing_empty_circuit":
      "Some circuits have no devices placed on them.",
  "warn_drawing_circuit_loaded":
      "A circuit load is above 80% of its breaker rating — check continuous-load and spare-capacity practice.",
  // Phase 10 — AI Engineer
  "warn_ai_assist":
      "AI Engineer proposals are design assistance assembled exclusively from calculator results (each number traces to a result_id and its clause references) — verify inputs, guidance values and licensed-code compliance before construction or ordering.",
  "warn_ai_brief_incomplete":
      "Brief is incomplete — the design pipeline will ask the returned questions rather than invent the missing values.",
  "warn_ai_incomplete":
      "Design not produced: essential brief fields are missing.",
  "warn_ai_codes_verify":
      "Library summaries are metadata-level guidance flagged for licensed verification — confirm against the licensed standard/code edition before professional use.",
  "warn_ai_no_match":
      "No library match — the assistant does not invent code text.",
  "warn_ai_project_no_answer":
      "No stored result answers this question — nothing was invented.",
  "warn_ai_guard":
      "LLM text contained numbers absent from tool outputs — offending sentences were stripped.",
  // Phase 11 — Project Manager
  "warn_pm_guidance":
      "Project Manager rollups are arithmetic over the tasks, milestones, site-progress entries and stored results you entered — progress percentages, the 50 % in-progress convention, the 14-day at-risk window and the 80 % milestone threshold are management guidance defaults pending Mohamed's sign-off (TABLE_VERIFICATION row 56). Verify site progress on site before reporting it externally.",
  "warn_pm_no_progress":
      "No tasks or site-progress entries — overall progress stays 0 until data is entered.",
  "warn_pm_overdue":
      "A milestone is past its date — review the schedule and update its percent or date.",
  "warn_pm_at_risk":
      "Schedule at risk: a near milestone with low completion, or overdue/blocked tasks.",
  "warn_pm_failed_checks":
      "Stored calculations contain failed checks — resolve them before construction or ordering.",
  "warn_pm_signoffs":
      "Pending sign-off rows affect this project — linked results stay guidance until approved.",
  // Phase 12 — verification gate
  "warn_verification_blocking":
      "Release-blocking sign-off rows (1-10) are still open — linked results stay preliminary until checked against licensed codes.",
  "warn_verification_open":
      "Some sign-off rows are open — see Verification status for what still awaits the responsible engineer's review.",
  // Phase 13 — 3D & photometry
  "warn_photometry_import":
      "Imported photometry is only as good as the source file: confirm the IES/LDT file is the manufacturer's current data for the exact product/optic before professional release.",
  "warn_lorl_mismatch":
      "File LORL vs integrated LORL differ by more than 5 points — check the file's lamp flux/conversion data.",
  "warn_photometry_grid_short":
      "Photometry grid stops before 90 deg — upward flux assumed zero beyond the grid.",
  "warn_manufacturer_file":
      "Photometry comes from a manufacturer IES/LDT file — verify the file matches the exact installed product, optic and lamp/LED package before professional release.",
  "warn_ugr_exceeded":
      "UGR exceeds the limit for this task — choose a lower-luminance optic, add shielding/louvres, or reposition luminaires out of the main field of view.",
  "warn_ugr_guidance":
      "UGR values use the CIE 117 tabular method with the Guth position-index formula and a flux-balance background-luminance estimate; task limits are EN 12464-1 guidance at metadata level — verify against the licensed standard (TABLE_VERIFICATION row 57).",
  "warn_ugr_no_limit":
      "No UGR limit supplied (pass space_type or ugr_limit to check).",
  "warn_ugr_typical":
      "Luminance derived from typical (analytic) photometry and the overall luminaire aperture — use manufacturer photometry and the true luminous area for detailed UGR verification.",
  "warn_df_below_target":
      "Average DF is below the target — increase window area/transmittance or reduce obstructions/depth.",
  "warn_daylight_depth":
      "Room depth exceeds 2.5 x window height: daylight uniformity will be poor at the back of the room; supplementary electric lighting zoning is recommended.",
  "warn_leni_no_power":
      "LENI not computed: supply installed_power_w for the energy estimate.",
  "warn_daylight_estimate":
      "Daylight factor and LENI are simplified BRE/EN 15193 estimates (uniform sky, no furniture or shading detail) — verify with a detailed daylight model for professional release (TABLE_VERIFICATION rows 58-59).",
  "warn_dxf_no_geometry":
      "No LINE/LWPOLYLINE geometry found — nothing to trace.",
  "warn_dxf_no_rooms":
      "No closed rooms detected (closed polylines or A-ROOM rectangles); trace rooms manually over the background layer.",
  "warn_dxf_no_units":
      "DXF header carries no \$INSUNITS — file units assumed to be metres; calibrate with two known points if dimensions look wrong.",
  // Phase 16 — Lighting Studio Pro (advisor + room geometry)
  "warn_advisor_need_more":
      "Average illuminance is below the target — add luminaires (see the computed suggestion).",
  "warn_advisor_uniformity":
      "Uniformity U0 is below the required value — closer spacing or a wider distribution (see the computed suggestion).",
  "warn_advisor_glare":
      "UGR exceeds the limit — swap to a lower-luminance/shielded model (see the computed suggestion).",
  "warn_advisor_ra":
      "Luminaire colour rendering Ra is below the required value — swap model (see the computed suggestion).",
  "warn_advisor_overlit":
      "Average illuminance exceeds 1.3x the target — fewer units save energy (see the computed suggestion).",
  "warn_photometry_published_specs":
      "Photometry is an analytic distribution fitted to the manufacturer's published lumens and beam angle — import the manufacturer IES/LDT file for certified results.",
};
