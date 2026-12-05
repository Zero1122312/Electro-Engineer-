"""Generate the Philips (Signify) seed module from researched data.

Run:  python -m calculation_engine.generate_philips_seed
Reads calculation_engine/photometry_data/philips/philips_models.json
plus the manufacturer IES files beside it (researched 2026-12-05;
see docs/PHILIPS_SOURCES.md for per-model verification) and writes
calculation_engine/philips_seed.py. Every catalog number traces to
the model's Signify source_url; manufacturer photometry is the
parsed IES file (candela rounded to 4 decimals for seed size);
analytic entries fit a cosine-power distribution to the published
beam spread (half intensity at beam/2) and are flagged
``published_specs``. SHRmax is not published by Signify for these
models, so category guidance defaults are used and noted as such.
"""

from __future__ import annotations

import json
import math
from pathlib import Path

from .photometry import parse_ies

BASE = Path(__file__).resolve().parent / "photometry_data" / "philips"
TARGET = Path(__file__).resolve().parent / "philips_seed.py"

_SHR_DEFAULTS = {
    "downlight": 1.5,
    "panel": 1.5,
    "batten": 1.5,
    "highbay": 1.2,
    "floodlight": 1.2,
    "street": 1.5,
    "spot": 1.0,
    "track": 1.0,
}

_TYPE_MAP = {"floodlight": "flood"}


def _rounded_photometry(model: dict) -> dict:
    filename = Path(model["photometry"]["file"]).name
    text = (BASE / filename).read_text(encoding="utf-8", errors="replace")
    photo = parse_ies(text, source_file=filename)
    photo["cct_k"] = float(model["cct_k"])
    photo["cri"] = float(model["cri"])
    photo["vertical_angles_deg"] = [round(v, 4) for v in photo["vertical_angles_deg"]]
    photo["horizontal_angles_deg"] = [round(v, 4) for v in photo["horizontal_angles_deg"]]
    photo["candela_cd"] = [[round(v, 4) for v in row] for row in photo["candela_cd"]]
    photo.pop("keywords", None)
    return photo


def _entry(model: dict) -> str:
    slug = model["slug"]
    prefix = "Signify " if slug.startswith("signify-") else "Philips "
    name_en = model["name_en"]
    if not name_en.startswith(("Philips", "Signify")):
        name_en = prefix + name_en
    photometry = model["photometry"]
    is_file = photometry["kind"] == "manufacturer_file"
    status = "manufacturer_file" if is_file else "published_specs"
    beam = model["beam_deg"] or 0.0
    if is_file:
        photo = _rounded_photometry(model)
        table_expr = f"_mfr_table(_PHOTO_{slug.replace('-', '_').upper()})"
        photo_expr = f"_PHOTO_{slug.replace('-', '_').upper()}"
        photo_note = (
            f"Manufacturer IES photometry ({Path(photometry['file']).name}) "
            "from Signify's public photometric API."
        )
        photo_note_ar = "بيانات ضوئية من ملف IES الخاص بالمصنع (Signify)."
    else:
        photo = None
        table_expr = f"_analytic_table({beam!r})"
        photo_expr = "None"
        photo_note = (
            f"Analytic distribution fitted to the published {beam:g}° beam "
            "spread — import the manufacturer IES/LDT file for certified results."
        )
        photo_note_ar = (
            f"توزيع تحليلي مبني على زاوية الشعاع المنشورة {beam:g}° — "
            "استورد ملف IES/LDT المصنع لنتائج معتمدة."
        )
    spread_note = model.get("beam_spread_note") or ""
    note_en = (
        f"{model['family']} · Signify 12NC {model['signify_12nc']}. "
        f"{photo_note} "
        + (f"{spread_note} " if spread_note else "")
        + "SHRmax is not published by Signify for this model; the "
        "category guidance default is used."
    )
    note_ar = (
        f"{model['family']} · رقم Signify {model['signify_12nc']}. "
        f"{photo_note_ar} "
        "SHRmax غير منشور من Signify لهذا الموديل؛ تُستخدم قيمة إرشادية حسب الفئة."
    )
    lines = []
    if photo is not None:
        lines.append(f"_PHOTO_{slug.replace('-', '_').upper()} = {photo!r}")
        lines.append("")
    lines += [
        "    Luminaire(",
        f"        id={slug!r},",
        f"        name_en={name_en!r},",
        f"        name_ar={model['name_ar']!r},",
        f"        luminaire_type={_TYPE_MAP.get(model['category'], model['category'])!r},",
        f"        lumens={float(model['lumens'])!r},",
        f"        watts={float(model['watts'])!r},",
        f"        cct_k={float(model['cct_k'])!r},",
        f"        cri={float(model['cri'])!r},",
        f"        distribution={'manufacturer_file' if is_file else 'custom_table'!r},",
        f"        intensity_table={table_expr},",
        f"        length_mm={float(model['length_mm'])!r},",
        f"        width_mm={float(model['width_mm'])!r},",
        f"        height_mm={float(model['height_mm'])!r},",
        f"        mounting={model['mounting']!r},",
        f"        shr_max={_SHR_DEFAULTS[model['category']]!r},",
        f"        verification_status={status!r},",
        "        custom=False,",
        f"        note_en={note_en!r},",
        f"        note_ar={note_ar!r},",
        f"        photometry={photo_expr},",
        "        brand='philips',",
        f"        source_url={model['source_url']!r},",
        f"        beam_angle_deg={float(beam)!r},",
        f"        ip_rating={model['ip_rating']!r},",
        f"        cct_options_k={tuple(float(v) for v in model['cct_options'])!r},",
        f"        ugr_rating={float(model['ugr_rating'] or 0.0)!r},",
        "    ),",
    ]
    return "\n".join(lines)


