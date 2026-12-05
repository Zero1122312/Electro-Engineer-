"""Phase 6 fire & ELV calculators: hand-computed checks + behaviour tests.

Expected values below were computed by hand from the specification
formulas (see calculation_engine/fire_elv.py docstring), independently
of the implementation. Reference vectors Y-AE in
reference_vectors.json lock the same numbers for the Dart mirror.
"""

import math

import pytest

from calculation_engine import (
    ValidationError,
    access_control_budget,
    cctv_budget,
    detector_layout,
    fire_alarm_battery,
    fire_loop_design,
    sounder_coverage,
    structured_cabling,
)


# ---------------------------------------------------------------------------
# Detector layout
# ---------------------------------------------------------------------------

def test_detector_layout_hand_computed():
    # 12 x 8 m, smoke, h=3: area estimate 2 -> grid grows to 2x2
    # (spacing_y 8 > 7.5 at 1 row), sx=6, sy=4, area/det=24.
    r = detector_layout(length_m=12, width_m=8, ceiling_height_m=3)
    v = r.values
    assert v["rows"] == 2 and v["cols"] == 2 and v["n_detectors"] == 4
    assert v["spacing_x_m"] == pytest.approx(6.0, rel=1e-9)
    assert v["spacing_y_m"] == pytest.approx(4.0, rel=1e-9)
    assert v["area_per_detector_m2"] == pytest.approx(24.0, rel=1e-9)
    assert v["wall_distance_x_m"] == pytest.approx(3.0, rel=1e-9)
    assert v["max_point_distance_m"] == pytest.approx(
        0.5 * math.sqrt(52), rel=1e-9)
    assert len(v["positions"]) == 4
    assert v["positions"][0] == [3.0, 2.0]
    assert r.ok is True
    assert r.engine_version == "1.13.1"
    assert any(c["clause_id"] == "en5414:detector-siting"
               for c in r.clause_refs)


def test_detector_layout_heat_and_height_bands():
    # Heat at h=7: band 40 m2 / 5.5 m. 10x10 room: area est 3 ->
    # cols=ceil(sqrt(3))=2, rows=2; sx=sy=5 <= 5.5 ok.
    r = detector_layout(length_m=10, width_m=10, ceiling_height_m=7,
                        detector_type="heat")
    assert r.values["max_area_per_detector_m2"] == 40.0
    assert r.values["max_spacing_m"] == 5.5
    assert r.values["n_detectors"] == 4
    assert r.ok is True
    # Smoke above 12 m: out of guidance range -> not ok + warning.
    r = detector_layout(length_m=10, width_m=10, ceiling_height_m=15)
    assert r.ok is False
    assert r.values["height_ok"] is False
    assert any("aspirating" in w for w in r.warnings)


def test_detector_layout_corridor_and_beams():
    # Corridor 30 x 2 m smoke: ceil(30/15) = 2 detectors.
    r = detector_layout(length_m=30, width_m=2, ceiling_height_m=3,
                        space_kind="corridor")
    assert r.values["corridor_applied"] is True
    assert r.values["n_detectors"] == 2
    assert r.values["spacing_x_m"] == pytest.approx(15.0, rel=1e-9)
    assert r.ok is True
    # Wide "corridor" falls back to room rules with a warning.
    r = detector_layout(length_m=30, width_m=4, ceiling_height_m=3,
                        space_kind="corridor")
    assert r.values["corridor_applied"] is False
    assert any("room spacing rules" in w for w in r.warnings)
    # Deep beams with 5 bays force >= 5 columns.
    r = detector_layout(length_m=20, width_m=8, ceiling_height_m=4,
                        beam_depth_m=0.6, beam_bays=5)
    assert r.values["cols"] >= 5
    assert any("Beam depth" in w for w in r.warnings)


def test_detector_layout_validation():
    with pytest.raises(ValidationError):
        detector_layout(length_m=0, width_m=5, ceiling_height_m=3)
    with pytest.raises(ValidationError):
        detector_layout(length_m=5, width_m=5, ceiling_height_m=3,
                        detector_type="flame")
    with pytest.raises(ValidationError):
        detector_layout(length_m=5, width_m=5, ceiling_height_m=3,
                        max_spacing_m=0)


