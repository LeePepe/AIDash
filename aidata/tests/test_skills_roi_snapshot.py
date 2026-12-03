from __future__ import annotations

import json
from pathlib import Path

from L5_apps.digest import skills_roi_snapshot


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
