"""AI Engineer API (Phase 10): rule-based design assistant + optional LLM.

Endpoints delegate to ``calculation_engine.ai_engineer`` — the
deterministic layer that only ever reports numbers produced by the
engine's calculators or copied from the Codes Library.

``POST /ai/chat`` is the conversational wrapper. It always runs the
rule-based ``ai_answer`` tool first. When an LLM API key is configured
(``ELECTRO_AI_API_KEY``, optional ``ELECTRO_AI_BASE_URL`` /
``ELECTRO_AI_MODEL``), the tool output is handed to the model with a
strict "answer only from this data" prompt, and the reply passes the
number guard: every number in the reply must appear in the tool
output, otherwise the offending sentences are stripped (and if nothing
usable remains, the deterministic answer is returned instead). Without
a key — or on any LLM error — the deterministic answer is returned
with ``mode: "rule_based"``.
"""

from __future__ import annotations

import json
import os
import urllib.error
import urllib.request
from typing import Any

from fastapi import APIRouter, HTTPException

from calculation_engine import (
    ValidationError,
    ai_answer,
    codes_qa,
    design_package,
    guard_llm_answer,
    parse_brief_text,
    project_qa,
)

from ..schemas import AiRequest

router = APIRouter(prefix="/ai", tags=["ai"])

_SYSTEM_PROMPT = (
    "You are the Electro Engineer design assistant. Answer ONLY from "
    "the tool output JSON provided by the user. Never introduce any "
    "number, size, rating or value that is not present in the tool "
    "output. Cite result ids (e.g. R8_panel_design) and clause "
    "references exactly as given. If the tool output asks follow-up "
    "questions, ask them. Reply in the same language as the user's "
    "question (Arabic questions get Arabic answers, Egyptian dialect "
    "is welcome). Keep the answer concise and structured."
)


def _run(fn, inputs: dict[str, Any]) -> dict[str, Any]:
    try:
        result = fn(**inputs)
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message, "code": exc.code},
        ) from exc
    except TypeError as exc:  # unknown / missing input keys
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    return result.to_dict()


@router.post("/parse-brief")
def ai_parse_brief(payload: AiRequest) -> dict[str, Any]:
    """Rule-based AR/EN brief parser: structured brief + missing fields."""
    return _run(parse_brief_text, payload.inputs)


@router.post("/design")
def ai_design(payload: AiRequest) -> dict[str, Any]:
    """Full design package from a brief dict or free text."""
    return _run(design_package, payload.inputs)


@router.post("/codes-qa")
def ai_codes_qa(payload: AiRequest) -> dict[str, Any]:
    """Codes Library Q&A with citations (library text only)."""
    return _run(codes_qa, payload.inputs)


@router.post("/project-qa")
def ai_project_qa(payload: AiRequest) -> dict[str, Any]:
    """Deterministic Q&A over a saved project's stored results."""
    return _run(project_qa, payload.inputs)


def _llm_chat(question: str, tool: dict[str, Any]) -> str:
    """One chat-completions call via stdlib HTTP. Raises on any failure."""
    api_key = os.environ["ELECTRO_AI_API_KEY"]
    base_url = os.environ.get("ELECTRO_AI_BASE_URL", "https://api.openai.com/v1")
    model = os.environ.get("ELECTRO_AI_MODEL", "gpt-4o-mini")
    tool_json = json.dumps(tool, ensure_ascii=False)[:15000]
    body = json.dumps({
        "model": model,
        "messages": [
            {"role": "system", "content": _SYSTEM_PROMPT},
            {"role": "user", "content": (
                f"Question: {question}\n\nTool output JSON:\n{tool_json}")},
        ],
        "temperature": 0,
    }).encode("utf-8")
    request = urllib.request.Request(
        base_url.rstrip("/") + "/chat/completions",
        data=body,
        headers={
            "Content-Type": "application/json",
            "Authorization": f"Bearer {api_key}",
        },
        method="POST",
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        payload = json.loads(response.read().decode("utf-8"))
    return str(payload["choices"][0]["message"]["content"])


@router.post("/chat")
def ai_chat(payload: AiRequest) -> dict[str, Any]:
    """Conversational assistant: tools first, guarded LLM phrasing second."""
    inputs = payload.inputs
    question = inputs.get("question") or inputs.get("text") or ""
    if not str(question).strip():
        raise HTTPException(
            status_code=422,
            detail={"field": "question", "message": "question is required"},
        )
    try:
        tool_result = ai_answer(
            question=str(question), project=inputs.get("project"))
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message, "code": exc.code},
        ) from exc
    tool = tool_result.to_dict()
    language = tool["values"].get("language", "en")
    deterministic = tool["values"].get(
        "answer_ar" if language == "ar" else "answer_en", "")

    if not os.environ.get("ELECTRO_AI_API_KEY"):
        return {
            "answer": deterministic,
            "mode": "rule_based",
            "language": language,
            "guard": None,
            "tool": tool,
        }
    try:
        llm_text = _llm_chat(str(question), tool)
    except (urllib.error.URLError, KeyError, ValueError, TimeoutError) as exc:
        return {
            "answer": deterministic,
            "mode": "rule_based",
            "language": language,
            "guard": None,
            "note": f"LLM unavailable ({type(exc).__name__}); rule-based answer used.",
            "tool": tool,
        }
    guard = guard_llm_answer(llm_text, [tool])
    if guard["usable"]:
        return {
            "answer": guard["cleaned_text"],
            "mode": "llm",
            "language": language,
            "guard": guard,
            "tool": tool,
        }
    return {
        "answer": deterministic,
        "mode": "rule_based",
        "language": language,
        "guard": guard,
        "note": "LLM answer contained numbers not present in tool "
                "outputs; deterministic answer used instead.",
        "tool": tool,
    }
