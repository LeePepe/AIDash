from __future__ import annotations

import json
import re
from datetime import datetime, timedelta, timezone
from pathlib import Path

import pytest
from L5_apps.digest import capability_radar_bridge as radar_bridge
from L5_apps.digest import skills_roi_snapshot
from quality_contracts import ACTIVE_SKILLS


def _daily_query_runner(_name: str, _params: dict | None = None):
    return (
        [("2026-11-11", "copilot_cli_skill", "team-lead", 2, 1)],
        ["day", "source", "skill", "n", "sessions"],
    )


def test_write_snapshot_hydrates_compacted_summary_in_process_via_retro_engine(tmp_path, monkeypatch):
    full_report_path = Path(__file__).parent / "fixtures" / "skills_roi_report.json"
    full_report = json.loads(full_report_path.read_text(encoding="utf-8"))

    compacted_report = tmp_path / "compacted-report.json"
    compacted_report.write_text(
        json.dumps(
            {
                "summary": True,
                "ok": True,
                "window_days": 30,
                "low_roi_proposals": [{"id": "prop-1", "title": "Tune skill"}],
                "proposals_written": 1,
                "proposals_skipped": 0,
            }
        ),
        encoding="utf-8",
    )

    engine = tmp_path / "retro_story_engine.py"
    engine.write_text(
        "import json\n"
        "from pathlib import Path\n"
        f"FULL_REPORT = {json.dumps(full_report)!r}\n"
        "def compute_skill_roi(warehouse_db=None, mirror_icloud_roi=False, **kwargs):\n"
        "    rep = json.loads(FULL_REPORT)\n"
        "    rep.pop('low_roi_proposals', None)\n"
        "    return rep\n",
        encoding="utf-8",
    )
    monkeypatch.setenv("RETRO_ENGINE", str(engine))

    output = tmp_path / "skills-roi.json"
    payload = skills_roi_snapshot.write_snapshot(
        output,
        compacted_report,
        query_runner=_daily_query_runner,
        icloud_sync_dir=tmp_path / "icloud",
        skills_repo=tmp_path / "skills",
        usage_jsonl=tmp_path / "usage.jsonl",
        clean_dir=tmp_path / "clean",
        raw_dir=tmp_path / "raw",
        quality_behavior=[],
        quality_judge={},
    )

    assert payload["coverage_status"] == "healthy"
    assert not payload.get("errors")
    assert "summary" not in payload["diagnostics"]
    assert payload["diagnostics"]["S2_gate_catch"] == full_report["S2_gate_catch"]
    assert payload["diagnostics"]["low_roi_proposals"] == [{"id": "prop-1", "title": "Tune skill"}]
    assert payload["diagnostics"]["proposals_written"] == 1
    assert payload["diagnostics"]["proposals_skipped"] == 0
    assert len(payload["skills_daily"]) == 1


def test_write_snapshot_falls_back_to_prior_snapshot_diagnostics_when_engine_unavailable(tmp_path, monkeypatch):
    full_report_path = Path(__file__).parent / "fixtures" / "skills_roi_report.json"
    full_report = json.loads(full_report_path.read_text(encoding="utf-8"))

    monkeypatch.delenv("RETRO_ENGINE", raising=False)

    output = tmp_path / "skills-roi.json"
    output.write_text(
        json.dumps(
            {
                "contract": "aidash-personal-skills-roi/v1",
                "coverage_status": "healthy",
                "diagnostics": full_report,
            }
        ),
        encoding="utf-8",
    )

    compacted_report = tmp_path / "compacted-report.json"
    compacted_report.write_text(
        json.dumps(
            {
                "summary": True,
                "ok": True,
                "window_days": 30,
                "low_roi_proposals": [{"id": "prop-2", "title": "Prior fallback"}],
            }
        ),
        encoding="utf-8",
    )

    payload = skills_roi_snapshot.write_snapshot(
        output,
        compacted_report,
        query_runner=_daily_query_runner,
        icloud_sync_dir=tmp_path / "icloud",
        skills_repo=tmp_path / "skills",
        usage_jsonl=tmp_path / "usage.jsonl",
        clean_dir=tmp_path / "clean",
        raw_dir=tmp_path / "raw",
        quality_behavior=[],
        quality_judge={},
    )

    assert payload["coverage_status"] == "healthy"
    assert not payload.get("errors")
    assert "summary" not in payload["diagnostics"]
    assert payload["diagnostics"]["S1_pin_drift"] == full_report["S1_pin_drift"]
    assert payload["diagnostics"]["low_roi_proposals"] == [{"id": "prop-2", "title": "Prior fallback"}]
    assert len(payload["skills_daily"]) == 1


