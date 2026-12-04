"""Elsewedy Egyptian cable reference: dataset spot-checks against the
catalogue pages and engine tests for the elsewedy_eg path.

Spot-check values below were read visually from the catalogue page
images (see docs/ELSEWEDY_EXTRACTION.md for the page-by-page method).
Hand-computed engine vectors AM–AO live in reference_vectors.json.
"""

import json
import math
import os

import pytest

from calculation_engine import size_cable
from calculation_engine.elsewedy import (
    ELSEWEDY_MC_RATINGS,
    ELSEWEDY_SC_1S_KA,
    ELSEWEDY_VD19_MV_A_M,
    elsewedy_kg,
    elsewedy_kt,
    elsewedy_rx_ohm_km,
    elsewedy_sc_k,
    elsewedy_sc_ok,
    elsewedy_sizes,
)
from calculation_engine.validation import ValidationError

DATASET = os.path.join(
    os.path.dirname(__file__), "..", "knowledge_core", "elsewedy_cables.json"
)


@pytest.fixture(scope="module")
def dataset():
    with open(DATASET, encoding="utf-8") as fh:
        return json.load(fh)


def _family(dataset, material, insulation, armour="unarmoured"):
    for fam in dataset["lv_families"]:
        if (
            fam["family"] == "0.6/1kV multicore"
            and fam["material"] == material
            and fam["insulation"] == insulation
            and fam["armour"] == armour
        ):
            return fam
    raise AssertionError("family not found")


def _row(fam, cores, size):
    for row in fam["rows"]:
        if row.get("cores") == cores and row.get("size_mm2") == size:
            return row
    raise AssertionError(f"row {cores}c {size}mm2 not found")


# --- dataset spot-checks (values read from the catalogue page images) ---


def test_dataset_identity(dataset):
    assert dataset["dataset_id"] == "elsewedy-eg-1"
    assert dataset["status"].startswith("approved Egyptian reference")
    assert dataset["source"]["pages"] == 170
    assert dataset["rating_conditions_p18"]["ambient_air_c"] == 30
    assert dataset["rating_conditions_p18"]["ground_temp_c"] == 20


def test_spot_cu_pvc_multicore_p70(dataset):
    fam = _family(dataset, "Cu", "PVC")
    row = _row(fam, 3, 120.0)
    assert row["ratings"] == {"ground": 315, "duct": 234, "free_air_shaded": 270}
    assert row["r_dc20"] == 0.153
    assert _row(fam, 3, 1.5)["ratings"]["free_air_shaded"] == 20
    assert _row(fam, 2, 50.0)["ratings"]["ground"] == 236


def test_spot_al_pvc_multicore_p72(dataset):
    fam = _family(dataset, "Al", "PVC")
    assert _row(fam, 3, 120.0)["ratings"]["free_air_shaded"] == 210
    assert _row(fam, 2, 16.0)["ratings"] == {
        "ground": 94,
        "duct": 68,
        "free_air_shaded": 71,
    }


def test_spot_cu_xlpe_multicore_p88(dataset):
    fam = _family(dataset, "Cu", "XLPE")
    row = _row(fam, 3, 120.0)
    assert row["ratings"] == {"ground": 368, "duct": 272, "free_air_shaded": 337}
    assert _row(fam, 3, 500.0)["ratings"]["free_air_shaded"] == 806


def test_spot_derating_tables(dataset):
    t3 = dataset["derating"]["table3_air_temperature_p19"]
    assert t3["PVC"][5] == 0.84  # 40 C
    assert t3["XLPE"][5] == 0.90
    t10 = dataset["derating"]["table10_multicore_air_p21"]
    assert t10["perforated_trays_touching"][0] == [1, 0.88, 0.82, 0.79, 0.76, 0.73]


def test_spot_voltage_drop_table19(dataset):
    vd = dataset["voltage_drop"]["table19_multicore_p27"]
    assert vd["120"]["Cu_PVC"] == 0.334
    assert vd["1.5"]["Cu_XLPE"] == 21.489
    assert vd["500"]["Al_XLPE"] == 0.186


