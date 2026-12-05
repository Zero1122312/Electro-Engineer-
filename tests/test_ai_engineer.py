"""Phase 10 AI Engineer tests: parser, pipeline, Q&A, number guard.

The hand-verified sample (Arabic office brief) anchors the pipeline:
demand 4.9022 kW = lighting 8x36 W + sockets 6x200 W x 0.5 + AC
2x1119 W x 0.9 + heater 2000 W; demand 5.339 kVA from pf values
0.95/0.9/0.85/1.0.
"""

import pytest

from calculation_engine import (
    ENGINE_VERSION,
    ValidationError,
    ai_answer,
    codes_qa,
    design_package,
    guard_llm_answer,
    guard_numbers,
    parse_brief_text,
    project_qa,
)

SAMPLE_TEXT = (
    "صمم مكتب 6×4 ارتفاع 3 متر فيه 2 تكييف 1.5 حصان و6 برايز "
    "وسخان 2000 واط ثلاثي الفاز"
)


@pytest.fixture(scope="module")
def package():
    return design_package(text=SAMPLE_TEXT)


@pytest.fixture(scope="module")
def project(package):
    return {
        "name": "sample",
        "calculations": [
            {"title": e["result_id"], "result": e}
            for e in package.values["results"]
        ],
    }


# -- parser -----------------------------------------------------------------

def test_engine_version():
    assert ENGINE_VERSION == "1.15.0"
    assert parse_brief_text(text="office 6x4").engine_version == "1.15.0"


def test_parse_arabic_sample():
    r = parse_brief_text(text=SAMPLE_TEXT)
    assert r.ok
    brief = r.values["brief"]
    assert brief["space_type"] == "office"
    assert brief["length_m"] == 6.0 and brief["width_m"] == 4.0
    assert brief["ceiling_height_m"] == 3.0
    assert brief["supply_phases"] == 3
    assert brief["socket_count"] == 6
    loads = {load["load_type"]: load for load in brief["loads"]}
    assert loads["ac"]["quantity"] == 2
    assert loads["ac"]["unit_power_w"] == pytest.approx(1119.0)  # 1.5 hp
    assert loads["heater"]["unit_power_w"] == 2000.0
    # Trailing "ثلاثي الفاز" is the supply, not the heater's phases.
    assert loads["heater"]["phases"] == 1


def test_parse_english_sample():
    r = parse_brief_text(text=(
        "Design an office 6x4 m, ceiling 3 m, with 2 air conditioners "
        "1.5 hp, 6 sockets and a 2000 W heater, three phase supply"))
    assert r.ok
    assert r.values["language"] == "en"
    assert r.values["missing_count"] == 0
    assert r.values["load_count"] == 2


def test_parse_arabic_indic_digits_and_dimensions():
    r = parse_brief_text(text="مكتب ٦ في ٤ فيه سخان ٢ كيلو واط")
    brief = r.values["brief"]
    assert brief["length_m"] == 6.0 and brief["width_m"] == 4.0
    assert brief["loads"][0]["unit_power_w"] == 2000.0


def test_parse_missing_fields_ask_questions():
    r = parse_brief_text(text="صمم مكتب")
    assert not r.ok
    assert r.values["missing_fields"] == ["dimensions", "loads"]
    assert len(r.values["questions"]["ar"]) == 2
    assert len(r.values["questions"]["en"]) == 2


def test_parse_three_phase_motor_and_quantity_word():
    r = parse_brief_text(text="ورشة 10×5 موتور ثلاثي 5.5 كيلو واط عدد 3 كمبيوتر")
    loads = {load["load_type"]: load for load in r.values["brief"]["loads"]}
    assert loads["motor"]["phases"] == 3
    assert loads["motor"]["unit_power_w"] == 5500.0
    assert loads["computer"]["quantity"] == 3


def test_parse_empty_text_raises():
    with pytest.raises(ValidationError):
        parse_brief_text(text="  ")


# -- design pipeline ---------------------------------------------------------

def test_pipeline_sample_values(package):
    v = package.values
    assert package.ok
    assert v["luminaire_count"] == 8
    assert v["detector_count"] == 2
    assert v["e_avg_lux"] == pytest.approx(663.066, rel=0.001)
    assert v["u0"] == pytest.approx(0.819, rel=0.01)
    assert v["demand_kw"] == pytest.approx(4.9022, abs=1e-9)
    assert v["demand_kva"] == pytest.approx(5.3395, rel=0.001)
    assert v["circuit_count"] == 5
    assert v["circuits_failed"] == 0
    assert v["incoming_in_a"] == 16.0
    assert v["feeder_size_mm2"] == 4.0
    assert v["plan_error_count"] == 0
    assert v["boq_grand_total_egp"] == pytest.approx(48680.89, rel=0.001)


