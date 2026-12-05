from __future__ import annotations

import json
from pathlib import Path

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


