"""Calculation result container for the Electro Engineer calculation engine.

Every calculator returns a :class:`CalculationResult` so that results can be
stored, audited and mirrored (e.g. by the Dart implementation) together with
their inputs, worked steps, assumptions, warnings and references, as required
by the project blueprint (Section 6, Engineering Calculation Engine).
"""

from __future__ import annotations

import copy
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Any

ENGINE_VERSION = "1.15.0"


def add_warning(warnings: list[str], warning_codes: list[str],
                code: str, text: str) -> None:
    """Append a warning text together with its stable parity code.

    Core calculators (Phase 15C) build both lists side by side so the
    Dart mirror and the shared reference vectors can assert identical
    ``warn_*`` code sequences, not just identical numbers.
    """
    warnings.append(text)
    warning_codes.append(code)


def _utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


@dataclass
class CalculationResult:
    """Structured outcome of one engineering calculation.

    Attributes:
        calculator: Name of the calculator that produced the result
            (e.g. ``"size_cable"``).
        inputs: The validated inputs actually used. Keys carry their units
            (e.g. ``length_m``, ``current_a``).
        values: The computed outputs. Keys carry their units where applicable.
        steps: Human-readable worked equations with numbers substituted.
        assumptions: Engineering assumptions behind the result.
        warnings: Non-fatal engineering warnings (limits exceeded, guidance
            ranges, typical-data disclaimers, ...).
        warning_codes: Stable machine-readable codes parallel to
            ``warnings`` (Phase 15C parity layer). The Dart mirror emits
            the same ``warn_*`` keys, and the shared reference vectors
            assert code-for-code equality between the two engines.
            Calculators that have not been migrated yet leave this empty;
            see docs/PARITY.md for the covered set.
        references: Standards / method references for the calculation.
        clause_refs: Codes Library clause references linked to this
            calculator (Phase 2); each entry is a dict with ``clause_id``,
            ``standard_id``, ``ref_label`` and ``topic``.
        ok: ``True`` when the calculation completed and all engineering
            checks passed; ``False`` when a check failed (the result still
            carries the computed values and explanatory warnings).
        engine_version: Version of the calculation engine.
        created_at: ISO-8601 UTC timestamp of when the result was produced.
    """

    calculator: str
    inputs: dict[str, Any]
    values: dict[str, Any]
    steps: list[str] = field(default_factory=list)
    assumptions: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)
    warning_codes: list[str] = field(default_factory=list)
    references: list[str] = field(default_factory=list)
    clause_refs: list[dict[str, Any]] = field(default_factory=list)
    ok: bool = True
    engine_version: str = ENGINE_VERSION
    created_at: str = field(default_factory=_utc_now_iso)

    def to_dict(self) -> dict[str, Any]:
        """Return a JSON-serialisable dictionary copy of this result."""
        return {
            "calculator": self.calculator,
            "inputs": copy.deepcopy(self.inputs),
            "values": copy.deepcopy(self.values),
            "steps": list(self.steps),
            "assumptions": list(self.assumptions),
            "warnings": list(self.warnings),
            "warning_codes": list(self.warning_codes),
            "references": list(self.references),
            "clause_refs": copy.deepcopy(self.clause_refs),
            "ok": self.ok,
            "engine_version": self.engine_version,
            "created_at": self.created_at,
        }