def test_write_snapshot_bare_unhydratable_partial_report_is_error(tmp_path, monkeypatch):
    monkeypatch.delenv("RETRO_ENGINE", raising=False)

    partial_report = tmp_path / "partial-report.json"
    partial_report.write_text(json.dumps({"ok": True}), encoding="utf-8")

    output = tmp_path / "skills-roi.json"
    payload = skills_roi_snapshot.write_snapshot(
        output,
        partial_report,
        query_runner=_daily_query_runner,
        icloud_sync_dir=tmp_path / "icloud",
        skills_repo=tmp_path / "skills",
        usage_jsonl=tmp_path / "usage.jsonl",
        clean_dir=tmp_path / "clean",
        raw_dir=tmp_path / "raw",
        quality_behavior=[],
        quality_judge={},
    )

    assert payload["coverage_status"] == "error"
    assert payload["errors"]
    assert payload["source_as_of"] is None
    assert payload["skills_daily"] == []


def test_active_skills_accepted_while_unmeasured_and_retired_speckit_are_rejected(tmp_path):
    retired_speckit = (
        "speckit-agent-context-update",
        "speckit-analyze",
        "speckit-checklist",
        "speckit-clarify",
        "speckit-constitution",
        "speckit-converge",
        "speckit-implement",
        "speckit-plan",
        "speckit-specify",
        "speckit-tasks",
        "speckit-taskstoissues",
    )

    # Even if local directories exist under skills_repo, unmeasured and retired speckit-* must stay excluded.
    fake_skills_root = tmp_path / "skills_repo" / "skills"
    for bad_name in ("unmeasured", *retired_speckit):
        bad_dir = fake_skills_root / bad_name
        bad_dir.mkdir(parents=True, exist_ok=True)
        (bad_dir / "SKILL.md").write_text(f"# {bad_name}\n", encoding="utf-8")

    assert len(ACTIVE_SKILLS) == 34
    for skill in ACTIVE_SKILLS:
        assert skills_roi_snapshot._is_valid_registered_skill(skill)
        assert skills_roi_snapshot._is_valid_registered_skill(skill, skills_repo=tmp_path / "skills_repo")

    assert not skills_roi_snapshot._is_valid_registered_skill("unmeasured")
    assert not skills_roi_snapshot._is_valid_registered_skill("unmeasured", skills_repo=tmp_path / "skills_repo")
    for retired in retired_speckit:
        assert retired not in skills_roi_snapshot._CANONICAL_SKILL_ALLOWLIST
        assert not skills_roi_snapshot._is_valid_registered_skill(retired)
        assert not skills_roi_snapshot._is_valid_registered_skill(retired, skills_repo=tmp_path / "skills_repo")

    report = {
        "S4_usage_and_r1": {
            "active_skills_count": 4,
            "idle_skills_30d": ["agent-bootstrap", "unmeasured", "speckit-plan", "grill-me"],
            "top_used_skills": [
                {"skill": "team-lead", "loads": 10},
                {"skill": "unmeasured", "loads": 99},
                {"skill": "speckit-specify", "loads": 5},
            ],
        },
        "S10_skill_roi_ranking": [
            {"skill": "team-lead", "loads_30d": 10},
            {"skill": "apple-qa-explorer", "loads_30d": 3},
            {"skill": "unmeasured", "loads_30d": 99},
            {"skill": "speckit-implement", "loads_30d": 4},
        ],
        "skill_details": [
            {"skill": "grilling", "scope": "user", "references": [], "scripts": [], "eval_cases": []},
            {"skill": "unmeasured", "scope": "user", "references": [], "scripts": [], "eval_cases": []},
            {"skill": "speckit-tasks", "scope": "user", "references": [], "scripts": [], "eval_cases": []},
        ],
    }
    skills_roi_snapshot._filter_pseudo_skills_from_report(report, skills_repo=tmp_path / "skills_repo")

    assert [r["skill"] for r in report["S10_skill_roi_ranking"]] == ["team-lead", "apple-qa-explorer"]
    assert [r["skill"] for r in report["skill_details"]] == ["grilling"]
    assert [r["skill"] for r in report["S4_usage_and_r1"]["top_used_skills"]] == ["team-lead"]
    assert report["S4_usage_and_r1"]["idle_skills_30d"] == ["agent-bootstrap", "grill-me"]
    assert report["S4_usage_and_r1"]["active_skills_count"] == 2

    full_report_path = Path(__file__).parent / "fixtures" / "skills_roi_report.json"
    output = tmp_path / "skills-roi-filtered.json"
    payload = skills_roi_snapshot.write_snapshot(
        output,
        full_report_path,
        query_runner=lambda _name, _params=None: (
            [
                ("2026-11-11", "copilot_cli_skill", "agent-bootstrap", 3, 1),
                ("2026-11-11", "copilot_cli_skill", "unmeasured", 9, 2),
                ("2026-11-11", "copilot_cli_skill", "speckit-plan", 4, 1),
            ],
            ["day", "source", "skill", "n", "sessions"],
        ),
        icloud_sync_dir=tmp_path / "icloud",
        skills_repo=tmp_path / "skills_repo",
        usage_jsonl=tmp_path / "usage.jsonl",
        clean_dir=tmp_path / "clean",
        raw_dir=tmp_path / "raw",
        quality_behavior=[],
        quality_judge={},
    )
    assert [row["skill"] for row in payload["skills_daily"]] == ["agent-bootstrap"]




