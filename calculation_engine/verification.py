"""Licensed-table verification gate (Phase 12).

Consolidates docs/TABLE_VERIFICATION.md sign-off rows 1-61 into
structured data so the app, the backend and the sign-off dashboard
all read the same gate state. Rows 39-46 (Elsewedy Egyptian cable
reference) were signed by Mohamed on 2026-12-04; every other row is
open until Mohamed checks it against the licensed source named in
the row and records the outcome in TABLE_VERIFICATION.md.

This module is bookkeeping, not engineering: it never changes a
calculator value. When Mohamed signs a row, update the row here and
in TABLE_VERIFICATION.md together, re-run the vectors, and bump
ENGINE_VERSION if engine data changed.
"""

from __future__ import annotations

from .result import CalculationResult

VERIFICATION_DISCLAIMER = (
    "Verification status is transparency bookkeeping: a signed row "
    "means Mohamed checked the underlying table/default against the "
    "named licensed source. Open rows keep the affected results "
    "preliminary. Manufacturer data (Elsewedy) is not Egyptian Code "
    "compliance; code sign-off is rows 11-12."
)

# ---------------------------------------------------------------------------
# Release gate (Phase 15C): the single source of truth for issuance
# state. While any blocking sign-off row (1-10) is open, generated
# reports must present themselves as preliminary; the gate opens
# automatically from this same data when the blocking rows close.
# ---------------------------------------------------------------------------

RELEASE_GATE_CLOSED_EN = "Preliminary — blocking verification items open"
RELEASE_GATE_CLOSED_AR = "نسخة تجريبية — بنود اعتماد مانعة مفتوحة"
RELEASE_GATE_OPEN_EN = "Release gate open — blocking verification items signed"
RELEASE_GATE_OPEN_AR = "بوابة الإصدار مفتوحة — بنود الاعتماد المانعة موقّعة"


def release_gate(rows: list[dict] | None = None) -> dict:
    """Release-gate state derived from the sign-off rows.

    ``rows`` defaults to the live registry; tests pass a fixture with
    the blocking rows marked signed to prove the gate opens. The gate
    never changes row statuses — it only reads them.
    """
    source = rows if rows is not None else verification_rows()
    blocking_open = sum(
        1 for r in source
        if r["status"] == "open" and r["priority"] == "blocking")
    gate_open = blocking_open == 0
    return {
        "gate_open": gate_open,
        "blocking_open": blocking_open,
        "issuance_state": "issued" if gate_open else "preliminary",
        "status_en": RELEASE_GATE_OPEN_EN if gate_open else RELEASE_GATE_CLOSED_EN,
        "status_ar": RELEASE_GATE_OPEN_AR if gate_open else RELEASE_GATE_CLOSED_AR,
    }

# module id -> (phase, label_en, label_ar)
MODULES = {
    "cables": (1, "Cables & protection", "الكابلات والحماية"),
    "codes": (2, "Codes Library editions", "إصدارات مكتبة الأكواد"),
    "lighting": (3, "Lighting design", "تصميم الإضاءة"),
    "panels": (4, "Panel design", "تصميم اللوحات"),
    "power": (5, "Power distribution", "التوزيع الكهربائي"),
    "fire_elv": (6, "Fire & ELV", "الحريق والتيار الخفيف"),
    "elsewedy": (2, "Elsewedy Egyptian reference", "مرجع السويدي المصري"),
    "site_testing": (7, "Site & testing", "الموقع والاختبارات"),
    "boq": (8, "BOQ & reports", "حصر الكميات والتقارير"),
    "drawing": (9, "Drawing Studio", "استوديو الرسم"),
    "ai": (10, "AI Engineer", "المهندس الذكي"),
    "project_manager": (11, "Project Manager", "مدير المشاريع"),
}

_SIGNED_DATE = "2026-12-04"

# Review-by target dates (Phase 15A, set 2026-12-05): when Mohamed
# plans to have checked each blocking/high row against its licensed
# source, following the dashboard burn-down order (IEC cable tables
# first, then the Egyptian Code position, safety criteria, BOQ
# rates, edition metadata). Dates are planning targets only — they
# never change a row's status. Normal-priority rows get dates when
# their module's burn-down session is scheduled.
_REVIEW_BY = {
    1: "2026-12-28", 2: "2026-12-28",
    3: "2027-01-04", 4: "2027-01-04", 5: "2027-01-04",
    6: "2027-01-11", 7: "2027-01-11",
    8: "2027-01-18", 9: "2027-01-18", 10: "2027-01-18",
    11: "2026-12-21",
    12: "2027-01-18", 17: "2027-01-18", 31: "2027-01-18",
    38: "2027-01-18", 52: "2027-01-18",
    16: "2027-01-11", 32: "2027-01-11",
    18: "2027-01-04", 24: "2027-01-04",
    47: "2027-01-11", 48: "2027-01-11", 49: "2027-01-11",
    34: "2027-01-18", 35: "2027-01-18",
    53: "2026-12-28",
    57: "2027-01-25",
}

