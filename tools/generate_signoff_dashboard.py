"""Regenerate docs/SIGNOFF_DASHBOARD.md (Phase 15A).

Single generation path for the licensed-table sign-off dashboard:
everything is derived from calculation_engine/verification.py, the
same data the app's Verification screen and GET /meta/verification
read, so the doc, the app and the backend cannot drift apart.

Run from the repo root after any sign-off or review-date change:

    python tools/generate_signoff_dashboard.py
    python calculation_engine/export_verification_dart.py
"""

from __future__ import annotations

import sys
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from calculation_engine.verification import MODULES, verification_rows

OUT = Path(__file__).resolve().parent.parent / "docs" / "SIGNOFF_DASHBOARD.md"

BURN_DOWN = """\
1. **Rows 1-7 (IEC cable tables)** — unblocks the release gate; one licensed IEC 60364-5-52/-4-43 session.
2. **Row 11 (Egyptian Code edition)** — the code position behind every Egyptian claim; pair with rows 16/32 (fire code).
3. **Rows 18/24/47-49 (safety criteria)** — disconnection, TT, test limits: highest engineering-risk rows.
4. **Row 53 (BOQ rates)** — commercial risk; needs current supplier quotations, quick to close.
5. **Edition rows 12/17/31/38/52** — metadata-only, batch them.
6. **Remaining guidance rows** — module by module, any order.
"""

HOW_TO_SIGN = """\
1. Check the item against the licensed source; record edition,
   date and differences in `docs/TABLE_VERIFICATION.md` §4.
2. If engine data changes: update the table, re-run vectors +
   full tests, bump `ENGINE_VERSION`.
3. Flip the row in `calculation_engine/verification.py`
   (priority -> "signed" with the date), regenerate the Dart
   data (`calculation_engine/export_verification_dart.py`) and
   this dashboard (`tools/generate_signoff_dashboard.py`).
4. The in-app Verification screen and the release gate update
   automatically from the same data.
"""


def main() -> None:
    rows = verification_rows()
    total = len(rows)
    signed = [r for r in rows if r["status"] == "signed"]
    open_rows = [r for r in rows if r["status"] == "open"]
    blocking = [r for r in open_rows if r["priority"] == "blocking"]
    high = [r for r in open_rows if r["priority"] == "high"]
    pct = 100.0 * len(signed) / total if total else 0.0

    dated = sorted(
        (r for r in open_rows if r["review_by"]),
        key=lambda r: (r["review_by"], r["row"]),
    )
    by_date: dict[str, list[int]] = defaultdict(list)
    for r in dated:
        by_date[r["review_by"]].append(r["row"])

    lines: list[str] = []
    lines.append("# Sign-off Dashboard — Licensed-Table Gate (Phase 12)")
    lines.append("")
    lines.append("Generated from `calculation_engine/verification.py` (the same")
    lines.append("data the app's Verification screen and `GET /meta/verification`")
    lines.append("read). Regenerate after any sign-off or review-date change:")
    lines.append("`python tools/generate_signoff_dashboard.py` plus")
    lines.append("`python calculation_engine/export_verification_dart.py`.")
    lines.append("")
    lines.append("## Gate status")
    lines.append("")
    lines.append(
        f"- Rows: **{total}** total · **{len(signed)} signed** · "
        f"**{len(open_rows)} open** ({pct:.1f}% signed)")
    lines.append(
        f"- Release-blocking open (rows 1-10): **{len(blocking)}** — "
        "while > 0 every release stays labeled preliminary/educational")
    lines.append(f"- High-priority open: **{len(high)}**")
    lines.append(
        "- Signed: Elsewedy rows 39-46 (Mohamed, 2026-12-04). "
        "Manufacturer-data approval — Egyptian Code compliance is rows 11-12.")
    lines.append("")
    lines.append("- **Last reviewed** column: date Mohamed last reviewed the row")
    lines.append('  (Elsewedy rows 39-46 signed 2026-12-04; "—" = not yet reviewed).')
    lines.append("  Rows reviewed long ago should be re-checked before signing.")
    lines.append("- **Review by** column (Phase 15A): target date for Mohamed's")
    lines.append("  licensed-source check of each blocking/high row, following the")
    lines.append("  burn-down order below. Targets are planning dates only; a row")
    lines.append("  stays open until it is actually checked and signed.")
    lines.append("")
    lines.append("## Next review targets")
    lines.append("")
    lines.append("| Review by | Rows |")
    lines.append("|---|---|")
    for date in sorted(by_date):
        row_list = ", ".join(str(n) for n in by_date[date])
        lines.append(f"| {date} | {row_list} |")
    lines.append("")
    lines.append("## Suggested burn-down order")
    lines.append("")
    lines.append(BURN_DOWN)
    lines.append("## Per-module status")
    lines.append("")
    lines.append("| Module | Phase | Rows | Signed | Open | Blocking | High |")
    lines.append("|---|---|---|---|---|---|---|")
    for mid, (phase, label_en, _label_ar) in MODULES.items():
        mrows = [r for r in rows if r["module"] == mid]
        msigned = sum(1 for r in mrows if r["status"] == "signed")
        mblocking = sum(
            1 for r in mrows
            if r["status"] == "open" and r["priority"] == "blocking")
        mhigh = sum(
            1 for r in mrows
            if r["status"] == "open" and r["priority"] == "high")
        lines.append(
            f"| {label_en} | {phase} | {len(mrows)} | {msigned} | "
            f"{len(mrows) - msigned} | {mblocking} | {mhigh} |")
    lines.append("")
    lines.append("## Rows in detail")
    for mid, (phase, label_en, label_ar) in MODULES.items():
        mrows = [r for r in rows if r["module"] == mid]
        lines.append("")
        lines.append(f"### {label_en} — {label_ar} (Phase {phase})")
        lines.append("")
        lines.append(
            "| Row | Status | Priority | Item | Mohamed must check | "
            "Where | Last reviewed | Review by |")
        lines.append("|---|---|---|---|---|---|---|---|")
        for r in mrows:
            if r["status"] == "signed":
                status = f"signed {r['signed_date']}"
                last = r["signed_date"]
            else:
                status = "open"
                last = "—"
            review_by = r["review_by"] or "—"
            lines.append(
                f"| {r['row']} | {status} | {r['priority']} | "
                f"{r['title_en']} (§{r['section']}) | {r['check_en']} | "
                f"`{r['where']}` | {last} | {review_by} |")
    lines.append("")
    lines.append("## How to sign a row")
    lines.append("")
    lines.append(HOW_TO_SIGN)
    OUT.write_text("\n".join(lines), encoding="utf-8")
    print(f"wrote {OUT} ({total} rows, {len(dated)} dated)")


if __name__ == "__main__":
    main()