_RADAR_FORBIDDEN_CODES = re.compile(
    r"\b(?:S(?:1[0-2]|[1-9])|M[1-5]|E[1-9][a-z]?|L[0-3]|"
    r"R[1-4](?:_[A-Za-z0-9_]+)?|H[1-5](?:_[A-Za-z0-9_]+)?|"
    r"HZN[1-5](?:_[A-Za-z0-9_]+)?)\b"
)


def _capability_radar_fixture():
    stamp = datetime.now(timezone.utc).isoformat()  # noqa: UP017
    personal_path = "/" + "Users" + "/fixture-owner/project"
    other_path = "/" + "home" + "/fixture-owner/rules"
    return {
        "schema_version": "capability-radar/v1",
        "generated_at": stamp,
        "host_scope": {"hostname_hash": "do-not-project"},
        "coverage_and_freshness": {
            key: {"status": "observed", "as_of": stamp}
            for key in ("workflow_nodes_catalog", "m2_domain_map", "aidata_warehouse")
        },
        "inventory": {
            "layer1_canonical_skills": {
                "collection_status": "observed", "count": 33,
                "skills": [{"cli_mirror_synced": True} for _ in range(33)],
            },
            "layer2_repo_local_skills": {
                "collection_status": "observed", "count": 18, "scanned_repo_count": 21,
            },
            "layer3_work_job_skills": {
                "collection_status": "unavailable", "count": None,
                "reason": "work_host_offline_or_unmounted", "skills": [],
            },
            "layer4_host_managed_skills": {"collection_status": "observed", "count": 6},
            "linked_collected_tools": {
                "collection_status": "observed", "repo_count": 21, "note_count": 13,
            },
        },
        "nodes_and_edges": {
            "summary_counts": {
                "total_nodes": 40,
                "by_lamp": {"green": 10, "yellow": 19, "orange": 7, "red": 4},
                "by_internal_readiness": {"closed_loop": 27, "partial": 9, "unmapped_stub": 4},
                "broken_edges_total": 16, "broken_edges_open": 16,
                "sub_workflows_total": 6,
                "self_evolution_loops_total": 7, "self_evolution_loops_backlog": 3,
            },
            "broken_edges": [
                {
                    "edge_id": f"TK-{index:02d}", "edge_spec": "E4a Personal轨→E3/E2回流",
                    "owned_paths": personal_path,
                    "acceptance_gate": "S1 S12 M5 E9 L0 L3 R4_gate H5_rule HZN5_rule " + other_path,
                    "probe_status": "open", "summary_label": "do-not-project",
                }
                for index in range(1, 17)
            ],
        },
        "topic_join_matrix": {
            "topic_count": 32,
            "summary_by_coverage": {"covered": 26, "workflow_only": 5, "gap": 1},
        },
        "bare_chat_gaps": {
            "collection_status": "observed", "window_days": 30,
            "window_start": "2026-11-05T01:00:21Z", "window_end": stamp,
            "count": 48,
            "confirmed_bare_sessions": {
                "session_count": 48, "turn_count": 330, "total_tokens": 1742179854,
                "measured_sessions_in_window": 1669, "multica_boilerplate_filtered": 264,
            },
            "unattributed_telemetry": {
                "unattributed_turn_count": 22, "unattributed_session_count": 0,
                "unattributed_request_count": 98075,
            },
            "hotspots": [{
                "bucket_id": "learning-and-blog", "bucket_kind": "m2_topic",
                "mapped_topic_id": "learning-and-blog", "session_count": 30,
                "turn_count": 161, "total_tokens": 850033835, "bound_skills_count": 4,
                "hits_weak_node": False, "orthogonal_candidate_signal": False,
                "summary_label": personal_path,
            }],
        },
    }