# ---------------------------------------------------------------------------
# Fire loop
# ---------------------------------------------------------------------------

def test_fire_loop_hand_computed():
    r = fire_loop_design(detectors=100, call_points=20, sounders=10,
                         io_modules=6, loop_length_m=800)
    v = r.values
    assert v["total_devices"] == 136
    assert v["loops_required"] == 2
    assert v["devices_per_loop_used"] == 68
    assert v["isolators_per_loop"] == 3
    assert v["quiescent_current_ma"] == pytest.approx(34.0, rel=1e-9)
    assert v["alarm_current_ma"] == pytest.approx(149.0, rel=1e-9)
    assert v["loop_resistance_ohm"] == pytest.approx(
        2 * 0.0175 * 800 / 1.5, rel=1e-9)
    assert v["voltage_drop_break_v"] == pytest.approx(
        0.149 * 2 * 0.0175 * 800 / 1.5, rel=1e-9)
    assert v["end_voltage_break_v"] == pytest.approx(
        24 - 0.149 * 2 * 0.0175 * 800 / 1.5, rel=1e-9)
    assert v["voltage_drop_normal_v"] == pytest.approx(
        v["voltage_drop_break_v"] / 4, rel=1e-9)
    assert r.ok is True


def test_fire_loop_voltage_failure_recommends_size():
    # 2 km of 1.0 mm2 with heavy sounder load: VD fails.
    r = fire_loop_design(detectors=50, sounders=40, loop_length_m=2000,
                         cable_size_mm2=1.0)
    v = r.values
    assert v["voltage_ok"] is False
    assert r.ok is False
    # Required size: I = 90*0.5 + 15 + 40*20 = 860 mA (1 loop of 126).
    required = 2 * 0.0175 * 2000 * 0.86 / (24 - 17)
    assert required == pytest.approx(8.6, rel=1e-9)
    assert v["recommended_cable_mm2"] is None  # above 6 mm2 series
    assert v["current_ok"] is False  # 860 mA > 500 mA limit


def test_fire_loop_validation():
    with pytest.raises(ValidationError):
        fire_loop_design(loop_length_m=100)  # no devices
    with pytest.raises(ValidationError):
        fire_loop_design(detectors=5, loop_length_m=100,
                         min_device_voltage_v=24)
    with pytest.raises(ValidationError):
        fire_loop_design(detectors=-1, loop_length_m=100)


# ---------------------------------------------------------------------------
# Fire battery
# ---------------------------------------------------------------------------

def test_fire_battery_hand_computed():
    r = fire_alarm_battery(quiescent_current_ma=500, alarm_current_ma=2000)
    v = r.values
    assert v["required_ah"] == pytest.approx(16.25, rel=1e-9)
    assert v["selected_ah"] == 17.0
    assert v["total_blocks"] == 2
    assert v["achieved_standby_h"] == pytest.approx(25.2, rel=1e-9)
    assert v["charger_required_a"] == pytest.approx(
        0.5 + 0.8 * 17 / 24, rel=1e-9)
    assert r.ok is True


def test_fire_battery_charger_and_strings():
    # Undersized charger fails the check.
    r = fire_alarm_battery(quiescent_current_ma=500, alarm_current_ma=2000,
                           charger_current_a=0.8)
    assert r.values["charger_ok"] is False
    assert r.ok is False
    # Large system: (3*24 + 8*0.5)*1.25 = 95 Ah -> 100 Ah block.
    r = fire_alarm_battery(quiescent_current_ma=3000, alarm_current_ma=8000)
    assert r.values["required_ah"] == pytest.approx(95.0, rel=1e-9)
    assert r.values["selected_ah"] == 100.0
    # Short standby warns.
    r = fire_alarm_battery(quiescent_current_ma=500, alarm_current_ma=2000,
                           standby_hours=12)
    assert any("below the usual 24 h" in w for w in r.warnings)