# (row, module, priority, section, title_en, title_ar, check_en, where)
_ROWS = [
    (1, "cables", "blocking", "2.1", "Iz0 Cu/PVC method C",
     "سعة كابلات النحاس PVC طريقة C",
     "Compare every engine Iz0 value with IEC 60364-5-52 Table B.52.2 (method C).",
     "calculation_engine/cables.py + constants"),
    (2, "cables", "blocking", "2.1", "Iz0 Cu/XLPE method C (doc/engine discrepancy)",
     "سعة كابلات النحاس XLPE طريقة C",
     "Resolve the 269 A (rules doc) vs 259 A (engine) 120 mm2 conflict against the licensed table.",
     "calculation_engine/cables.py; ENGINEERING_RULES §3.4"),
    (3, "cables", "blocking", "2.1", "Iz0 Al/PVC + Al/XLPE method C",
     "سعة كابلات الألومنيوم طريقة C",
     "Compare aluminium Iz0 values with IEC 60364-5-52 Table B.52.2.",
     "calculation_engine/cables.py"),
    (4, "cables", "blocking", "2.2", "Grouping factors kg (arrangement basis)",
     "معاملات التجميع kg",
     "Confirm the kg arrangement basis against IEC 60364-5-52 Tables B.52.17-21.",
     "calculation_engine/cables.py"),
    (5, "cables", "blocking", "2.3", "kt table vs formula",
     "معامل الحرارة kt",
     "Confirm kt interpolation/formula against IEC 60364-5-52 Tables B.52.14-15.",
     "calculation_engine/cables.py"),
    (6, "cables", "blocking", "2.4", "k factors (4 combinations)",
     "معاملات k لقصر الدائرة",
     "Confirm k = 115/143/76/94 against IEC 60364-4-43 Table 43A.",
     "calculation_engine/cables.py"),
    (7, "cables", "blocking", "2.5", "rho20 / alpha / Tmax constants",
     "ثوابت المقاومة والحرارة",
     "Confirm resistivity, temperature coefficient and max conductor temperatures.",
     "calculation_engine/cables.py"),
    (8, "cables", "blocking", "2.6", "UF tables (luminaire basis recorded)",
     "جداول معامل الاستخدام UF",
     "Record which luminaire basis the UF table assumes, or accept the split-flux path.",
     "calculation_engine/lighting.py"),
    (9, "cables", "blocking", "2.7", "Standard size series (breakers/cables/transformers)",
     "سلاسل المقاسات القياسية",
     "Confirm preferred size series against IEC 60059 / manufacturer ranges.",
     "calculation_engine/constants (Dart) + engine tables"),
    (10, "cables", "blocking", "2.8", "Guidance values (Phase 1 defaults)",
     "القيم الإرشادية للمرحلة الأولى",
     "Review Phase 1 guidance defaults (VD limits, demand factors) against the Egyptian Code.",
     "docs/TABLE_VERIFICATION.md §2.8"),
    (11, "codes", "high", "2.8", "Egyptian Code edition confirmed + clause refs",
     "تأكيد إصدار الكود المصري",
     "Name the licensed Egyptian Code edition in hand and record clause refs per topic.",
     "knowledge_core/seed.json (eg-code)"),
    (12, "codes", "high", "2.8", "SBC 401 edition confirmed (Saudi positioning only)",
     "تأكيد إصدار الكود السعودي SBC 401",
     "Only needed if Saudi positioning is claimed in the store listing.",
     "knowledge_core/seed.json (sbc-401)"),
    (13, "lighting", "normal", "2.9", "Seed luminaire photometry replaced/accepted",
     "بيانات الكشافات الأولية",
     "Replace the 13 analytic seed luminaires with manufacturer photometry, or accept as typical.",
     "calculation_engine/luminaires.py"),
    (14, "lighting", "normal", "2.10", "Split-flux UF vs manufacturer CU comparison",
     "مقارنة UF المحسوبة بجداول المصنعين",
     "Compare split-flux UF (0.61 at K=1.0) with manufacturer CU tables (0.52).",
     "calculation_engine/lighting_design.py"),
    (15, "lighting", "normal", "2.11", "Space-type lux/U0 targets vs EN 12464-1",
     "أهداف الإضاءة حسب نوع المكان",
     "Check the space-type target table against EN 12464-1 task tables.",
     "calculation_engine/lighting_design.py (SPACE_TYPES)"),
    (16, "lighting", "high", "2.12", "Emergency criteria vs EN 1838 + Egyptian fire code",
     "معايير إضاءة الطوارئ",
     "Confirm 1 lx centre-line, 40:1 uniformity and battery basis against EN 1838 and the Egyptian fire/building code.",
     "calculation_engine/lighting_design.py"),
    (17, "lighting", "high", "2.12", "EN 1838 edition confirmed + clause refs",
     "تأكيد إصدار EN 1838",
     "Record the EN 1838 edition and clause refs in the Codes Library.",
     "knowledge_core/seed.json"),
    (18, "panels", "high", "2.13", "Disconnection times vs IEC 60364-4-41",
     "أزمنة الفصل الوقائي",
     "Confirm TN 0.4/5 s and TT 0.2/1 s limits against IEC 60364-4-41 tables.",
     "calculation_engine/panels.py"),
    (19, "panels", "normal", "2.13", "Ia multiples + Icu/Ics policy vs device data",
     "مضاعفات Ia وسياسة Icu/Ics",
     "Confirm MCB magnetic multiples (B 5x, C 10x, D 20x upper) and Icu/Ics policy against device data.",
     "calculation_engine/panels.py"),
    (20, "panels", "normal", "2.13", "SC thermal t_eff vs manufacturer I2t",
     "التحقق الحراري لقصر الدائرة",
     "Compare adiabatic far-end check with manufacturer let-through I2t.",
     "calculation_engine/panels.py"),
    (21, "panels", "normal", "2.13", "Selectivity ratio rules vs manufacturer tables",
     "قواعد الانتقائية",
     "Replace indicative selectivity ratios with manufacturer selectivity tables.",
     "calculation_engine/panels.py"),
    (22, "panels", "normal", "2.13", "Busbar/neutral ratings + Icw/Ipk vs IEC 61439",
     "سعات الباسبار والقصر",
     "Confirm busbar/neutral guidance against IEC 61439 assembly data.",
     "calculation_engine/panels.py"),
    (23, "panels", "normal", "2.13", "Enclosure module/space guidance",
     "إرشادات مقاسات اللوحات",
     "Confirm 20% spare, 150 mm/row guidance against enclosure manufacturer data.",
     "calculation_engine/panels.py"),
    (24, "panels", "high", "2.13", "TT Ra default + Ra x Idn <= 50 V policy",
     "مقاومة الأرضي في نظام TT",
     "Confirm the TT earth-resistance default and 50 V touch-voltage policy.",
     "calculation_engine/panels.py"),
    (25, "power", "normal", "2.14", "Transformer losses P0/Pk + uk guidance",
     "فقد المحولات وجهد القصر",
     "Confirm typical P0/Pk and uk% guidance against IEC 60076 / manufacturer data.",
     "calculation_engine/power.py"),
    (26, "power", "normal", "2.15", "Generator starting multiples / Xd'' / fuel curve",
     "معاملات بدء المولدات والوقود",
     "Confirm DOL 6x / star-delta 2x / soft 3x / VSD 1.2x, Xd'' dip and fuel model.",
     "calculation_engine/power.py"),
    (27, "power", "normal", "2.16", "UPS battery factors + discharge tables",
     "معاملات بطاريات UPS",
     "Confirm battery sizing factors against IEC 62040 / manufacturer discharge tables.",
     "calculation_engine/power.py"),
    (28, "power", "normal", "2.17", "Capacitor steps / 1.5xIc rule / detuned policy",
     "خطوات المكثفات وسياسة الديتوننج",
     "Confirm capacitor step series, resonance and detuned-reactor guidance (IEC 60831).",
     "calculation_engine/power.py"),
    (29, "power", "normal", "2.18", "Earthing eta factors, soil ranges, Sverak grid",
     "معاملات التأريض وشبكة Sverak",
     "Confirm multi-rod eta, soil resistivity ranges and the IEEE 80 Sverak grid model.",
     "calculation_engine/power.py"),
    (30, "power", "normal", "2.19", "MCCB/ACB frames + Icu/Ics policy",
     "فريمات MCCB/ACB",
     "Confirm 800-3200 A frame series and breaking-capacity policy.",
     "calculation_engine/power.py"),
    (31, "power", "high", "2.19", "IEC 60076 / 62040 / 60831 editions confirmed",
     "تأكيد إصدارات أكواد القدرة",
     "Record editions and clause refs for the power standards in the Codes Library.",
     "knowledge_core/seed.json"),
    (32, "fire_elv", "high", "2.20", "Detector spacing bands vs EN 54-14 + Egyptian fire code",
     "مسافات توزيع الكواشف",
     "Confirm smoke 60/80 m2, heat 30/40 m2 and corridor rules against EN 54-14 and the Egyptian fire code.",
     "calculation_engine/fire_elv.py"),
    (33, "fire_elv", "normal", "2.21", "Loop capacities/currents/isolators vs panel data",
     "سعات حلقات الحريق",
     "Confirm loop device/current/isolator guidance against panel manufacturer data.",
     "calculation_engine/fire_elv.py"),
    (34, "fire_elv", "high", "2.22", "Fire battery basis (24 h + 30 min) vs EN 54-4",
     "أساس بطارية الحريق",
     "Confirm Ah = (Is x 24 + Ia x 0.5) x 1.25 and charger rule against EN 54-4 and the fire code.",
     "calculation_engine/fire_elv.py"),
    (35, "fire_elv", "high", "2.23", "Sounder criteria + VAD thresholds vs EN 54-14/-3/-23",
     "معايير السراين والفلاشات",
     "Confirm 65 dB(A) / +5 dB / 75 dB(A) and VAD thresholds.",
     "calculation_engine/fire_elv.py"),
    (36, "fire_elv", "normal", "2.24", "PoE powers, channel rules, cable resistances",
     "قدرات PoE وقواعد الكابلات",
     "Confirm PoE class powers and TIA-568 channel rules against IEEE 802.3 / TIA-568.",
     "calculation_engine/fire_elv.py"),
    (37, "fire_elv", "normal", "2.25", "Access-control currents/standby vs EN 60839-11",
     "تيارات التحكم في الدخول",
     "Confirm controller/reader/lock currents and standby basis against EN 60839-11 and hardware data.",
     "calculation_engine/fire_elv.py"),
    (38, "fire_elv", "high", "2.25", "EN 54 / 60839-11 / 62676 / TIA-568 editions",
     "تأكيد إصدارات أكواد الحريق والتيار الخفيف",
     "Record editions and clause refs for the fire/ELV standards.",
     "knowledge_core/seed.json"),
    (39, "elsewedy", "signed", "2.26", "Elsewedy catalogue edition accepted (A5)",
     "اعتماد إصدار كتالوج السويدي",
     "Signed 2026-12-04: Power Cables Catalogue (PDF 2024, no printed edition) accepted.",
     "knowledge_core/elsewedy_cables.json"),
    (40, "elsewedy", "signed", "2.26", "Elsewedy multicore ratings + 2/3-core mapping",
     "سعات كابلات السويدي متعددة القلوب",
     "Signed 2026-12-04: pp.70/72/88/90 ratings, free-air default.",
     "calculation_engine/elsewedy.py"),
    (41, "elsewedy", "signed", "2.26", "Elsewedy kt Tables 3-4 interpolation/clamping",
     "معاملات حرارة السويدي",
     "Signed 2026-12-04: p.19 Tables 3-4 with clamping outside 15-55 C.",
     "calculation_engine/elsewedy.py"),
    (42, "elsewedy", "signed", "2.26", "Elsewedy kg Tables 9-10 + duct IEC fallback",
     "معاملات تجميع السويدي",
     "Signed 2026-12-04: p.21 Tables 9-10; duct uses IEC fallback (approved).",
     "calculation_engine/elsewedy.py"),
    (43, "elsewedy", "signed", "2.26", "Elsewedy VD R/X derivation from Table 19",
     "اشتقاق مقاومة هبوط الجهد",
     "Signed 2026-12-04: p.27 Table 19 + DC20/alpha derivation.",
     "calculation_engine/elsewedy.py"),
    (44, "elsewedy", "signed", "2.26", "Elsewedy SC Tables 14-17 method",
     "طريقة قصر دائرة السويدي",
     "Signed 2026-12-04: pp.24-25 Tables 14-17 (1 s + implied k).",
     "calculation_engine/elsewedy.py"),
    (45, "elsewedy", "signed", "2.26", "Elsewedy anomalies A1-A4 disposition",
     "معالجة ملاحظات كتالوج السويدي",
     "Signed 2026-12-04: A1 9->69 A print error with in-result warning; A2-A4 noted.",
     "knowledge_core/elsewedy_cables.json"),
    (46, "elsewedy", "signed", "2.26", "elsewedy_eg default + Egyptian Code position",
     "اعتماد السويدي مرجعًا افتراضيًا",
     "Signed 2026-12-04: elsewedy_eg is DEFAULT; manufacturer data is not code compliance.",
     "calculation_engine/cables.py"),
    (47, "site_testing", "high", "2.27", "Insulation minima/test voltages vs IEC 60364-6",
     "حدود اختبار العزل",
     "Confirm 0.5/0.5/1.0 MOhm minima, 250/500/1000 V test voltages and temperature correction vs Table 6.1.",
     "calculation_engine/site_testing.py"),
    (48, "site_testing", "high", "2.28", "Zs criteria, Ia basis and 80% rule",
     "معايير معاوقة الحلقة Zs",
     "Confirm Zs <= U0/Ia, Ia basis and the 80% rule band vs IEC 60364-4-41/-6.",
     "calculation_engine/site_testing.py"),
    (49, "site_testing", "high", "2.29", "RCD trip-time/ramp limits vs IEC 61008",
     "حدود اختبار RCD",
     "Confirm 1x <=300 ms, 5x <=40 ms, S-type and ramp limits.",
     "calculation_engine/site_testing.py"),
    (50, "site_testing", "normal", "2.30", "Fall-of-potential probe rules + seasonal factor",
     "قواعد قياس مقاومة الأرضي",
     "Confirm 62% rule probe placement and seasonal factor vs IEC 60364-5-54/-6.",
     "calculation_engine/site_testing.py"),
    (51, "site_testing", "normal", "2.31", "Continuity tolerance + checklist content",
     "سماحية الاستمرارية وقائمة الفحص",
     "Confirm R1+R2 tolerance and commissioning checklist content vs IEC 60364-6.",
     "calculation_engine/site_testing.py"),
    (52, "site_testing", "high", "2.31", "IEC 60364-6 / 61008 / 61557 editions",
     "تأكيد إصدارات أكواد الاختبار",
     "Record editions and clause refs for the testing standards.",
     "knowledge_core/seed.json"),
    (53, "boq", "high", "2.32", "BOQ seed rates + waste/contingency/VAT defaults",
     "أسعار المقايسة الأولية",
     "Replace seed EGP rates with current market quotations; confirm waste/contingency/VAT defaults.",
     "calculation_engine/boq.py (SEED_RATES)"),
    (54, "drawing", "normal", "2.33", "Drawing Studio guidance values",
     "قيم استوديو الرسم الإرشادية",
     "Confirm coverage radius, 200 W socket load, route height, conduit classes, default Ik 6 kA.",
     "calculation_engine/drawing.py"),
    (55, "ai", "normal", "2.34", "AI Engineer pipeline defaults",
     "قيم المهندس الذكي الافتراضية",
     "Confirm socket 200 W/demand 0.5, grouping limits, spare 1.25, feeder min 4 mm2, parser pf/demand defaults.",
     "calculation_engine/ai_engineer.py"),
    (56, "project_manager", "normal", "2.35", "Project Manager guidance defaults",
     "قيم مدير المشاريع الإرشادية",
     "Confirm 50% in-progress, 14-day at-risk window, 80% milestone threshold, equal task/site weighting.",
     "calculation_engine/project_manager.py"),
    (57, "lighting", "high", "2.36", "UGR method + EN 12464-1 task limits",
     "طريقة UGR وحدود EN 12464-1",
     "Confirm CIE 117 Guth position-index implementation, flux-balance Lb estimate, MF-on-luminance choice and per-task UGR limits (office 19 etc.) against CIE 117 / licensed EN 12464-1.",
     "calculation_engine/photometry.py (ugr_calculation); lighting_design SPACE_TYPES"),
    (58, "lighting", "normal", "2.37", "Daylight factor BRE split-flux method",
     "طريقة عامل ضوء النهار BRE",
     "Confirm BRE/Lynes DF formula application, sky/external/internal component fractions and depth-ratio uniformity guidance against EN 17037 / BRE guidance.",
     "calculation_engine/photometry.py (daylight_calculation)"),
    (59, "lighting", "normal", "2.38", "LENI simplified factors (EN 15193)",
     "عوامل LENI المبسطة",
     "Confirm DF-binned daylight dependency factors F_D and occupancy defaults against licensed EN 15193-1.",
     "calculation_engine/photometry.py (_LENI_FD_BINS)"),
    (60, "lighting", "normal", "2.39", "IES/LDT parsing conventions + DXF import subset",
     "اتفاقيات قراءة IES/LDT واستيراد DXF",
     "Confirm LM-63 relative/absolute scaling, TILT=INCLUDE at 0 deg, EULUMDAT symmetry handling, and DXF room-detection rules against manufacturer files / CAD drawings.",
     "calculation_engine/photometry.py; calculation_engine/drawing.py (drawing_dxf_import)"),
    (61, "drawing", "normal", "2.40", "CAD/DIALux-style UI conventions + realistic-mode shading approximations",
     "اتفاقيات واجهة CAD وتقريب التظليل الواقعي",
     "Confirm CAD conventions (snap priority endpoint>midpoint>center>grid, dimension geometry, wall-closure rule, DXF layer map incl. E-LITE) and realistic-mode Lambert shading approximations (0-1000 lx -> 0.25-1.0 brightness, glow sprites) against office CAD practice; shading is visualisation only, not a lighting calculation.",
     "calculation_engine/drawing.py; docs/ENGINEERING_RULES.md §13"),
]