def test_spot_short_circuit_tables(dataset):
    sc = dataset["short_circuit_tables14_17_pp24_25"]
    assert sc["Cu_PVC"]["120"][5] == 13.8  # 1 s
    assert sc["Cu_XLPE"]["120"][5] == 17.2
    assert sc["Al_PVC"]["120"][5] == 9.1
    assert sc["Al_XLPE"]["120"][5] == 11.3


def test_anomalies_flagged_not_guessed(dataset):
    ids = {a["id"] for a in dataset["anomalies"]}
    assert {"A1", "A2", "A3", "A5"} <= ids
    # A1 dispositioned by Mohamed (2026-12-04): p.63 "9" is a print
    # error treated as 69 A; the printed 9 is retained alongside.
    for fam in dataset["lv_families"]:
        if fam["family"] == "0.6/1kV single-core" and fam["material"] == "Cu" and fam["insulation"] == "PVC" and fam["armour"] == "unarmoured":
            row = _row(fam, 1, 10.0)
            assert row["ratings"]["air_flat_touched"] == 69
            assert row["ratings"]["air_flat_touched_printed"] == 9


def test_ratings_monotonic_except_flagged(dataset):
    for fam in dataset["lv_families"]:
        by_cores = {}
        for row in fam["rows"]:
            if "ratings" in row and "size_mm2" in row:
                by_cores.setdefault(row["cores"], []).append(row)
        for cores, rows in by_cores.items():
            rows.sort(key=lambda r: r["size_mm2"])
            for col in rows[0]["ratings"]:
                seq = [r["ratings"][col] for r in rows]
                for prev, cur in zip(seq, seq[1:]):
                    if cur < prev:
                        # only the flagged p.63 anomaly may break monotonicity
                        assert col == "air_flat_touched" and cur == 9


# --- engine data helpers ---


def test_elsewedy_sizes():
    assert elsewedy_sizes("Cu", "PVC", 3)[0] == 1.5
    assert elsewedy_sizes("Al", "XLPE", 3)[0] == 16.0
    assert elsewedy_sizes("Cu", "PVC", 1) == elsewedy_sizes("Cu", "PVC", 3)


def test_kt_interpolation_and_clamp():
    kt, clamped = elsewedy_kt("PVC", 40, "free_air")
    assert kt == pytest.approx(0.84) and not clamped
    kt, clamped = elsewedy_kt("PVC", 42.5, "free_air")
    assert kt == pytest.approx(0.84 + 0.5 * (0.75 - 0.84))
    kt, clamped = elsewedy_kt("XLPE", 60, "free_air")
    assert kt == pytest.approx(0.72) and clamped
    kt, _ = elsewedy_kt("XLPE", 25, "ground")
    assert kt == pytest.approx(0.96)


def test_kg_tables():
    assert elsewedy_kg(2, "free_air") == (0.88, False)
    assert elsewedy_kg(5, "free_air") == (0.76, False)  # next-higher count
    assert elsewedy_kg(12, "free_air") == (0.73, True)
    assert elsewedy_kg(3, "ground") == (0.69, False)
    assert elsewedy_kg(4, "duct") == (None, False)


def test_rx_reproduces_table19_at_pf08():
    # Derived X must reproduce the catalog mV/A/m at pf 0.8 (3-phase).
    for combo, table in ELSEWEDY_VD19_MV_A_M.items():
        material, insulation = combo
        for size, mv in table.items():
            r_km, x_km = elsewedy_rx_ohm_km(material, insulation, size)
            mv_calc = math.sqrt(3) * ((r_km / 1000) * 0.8 + (x_km / 1000) * 0.6) * 1000
            assert mv_calc == pytest.approx(mv, rel=1e-9)
            assert 0.05 < x_km < 0.15  # physically sane LV reactance


