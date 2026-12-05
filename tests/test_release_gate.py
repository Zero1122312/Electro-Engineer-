"""Release gate (Phase 15C, WS3).

Proof obligations:
- with the live registry (10 blocking rows open) the gate is closed
  and every generated report surface carries the preliminary status
  and no approved issuance state;
- with a test-only fixture marking the blocking rows signed, the
  same code opens the gate automatically. Real sign-off statuses are
  never changed by these tests.
"""

import copy

import calculation_engine.boq as boq_module
from calculation_engine import release_gate, report_pack, verification_status
from calculation_engine.boq import boq_to_csv, boq_to_xlsx_bytes, report_pack_text
from calculation_engine.verification import verification_rows

PRELIM_EN = "Preliminary — blocking verification items open"
PRELIM_AR = "نسخة تجريبية — بنود اعتماد مانعة مفتوحة"
OPEN_EN = "Release gate open — blocking verification items signed"


def _signed_fixture():
    rows = copy.deepcopy(verification_rows())
    for r in rows:
        if r["priority"] == "blocking":
            r["status"] = "signed"
    return rows


def test_gate_closed_with_live_registry():
    gate = release_gate()
    assert gate["gate_open"] is False
    assert gate["blocking_open"] == 10
    assert gate["issuance_state"] == "preliminary"
    assert gate["status_en"] == PRELIM_EN
    assert gate["status_ar"] == PRELIM_AR


def test_gate_opens_when_blocking_rows_signed_fixture():
    gate = release_gate(_signed_fixture())
    assert gate["gate_open"] is True
    assert gate["blocking_open"] == 0
    assert gate["issuance_state"] == "issued"
    assert gate["status_en"] == OPEN_EN
    # The live registry is untouched by the fixture.
    assert release_gate()["blocking_open"] == 10


def test_verification_status_carries_gate():
    r = verification_status()
    assert r.values["release_gate_open"] == 0
    assert r.values["issuance_state"] == "preliminary"
    assert r.values["release_gate_status_en"] == PRELIM_EN
    assert r.values["release_gate_status_ar"] == PRELIM_AR


def test_report_pack_preliminary_while_gate_closed():
    r = report_pack(
        project_name="Gate proof",
        calculations=[{"calculator": "size_cable", "title": "C1", "ok": True}])
    assert r.values["issuance_state"] == "preliminary"
    assert r.values["release_gate"]["gate_open"] is False
    assert "warn_release_gate_closed" in r.warning_codes
    assert any(PRELIM_EN in line for line in r.values["summary_lines"])
    assert any(PRELIM_AR in line for line in r.values["summary_lines"])
    text = report_pack_text(r.values)
    assert PRELIM_EN in text and PRELIM_AR in text
    assert "Approved" not in text


def test_report_pack_opens_with_fixture(monkeypatch):
    monkeypatch.setattr(
        boq_module, "release_gate",
        lambda rows=None: release_gate(_signed_fixture()))
    r = report_pack(
        project_name="Gate proof",
        calculations=[{"calculator": "size_cable", "title": "C1", "ok": True}])
    assert r.values["issuance_state"] == "issued"
    assert "warn_release_gate_closed" not in r.warning_codes
    assert any(OPEN_EN in line for line in r.values["summary_lines"])


def test_boq_exports_carry_preliminary_status():
    values = {"items": [], "subtotal_egp": 0, "contingency_pct": 10,
              "contingency_egp": 0, "vat_pct": 0, "grand_total_egp": 0}
    csv_text = boq_to_csv(values)
    assert csv_text.startswith("issuance_status,")
    assert PRELIM_EN in csv_text and PRELIM_AR in csv_text
    xlsx = boq_to_xlsx_bytes(values)
    import io
    import zipfile

    with zipfile.ZipFile(io.BytesIO(xlsx)) as z:
        sheet = z.read("xl/worksheets/sheet1.xml").decode("utf-8")
    assert PRELIM_EN in sheet
    assert PRELIM_AR in sheet
