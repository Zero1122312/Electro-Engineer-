"""Independent photometry reference validation (Phase 15C, WS2).

Every expected value here is derived *outside* the engine's code
paths: closed-form inverse-square / cosine law arithmetic, the
isotropic-source flux integral 4*pi*I, CIE 117 Guth coefficients
transcribed from the published formula, and lumen-method arithmetic
with UF table values transcribed into the test. The tests therefore
check the engine against physics, not against itself.

Limit (stated plainly): no DIALux licence or manufacturer-software
output is available in this environment, so no case here compares
against DIALux. The references are analytic; a DIALux cross-check
remains open work for the licensed-code sign-off (rows 20-23).
"""

import math

import pytest

from calculation_engine import lumen_method, ugr_calculation
from calculation_engine.lighting_design import point_illuminance_direct
from calculation_engine.luminaires import Luminaire, photometry_flux
from calculation_engine.photometry import parse_ies

# Isotropic downward hemisphere source: I(theta) = I0 for theta <= 90.
# Flux into the hemisphere = 2*pi*I0, so for 1000 lm, I0 = 1000/(2*pi).
I0 = 1000.0 / (2.0 * math.pi)  # 159.1549 cd
ISO_TABLE = tuple((float(a), I0) for a in range(0, 91, 5))  # cd per klm


def _iso_luminaire(lumens=1000.0):
    return Luminaire(
        id="ref-iso", name_en="Reference isotropic", name_ar="مرجع",
        luminaire_type="panel", lumens=lumens, watts=10.0, cct_k=4000,
        cri=80, distribution="custom_table",
        intensity_table=ISO_TABLE, length_mm=600, width_mm=600,
        verification_status="user_defined", custom=True)


# ----------------------------------------------------------------------
# Point illuminance: E = I(theta) * cos^3(theta) / h^2  (inverse-square
# law with the cosine incidence factor folded in).
# ----------------------------------------------------------------------

def test_point_directly_below_inverse_square():
    # Directly below: theta=0, E = I0 / h^2 = 159.1549 / 9 = 17.684 lx.
    e = point_illuminance_direct(_iso_luminaire(), [(0.0, 0.0)], 0.0, 0.0, 3.0)
    assert e == pytest.approx(I0 / 9.0, rel=1e-9)
    assert e == pytest.approx(17.6839, abs=1e-3)


def test_point_off_axis_cosine_cubed():
    # Point at horizontal distance h from the luminaire: theta = 45 deg,
    # E = I0 * cos^3(45) / h^2. cos^3(45) = (sqrt(2)/2)^3 = 0.353553.
    e = point_illuminance_direct(_iso_luminaire(), [(0.0, 0.0)], 3.0, 0.0, 3.0)
    expected = I0 * (math.sqrt(2) / 2) ** 3 / 9.0
    assert e == pytest.approx(expected, rel=1e-9)
    assert e == pytest.approx(6.2521, abs=1e-3)


def test_point_inverse_square_ratio():
    # Doubling the mounting height quarters the on-axis illuminance.
    lum = _iso_luminaire()
    e3 = point_illuminance_direct(lum, [(0.0, 0.0)], 0.0, 0.0, 3.0)
    e6 = point_illuminance_direct(lum, [(0.0, 0.0)], 0.0, 0.0, 6.0)
    assert e6 == pytest.approx(e3 / 4.0, rel=1e-12)


def test_point_superposition_two_luminaires():
    # Illuminance superposes linearly: two sources at (+/-1.5, 0),
    # point at origin, h=3: each contributes I0*cos^3(theta)/h^2 with
    # tan(theta)=1.5/3=0.5 -> cos = 1/sqrt(1.25), cos^3 = 0.715542.
    cos_t = 1.0 / math.sqrt(1.25)
    expected = 2 * I0 * cos_t**3 / 9.0
    e = point_illuminance_direct(
        _iso_luminaire(), [(-1.5, 0.0), (1.5, 0.0)], 0.0, 0.0, 3.0)
    assert e == pytest.approx(expected, rel=1e-9)


def test_point_maintenance_factor_scales():
    lum = _iso_luminaire()
    e1 = point_illuminance_direct(lum, [(0.0, 0.0)], 1.0, 1.0, 2.5, 1.0)
    e08 = point_illuminance_direct(lum, [(0.0, 0.0)], 1.0, 1.0, 2.5, 0.8)
    assert e08 == pytest.approx(0.8 * e1, rel=1e-12)


# ----------------------------------------------------------------------
# Flux integration: an isotropic 100 cd source radiates 4*pi*100 lm.
# ----------------------------------------------------------------------

