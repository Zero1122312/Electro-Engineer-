"""Phase 16 DWG support tests: header parsing, DWG -> DXF conversion
(LibreDWG dwg2dxf), the /drawing/dwg/convert endpoint, and the gold
round-trip DWG -> DXF -> drawing_dxf_import when the tools allow a
real DWG sample to be produced.
"""

import base64
import shutil
import subprocess

import pytest

from calculation_engine import ValidationError, drawing_dxf_import, plan_to_dxf
from calculation_engine import dwg as dwg_module
from calculation_engine.dwg import (
    MAX_DWG_BYTES,
    convert_dwg_to_dxf,
    dwg_converter_available,
    dwg_version,
)
from tests.test_drawing import SAMPLE_PLAN

fastapi = pytest.importorskip("fastapi")
from fastapi.testclient import TestClient  # noqa: E402

from backend.app.main import app  # noqa: E402

client = TestClient(app)

# Minimal valid-header DWG payload (header only; conversion of this
# needs a real converter and would fail there, which is exactly what
# the missing-converter / fake-converter tests exercise).
FAKE_DWG = b"AC1015" + b"\x00" * 64


# ---------------------------------------------------------------------------
# Header parsing
# ---------------------------------------------------------------------------

@pytest.mark.parametrize("magic,label", [
    (b"AC1009", "AC1009 (R11/R12)"),
    (b"AC1012", "AC1012 (R13)"),
    (b"AC1014", "AC1014 (R14)"),
    (b"AC1015", "AC1015 (R2000)"),
    (b"AC1018", "AC1018 (R2004)"),
    (b"AC1021", "AC1021 (R2007)"),
    (b"AC1024", "AC1024 (R2010)"),
    (b"AC1027", "AC1027 (R2013)"),
    (b"AC1032", "AC1032 (R2018)"),
])
def test_dwg_version_known_magics(magic, label):
    assert dwg_version(magic + b"\x00" * 32) == label
    assert dwg_version(magic) == label  # exactly 6 bytes is enough


def test_dwg_version_unknown_ac_magic_returns_magic():
    assert dwg_version(b"AC9999" + b"\x00" * 10) == "AC9999"


@pytest.mark.parametrize("data", [
    b"",
    b"AC10",                 # too short
    b"AC101",                # too short
    b"not a dwg file at all",
    b"ac1015" + b"\x00" * 10,  # magic is case-sensitive
    b"AC101X" + b"\x00" * 10,  # digits only
    b"\x00\x01\x02\x03\x04\x05\x06\x07",
    b"  0\nSECTION\n",       # a DXF file is not a DWG file
])
def test_dwg_version_rejects_non_dwg(data):
    assert dwg_version(data) is None


# ---------------------------------------------------------------------------
# convert_dwg_to_dxf validation + missing converter
# ---------------------------------------------------------------------------

def test_convert_empty_data():
    with pytest.raises(ValidationError) as excinfo:
        convert_dwg_to_dxf(b"")
    assert excinfo.value.code == "dwg_invalid"


def test_convert_non_dwg_data():
    with pytest.raises(ValidationError) as excinfo:
        convert_dwg_to_dxf(b"this is not a dwg file")
    assert excinfo.value.code == "dwg_invalid"
    assert excinfo.value.field == "data"


def test_convert_too_large():
    big = b"AC1015" + b"\x00" * MAX_DWG_BYTES
    with pytest.raises(ValidationError) as excinfo:
        convert_dwg_to_dxf(big)
    assert excinfo.value.code == "dwg_too_large"


def test_convert_missing_converter(monkeypatch):
    monkeypatch.setattr(dwg_module.shutil, "which", lambda name: None)
    assert dwg_converter_available() is False
    with pytest.raises(ValidationError) as excinfo:
        convert_dwg_to_dxf(FAKE_DWG)
    assert excinfo.value.code == "dwg_converter_unavailable"
    assert "DXF" in excinfo.value.message  # tells the user the workaround


# ---------------------------------------------------------------------------
# Conversion plumbing via a fake dwg2dxf (deterministic, no LibreDWG needed)
# ---------------------------------------------------------------------------

def _install_fake_converter(tmp_path, monkeypatch, *, fail=False):
    script = tmp_path / "fake_dwg2dxf.py"
    dxf = plan_to_dxf(SAMPLE_PLAN)
    if fail:
        body = "import sys\nsys.stderr.write('fake converter boom\\n')\nsys.exit(3)\n"
    else:
        body = (
            "import sys\n"
            "args = sys.argv[1:]\n"
            "out = args[args.index('-o') + 1]\n"
            f"open(out, 'w').write({dxf!r})\n"
        )
    script.write_text("#!/usr/bin/env python3\n" + body)
    script.chmod(0o755)
    monkeypatch.setattr(
        dwg_module.shutil, "which",
        lambda name: str(script) if name == "dwg2dxf" else None)
    return script