def test_sc_k_matches_engine_k_factors():
    # Catalog 1 s tables imply the same k factors the engine already used.
    assert elsewedy_sc_k("Cu", "PVC") == pytest.approx(115.0)
    assert elsewedy_sc_k("Cu", "XLPE") == pytest.approx(143.33, abs=0.01)
    assert elsewedy_sc_k("Al", "PVC") == pytest.approx(75.83, abs=0.01)
    assert elsewedy_sc_k("Al", "XLPE") == pytest.approx(94.17, abs=0.01)
    assert elsewedy_sc_ok("Cu", "XLPE", 120.0, 20.0, 0.5)
    assert not elsewedy_sc_ok("Cu", "XLPE", 95.0, 20.0, 0.5)


def test_engine_tables_match_dataset(dataset):
    fam = _family(dataset, "Cu", "XLPE")
    for row in fam["rows"]:
        if row.get("cores") == 3 and row.get("size_mm2", 999) <= 300:
            eng = ELSEWEDY_MC_RATINGS[("Cu", "XLPE", 3)][row["size_mm2"]]
            assert eng["free_air"] == row["ratings"]["free_air_shaded"]
            assert eng["ground"] == row["ratings"]["ground"]
    assert ELSEWEDY_SC_1S_KA[("Cu", "PVC")][120.0] == 13.8


# --- engine path ---


def test_elsewedy_free_air_hand_case():
    # Vector AM, verified by hand: kt=0.84 (Table 3, 40C), kg=0.88
    # (Table 10, 2 cables), It=135.28 A -> 50 mm2 (Iz0=151, p.70).
    r = size_cable(
        design_current_a=100, phases=3, voltage_v=400, pf=0.9,
        material="Cu", insulation="PVC", ambient_temp_c=40,
        grouped_circuits=2, length_m=50,
        reference="elsewedy_eg", installation="free_air",
    )
    assert r.ok
    assert r.values["selected_size_mm2"] == 50.0
    assert r.values["iz_a"] == pytest.approx(111.6192)
    assert r.values["voltage_drop_pct"] == pytest.approx(0.9789, abs=1e-3)
    assert any("Elsewedy Power Cables Catalogue (PDF 2024)" in ref and "p.70" in ref
               and "approved reference (Mohamed, 2026-12-04)" in ref
               for ref in r.references)
    assert any("approved Egyptian reference" in a for a in r.assumptions)
    assert not any("pending Mohamed sign-off" in a for a in r.assumptions)
    assert not any("pending" in w for w in r.warnings)


def test_elsewedy_ground_sc_upsize():
    r = size_cable(
        design_current_a=200, phases=3, voltage_v=400, pf=0.85,
        material="Cu", insulation="XLPE", ambient_temp_c=25,
        grouped_circuits=3, length_m=80,
        short_circuit_ka=20, disconnection_time_s=0.5,
        reference="elsewedy_eg", installation="ground",
    )
    assert r.ok
    assert r.values["selected_size_mm2"] == 120.0  # SC upsizes 95 -> 120
    assert r.values["sc_min_size_mm2"] == pytest.approx(98.666, abs=1e-3)


def test_elsewedy_duct_uses_catalog_duct_ratings():
    r = size_cable(
        design_current_a=100, phases=3, voltage_v=400, pf=0.9,
        material="Cu", insulation="PVC", ambient_temp_c=20,
        grouped_circuits=1, length_m=30,
        reference="elsewedy_eg", installation="duct",
    )
    # Table 4 PVC 20C kt=1.0; duct ratings p.70: 35mm2=114 >= It=100
    assert r.values["selected_size_mm2"] == 35.0
    assert r.values["iz0_a"] == 114.0
    assert any("duct" in a.lower() for a in r.assumptions)


def test_elsewedy_single_phase_uses_2core():
    r = size_cable(
        design_current_a=40, phases=1, voltage_v=230, pf=0.95,
        material="Cu", insulation="PVC", ambient_temp_c=30,
        grouped_circuits=1, length_m=20,
        reference="elsewedy_eg", installation="free_air",
    )
    # 2-core free air p.70: 4mm2=41 >= 40 (In=40, kt=kg=1); 2.5mm2=29 < 40
    assert r.values["selected_size_mm2"] == 4.0
    assert r.values["iz0_a"] == 41.0


