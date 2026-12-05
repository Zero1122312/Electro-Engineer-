"""Phase 16: Philips (Signify) catalog data validation.

Every model traces to a retrieved Signify source
(docs/PHILIPS_SOURCES.md, accessed 2026-12-05). These tests lock:
count/categories, source presence, efficacy = lumens/watts,
manufacturer IES flux vs rated lumens, analytic beam fits, and
advisor integration (a Philips panel passes an office; the generic
panel gets an efficacy/uniformity path to it).
"""

import json
import math
from pathlib import Path

import pytest

from calculation_engine import PHILIPS_LUMINAIRES, SEED_LUMINAIRES, lighting_advisor

DATA = (
    Path(__file__).resolve().parent.parent
    / "calculation_engine" / "photometry_data" / "philips" / "philips_models.json"
)
MODELS = json.loads(DATA.read_text(encoding="utf-8"))["models"]
BY_ID = {lum.id: lum for lum in PHILIPS_LUMINAIRES}


def test_philips_count_and_categories():
    assert len(PHILIPS_LUMINAIRES) == 18
    assert len(SEED_LUMINAIRES) == 13 + 18
    cats = {}
    for m in MODELS:
        cats[m["category"]] = cats.get(m["category"], 0) + 1
    assert cats == {
        "downlight": 3, "panel": 3, "batten": 4, "highbay": 3,
        "floodlight": 2, "street": 1, "spot": 1, "track": 1,
    }
    for lum in PHILIPS_LUMINAIRES:
        assert lum.brand == "philips"
        assert lum.id in SEED_LUMINAIRES


def test_philips_every_model_has_source_and_consistent_efficacy():
    for m in MODELS:
        lum = BY_ID[m["slug"]]
        assert lum.source_url == m["source_url"]
        assert lum.source_url.startswith("https://")
        assert "signify" in lum.source_url or "philips" in lum.source_url
        assert lum.lumens == pytest.approx(m["lumens"])
        assert lum.watts == pytest.approx(m["watts"])
        # Efficacy is computed, never copied: lm/W = lumens/watts.
        assert lum.efficacy_lm_per_w == pytest.approx(
            m["lumens"] / m["watts"], rel=1e-9
        )
        assert lum.efficacy_lm_per_w == pytest.approx(m["efficacy_lm_w"], abs=0.06)
        assert lum.cri == pytest.approx(m["cri"])
        assert lum.ip_rating == m["ip_rating"]
        assert lum.length_mm == pytest.approx(m["length_mm"])
        assert lum.width_mm == pytest.approx(m["width_mm"])
        assert list(lum.cct_options_k) == [float(v) for v in m["cct_options"]]
        assert lum.ugr_rating == pytest.approx(m["ugr_rating"] or 0.0)
        assert lum.beam_angle_deg == pytest.approx(m["beam_deg"] or 0.0)
        assert m["signify_12nc"] in lum.note_en
        assert lum.name_ar  # AR name present


def test_philips_manufacturer_ies_flux_matches_rated():
    files = [m for m in MODELS if m["photometry"]["kind"] == "manufacturer_file"]
    assert len(files) == 15
    for m in files:
        lum = BY_ID[m["slug"]]
        assert lum.verification_status == "manufacturer_file"
        assert lum.photometry is not None
        assert lum.photometry["ies_scaling"] == "absolute_detected"
        total = lum.photometry["total_flux_lm"]
        # File (lab) flux vs rated lumens: within 3% for all but the
        # two documented test-flux cases (BVP130 lab 21134 vs rated
        # 21000 = 0.6%; Luma module test 9238 vs CLO rated 9016 =
        # 2.5%) — all inside 3%.
        assert total == pytest.approx(m["lumens"], rel=0.03), m["slug"]
        assert lum.intensity_cd_phi(0.0) > 0


def test_philips_analytic_models_fit_published_beam():
    analytic = [m for m in MODELS if m["photometry"]["kind"] == "analytic"]
    assert len(analytic) == 3
    for m in analytic:
        lum = BY_ID[m["slug"]]
        assert lum.verification_status == "published_specs"
        assert lum.photometry is None
        beam = m["beam_deg"]
        ratio = lum.intensity_cd(beam / 2.0) / lum.intensity_cd(0.0)
        assert ratio == pytest.approx(0.5, abs=0.03), m["slug"]
        # Table normalised to ~1000 lm per 1000 lm.
        _down, _up, total_per_klm = lum.flux_fractions()
        assert total_per_klm == pytest.approx(1000.0, rel=0.02)


def test_philips_panel_passes_office_via_advisor():
    r = lighting_advisor(
        length_m=6, width_m=4, ceiling_height_m=3.0,
        luminaire_id="philips-coreline-panel-rc132v-g6-36s-840-w60l60-oc",
        space_type="office",
    )
    assert r.values["verdict"] == "pass"
    assert r.values["e_avg_lux"] == pytest.approx(596.6173229948369)
    assert r.values["u0"] == pytest.approx(0.8031041547828949)
    assert r.values["ugr"] == pytest.approx(11.405564234911491)
    assert r.values["total_power_w"] == pytest.approx(156.0)
    assert "warn_manufacturer_file" in r.warning_codes


def test_philips_analytic_downlight_warns_published_specs():
    r = lighting_advisor(
        length_m=4, width_m=3, ceiling_height_m=3.0,
        luminaire_id="philips-coreline-downlight-dn140b-led10s-830-ip54",
        space_type="bathroom",
    )
    assert "warn_photometry_published_specs" in r.warning_codes
    assert math.isfinite(r.values["e_avg_lux"])


def test_philips_highbay_warehouse():
    r = lighting_advisor(
        length_m=20, width_m=12, ceiling_height_m=7.0,
        working_plane_height_m=0.8,
        luminaire_id="philips-coreline-highbay-by121x-g6-led250-840-wb",
        space_type="warehouse",
    )
    assert r.values["e_avg_lux"] >= 200.0
    assert r.values["n_installed"] >= 2
    assert r.values["efficacy_lm_per_w"] == pytest.approx(25000 / 137, rel=1e-9)


def test_philips_spot_cri90_for_clinic():
    lum = BY_ID["philips-greenspace-accent-rs350b-39s-pw930-wb"]
    assert lum.cri == 90
    # As the chosen luminaire in a clinic exam room it satisfies the
    # Ra 90 requirement (its narrow 36° beam is an accent optic, so
    # general-lighting uniformity is the binding check instead).
    r = lighting_advisor(
        length_m=5, width_m=4, ceiling_height_m=3.0,
        luminaire_id=lum.id, space_type="clinic_exam",
    )
    assert r.values["pass_ra"] == 1
    assert r.values["ra_required"] == pytest.approx(90.0)
    assert "ra_fail" not in r.values["findings"]