def test_convert_with_fake_converter(tmp_path, monkeypatch):
    _install_fake_converter(tmp_path, monkeypatch)
    assert dwg_converter_available() is True
    dxf_text = convert_dwg_to_dxf(FAKE_DWG)
    assert "SECTION" in dxf_text and "ENTITIES" in dxf_text
    # The converted DXF feeds the normal import path.
    result = drawing_dxf_import(dxf_text=dxf_text, filename="fake.dwg")
    assert result.values["segment_count"] > 0


def test_convert_converter_failure(tmp_path, monkeypatch):
    _install_fake_converter(tmp_path, monkeypatch, fail=True)
    with pytest.raises(ValidationError) as excinfo:
        convert_dwg_to_dxf(FAKE_DWG)
    assert excinfo.value.code == "dwg_conversion_failed"
    assert "fake converter boom" in excinfo.value.message


# ---------------------------------------------------------------------------
# POST /drawing/dwg/convert
# ---------------------------------------------------------------------------

def test_endpoint_invalid_base64():
    r = client.post("/drawing/dwg/convert", json={
        "filename": "plan.dwg", "data_base64": "!!!not-base64!!!"})
    assert r.status_code == 422
    assert r.json()["detail"]["code"] == "dwg_invalid_base64"
    assert r.json()["detail"]["field"] == "data_base64"


def test_endpoint_non_dwg_payload():
    r = client.post("/drawing/dwg/convert", json={
        "filename": "plan.dwg",
        "data_base64": base64.b64encode(b"hello, not dwg").decode()})
    assert r.status_code == 422
    assert r.json()["detail"]["code"] == "dwg_invalid"


def test_endpoint_missing_converter(monkeypatch):
    monkeypatch.setattr(dwg_module.shutil, "which", lambda name: None)
    r = client.post("/drawing/dwg/convert", json={
        "filename": "plan.dwg",
        "data_base64": base64.b64encode(FAKE_DWG).decode()})
    assert r.status_code == 422
    assert r.json()["detail"]["code"] == "dwg_converter_unavailable"


def test_endpoint_success_with_fake_converter(tmp_path, monkeypatch):
    _install_fake_converter(tmp_path, monkeypatch)
    r = client.post("/drawing/dwg/convert", json={
        "filename": "apartment.dwg",
        "data_base64": base64.b64encode(FAKE_DWG).decode()})
    assert r.status_code == 200
    body = r.json()
    assert body["dwg_version"] == "AC1015 (R2000)"
    assert body["filename"] == "apartment.dwg"
    assert "SECTION" in body["dxf_text"]


# ---------------------------------------------------------------------------
# Gold test: real DWG -> DXF -> drawing_dxf_import (needs LibreDWG tools)
# ---------------------------------------------------------------------------

def _make_real_dwg(tmp_path) -> bytes:
    """Produce a real DWG sample with LibreDWG tools, or skip."""
    dxf2dwg = shutil.which("dxf2dwg")
    if dxf2dwg is None:
        pytest.skip("dxf2dwg not available to produce a DWG sample")
    dxf_path = tmp_path / "sample.dxf"
    dwg_path = tmp_path / "sample.dwg"
    dxf_path.write_text(plan_to_dxf(SAMPLE_PLAN))
    for cmd in ([dxf2dwg, "-o", str(dwg_path), str(dxf_path)],
                [dxf2dwg, str(dxf_path)]):
        proc = subprocess.run(cmd, capture_output=True, timeout=60,
                              cwd=str(tmp_path))
        if dwg_path.exists() and dwg_path.stat().st_size > 0:
            data = dwg_path.read_bytes()
            if dwg_version(data) is not None:
                return data
        if proc.returncode == 0 and dwg_path.exists():
            break
    pytest.skip("dxf2dwg could not produce a usable DWG sample")


@pytest.mark.skipif(shutil.which("dwg2dxf") is None,
                    reason="LibreDWG dwg2dxf not installed")
def test_gold_real_dwg_round_trip(tmp_path):
    dwg_data = _make_real_dwg(tmp_path)
    assert dwg_version(dwg_data) is not None
    dxf_text = convert_dwg_to_dxf(dwg_data)
    assert "SECTION" in dxf_text
    result = drawing_dxf_import(dxf_text=dxf_text, filename="sample.dwg")
    assert result.ok is True
    assert result.values["segment_count"] > 0
    assert result.values["entity_count"] > 0


@pytest.mark.skipif(shutil.which("dwg2dxf") is None,
                    reason="LibreDWG dwg2dxf not installed")
def test_gold_endpoint_real_dwg(tmp_path):
    dwg_data = _make_real_dwg(tmp_path)
    r = client.post("/drawing/dwg/convert", json={
        "filename": "sample.dwg",
        "data_base64": base64.b64encode(dwg_data).decode()})
    assert r.status_code == 200
    body = r.json()
    assert body["dwg_version"] == dwg_version(dwg_data)
    assert "SECTION" in body["dxf_text"]