def _isotropic_ies(candela=100.0):
    gammas = list(range(0, 181, 5))
    lines = [
        "IESNA:LM-63-1995",
        "[TEST] isotropic reference",
        "TILT=NONE",
        # lamps, lumens/lamp (-1 = absolute), multiplier, n_vert,
        # n_horiz, photometric type 1 (C), units 2 (m), w, l, h
        f"1 -1 1.0 {len(gammas)} 1 1 2 0.6 0.6 0.1",
        "1.0 1.0 10.0",
        " ".join(str(g) for g in gammas),
        "0",
        " ".join(str(candela) for _ in gammas),
    ]
    return "\n".join(lines)


def test_isotropic_ies_flux_is_4pi_i():
    photo = parse_ies(_isotropic_ies(100.0))
    down, up, total = photometry_flux(photo)
    # Analytic: total = 4*pi*100 = 1256.637 lm; hemispheres split evenly.
    assert total == pytest.approx(4 * math.pi * 100, rel=0.01)
    assert down == pytest.approx(2 * math.pi * 100, rel=0.01)
    assert up == pytest.approx(2 * math.pi * 100, rel=0.01)


def test_cosine_source_flux_is_pi_i0():
    # Lambertian (cosine) emitter I(theta)=I0*cos(theta), theta<=90:
    # flux = pi*I0. With I0 = 318.31 cd -> 1000 lm.
    i0 = 1000.0 / math.pi
    gammas = list(range(0, 181, 5))
    candela = [i0 * math.cos(math.radians(g)) if g <= 90 else 0.0
               for g in gammas]
    lines = [
        "IESNA:LM-63-1995", "[TEST] cosine reference", "TILT=NONE",
        f"1 -1 1.0 {len(gammas)} 1 1 2 0.6 0.6 0.1",
        "1.0 1.0 10.0",
        " ".join(str(g) for g in gammas),
        "0",
        " ".join(f"{c:.4f}" for c in candela),
    ]
    photo = parse_ies("\n".join(lines))
    down, up, total = photometry_flux(photo)
    assert total == pytest.approx(math.pi * i0, rel=0.01)
    assert up == pytest.approx(0.0, abs=1.0)


# ----------------------------------------------------------------------
# Lumen method cross-check (UF values transcribed from the standard
# 70/50/20 table: K=0.8 -> 0.46, K=1.0 -> 0.52).
# ----------------------------------------------------------------------

def test_lumen_method_hand_case():
    # Room 5x3 m, ceiling 3.0, workplane 0.75 -> hm = 2.25 m.
    # K = A/(hm*(L+W)) = 15/(2.25*8) = 0.83333.
    # UF = 0.46 + (0.52-0.46)*(0.83333-0.8)/(1.0-0.8) = 0.47.
    # N = E*A/(Phi*UF*MF) = 500*15/(4000*0.47*0.8) = 4.986 -> 5.
    # Grid: cols = ceil(sqrt(5*5/3)) = 3, rows = ceil(5/3) = 2 -> 6.
    # Achieved E = 6*4000*0.47*0.8/15 = 601.6 lx.
    r = lumen_method(
        length_m=5, width_m=3, ceiling_height_m=3.0,
        working_plane_height_m=0.75, target_lux=500,
        luminaire_lumens=4000, luminaire_watts=36,
        maintenance_factor=0.8, reflectance_set="70/50/20", shr_max=1.5)
    assert r.values["room_index_k"] == pytest.approx(15 / 18, rel=1e-9)
    assert r.values["uf"] == pytest.approx(0.47, rel=1e-9)
    assert r.values["n_exact"] == pytest.approx(7500 / 1504, rel=1e-9)
    assert r.values["n_required"] == 5
    assert r.values["n_installed"] == 6
    assert r.values["achieved_lux"] == pytest.approx(601.6, rel=1e-9)


# ----------------------------------------------------------------------
# UGR (CIE 117): hand computation with the published Guth formula.
#   p = exp(a*sigma + b*sigma^2),
#   a = (35.2 - 0.31889*tau - 1.22*exp(-2*tau/9)) * 1e-3,
#   b = (21 + 0.26667*tau - 0.002963*tau^2) * 1e-5.
# Geometry: room 6x4 m, ceiling 3.0 m, eye 1.2 m -> dz = 1.8 m.
# One isotropic luminaire (1000 lm, I0 = 159.155 cd) at (4, 2);
# observer at (1, 2) looking +x (view 0 deg). Forward = 3 m,
# lateral = 0 -> tau = 0. d = sqrt(3^2 + 1.8^2) = 3.4986 m.
# sigma = acos(forward/d) = acos(3/3.4986) = 30.96 deg.
# gamma (from downward vertical) = atan2(3, 1.8) = 59.04 deg.
# Luminous area A = 0.36 m2 (600x600). A_proj = A*cos(gamma) = 0.1852.
# L = I*MF/A_proj with MF=0.8: 159.155*0.8/0.1852 = 687.6 cd/m2.
# omega = A_proj/d^2 = 0.01513 sr.
# p(sigma=30.96, tau=0): a = (35.2 - 1.22)*1e-3 = 0.03398,
#   b = 21e-5 = 0.00021; p = exp(0.03398*30.96 + 0.00021*30.96^2)
#   = exp(1.2533) = 3.502.
# Lb uses the engine-reported Eavg (flux balance is cross-checked by
# the lumen test above): Lb = rho_avg*Eavg/pi. For 70/50/20 in this
# room rho_avg is taken from the engine's uf breakdown via the
# reported background luminance; the CIE summation itself is what is
# independently recomputed here.
# ----------------------------------------------------------------------

