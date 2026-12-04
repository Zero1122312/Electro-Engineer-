"""Phase 2 tests: Codes Library dataset, search, and calculator linking."""

import json
from pathlib import Path

from knowledge_core import (
    SearchFilters,
    VerificationStatus,
    clause_refs_for_calculator,
    load_dataset,
    search,
)
from knowledge_core.textnorm import normalize_text, tokenize

ROOT = Path(__file__).resolve().parent.parent


def test_dataset_loads_with_expected_shape():
    ds = load_dataset()
    assert len(ds.standards) >= 9
    assert len(ds.clauses) >= 19
    ids = [s.id for s in ds.standards]
    assert len(ids) == len(set(ids))
    clause_ids = [c.id for c in ds.clauses]
    assert len(clause_ids) == len(set(clause_ids))


def test_every_clause_belongs_to_a_standard():
    ds = load_dataset()
    for clause in ds.clauses:
        assert ds.standard_by_id(clause.standard_id) is not None, clause.id


def test_seed_asset_parity_with_flutter():
    """The Flutter asset must be byte-identical to the Python seed."""
    seed = (ROOT / "knowledge_core" / "seed.json").read_bytes()
    asset = (ROOT / "mobile" / "assets" / "data" / "codes_seed.json").read_bytes()
    assert seed == asset, "run: python -m knowledge_core.export_seed"


def test_no_clause_claims_verified_code_text():
    """Licensing rule: clause detail stays flagged until licensed review."""
    ds = load_dataset()
    for clause in ds.clauses:
        assert (
            clause.verification_status
            == VerificationStatus.NEEDS_LICENSED_VERIFICATION
        ), clause.id
        assert clause.summary_en and clause.summary_ar


def test_arabic_normalisation_folds_variants():
    assert normalize_text("سَعَةُ التَّحَمُّل") == normalize_text("سعه التحمل")
    assert normalize_text("الألف") == normalize_text("الالف")
    assert tokenize("IEC 60364-5-52 §523") == ["iec", "60364", "5", "52", "523"]


def test_search_english_ampacity_finds_523():
    ds = load_dataset()
    hits = search(ds, "ampacity")
    clause_ids = [h.id for h in hits if h.kind == "clause"]
    assert "iec60364-5-52:523" in clause_ids


def test_search_arabic_voltage_drop_ranks_525_first():
    ds = load_dataset()
    hits = search(ds, "هبوط الجهد")
    assert hits[0].id == "iec60364-5-52:525"


def test_search_egyptian_code():
    ds = load_dataset()
    hits = search(ds, "الكود المصري")
    assert hits[0].id == "eg-code"
    assert all(
        (h.standard.country == "EG") for h in hits if h.standard is not None
    )


def test_search_filters_country_and_topic():
    ds = load_dataset()
    hits = search(ds, "", SearchFilters(country="SA", topic="cables"))
    assert hits
    assert all(h.standard.country == "SA" for h in hits)
    assert any(h.id == "sbc401:cables" for h in hits)


def test_search_filter_by_calculator():
    ds = load_dataset()
    hits = search(ds, "", SearchFilters(calculator_id="lumen_method"))
    ids = {h.id for h in hits}
    assert "en12464-1:illuminance" in ids
    assert "iec60364-5-52:523" not in ids


def test_search_empty_query_lists_filtered():
    ds = load_dataset()
    hits = search(ds, "", SearchFilters(standard_id="iec-60364-5-52"))
    assert {h.id for h in hits} >= {
        "iec-60364-5-52",
        "iec60364-5-52:521",
        "iec60364-5-52:523",
        "iec60364-5-52:524",
        "iec60364-5-52:525",
    }


def test_search_no_match_returns_empty():
    ds = load_dataset()
    assert search(ds, "zzzqqq nonexistent") == []


def test_clause_refs_for_each_calculator():
    ds = load_dataset()
    cable = {r["clause_id"] for r in clause_refs_for_calculator(ds, "size_cable")}
    assert {"iec60364-5-52:523", "iec60364-4-43:433", "iec60364-4-43:434"} <= cable
    vd = {r["clause_id"] for r in clause_refs_for_calculator(ds, "voltage_drop")}
    assert vd == {"iec60364-5-52:525", "eg-code:cables", "sbc401:cables"}
    lighting = {
        r["clause_id"] for r in clause_refs_for_calculator(ds, "lumen_method")
    }
    assert lighting == {
        "en12464-1:illuminance",
        "en12464-1:uniformity",
        "eg-code:lighting",
    }
    loads = {r["clause_id"] for r in clause_refs_for_calculator(ds, "load_schedule")}
    assert loads == {"iec60364-5-53:533", "iec60364-1:assessment", "eg-code:loads"}


def test_dart_clause_links_match_dataset():
    """Generated Dart link table must cover every linked clause."""
    dart = (ROOT / "mobile" / "lib" / "core" / "calc" / "clause_links.dart").read_text(
        encoding="utf-8"
    )
    ds = load_dataset()
    for clause in ds.clauses:
        if clause.calculator_ids:
            assert f'"{clause.id}"' in dart, clause.id


def test_calculator_results_carry_clause_refs():
    from calculation_engine import lumen_method, size_cable, voltage_drop

    cable = size_cable(reference="iec_typical", load_power_kw=15, voltage_v=400, phases=3, pf=0.85,
                       length_m=50)
    assert any(c["clause_id"] == "iec60364-5-52:523" for c in cable.clause_refs)

    vd = voltage_drop(current_a=40, length_m=50, size_mm2=10, phases=3,
                      voltage_v=400, pf=0.9)
    assert {c["clause_id"] for c in vd.clause_refs} == {
        "iec60364-5-52:525",
        "eg-code:cables",
        "sbc401:cables",
    }

    light = lumen_method(length_m=6, width_m=4, ceiling_height_m=3.2,
                         working_plane_height_m=0.8, target_lux=300,
                         luminaire_lumens=4000, luminaire_watts=40)
    assert any(c["clause_id"] == "en12464-1:illuminance" for c in light.clause_refs)
    json.dumps(cable.to_dict())  # clause_refs stay JSON-serialisable