def test_pipeline_traceability(package):
    by_id = {e["result_id"]: e for e in package.values["results"]}
    assert package.values["demand_kw"] == by_id["R5_load_schedule"]["values"]["demand_kw"]
    assert package.values["incoming_in_a"] == by_id["R8_panel_design"]["values"]["incoming_in_a"]
    assert package.values["feeder_size_mm2"] == by_id["R10_feeder_cable"]["values"]["selected_size_mm2"]
    assert package.values["boq_grand_total_egp"] == by_id["R12_boq_pricing"]["values"]["grand_total_egp"]
    assert package.values["e_avg_lux"] == by_id["R2_lighting_layout"]["values"]["e_avg_lux"]
    # Every headline number cites its result id in the summary.
    assert "(R8)" in package.values["summary_en"]
    assert "(R12)" in package.values["summary_ar"]
    # Elsewedy default is used and disclosed.
    assert package.values["brief"]["cable_reference"] == "elsewedy_eg"
    cable_entries = [e for e in package.values["results"]
                     if e["calculator"] == "size_cable"]
    assert cable_entries
    assert all(e["inputs"]["reference"] == "elsewedy_eg" for e in cable_entries)


def test_pipeline_plan_is_valid(package):
    plan = package.values["plan"]
    assert len(plan["rooms"]) == 1
    assert len(plan["panels"]) == 1
    assert len(plan["circuits"]) == package.values["circuit_count"]
    kinds = {d["kind"] for d in plan["devices"]}
    assert {"luminaire", "socket", "switch", "detector"} <= kinds


def test_pipeline_incomplete_brief_asks_not_invents():
    r = design_package(brief={"space_type": "office"})
    assert not r.ok
    assert r.values["missing_fields"] == ["dimensions", "loads"]
    assert r.values["results"] == []
    assert r.values["questions"]["en"]


def test_pipeline_structured_brief_with_transformer():
    r = design_package(brief={
        "space_type": "warehouse", "length_m": 12, "width_m": 8,
        "ceiling_height_m": 4, "supply_phases": 3,
        "transformer_kva": 100, "transformer_uk_pct": 4,
        "loads": [{"name": "Motor", "quantity": 1, "unit_power_w": 5500,
                   "pf": 0.85, "phases": 3, "demand_factor": 0.8}],
        "socket_count": 4,
    })
    assert r.ok
    assert r.values["luminaire_count"] == 12
    # Ik = c*S/(sqrt(3)*V*uk) with c = 1.05 (fault_level basis)
    assert r.values["ik_ka"] == pytest.approx(1.05 * 100 / (1.7320508075688772 * 0.4 * 0.04) / 1000, rel=0.001)


def test_pipeline_aggregated_small_loads_count_fully():
    # 3 x 300 W computers aggregate into one circuit; the R5 schedule
    # must still count all three units (0.9 kW x 0.8 df = 0.72 kW).
    r = design_package(brief={
        "space_type": "office", "length_m": 5, "width_m": 4,
        "loads": [{"name": "Computer", "quantity": 3, "unit_power_w": 300,
                   "pf": 0.9, "demand_factor": 0.8, "phases": 1}],
        "socket_count": 2,
    })
    assert r.ok
    schedule = [e for e in r.values["results"]
                if e["calculator"] == "load_schedule"][0]
    computer = [i for i in schedule["values"]["items"]
                if i["name"] == "Computer"][0]
    assert computer["quantity"] == 3
    assert computer["demand_w"] == pytest.approx(720.0)


def test_pipeline_deterministic(package):
    again = design_package(text=SAMPLE_TEXT)
    assert again.values["boq_grand_total_egp"] == package.values["boq_grand_total_egp"]
    assert again.values["summary_en"] == package.values["summary_en"]


def test_pipeline_rejects_bad_brief():
    with pytest.raises(ValidationError):
        design_package(brief={"space_type": "castle", "length_m": 5, "width_m": 4,
                              "loads": [{"name": "X", "unit_power_w": 100}]})
    with pytest.raises(ValidationError):
        design_package()


# -- codes Q&A ----------------------------------------------------------------