def _guth_p(sigma_deg, tau_deg):
    a = (35.2 - 0.31889 * tau_deg - 1.22 * math.exp(-2.0 * tau_deg / 9.0)) * 1e-3
    b = (21.0 + 0.26667 * tau_deg - 0.002963 * tau_deg * tau_deg) * 1e-5
    return max(1.0, math.exp(a * sigma_deg + b * sigma_deg * sigma_deg))


def test_ugr_hand_computed_single_luminaire():
    lum = _iso_luminaire()
    r = ugr_calculation(
        length_m=6, width_m=4, ceiling_height_m=3.0,
        working_plane_height_m=0.75, luminaire=lum,
        positions=[(4.0, 2.0)], observers=[(1.0, 2.0, 0.0)],
        maintenance_factor=0.8, reflectance_set="70/50/20")
    lb = r.values["background_luminance_cd_m2"]
    dz = 1.8
    forward = 3.0
    d = math.sqrt(forward**2 + dz**2)
    sigma = math.degrees(math.acos(forward / d))
    gamma = math.degrees(math.atan2(forward, dz))
    a_proj = 0.36 * math.cos(math.radians(gamma))
    lum_cd_m2 = I0 * 0.8 / a_proj
    omega = a_proj / (d * d)
    p = _guth_p(sigma, 0.0)
    total = lum_cd_m2**2 * omega / (p * p)
    ugr_hand = 8.0 * math.log10(0.25 / lb * total)
    assert r.values["ugr_max"] == pytest.approx(ugr_hand, abs=0.05)


def test_ugr_halving_luminous_area_adds_8log2():
    # L^2*omega = I^2/(A_proj*d^2): halving the luminous area doubles
    # the glare term, so UGR rises by exactly 8*log10(2) = 2.4082
    # (Lb unchanged: same flux, same room).
    lum = _iso_luminaire()
    base = ugr_calculation(
        length_m=6, width_m=4, ceiling_height_m=3.0, luminaire=lum,
        positions=[(4.0, 2.0)], observers=[(1.0, 2.0, 0.0)],
        maintenance_factor=0.8, luminous_area_m2=0.36)
    half = ugr_calculation(
        length_m=6, width_m=4, ceiling_height_m=3.0, luminaire=lum,
        positions=[(4.0, 2.0)], observers=[(1.0, 2.0, 0.0)],
        maintenance_factor=0.8, luminous_area_m2=0.18)
    delta = half.values["ugr_max"] - base.values["ugr_max"]
    assert delta == pytest.approx(8.0 * math.log10(2.0), abs=0.01)


def test_ugr_doubling_luminaires_same_position_invariant():
    # Two luminaires at the same position double both the glare sum
    # and the background luminance (Lb ~ Eavg ~ N), so UGR is
    # unchanged — a structural CIE 117 invariant.
    lum = _iso_luminaire()
    one = ugr_calculation(
        length_m=6, width_m=4, ceiling_height_m=3.0, luminaire=lum,
        positions=[(4.0, 2.0)], observers=[(1.0, 2.0, 0.0)],
        maintenance_factor=0.8)
    two = ugr_calculation(
        length_m=6, width_m=4, ceiling_height_m=3.0, luminaire=lum,
        positions=[(4.0, 2.0), (4.0, 2.0)], observers=[(1.0, 2.0, 0.0)],
        maintenance_factor=0.8)
    assert two.values["ugr_max"] == pytest.approx(
        one.values["ugr_max"], abs=0.01)


def test_ugr_guth_p_on_axis_is_one():
    # A source on the line of sight (sigma=0) has position index 1 by
    # definition of the Guth formula (exp(0) = 1).
    assert _guth_p(0.0, 0.0) == pytest.approx(1.0)
    assert _guth_p(0.0, 45.0) == pytest.approx(1.0)