def _assert_capability_radar_observed(radar):
    assert radar["schema_version"] == "capability-radar/v1"
    assert radar["status"] == "observed"
    assert radar["as_of"] == radar["generated_at"]
    assert radar["reason"] is None
    layers = radar["inventory_layers"]
    assert layers["canonical_global"] == {"status": "observed", "count": 33, "synced_count": 33}
    assert layers["repo_local"]["count"] == 18
    assert layers["repo_local"]["scanned_repo_count"] == 21
    assert layers["work_job"]["status"] == "unavailable"
    assert layers["work_job"]["count"] is None
    assert layers["host_managed"]["count"] == 6
    assert layers["linked_collected_tools"]["repo_count"] == 21
    assert layers["linked_collected_tools"]["note_count"] == 13
    workflow = radar["workflow_readiness"]
    assert workflow["total_nodes"] == 40
    assert workflow["by_lamp"] == {"green": 10, "yellow": 19, "orange": 7, "red": 4}
    assert workflow["by_readiness"] == {"closed_loop": 27, "partial": 9, "unmapped_stub": 4}
    assert workflow["broken_edges_total"] == workflow["broken_edges_open"] == 16
    assert len(workflow["broken_edges"]) == 16
    for edge in workflow["broken_edges"]:
        assert not _RADAR_FORBIDDEN_CODES.search(json.dumps(edge, ensure_ascii=False))
        assert "节点 4a" in edge["edge_spec"]
        assert "E2" not in edge["edge_spec"]
        assert edge["owned_paths"] == "~/project"
        assert "~/rules" in edge["acceptance_gate"]
    assert workflow["sub_workflows_total"] == 6
    assert workflow["loops_total"] == 7
    assert workflow["loops_backlog"] == 3
    assert workflow["topics_count"] == 32
    assert workflow["topics_by_coverage"] == {"covered": 26, "workflow_only": 5, "gap": 1}
    chat = radar["bare_chat_30d"]
    assert chat["status"] == "observed"
    assert chat["window_days"] == 30
    assert chat["measured_sessions"] == 1669
    assert chat["confirmed_bare_sessions"] == 48
    assert chat["confirmed_bare_turns"] == 330
    assert chat["confirmed_bare_tokens"] == 1742179854
    assert chat["multica_boilerplate_filtered"] == 264
    assert chat["unattributed_turns"] == 22
    assert chat["unattributed_sessions"] == 0
    assert chat["unattributed_requests"] == 98075
    assert chat["isolation_note"] == "未支持技能归因的采集源已单独隔离，不计入无技能裸聊统计"
    assert chat["hotspots"][0]["mapped_topic_id"] == "learning-and-blog"
    assert chat["hotspots"][0]["session_count"] == 30
    assert chat["hotspots"][0]["hits_weak_node"] is False
    text = json.dumps(radar, ensure_ascii=False)
    assert not re.search(r"/(?:Users|home)/", text)
    assert "summary_label" not in text
    assert "hostname_hash" not in text