def test_default_reference_is_elsewedy():
    # Mohamed approved Elsewedy as the default reference on 2026-12-04.
    r = size_cable(
        design_current_a=100, phases=3, voltage_v=400, pf=0.9,
        material="Cu", insulation="PVC", ambient_temp_c=40,
        grouped_circuits=2, length_m=50,
    )
    assert r.values["selected_size_mm2"] == 50  # Elsewedy free-air path
    assert r.inputs["reference"] == "elsewedy_eg"
    assert r.inputs["installation"] == "free_air"
    # IEC-typical remains selectable and gives its method-C result.
    r_iec = size_cable(
        design_current_a=100, phases=3, voltage_v=400, pf=0.9,
        material="Cu", insulation="PVC", ambient_temp_c=40,
        grouped_circuits=2, length_m=50, reference="iec_typical",
    )
    assert r_iec.values["selected_size_mm2"] == 70
    assert r_iec.inputs["reference"] == "iec_typical"


def test_anomaly_a1_warning_and_dataset_disposition():
    # Cu/PVC 10 mm2 free-air selection carries the A1 warning; the
    # dataset stores the corrected 69 A with the printed 9 retained.
    r = size_cable(
        design_current_a=40, phases=1, voltage_v=230, pf=0.95,
        material="Cu", insulation="PVC", ambient_temp_c=30,
        grouped_circuits=1, length_m=20,
    )
    assert r.values["selected_size_mm2"] == 4.0  # not the A1 size
    assert not any("anomaly A1" in w for w in r.warnings)
    r10 = size_cable(
        design_current_a=50, phases=3, voltage_v=400, pf=0.9,
        material="Cu", insulation="PVC", ambient_temp_c=30,
        grouped_circuits=1, length_m=20,
    )
    assert r10.values["selected_size_mm2"] == 10.0
    assert any("anomaly A1" in w and "69 A" in w for w in r10.warnings)
    with open(DATASET, encoding="utf-8") as fh:
        dataset = json.load(fh)
    row = dataset["lv_families"][1]["rows"][2]
    assert row["ratings"]["air_flat_touched"] == 69
    assert row["ratings"]["air_flat_touched_printed"] == 9


def test_invalid_reference_and_installation():
    with pytest.raises(ValidationError):
        size_cable(design_current_a=10, length_m=10, reference="nec")
    with pytest.raises(ValidationError):
        size_cable(
            design_current_a=10, length_m=10,
            reference="elsewedy_eg", installation="tray",
        )


def test_elsewedy_clamp_warnings():
    r = size_cable(
        design_current_a=30, phases=3, voltage_v=400, pf=0.9,
        material="Cu", insulation="XLPE", ambient_temp_c=58,
        grouped_circuits=15, length_m=20,
        reference="elsewedy_eg", installation="free_air",
    )
    assert any("outside the Elsewedy" in w for w in r.warnings)
    assert any("exceed the Elsewedy" in w for w in r.warnings)


def test_elsewedy_via_api():
    pytest.importorskip("fastapi")
    pytest.importorskip("httpx")
    from fastapi.testclient import TestClient

    from backend.app.main import app

    client = TestClient(app)
    resp = client.post(
        "/calculations/run",
        json={
            "calculator": "size_cable",
            "inputs": {
                "design_current_a": 100,
                "phases": 3,
                "voltage_v": 400,
                "pf": 0.9,
                "material": "Cu",
                "insulation": "PVC",
                "ambient_temp_c": 40,
                "grouped_circuits": 2,
                "length_m": 50,
                "reference": "elsewedy_eg",
                "installation": "free_air",
            },
        },
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["values"]["selected_size_mm2"] == 50.0
    assert body["inputs"]["reference"] == "elsewedy_eg"
    assert any("Elsewedy Power Cables Catalogue" in r for r in body["references"])