def verification_rows(module: str | None = None,
                      status: str | None = None) -> list[dict]:
    """Return sign-off rows as dicts, optionally filtered."""
    rows = []
    for (row, mod, priority, section, title_en, title_ar, check_en,
         where) in _ROWS:
        signed = priority == "signed"
        entry = {
            "row": row,
            "module": mod,
            "phase": MODULES[mod][0],
            "priority": "normal" if signed else priority,
            "section": section,
            "title_en": title_en,
            "title_ar": title_ar,
            "check_en": check_en,
            "where": where,
            "status": "signed" if signed else "open",
            "signed_date": _SIGNED_DATE if signed else "",
            "review_by": "" if signed else _REVIEW_BY.get(row, ""),
        }
        if module is not None and mod != module:
            continue
        if status is not None and entry["status"] != status:
            continue
        rows.append(entry)
    return rows


def verification_status(module: str | None = None) -> CalculationResult:
    """Summarise the licensed-table gate (all modules or one module)."""
    rows = verification_rows(module=module)
    total = len(rows)
    signed = sum(1 for r in rows if r["status"] == "signed")
    blocking_open = sum(
        1 for r in rows
        if r["status"] == "open" and r["priority"] == "blocking")
    high_open = sum(
        1 for r in rows
        if r["status"] == "open" and r["priority"] == "high")
    by_module: dict[str, dict[str, int]] = {}
    for r in verification_rows():
        bucket = by_module.setdefault(
            r["module"], {"total": 0, "signed": 0, "open": 0})
        bucket["total"] += 1
        bucket["signed" if r["status"] == "signed" else "open"] += 1
    signed_pct = (100.0 * signed / total) if total else 0.0
    gate = release_gate()
    values = {
        "total_rows": total,
        "signed_rows": signed,
        "open_rows": total - signed,
        "blocking_open": blocking_open,
        "high_open": high_open,
        "signed_pct": signed_pct,
        "release_gate_open": 1 if blocking_open == 0 else 0,
        "issuance_state": gate["issuance_state"],
        "release_gate_status_en": gate["status_en"],
        "release_gate_status_ar": gate["status_ar"],
        "by_module": by_module,
        "rows": rows,
        "modules": {
            mid: {"phase": p, "label_en": en, "label_ar": ar}
            for mid, (p, en, ar) in MODULES.items()
        },
    }
    warnings = []
    if blocking_open:
        warnings.append("warn_verification_blocking")
    if total - signed > 0:
        warnings.append("warn_verification_open")
    return CalculationResult(
        calculator="verification_status",
        inputs={"module": module or "all"},
        values=values,
        steps=[
            f"rows={total} signed={signed} open={total - signed}",
            f"blocking_open={blocking_open} high_open={high_open}",
            f"signed_pct=100*{signed}/{total}={signed_pct:.4f}",
        ],
        assumptions=[VERIFICATION_DISCLAIMER],
        warnings=warnings,
        warning_codes=list(warnings),
        references=[
            "docs/TABLE_VERIFICATION.md §4 (sign-off checklist)",
            "docs/SIGNOFF_DASHBOARD.md (Phase 12 burn-down)",
        ],
        ok=blocking_open == 0,
    )
