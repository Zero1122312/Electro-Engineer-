"""Phase 10 AI Engineer API tests (FastAPI TestClient, no network)."""

import pytest

fastapi = pytest.importorskip("fastapi")
from fastapi.testclient import TestClient  # noqa: E402

from backend.app.main import app  # noqa: E402
from tests.test_ai_engineer import SAMPLE_TEXT  # noqa: E402

client = TestClient(app)


def test_health_engine_version():
    body = client.get("/health").json()
    assert body["engine_version"] == "1.13.1"


def test_parse_brief_endpoint():
    r = client.post("/ai/parse-brief", json={"inputs": {"text": SAMPLE_TEXT}})
    assert r.status_code == 200
    values = r.json()["values"]
    assert values["complete"] is True
    assert values["brief"]["socket_count"] == 6


def test_design_endpoint():
    r = client.post("/ai/design", json={"inputs": {"text": SAMPLE_TEXT}})
    assert r.status_code == 200
    body = r.json()
    assert body["ok"] is True
    assert body["values"]["incoming_in_a"] == 16.0
    assert body["values"]["result_count"] == 16


def test_codes_qa_endpoint():
    r = client.post("/ai/codes-qa", json={
        "inputs": {"question": "What RCD protection is required?"}})
    assert r.status_code == 200
    assert r.json()["values"]["answer_count"] >= 1


def test_project_qa_endpoint():
    design = client.post("/ai/design", json={"inputs": {"text": SAMPLE_TEXT}}).json()
    project = {
        "name": "sample",
        "calculations": [
            {"title": e["result_id"], "result": e}
            for e in design["values"]["results"]
        ],
    }
    r = client.post("/ai/project-qa", json={"inputs": {
        "question": "القاطع الرئيسي كام؟", "project": project}})
    assert r.status_code == 200
    assert r.json()["values"]["intent"] == "incomer"


def test_chat_rule_based_without_key(monkeypatch):
    monkeypatch.delenv("ELECTRO_AI_API_KEY", raising=False)
    r = client.post("/ai/chat", json={"inputs": {"question": SAMPLE_TEXT}})
    assert r.status_code == 200
    body = r.json()
    assert body["mode"] == "rule_based"
    assert body["guard"] is None
    assert "16" in body["answer"]


def test_chat_llm_guard_fallback(monkeypatch):
    """A mocked LLM inventing numbers must be replaced by the tool answer."""
    monkeypatch.setenv("ELECTRO_AI_API_KEY", "test-key")
    import backend.app.routers.ai as ai_router

    monkeypatch.setattr(
        ai_router, "_llm_chat",
        lambda q, tool: "The incomer is 999 A and total cost is 123456 EGP.")
    r = client.post("/ai/chat", json={"inputs": {"question": SAMPLE_TEXT}})
    assert r.status_code == 200
    body = r.json()
    assert body["mode"] == "rule_based"
    assert body["guard"]["disallowed_numbers"]
    assert "999" not in body["answer"]


def test_chat_llm_clean_answer_passes(monkeypatch):
    monkeypatch.setenv("ELECTRO_AI_API_KEY", "test-key")
    import backend.app.routers.ai as ai_router

    monkeypatch.setattr(
        ai_router, "_llm_chat",
        lambda q, tool: "The incoming breaker is 16 A (R8_panel_design).")
    r = client.post("/ai/chat", json={"inputs": {"question": SAMPLE_TEXT}})
    assert r.status_code == 200
    body = r.json()
    assert body["mode"] == "llm"
    assert body["guard"]["ok"] is True


def test_chat_requires_question():
    r = client.post("/ai/chat", json={"inputs": {}})
    assert r.status_code == 422


def test_calculations_run_ai():
    r = client.post("/calculations/run", json={
        "calculator": "ai_number_guard",
        "inputs": {
            "text": "Incomer 16 A. Demand 9.9 kW.",
            "tool_outputs": [{"values": {"incoming_in_a": 16}}],
        },
    })
    assert r.status_code == 200
    assert r.json()["values"]["disallowed_count"] == 1