def test_fire_battery_validation():
    with pytest.raises(ValidationError):
        fire_alarm_battery(quiescent_current_ma=500, alarm_current_ma=400)
    with pytest.raises(ValidationError):
        fire_alarm_battery(quiescent_current_ma=500, alarm_current_ma=1000,
                           battery_voltage_v=30)
    with pytest.raises(ValidationError):
        fire_alarm_battery(quiescent_current_ma=0, alarm_current_ma=1000)


# ---------------------------------------------------------------------------
# Sounder coverage
# ---------------------------------------------------------------------------

def test_sounder_hand_computed():
    r = sounder_coverage(area_m2=2000, ambient_noise_dba=70)
    v = r.values
    assert v["required_dba"] == 75.0
    assert v["coverage_radius_m"] == pytest.approx(10 ** 0.95, rel=1e-9)
    assert v["sounder_count"] == 13
    expected_spl = 100 - 6 - 20 * math.log10(math.sqrt(2000 / 13) / math.sqrt(2))
    assert v["min_spl_dba"] == pytest.approx(expected_spl, rel=1e-9)
    assert r.ok is True


def test_sounder_sleeping_beacons_and_rooms():
    r = sounder_coverage(area_m2=100, ambient_noise_dba=50,
                         sleeping_area=True, enclosed_rooms=6)
    assert r.values["required_dba"] == 75.0
    assert r.values["sounder_count"] >= 6  # one per enclosed room
    assert any("bedhead" in w for w in r.warnings)
    r = sounder_coverage(area_m2=500, ambient_noise_dba=90)
    assert r.values["beacons_recommended"] is True
    assert r.values["required_dba"] == 95.0
    assert any("visual alarm" in w for w in r.warnings)


def test_sounder_validation():
    with pytest.raises(ValidationError):
        sounder_coverage(area_m2=0)
    with pytest.raises(ValidationError):
        sounder_coverage(area_m2=100, ambient_noise_dba=200)


# ---------------------------------------------------------------------------
# CCTV budget
# ---------------------------------------------------------------------------

def test_cctv_hand_computed():
    r = cctv_budget(
        [
            {"count": 16, "watts_each": 7, "bitrate_mbps_each": 4,
             "record_hours_per_day": 24, "motion_pct": 50},
            {"count": 4, "poe_class": "at", "bitrate_mbps_each": 8,
             "record_hours_per_day": 24, "motion_pct": 100},
        ],
        switch_poe_budget_w=370, disk_size_tb=8)
    v = r.values
    assert v["total_cameras"] == 20
    assert v["poe_total_w"] == pytest.approx(232.0, rel=1e-9)
    assert v["storage_tb"] == pytest.approx(20.736, rel=1e-9)
    assert v["required_storage_tb"] == pytest.approx(22.8096, rel=1e-9)
    assert v["disks_required"] == 3
    assert v["total_load_w"] == pytest.approx(312.0, rel=1e-9)
    assert v["battery_wh"] == pytest.approx(
        312 * 0.5 / (0.92 * 0.85 * 0.8), rel=1e-9)
    assert r.ok is True


def test_cctv_budget_failures():
    r = cctv_budget([{"count": 10, "poe_class": 8}],
                    switch_poe_budget_w=370, nvr_channels=8)
    assert r.values["poe_total_w"] == pytest.approx(900.0, rel=1e-9)
    assert r.values["poe_ok"] is False
    assert r.values["nvr_channels_ok"] is False
    assert r.ok is False


def test_cctv_validation():
    with pytest.raises(ValidationError):
        cctv_budget([])
    with pytest.raises(ValidationError):
        cctv_budget([{"count": 2}])  # no watts / poe_class
    with pytest.raises(ValidationError):
        cctv_budget([{"count": 2, "poe_class": "xx"}])
    with pytest.raises(ValidationError):
        cctv_budget([{"count": 2, "watts_each": 5, "motion_pct": 120}])