def main() -> None:
    data = json.loads((BASE / "philips_models.json").read_text(encoding="utf-8"))
    models = data["models"]
    header = '''"""Philips (Signify) seed luminaires — GENERATED, do not edit.

Generated by calculation_engine/generate_philips_seed.py from
calculation_engine/photometry_data/philips/philips_models.json and
the manufacturer IES files beside it. Sources and verification
notes: docs/PHILIPS_SOURCES.md (all values retrieved from Signify
public datasheets/product pages on 2026-12-05; efficacy computed
as lumens/watts; CRI ">80" recorded as 80).

Photometry: 15 models carry the manufacturer IES file
(verification_status="manufacturer_file"); 3 carry an analytic
cosine-power distribution fitted to the published beam spread
(verification_status="published_specs" — import the manufacturer
IES/LDT for certified results). SHRmax is not published by Signify
for these models; category guidance defaults are used.
"""

from __future__ import annotations

import math

from .luminaires import (
    Luminaire,
    _cosine_power,
    _table_from_shape,
    photometry_average_table,
)


def _analytic_table(beam_deg: float):
    """Cosine-power table with half intensity at beam_deg/2."""
    half = math.radians(beam_deg / 2.0)
    exponent = math.log(0.5) / math.log(math.cos(half))
    return _table_from_shape(_cosine_power(exponent))


def _mfr_table(photometry: dict):
    return photometry_average_table(photometry, photometry["total_flux_lm"])


'''
    body = "\n".join(_entry(m) for m in models)
    # Photometry dict literals must precede the list; _entry emits them
    # inline before each Luminaire(, so split them out.
    photo_blocks: list[str] = []
    entries: list[str] = []
    for block in body.split("\n"):
        entries.append(block)
    # Rebuild properly: entries already contain _PHOTO assignments at
    # list level, which is invalid inside a list literal. Emit photo
    # dicts first, then the list.
    photo_blocks = []
    entry_blocks = []
    for model in models:
        text = _entry(model)
        if text.startswith("_PHOTO_"):
            photo_part, entry_part = text.split("\n\n", 1)
            photo_blocks.append(photo_part)
            entry_blocks.append(entry_part)
        else:
            entry_blocks.append(text)
    out = header + "\n\n".join(photo_blocks) + "\n\n\nPHILIPS_LUMINAIRES: list[Luminaire] = [\n" + "\n".join(entry_blocks) + "\n]\n"
    TARGET.write_text(out, encoding="utf-8")
    print(f"Wrote {TARGET} with {len(models)} Philips models")


if __name__ == "__main__":
    main()
