"""Phase 8 BOQ tests — hand-computed vectors AP/AQ/AR plus behaviour.

Hand arithmetic for the sample project (waste 10 %):
- CAB-2.5-3C: (20 + 30) m × 1.10 = 55 m;  CAB-6-5C: 15 × 1.10 = 16.5 m.
- BRK-1P-C-16 seed rate: 350 + 9×16 = 494 EGP.
- BRK-3P-C-32 seed rate: (350 + 9×32) × (1 + 0.55×2) = 638 × 2.1 = 1339.8.
- CAB-6-5C rate: 150 × 1.55 = 232.5 EGP/m → 16.5 × 232.5 = 3836.25.
- Subtotal: 6500 + 18000 + 988 + 4400 + 3850 + 1339.8 + 3836.25
  + 14400 + 11600 = 64914.05 EGP.
- Contingency 5 % = 3245.70; VAT 14 % on 68159.75 = 9542.37;
  grand total = 77702.12 EGP.
"""

import io
import zipfile

import pytest

from calculation_engine import (
    ValidationError,
    boq_to_csv,
    boq_to_xlsx_bytes,
    cable_schedule,
    price_boq,
    quantity_takeoff,
    report_pack,
    report_pack_text,
    seed_rate_for,
)

PANEL = {
    "calculator": "panel_design", "title": "DB-1 panel", "ok": True,
    "inputs": {"panel": {"name": "DB-1"}},
    "values": {
        "enclosure_rows": 2, "enclosure_width_mm": 400,
        "enclosure_height_mm": 500, "incoming_in_a": 100,
        "incoming_device_type": "MCCB", "incoming_icu_ka": 36,
        "circuits": [
            {"name": "C1 lights", "phases": 1, "breaker_in_a": 16,
             "breaker_curve": "C", "rcd_ma": 30, "cable_size_mm2": 2.5,
             "pe_size_mm2": 2.5, "length_m": 20},
            {"name": "C2 sockets", "phases": 1, "breaker_in_a": 16,
             "breaker_curve": "C", "rcd_ma": 30, "cable_size_mm2": 2.5,
             "pe_size_mm2": 2.5, "length_m": 30},
            {"name": "C3 AC", "phases": 3, "breaker_in_a": 32,
             "breaker_curve": "C", "rcd_ma": None, "cable_size_mm2": 6,
             "pe_size_mm2": 6, "length_m": 15},
        ],
    },
}
LUMEN = {"calculator": "lumen_method", "title": "Office lighting", "ok": True,
         "inputs": {"luminaire_lumens": 4000, "luminaire_watts": 36},
         "values": {"n_installed": 12}}
DET = {"calculator": "detector_layout", "title": "Office detectors", "ok": True,
       "inputs": {"detector_type": "smoke"}, "values": {"n_detectors": 8}}
CALCS = [PANEL, LUMEN, DET]


def test_takeoff_quantities_hand_computed():
    r = quantity_takeoff(calculations=CALCS, waste_pct=10)
    by_code = {it["code"]: it for it in r.values["items"]}
    assert r.values["item_count"] == 9
    assert by_code["CAB-2.5-3C"]["qty"] == 55.0
    assert by_code["CAB-6-5C"]["qty"] == 16.5
    assert by_code["BRK-1P-C-16"]["qty"] == 2
    assert by_code["RCD-30"]["qty"] == 2
    assert by_code["LUM-GEN"]["qty"] == 12
    assert by_code["DET-SMOKE"]["qty"] == 8
    assert r.values["section_counts"] == {
        "panels": 5, "cables": 2, "lighting": 1, "fire": 1}
    assert r.ok is True


def test_pricing_totals_hand_computed():
    t = quantity_takeoff(calculations=CALCS, waste_pct=10)
    p = price_boq(items=t.values["items"], contingency_pct=5, vat_pct=14)
    assert p.values["subtotal_egp"] == pytest.approx(64914.05, abs=0.01)
    assert p.values["contingency_egp"] == pytest.approx(3245.70, abs=0.01)
    assert p.values["vat_egp"] == pytest.approx(9542.37, abs=0.01)
    assert p.values["grand_total_egp"] == pytest.approx(77702.12, abs=0.01)
    assert p.values["section_subtotals"]["panels"] == pytest.approx(31227.8, abs=0.01)
    assert p.values["section_subtotals"]["cables"] == pytest.approx(7686.25, abs=0.01)


def test_seed_rate_patterns():
    assert seed_rate_for("BRK-1P-C-16")[3] == 494.0
    assert seed_rate_for("BRK-3P-C-32")[3] == 1339.8
    assert seed_rate_for("CAB-6-5C")[3] == 232.5
    assert seed_rate_for("CAB-2.5-3C")[3] == 70.0
    assert seed_rate_for("NOPE-1") is None