def test_codes_qa_citations():
    r = codes_qa(question="What RCD protection is required?")
    assert r.ok
    assert r.values["answer_count"] >= 1
    for answer in r.values["answers"]:
        assert answer["citation"]
        assert answer["standard_code"]
        assert answer["summary_en"]
    assert "IEC 60364-4-41" in r.values["answer_en"]
    assert r.clause_refs


def test_codes_qa_arabic():
    r = codes_qa(question="إيه المطلوب لحماية الكابلات من الحمل الزائد؟")
    assert r.ok
    assert r.values["language"] == "ar"
    assert r.values["answers"]


def test_codes_qa_no_match_never_invents():
    r = codes_qa(question="zzqqxx")
    assert not r.ok
    assert r.values["answer_count"] == 0
    assert "No Codes Library entry matches" in r.values["answer_en"]


# -- project Q&A ---------------------------------------------------------------

def test_project_qa_incomer_arabic(project):
    r = project_qa(question="القاطع الرئيسي كام؟", project=project)
    assert r.ok
    assert r.values["intent"] == "incomer"
    assert "16" in r.values["answer_en"]
    assert r.values["sources"][0]["title"] == "R8_panel_design"


def test_project_qa_failed_circuits(project):
    r = project_qa(question="which circuits failed?", project=project)
    assert r.ok
    assert "No circuits failed" in r.values["answer_en"]


def test_project_qa_cable_size(project):
    r = project_qa(question="cable size for Air conditioner 1", project=project)
    assert r.ok
    assert "Air conditioner 1: 1.5" in r.values["answer_en"]


def test_project_qa_boq_total(project):
    r = project_qa(question="إجمالي المقايسة كام؟", project=project)
    assert r.ok
    assert "48,680.89" in r.values["answer_en"]


def test_project_qa_unknown_lists_calculators(project):
    r = project_qa(question="what is the weather?", project=project)
    assert not r.ok
    assert "panel_design" in r.values["answer_en"]


def test_project_qa_empty_project():
    with pytest.raises(ValidationError):
        project_qa(question="incomer?", project={"name": "x", "calculations": []})


# -- number guard ---------------------------------------------------------------

def test_guard_clean_text_passes(package):
    text = "The incoming breaker is 16 A and demand is 4.90 kW."
    g = guard_llm_answer(text, [package.to_dict()])
    assert g["ok"] and g["usable"]
    assert g["cleaned_text"] == text


def test_guard_strips_invented_numbers(package):
    text = "The incomer is 63 A. The feeder is 4 mm2. Total is 999999 EGP."
    g = guard_llm_answer(text, [package.to_dict()])
    assert not g["ok"]
    assert 999999.0 in g["disallowed_numbers"]
    assert g["stripped_sentences"] >= 1
    assert "999999" not in g["cleaned_text"]


def test_guard_rounding_tolerance():
    g = guard_llm_answer("Average is 663 lx.", [{"values": {"e_avg_lux": 663.066}}])
    assert g["ok"]
    g2 = guard_llm_answer("Average is 664 lx.", [{"values": {"e_avg_lux": 663.066}}])
    assert not g2["ok"]


def test_guard_calculator_wrapper():
    r = guard_numbers(
        text="Incomer 16 A. Demand 9.9 kW.",
        tool_outputs=[{"values": {"incoming_in_a": 16}}])
    assert not r.ok
    assert r.values["disallowed_count"] == 1
    assert r.values["cleaned_text"] == "Incomer 16 A."


# -- ai_answer routing -----------------------------------------------------------

def test_ai_answer_design_routing():
    r = ai_answer(question=SAMPLE_TEXT)
    assert r.values["intent"] == "design"
    assert r.ok
    assert r.values["tool_calculator"] == "ai_design_package"


def test_ai_answer_codes_routing():
    r = ai_answer(question="What does the code say about voltage drop?")
    assert r.values["intent"] == "codes"
    assert r.values["tool_calculator"] == "ai_codes_qa"


def test_ai_answer_project_routing(project):
    r = ai_answer(question="القاطع الرئيسي كام؟", project=project)
    assert r.values["intent"].startswith("project:")
    assert r.values["tool_calculator"] == "ai_project_qa"


def test_ai_answer_incomplete_design_asks():
    r = ai_answer(question="صمم مكتب")
    assert r.values["intent"] == "design"
    assert not r.ok
    assert "dimensions" in r.values["answer_en"]