def _assert_capability_radar_unavailable(radar):
    assert radar["status"] == "unavailable"
    assert radar["generated_at"] is None
    assert radar["as_of"] is None
    for layer in radar["inventory_layers"].values():
        assert layer["status"] == "unavailable"
        for key, value in layer.items():
            if key.endswith("count"):
                assert value is None
    workflow = radar["workflow_readiness"]
    assert workflow["status"] == "unavailable"
    assert workflow["broken_edges"] == []
    for key, value in workflow.items():
        if key.endswith(("total", "open", "backlog", "count")):
            assert value is None
        elif isinstance(value, dict):
            assert all(count is None for count in value.values())
    chat = radar["bare_chat_30d"]
    assert chat["status"] == "unavailable"
    assert chat["hotspots"] == []
    for key, value in chat.items():
        if key not in {"status", "window_days", "isolation_note", "hotspots"}:
            assert value is None


def test_skills_roi_snapshot_projects_and_persists_observed_capability_radar(tmp_path):
    source = tmp_path / "capability-radar.json"
    source.write_text(json.dumps(_capability_radar_fixture()), encoding="utf-8")
    report_path = Path(__file__).parent / "fixtures" / "skills_roi_report.json"
    payload = skills_roi_snapshot.write_snapshot(
        tmp_path / "skills-roi.json", report_path,
        query_runner=_daily_query_runner, icloud_sync_dir=tmp_path / "icloud",
        skills_repo=tmp_path / "skills", usage_jsonl=tmp_path / "usage.jsonl",
        clean_dir=tmp_path / "clean", raw_dir=tmp_path / "raw",
        quality_behavior=[], quality_judge={}, capability_radar_path=source,
    )
    _assert_capability_radar_observed(payload["capability_radar"])
    assert json.loads((tmp_path / "skills-roi.json").read_text())["capability_radar"] == payload["capability_radar"]
    mirror = tmp_path / "icloud" / "jobs" / "aidata-digest" / "skills-roi.json"
    assert json.loads(mirror.read_text())["capability_radar"] == payload["capability_radar"]


@pytest.mark.parametrize("source_case", ["missing", "corrupt", "wrong_schema", "non_object", "invalid_timestamp", "invalid_shape", "unreadable"])
def test_skills_roi_snapshot_capability_radar_unavailable_is_not_zero(tmp_path, source_case):
    path = tmp_path / "capability-radar.json"
    if source_case == "unreadable":
        path.mkdir()
    elif source_case == "corrupt":
        path.write_bytes(b"\xff")
    elif source_case != "missing":
        fixture = _capability_radar_fixture()
        if source_case == "wrong_schema":
            fixture["schema_version"] = "capability-radar/v2"
        elif source_case == "non_object":
            fixture = []
        elif source_case == "invalid_timestamp":
            fixture["generated_at"] = "not-a-timestamp"
        else:
            fixture["inventory"] = []
        path.write_text(json.dumps(fixture), encoding="utf-8")
    payload = skills_roi_snapshot.build_snapshot({}, [], skills_repo=tmp_path, capability_radar_path=path)
    _assert_capability_radar_unavailable(payload["capability_radar"])


