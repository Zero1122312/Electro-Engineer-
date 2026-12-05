"""DWG support (Phase 16): DWG header detection + DWG -> DXF conversion.

DWG is Autodesk's binary CAD format; the app imports DXF natively
(:func:`calculation_engine.drawing.drawing_dxf_import`), so a DWG
upload is first converted to ASCII DXF with the external LibreDWG
``dwg2dxf`` tool and then fed through the normal DXF import path.

This module is a conversion utility, not a calculator: it returns
plain values (no :class:`CalculationResult`) and is deliberately not
registered in the ``/calculations/run`` dispatch. Errors raise
:class:`ValidationError` with stable machine-readable codes so the
API can surface them as HTTP 422 exactly like calculator errors:

- ``dwg_invalid`` — the bytes are not a DWG file (no AC10xx header).
- ``dwg_too_large`` — the upload exceeds :data:`MAX_DWG_BYTES`.
- ``dwg_converter_unavailable`` — ``dwg2dxf`` is not installed on
  this host; the caller should ask the user to save/export DXF from
  their CAD program instead.
- ``dwg_conversion_failed`` — ``dwg2dxf`` ran but failed, timed out
  or produced no DXF output.

Version detection reads the 6-byte ASCII magic at the start of every
DWG file (``AC1015`` = R2000, ``AC1018`` = R2004, ``AC1021`` =
R2007, ``AC1024`` = R2010, ``AC1027`` = R2013, ``AC1032`` = R2018,
plus the older AC100x releases). LibreDWG reads R13-R2018 with
varying fidelity; conversion is best-effort and the DXF import
assumptions (LINE/LWPOLYLINE/CIRCLE/TEXT/ARC subset) still apply.
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import tempfile

from .validation import ValidationError

# DWG magic (first 6 bytes) -> AutoCAD release label.
DWG_RELEASES = {
    "AC1002": "R2.6",
    "AC1003": "R2.6",
    "AC1004": "R9",
    "AC1006": "R10",
    "AC1009": "R11/R12",
    "AC1012": "R13",
    "AC1014": "R14",
    "AC1015": "R2000",
    "AC1018": "R2004",
    "AC1021": "R2007",
    "AC1024": "R2010",
    "AC1027": "R2013",
    "AC1032": "R2018",
}

_MAGIC_RE = re.compile(r"^AC\d{4}$")

MAX_DWG_BYTES = 50 * 1024 * 1024  # 50 MiB upload cap
CONVERT_TIMEOUT_S = 60

CONVERTER_NAME = "dwg2dxf"


def dwg_version(data: bytes) -> str | None:
    """Return the DWG version label for ``data``'s header, or None.

    Known magics return ``"AC1015 (R2000)"`` style labels; an
    unrecognised but well-formed ``AC####`` magic returns the magic
    itself; anything else (empty, too short, non-DWG bytes) returns
    ``None``.
    """
    if not data or len(data) < 6:
        return None
    try:
        magic = data[:6].decode("ascii")
    except UnicodeDecodeError:
        return None
    if not _MAGIC_RE.match(magic):
        return None
    release = DWG_RELEASES.get(magic)
    if release is None:
        return magic
    return f"{magic} ({release})"


def dwg_converter_available() -> bool:
    """True when the LibreDWG ``dwg2dxf`` executable is on PATH."""
    return shutil.which(CONVERTER_NAME) is not None


def convert_dwg_to_dxf(data: bytes) -> str:
    """Convert DWG ``data`` to ASCII DXF text via LibreDWG ``dwg2dxf``.

    Raises :class:`ValidationError` (see module docstring for codes)
    when the data is not a DWG file, is too large, the converter is
    missing, or the conversion fails / times out.
    """
    if not data:
        raise ValidationError(
            "data", "DWG data is empty", code="dwg_invalid")
    if len(data) > MAX_DWG_BYTES:
        raise ValidationError(
            "data",
            f"DWG file is {len(data)} bytes; the limit is "
            f"{MAX_DWG_BYTES} bytes",
            code="dwg_too_large")
    if dwg_version(data) is None:
        raise ValidationError(
            "data",
            "not a DWG file (missing AC10xx header); save the drawing "
            "as DWG or DXF from your CAD program and try again",
            code="dwg_invalid")
    converter = shutil.which(CONVERTER_NAME)
    if converter is None:
        raise ValidationError(
            "dwg",
            "DWG conversion is unavailable on this server "
            "(LibreDWG dwg2dxf is not installed); export the drawing "
            "as DXF from your CAD program and import the DXF instead",
            code="dwg_converter_unavailable")

    with tempfile.TemporaryDirectory(prefix="electro-dwg-") as tmpdir:
        src_path = os.path.join(tmpdir, "input.dwg")
        out_path = os.path.join(tmpdir, "input.dxf")
        with open(src_path, "wb") as fh:
            fh.write(data)
        try:
            proc = subprocess.run(
                [converter, "-o", out_path, src_path],
                capture_output=True,
                timeout=CONVERT_TIMEOUT_S,
                check=False,
            )
        except subprocess.TimeoutExpired as exc:
            raise ValidationError(
                "dwg",
                f"DWG conversion timed out after {CONVERT_TIMEOUT_S} s; "
                "try a smaller drawing or export DXF from CAD",
                code="dwg_conversion_failed") from exc
        except OSError as exc:
            raise ValidationError(
                "dwg",
                f"could not run the DWG converter: {exc}",
                code="dwg_conversion_failed") from exc
        if proc.returncode != 0 or not os.path.exists(out_path):
            detail = proc.stderr.decode("utf-8", errors="replace").strip()
            detail = detail.splitlines()[-1] if detail else ""
            message = "DWG conversion failed"
            if detail:
                message = f"{message}: {detail[:300]}"
            raise ValidationError(
                "dwg", message, code="dwg_conversion_failed")
        with open(out_path, "rb") as fh:
            dxf_bytes = fh.read()
    if not dxf_bytes:
        raise ValidationError(
            "dwg", "DWG conversion produced an empty DXF file",
            code="dwg_conversion_failed")
    return dxf_bytes.decode("utf-8", errors="replace")