def test_user_rate_override_and_missing_rate():
    p = price_boq(
        items=[{"code": "CAM", "qty": 4, "section": "elv"},
               {"code": "CUSTOM-X", "qty": 1, "section": "elv"}],
        rates={"CAM": 5000}, contingency_pct=0, vat_pct=0)
    cam, custom = p.values["items"]
    assert cam["rate_egp"] == 5000 and cam["rate_source"] == "user"
    assert cam["total_egp"] == 20000
    assert custom["rate_source"] == "missing"
    assert any("CUSTOM-X" in w for w in p.warnings)


def test_cable_schedule_hand_computed():
    cs = cable_schedule(calculations=CALCS, waste_pct=10)
    assert cs.values["cable_count"] == 3
    assert cs.values["total_length_with_waste_m"] == pytest.approx(71.5)
    first = cs.values["cables"][0]
    assert first["from"] == "DB-1" and first["to"] == "C1 lights"
    assert first["breaker"] == "C16"


def test_takeoff_power_and_fire_items():
    calcs = [
        {"calculator": "size_transformer", "title": "TX", "ok": True,
         "inputs": {"parallel_units": 2}, "values": {"selected_kva": 500}},
        {"calculator": "pf_correction", "title": "PF", "ok": True,
         "inputs": {}, "values": {"bank_kvar": 150, "steps_count": 6,
                                  "step_kvar": 25, "detuned_recommended": True}},
        {"calculator": "earthing_resistance", "title": "Earth", "ok": True,
         "inputs": {"rod_spacing_m": 3}, "values": {"required_rods": 4}},
        {"calculator": "cctv_budget", "title": "CCTV", "ok": True,
         "inputs": {"disk_size_tb": 8},
         "values": {"total_cameras": 16, "disks_required": 2}},
        {"calculator": "fire_loop_design", "title": "Loop", "ok": True,
         "inputs": {"loop_length_m": 400},
         "values": {"loops_required": 2, "recommended_cable_mm2": 1.5}},
    ]
    r = quantity_takeoff(calculations=calcs, waste_pct=10)
    by_code = {it["code"]: it for it in r.values["items"]}
    assert by_code["TRF-KVA"]["qty"] == 1000  # 500 kVA × 2 units
    assert by_code["CAP-KVAR"]["qty"] == 150
    assert by_code["ROD"]["qty"] == 4
    assert by_code["EARTH-COND"]["qty"] == 22  # 4×3 + 10
    assert by_code["CAM"]["qty"] == 16
    assert by_code["LOOP-CAB"]["qty"] == 880  # 400 × 2 × 1.10
    assert by_code["FACP"]["qty"] == 2


def test_failed_source_calculation_warns():
    bad = dict(PANEL, ok=False)
    r = quantity_takeoff(calculations=[bad], waste_pct=10)
    assert any("failed checks" in w for w in r.warnings)


def test_report_pack_manifest():
    p = price_boq(items=quantity_takeoff(calculations=CALCS).values["items"])
    rp = report_pack(project_name="Sample", calculations=CALCS, boq=p.values,
                     client="Client", site="Cairo")
    sections = [s["section"] for s in rp.values["toc"]]
    assert sections[0] == "cover" and "boq" in sections
    assert rp.values["calculations_passed"] == 3
    text = report_pack_text(rp.values)
    assert "Sample" in text and "CONTENTS" in text


def test_csv_and_xlsx_exports():
    p = price_boq(items=quantity_takeoff(calculations=CALCS).values["items"],
                  contingency_pct=5, vat_pct=14)
    csv_text = boq_to_csv(p.values)
    assert "CAB-2.5-3C" in csv_text and "77702.12" in csv_text
    xlsx = boq_to_xlsx_bytes(p.values)
    with zipfile.ZipFile(io.BytesIO(xlsx)) as z:
        names = z.namelist()
        assert "xl/worksheets/sheet1.xml" in names
        sheet = z.read("xl/worksheets/sheet1.xml").decode()
        assert "64914.05" in sheet and "DET-SMOKE" in sheet


def test_validation_errors():
    with pytest.raises(ValidationError):
        quantity_takeoff(calculations=[])
    with pytest.raises(ValidationError):
        quantity_takeoff(calculations=CALCS, waste_pct=80)
    with pytest.raises(ValidationError):
        price_boq(items=[])
    with pytest.raises(ValidationError):
        report_pack(project_name="X", calculations=CALCS, sections=["nope"])
