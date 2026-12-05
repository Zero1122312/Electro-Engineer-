"""Phase 12 — backend launch tests: structured logging middleware,
verification endpoint, calculation dispatch."""

import logging

import pytest

pytest.importorskip("fastapi")
pytest.importorskip("httpx")

from fastapi.testclient import TestClient  # noqa: E402

from backend.app.main import _JsonLogFormatter, app  # noqa: E402

client = TestClient(app)


def test_health_has_request_id_header():
    r = client.get("/health")
    assert r.status_code == 200
    assert r.headers.get("x-request-id")
    assert r.json()["engine_version"] == "1.13.1"


def test_request_id_echoed_when_supplied():
    r = client.get("/health", headers={"x-request-id": "test-123"})
    assert r.headers["x-request-id"] == "test-123"


def test_verification_endpoint():
    r = client.get("/meta/verification")
    assert r.status_code == 200
    body = r.json()
    assert body["calculator"] == "verification_status"
    assert body["values"]["total_rows"] == 61
    assert body["values"]["signed_rows"] == 8
    assert body["values"]["blocking_open"] == 10
    assert body["ok"] is False


def test_verification_endpoint_module_filter():
    r = client.get("/meta/verification", params={"module": "elsewedy"})
    assert r.status_code == 200
    assert r.json()["values"]["signed_pct"] == 100.0
    assert r.json()["ok"] is True


def test_verification_via_calculations_run():
    r = client.post("/calculations/run", json={
        "calculator": "verification_status",
        "inputs": {"module": "cables"},
    })
    assert r.status_code == 200
    assert r.json()["values"]["total_rows"] == 10


def test_json_log_formatter_shape():
    import json

    record = logging.LogRecord(
        name="electro_engineer", level=logging.INFO, pathname="",
        lineno=0, msg="hello %s", args=("world",), exc_info=None)
    record.request_id = "abc123"
    out = json.loads(_JsonLogFormatter().format(record))
    assert out["level"] == "INFO"
    assert out["msg"] == "hello world"
    assert out["request_id"] == "abc123"
    assert out["ts"]