def test_capability_radar_default_never_reads_host_in_pytest_and_env_precedes_guard(tmp_path, monkeypatch):
    source = tmp_path / "capability-radar.json"
    source.write_text(json.dumps(_capability_radar_fixture()), encoding="utf-8")
    monkeypatch.setattr(radar_bridge, "_DEFAULT_CAPABILITY_RADAR_PATH", source)
    monkeypatch.setenv("PYTEST_CURRENT_TEST", "hermetic-default")
    monkeypatch.delenv("CAPABILITY_RADAR_PATH", raising=False)
    radar = radar_bridge.load_capability_radar_summary()
    _assert_capability_radar_unavailable(radar)
    assert radar["reason"] == "hermetic_test_default"
    monkeypatch.setenv("CAPABILITY_RADAR_PATH", str(source))
    _assert_capability_radar_observed(radar_bridge.load_capability_radar_summary())
    monkeypatch.delenv("CAPABILITY_RADAR_PATH")
    monkeypatch.delenv("PYTEST_CURRENT_TEST")
    _assert_capability_radar_observed(radar_bridge.load_capability_radar_summary())
    monkeypatch.setenv("CAPABILITY_RADAR_PATH", "~/fixture-radar.json")
    monkeypatch.setenv("HOME", str(tmp_path))
    (tmp_path / "fixture-radar.json").write_text(source.read_text(), encoding="utf-8")
    _assert_capability_radar_observed(radar_bridge.load_capability_radar_summary())
    monkeypatch.setenv("CAPABILITY_RADAR_PATH", str(tmp_path / "missing.json"))
    _assert_capability_radar_observed(radar_bridge.load_capability_radar_summary(source))


@pytest.mark.parametrize("age_seconds, expected", [(7 * 86400, "observed"), (7 * 86400 + 1, "stale")])
def test_capability_radar_freshness_boundary_keeps_observed_counts(tmp_path, age_seconds, expected):
    reference = datetime(2026, 12, 5, tzinfo=timezone.utc)  # noqa: UP017
    fixture = _capability_radar_fixture()
    fixture["generated_at"] = (reference - timedelta(seconds=age_seconds)).isoformat()
    source = tmp_path / "capability-radar.json"
    source.write_text(json.dumps(fixture), encoding="utf-8")
    radar = radar_bridge.load_capability_radar_summary(source, reference_now=reference)
    assert radar["status"] == expected
    assert radar["inventory_layers"]["canonical_global"]["count"] == 33
    assert radar["inventory_layers"]["work_job"]["count"] is None
    assert radar["workflow_readiness"]["total_nodes"] == 40
    assert radar["bare_chat_30d"]["confirmed_bare_sessions"] == 48


def test_capability_radar_unavailable_layer_and_invalid_optional_counts_stay_null(tmp_path):
    fixture = _capability_radar_fixture()
    inventory = fixture["inventory"]
    inventory["layer3_work_job_skills"]["count"] = 0
    inventory["layer1_canonical_skills"]["count"] = True
    inventory["layer1_canonical_skills"].pop("skills")
    inventory["linked_collected_tools"]["repo_count"] = -1
    source = tmp_path / "capability-radar.json"
    source.write_text(json.dumps(fixture), encoding="utf-8")
    radar = radar_bridge.load_capability_radar_summary(source)
    assert radar["inventory_layers"]["work_job"]["count"] is None
    assert radar["inventory_layers"]["canonical_global"]["count"] is None
    assert radar["inventory_layers"]["canonical_global"]["synced_count"] is None
    assert radar["inventory_layers"]["linked_collected_tools"]["repo_count"] is None


def test_build_snapshot_normalizes_compact_skill_details_and_derives_source_as_of():
    full_report_path = Path(__file__).parent / "fixtures" / "skills_roi_report.json"
    report = json.loads(full_report_path.read_text(encoding="utf-8"))
    report["source_as_of"] = None
    report["S4_usage_and_r1"]["source_as_of"] = "2026-11-11T16:30:00+08:00"
    report["skill_details"] = [
        {
            "skill": "team-lead",
            "skill_md_bytes": 7755,
            "references": 2,
            "scripts": 3,
            "loads": 4,
        },
        {
            "skill": "agent-bootstrap",
            "skill_md_bytes": 4200,
            "references": 0,
            "scripts": 1,
            "eval_cases": 5,
            "loads": 0,
        },
    ]

    payload = skills_roi_snapshot.build_snapshot(report, [])

    assert payload["coverage_status"] == "healthy"
    assert "errors" not in payload
    assert payload["source_as_of"] == "2026-11-11T16:30:00+08:00"
    assert payload["diagnostics"]["source_as_of"] == "2026-11-11T16:30:00+08:00"
    details = payload["skill_details"]
    assert len(details) == 2
    assert details[0]["skill"] == "team-lead"
    assert details[0]["scope"] == "user"
    assert details[0]["references"] == []
    assert details[0]["references_count"] == 2
    assert details[0]["scripts"] == []
    assert details[0]["scripts_count"] == 3
    assert details[0]["eval_cases"] == []
    assert details[1]["eval_cases"] == []
    assert details[1]["eval_cases_count"] == 5
    assert payload["skill_retro"]["summary"]["hot_drawers_count"] == 0