# ---------------------------------------------------------------------------
# Access control
# ---------------------------------------------------------------------------

def test_access_hand_computed():
    r = access_control_budget(doors=8, lock_type="strike", psu_current_a=5)
    v = r.values
    assert v["controllers_required"] == 4
    assert v["quiescent_current_a"] == pytest.approx(2.24, rel=1e-9)
    assert v["peak_current_a"] == pytest.approx(4.4, rel=1e-9)
    assert v["psu_loading_pct"] == pytest.approx(88.0, rel=1e-9)
    assert v["recommended_psu_a"] == 7.0
    assert v["battery_ah_required"] == pytest.approx(13.95, rel=1e-9)
    assert v["battery_selected_ah"] == 17.0
    assert v["achieved_standby_h"] == pytest.approx(
        (17 / 1.25 - 4.4 * 0.5) / 2.24, rel=1e-9)
    assert r.ok is True
    assert any("Fire interface" in w for w in r.warnings)


def test_access_maglock_and_psu_failure():
    # Maglocks draw continuously: standby == peak lock contribution.
    r = access_control_budget(doors=4, lock_type="maglock")
    assert r.values["quiescent_current_a"] == pytest.approx(
        r.values["peak_current_a"], rel=1e-9)
    r = access_control_budget(doors=20, lock_type="maglock",
                              psu_current_a=5)
    assert r.values["psu_ok"] is False
    assert r.ok is False


def test_access_validation():
    with pytest.raises(ValidationError):
        access_control_budget(doors=0)
    with pytest.raises(ValidationError):
        access_control_budget(doors=4, readers_per_door=3)
    with pytest.raises(ValidationError):
        access_control_budget(doors=4, lock_type="bolt")


# ---------------------------------------------------------------------------
# Structured cabling
# ---------------------------------------------------------------------------

def test_cabling_hand_computed():
    r = structured_cabling(horizontal_length_m=80, patch_cord_m=8,
                           pd_power_w=20)
    v = r.values
    assert v["channel_length_m"] == 88.0
    assert v["loop_resistance_ohm"] == pytest.approx(16.544, rel=1e-9)
    assert v["effective_resistance_ohm"] == pytest.approx(8.272, rel=1e-9)
    expected_v = (48 + math.sqrt(48 * 48 - 4 * 20 * 8.272)) / 2
    assert v["pd_voltage_v"] == pytest.approx(expected_v, rel=1e-9)
    assert v["cable_power_loss_w"] == pytest.approx(
        (20 / expected_v) ** 2 * 8.272, rel=1e-9)
    assert v["max_pd_power_w"] == pytest.approx(25.5, rel=1e-9)
    assert r.ok is True


def test_cabling_failures():
    # Over-length channel.
    r = structured_cabling(horizontal_length_m=95, patch_cord_m=10,
                           pd_power_w=10)
    assert r.values["channel_ok"] is False
    assert r.ok is False
    # PD voltage below minimum: at-class 25 W over 100 m of warm cable.
    r = structured_cabling(horizontal_length_m=90, patch_cord_m=10,
                           poe_standard="at", pd_power_w=25,
                           conductor_temp_c=50)
    assert r.values["pd_voltage_v"] < 42.5
    assert r.values["voltage_ok"] is False
    assert r.ok is False
    # bt 4-pair delivers more power on the same channel.
    r = structured_cabling(horizontal_length_m=90, patch_cord_m=10,
                           poe_standard="bt4", pd_power_w=60)
    assert r.values["voltage_ok"] is True
    assert any("bundle" in w for w in r.warnings)


def test_cabling_validation():
    with pytest.raises(ValidationError):
        structured_cabling(horizontal_length_m=50, pd_power_w=10,
                           category="cat7")
    with pytest.raises(ValidationError):
        structured_cabling(horizontal_length_m=50, pd_power_w=10,
                           pse_voltage_v=40)  # below at minimum 42.5
    with pytest.raises(ValidationError):
        structured_cabling(horizontal_length_m=-5, pd_power_w=10)
