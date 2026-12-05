"""Phase 12 — licensed-table verification gate tests."""

from calculation_engine import ENGINE_VERSION
from calculation_engine.verification import (
    MODULES,
    verification_rows,
    verification_status,
)


def test_engine_version_bumped():
    assert ENGINE_VERSION == "1.13.1"
    assert verification_status().engine_version == "1.13.1"


def test_rows_cover_1_to_61_exactly_once():
    rows = verification_rows()
    assert [r["row"] for r in rows] == list(range(1, 62))


def test_elsewedy_rows_signed_rest_open():
    signed = verification_rows(status="signed")
    assert [r["row"] for r in signed] == list(range(39, 47))
    assert all(r["signed_date"] == "2026-12-04" for r in signed)
    assert all(r["module"] == "elsewedy" for r in signed)
    open_rows = verification_rows(status="open")
    assert len(open_rows) == 53


def test_blocking_rows_are_1_to_10():
    blocking = [r for r in verification_rows()
                if r["priority"] == "blocking"]
    assert [r["row"] for r in blocking] == list(range(1, 11))
    assert all(r["status"] == "open" for r in blocking)


def test_status_all_values():
    r = verification_status()
    v = r.values
    assert v["total_rows"] == 61
    assert v["signed_rows"] == 8
    assert v["open_rows"] == 53
    assert v["blocking_open"] == 10
    assert v["high_open"] == 17
    assert v["signed_pct"] == 100.0 * 8 / 61
    assert v["release_gate_open"] == 0
    assert r.ok is False
    assert "warn_verification_blocking" in r.warnings
    assert "warn_verification_open" in r.warnings


def test_status_by_module_sums_to_total():
    v = verification_status().values
    by_module = v["by_module"]
    assert set(by_module) == set(MODULES)
    assert sum(b["total"] for b in by_module.values()) == 61
    assert by_module["elsewedy"] == {"total": 8, "signed": 8, "open": 0}
    assert by_module["cables"]["total"] == 10
    assert by_module["drawing"] == {"total": 2, "signed": 0, "open": 2}


def test_status_module_filter():
    r = verification_status(module="elsewedy")
    assert r.values["total_rows"] == 8
    assert r.values["signed_rows"] == 8
    assert r.values["signed_pct"] == 100.0
    assert r.values["release_gate_open"] == 1
    assert r.ok is True
    assert r.warnings == []


def test_status_cables_filter():
    r = verification_status(module="cables")
    assert r.values["total_rows"] == 10
    assert r.values["blocking_open"] == 10
    assert r.ok is False


def test_every_row_has_bilingual_titles_and_check():
    for r in verification_rows():
        assert r["title_en"] and r["title_ar"]
        assert r["check_en"] and r["where"] and r["section"]


def test_review_by_dates_cover_blocking_and_high_rows():
    """Phase 15A: every blocking/high open row carries a target date."""
    rows = verification_rows()
    for r in rows:
        if r["status"] == "open" and r["priority"] in ("blocking", "high"):
            assert r["review_by"], f"row {r['row']} missing review_by"
            assert "2026-12-01" <= r["review_by"] <= "2027-01-31"
        if r["status"] == "signed":
            assert r["review_by"] == ""
    by_row = {r["row"]: r["review_by"] for r in rows}
    assert by_row[11] == "2026-12-21"  # Egyptian Code edition first
    assert by_row[1] == "2026-12-28"   # first IEC cable session
    assert by_row[53] == "2026-12-28"  # BOQ market quotes