def test_build_snapshot_derives_source_as_of_from_daily_when_sections_lack_timestamp_and_never_uses_window_end():
    full_report_path = Path(__file__).parent / "fixtures" / "skills_roi_report.json"
    report = json.loads(full_report_path.read_text(encoding="utf-8"))
    report["source_as_of"] = None
    for key in skills_roi_snapshot._SECTION_TYPES:
        section = report[key]
        if isinstance(section, dict):
            section["source_as_of"] = None
        elif isinstance(section, list):
            for pop in section:
                pop["source_as_of"] = None

    # Without daily watermarks, window_end / generated_at must never be substituted
    no_daily_payload = skills_roi_snapshot.build_snapshot(json.loads(json.dumps(report)), [])
    assert no_daily_payload["coverage_status"] == "error"
    assert no_daily_payload["source_as_of"] is None

    daily = [
        {"day": "2026-11-10", "source": "copilot_cli_skill", "skill": "team-lead", "n": 1, "sessions": 1, "source_as_of": "2026-11-10"},
        {"day": "2026-11-11", "source": "copilot_cli_skill", "skill": "team-lead", "n": 2, "sessions": 1, "source_as_of": "2026-11-11"},
    ]
    payload = skills_roi_snapshot.build_snapshot(report, daily)
    assert payload["coverage_status"] == "healthy"
    assert "errors" not in payload
    assert payload["source_as_of"] == "2026-11-11"


def test_synthesize_skill_retro_summary_handles_integer_references_and_scripts():
    report = {
        "ok": True,
        "window_cst": "30d",
        "window_start": "2026-10-13T00:00:00+08:00",
        "window_end": "2026-11-11T23:59:59+08:00",
        "source_as_of": "2026-11-11T14:00:00+08:00",
        "sample_size": 2,
        "coverage_status": "healthy",
        "skill_details": [
            {"skill": "team-lead", "references": 2, "scripts": 5, "loads": 1},
        ],
    }

    retro = skills_roi_snapshot._synthesize_skill_retro_summary(report)
    assert retro["ok"] is True
    assert retro["summary"]["hot_drawers_count"] == 0
    assert retro["summary"]["true_catcher_scripts_count"] == 0


def test_build_snapshot_rejects_malformed_skill_details_and_bool_references():
    full_report_path = Path(__file__).parent / "fixtures" / "skills_roi_report.json"
    base_report = json.loads(full_report_path.read_text(encoding="utf-8"))

    broken_only = {**base_report, "skill_details": [{"skill": "broken-only"}]}
    broken_payload = skills_roi_snapshot.build_snapshot(broken_only, [])
    assert broken_payload["coverage_status"] == "error"
    assert any("skill_details[0] missing" in err for err in broken_payload.get("errors", []))

    bool_refs = {
        **base_report,
        "skill_details": [
            {
                "skill": "team-lead",
                "scope": "user",
                "references": True,
                "scripts": [],
                "eval_cases": [],
            }
        ],
    }
    bool_payload = skills_roi_snapshot.build_snapshot(bool_refs, [])
    assert bool_payload["coverage_status"] == "error"
    assert any("skill_details[0].references must be a list" in err for err in bool_payload.get("errors", []))

    neg_refs = {
        **base_report,
        "skill_details": [
            {
                "skill": "team-lead",
                "scope": "user",
                "references": -1,
                "scripts": [],
                "eval_cases": [],
            }
        ],
    }
    neg_payload = skills_roi_snapshot.build_snapshot(neg_refs, [])
    assert neg_payload["coverage_status"] == "error"
    assert any("skill_details[0].references must be a list" in err for err in neg_payload.get("errors", []))

