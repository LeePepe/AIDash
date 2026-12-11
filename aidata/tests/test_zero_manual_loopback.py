"""Hermetic regression coverage for blocker visibility and unattended loopback."""

import json
import os
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock

import pytest
from L5_apps.digest import auto_loopback_sync as loopback
from L5_apps.digest import event_bridge, inbox
from L5_apps.digest.proposals import read_latest_records

pytestmark = pytest.mark.unit


@pytest.fixture
def provider(monkeypatch):
    monkeypatch.setattr(inbox.serve, "run_query", lambda *_: ([], []))
    return SimpleNamespace(name="linear", is_enabled=lambda: True,
                           promote_proposal=Mock(return_value=(0, "TIA-101")),
                           sync_status=Mock(return_value=0), parse_ref=lambda ref: None)


def _proposal(path, pid="goal-x", **extra):
    record = {"id": pid, "ts": "2026-12-05T00:00:00Z", "agent": "fixture",
              "title": "A completed improvement", "detail": "Evidence", "status": "pending", "revision": 3, **extra}
    with path.open("a", encoding="utf-8") as handle:
        handle.write(json.dumps(record) + "\n")
    return record


def _goal(root, name="goal-x", *, status="done", task_status="done", event="GOAL_DONE", evidence="commit=abcdef1", receipt=None):
    goal = root / name
    goal.mkdir(parents=True)
    text = (f"# Goal\n- Status: {status}\n- Linear: TIA-101\n\n## Tasks\n"
            f"| ID | Layer | Owner | Depends | Status | SHA |\n| T1 | L5 | Writer | - | {task_status} | - |\n\n"
            f"## Events\n- 2026-12-05T00:00:00Z | EVT={event} | {evidence}\n")
    (goal / "ledger.md").write_text(text, encoding="utf-8")
    if receipt:
        (goal / "receipts").mkdir()
        (goal / "receipts/T1.md").write_text(receipt, encoding="utf-8")
    return goal


def _pulse(tmp_path, **kwargs):
    return loopback.run_auto_loopback_sync(
        handoff_root=tmp_path / "handoff", proposals_path=tmp_path / "proposals.jsonl",
        watermark_path=tmp_path / "state/watermark.json",
        story_pool_script=tmp_path / "missing-story.py", skill_contract_script=tmp_path / "missing-contract.py", **kwargs)


@pytest.mark.parametrize("ref", ["goal-x", "gtt://goal-x", "gtt-blocker:goal-x", "gtt-blocker-goal-x"])
def test_blockers_visible_without_triage_creation(tmp_path, provider, ref):
    item = inbox.InboxItem("GTT 阻塞：goal-x（2 项阻塞）", "high", "卡顿", ref=ref, source="GTT Blocker")
    action = inbox.build_job_actions([item], proposals_path=tmp_path / "proposals.jsonl", provider=provider, sync_triage=True)[0]
    assert (action["id"], action["ref"]) == ("gtt-blocker-goal-x", "gtt://goal-x")
    assert (action["source"], action["status"], action["domain"]) == ("GTT Blocker", "blocked", "blockers")
    provider.promote_proposal.assert_not_called()
    ordinary = inbox.InboxItem("A normal decision", "high", "待决策", ref="proposal://normal", source="Retro")
    inbox.build_job_actions([ordinary], proposals_path=tmp_path / "proposals.jsonl", provider=provider, sync_triage=True)
    provider.promote_proposal.assert_called_once()


@pytest.mark.parametrize("decision", ["Approve", "Promote", "Approve to Todo", "Done", "Dismiss", "Confirm", "Resolve", "Snooze"])
@pytest.mark.parametrize("target", ["new-id", "legacy-source", "legacy-title", "proposal", "gtt-ref"])
def test_blocker_receipts_consumed_without_external_effects(tmp_path, provider, decision, target):
    path = tmp_path / "proposals.jsonl"
    _proposal(path, "gtt-prop", ref="gtt://goal-x", source="GTT Blocker")
    event = {"action": "acknowledgeJobAction", "job_id": "aidata-digest", "action_id": "item-goal-x",
             "responses": {"decision": decision}, "id": "receipt-1", "revision": 3}
    if target == "new-id":
        event["action_id"] = "gtt-blocker-goal-x"
    elif target == "legacy-source":
        event["source"] = "GTT Blocker"
    elif target == "legacy-title":
        event["title"] = "GTT 阻塞：goal-x"
    elif target == "proposal":
        event["action_id"] = "proposal-gtt-prop"
    else:
        event["ref"] = "gtt://goal-x"
    event.update(card_type="scheduledPulse", card_id="scheduled-pulse/aidata-digest",
                 item_ref=f"aidata-digest:{event['action_id']}|" + json.dumps([{"controlID": "decision", "value": decision}]))
    cursor = tmp_path / "cursor.json"
    result = event_bridge.process_user_events([event], proposals_path=path, provider=provider, cursor_path=cursor)
    assert result["resolved"] == (decision != "Snooze")
    assert result["ignored"] == (decision == "Snooze")
    assert result["promoted"] == result["errors"] == 0
    provider.promote_proposal.assert_not_called()
    provider.sync_status.assert_not_called()
    consumed = json.loads(cursor.read_text())["consumed"]
    assert len(consumed) == 1 and "receipt-1" in consumed[0]
    replay = event_bridge.process_user_events([event], proposals_path=path, provider=provider, cursor_path=cursor)
    assert replay["ignored"] == 1 and replay["resolved"] == 0


@pytest.mark.parametrize("action", ["star", "bookmark"])
@pytest.mark.parametrize("ref", ["gtt://goal-x", "gtt-blocker:goal-x", "proposal://gtt-prop", "retro://gtt-prop"])
def test_blocker_bookmarks_never_promote(tmp_path, provider, action, ref):
    path = tmp_path / "proposals.jsonl"
    _proposal(path, "gtt-prop", ref="gtt://goal-x", source="GTT Blocker")
    result = event_bridge.process_user_events([{"action": action, "item_ref": ref}], proposals_path=path, provider=provider)
    assert result["promoted"] == result["errors"] == 0 and result["ignored"] == 1
    provider.promote_proposal.assert_not_called()


@pytest.mark.parametrize("link", ["id", "ref", "origin_ref", "goal_id", "external_id", "linear_ref"])
def test_verified_closeout_idempotent_and_late_proposals(tmp_path, provider, link):
    _goal(tmp_path / "handoff")
    path = tmp_path / "proposals.jsonl"
    extra = {"id": "goal-x"} if link == "id" else {link: {"ref": "retro://goal-x", "origin_ref": "gtt://goal-x", "goal_id": "goal-x",
                                                       "external_id": "TIA-101", "linear_ref": "linear://TIA-101"}[link]}
    if link == "linear_ref":
        extra = {"ref": extra["linear_ref"]}
    pid = extra.pop("id", "unrelated-id")
    _proposal(path, pid, **extra)
    first = _pulse(tmp_path, provider=provider, sync_linear_done=True)
    assert first["proposals_resolved"] == 1 and first["goals_completed_verified"] == 1
    latest = read_latest_records(path)[pid]
    assert (latest["status"], latest["outcome"], latest["revision"]) == ("resolved", "auto_goal_done", 4)
    content = path.read_bytes()
    again = _pulse(tmp_path, provider=provider, sync_linear_done=True)
    assert again["proposals_resolved"] == 0 and path.read_bytes() == content
    provider.sync_status.assert_called_once_with("TIA-101", "done")
    provider.promote_proposal.assert_not_called()
    _proposal(path, "late", goal_id="goal-x")
    assert _pulse(tmp_path, provider=provider, sync_linear_done=True)["resolved_proposal_ids"] == ["late"]
    provider.sync_status.assert_called_once()
    watermark = tmp_path / "state/watermark.json"
    assert os.stat(watermark).st_mode & 0o777 == 0o600
    assert os.stat(watermark.parent).st_mode & 0o777 == 0o700
    assert not list(watermark.parent.glob(".watermark.json.*"))


@pytest.mark.parametrize("change", ["superseded", "cancelled", "header", "task", "queue", "queue-task", "negated", "unverified", "later-event", "failed", "symlink", "empty-queue", "markup-header"])
def test_invalid_completion_never_closes(tmp_path, provider, change):
    goal = _goal(tmp_path / "handoff", evidence="" if change in {"unverified", "negated"} else "commit=abcdef1",
                 event={"superseded": "GOAL_SUPERSEDED", "cancelled": "GOAL_CANCELLED"}.get(change, "GOAL_DONE"),
                 status="in_progress" if change == "header" else "done", task_status="in_review" if change == "task" else "done",
                 receipt="Do not record V5=PASS. Commit SHA: abcdef1" if change == "negated" else None)
    if change in {"queue", "queue-task"}:
        (goal / "queue.json").write_text(json.dumps({"status": "blocked" if change == "queue" else "done", "tasks": [{"status": "ready"}] if change == "queue-task" else []}))
    if change == "empty-queue":
        (goal / "queue.json").touch()
    if change == "markup-header":
        ledger = goal / "ledger.md"
        ledger.write_text(ledger.read_text().replace("- Status: done", "- **Status:** `in_progress`"))
    if change in {"later-event", "failed"}:
        with (goal / "ledger.md").open("a") as handle:
            handle.write("- 2026-12-05T01:00:00Z | EVT=GOAL_SUPERSEDED | old\n" if change == "later-event" else "- 2026-12-05T01:00:00Z | EVT=GOAL_DONE | V5=FAIL commit=abcdef1\n")
    if change == "symlink":
        (tmp_path / "handoff/linked").symlink_to(goal, target_is_directory=True)
        goal.rename(tmp_path / "external-goal")
    path = tmp_path / "proposals.jsonl"
    _proposal(path)
    result = _pulse(tmp_path, provider=provider, sync_linear_done=True)
    assert result["proposals_resolved"] == result["goals_completed_verified"] == 0
    assert read_latest_records(path)["goal-x"]["status"] == "pending"
    provider.sync_status.assert_not_called()


@pytest.mark.parametrize("evidence,receipt", [("PR=https://github.com/example/project/pull/42", None), ("", "Commit SHA: abcdef123\nV5=PASS\n")])
def test_pr_or_positive_receipt_provenance(tmp_path, evidence, receipt):
    _goal(tmp_path / "handoff", evidence=evidence, receipt=receipt)
    _proposal(tmp_path / "proposals.jsonl")
    assert _pulse(tmp_path)["proposals_resolved"] == 1


@pytest.mark.parametrize("wrapped", [False, True])
def test_downstream_delivery_and_private_roi_unwrap(tmp_path, monkeypatch, wrapped):
    root = tmp_path / "handoff"
    _goal(root)
    story, contract = tmp_path / "story.py", tmp_path / "contract.py"
    story.touch()
    contract.touch()
    report = tmp_path / "roi.json"
    roi = {"low_roi_proposals": [{"skill": "fixture", "consecutive_breaches": 2}]}
    report.write_text(json.dumps({"diagnostics": roi} if wrapped else roi))
    calls, staged = [], []

    def run(argv, **kwargs):
        calls.append(argv)
        assert kwargs["check"] is False
        if "ingest-completed-goals" in argv:
            assert "--handoff-root" in argv and str(root) in argv
            return SimpleNamespace(returncode=0, stdout=json.dumps({"ok": True, "auto_publish": False, "candidate_count": 1}))
        if "enqueue-evolution" in argv:
            path = Path(argv[argv.index("--from-roi-report") + 1])
            assert json.loads(path.read_text()) == roi
            if wrapped:
                assert path != report and os.stat(path).st_mode & 0o777 == 0o600
                staged.append(path)
            return SimpleNamespace(returncode=0, stdout=json.dumps({"ok": True, "enqueued_count": 1}))
        assert "auto-harvest-jev" in argv and "--all" in argv and kwargs["timeout"] == 90
        return SimpleNamespace(returncode=0, stdout=json.dumps({"ok": True, "total_added": 2}))

    monkeypatch.setattr(loopback.subprocess, "run", run)
    result = loopback.run_auto_loopback_sync(handoff_root=root, proposals_path=tmp_path / "proposals.jsonl",
                                           watermark_path=tmp_path / "state/watermark.json", story_pool_script=story,
                                           skill_contract_script=contract, roi_report_path=report, harvest_jev=True,
                                           story_pool_path=tmp_path / "pool.jsonl", evolution_queue_path=tmp_path / "queue.jsonl",
                                           jev_db_path=tmp_path / "falcon.sqlite")
    assert len(calls) == 3 and not result["warnings"]
    assert result["story_candidates"]["auto_publish"] is False
    assert result["skill_evolution"]["enqueued_count"] == 1 and result["jev_harvest"]["total_added"] == 2
    assert all(not path.exists() for path in staged)


def test_empty_roi_and_missing_jev_fail_open(tmp_path, monkeypatch):
    contract = tmp_path / "contract.py"
    contract.touch()
    report = tmp_path / "roi.json"
    report.write_text('{"low_roi_proposals": [], "skills": []}')
    run = Mock(return_value=SimpleNamespace(returncode=0, stdout='{"ok": true, "status": "db_not_found"}'))
    monkeypatch.setattr(loopback.subprocess, "run", run)
    result = loopback.run_auto_loopback_sync(handoff_root=tmp_path / "missing", proposals_path=tmp_path / "proposals.jsonl",
                                           watermark_path=tmp_path / "state/watermark.json", skill_contract_script=contract,
                                           roi_report_path=report, harvest_jev=True)
    assert result["ok"] and result["skill_evolution"]["status"] == "no_actionable_entries"
    assert result["jev_harvest"]["status"] == "db_not_found" and result["warnings"]
    run.assert_called_once()


def test_failed_linear_sync_retries_without_reopening_proposals(tmp_path, provider):
    _goal(tmp_path / "handoff")
    _proposal(tmp_path / "proposals.jsonl")
    provider.sync_status.side_effect = [1, 0]
    assert _pulse(tmp_path, provider=provider, sync_linear_done=True)["warnings"]
    result = _pulse(tmp_path, provider=provider, sync_linear_done=True)
    assert result["proposals_resolved"] == 0 and result["linear_done_synced"] == ["TIA-101"]
    assert provider.sync_status.call_count == 2


def test_cli_standalone_and_combined_loopback(tmp_path, monkeypatch, capsys):
    sync = Mock(return_value={"ok": True, "proposals_resolved": 1})
    bridge = Mock(return_value={"resolved": 2})
    monkeypatch.setattr(event_bridge, "run_auto_loopback_sync", sync)
    monkeypatch.setattr(event_bridge, "process_user_events", bridge)
    args = ["--auto-loopback", "--harvest-jev", "--handoff-root", str(tmp_path), "--roi-report", str(tmp_path / "roi.json")]
    assert event_bridge.main(args) == 0
    assert json.loads(capsys.readouterr().out)["auto_loopback"]["proposals_resolved"] == 1
    bridge.assert_not_called()
    assert sync.call_args.kwargs["harvest_jev"] is True and sync.call_args.kwargs["handoff_root"] == tmp_path
    assert event_bridge.main([*args, "--events-json", "[]"]) == 0
    combined = json.loads(capsys.readouterr().out)
    assert combined["resolved"] == 2 and "auto_loopback" in combined
    bridge.assert_called_once()


def test_default_config_paths_stay_hermetic(tmp_path, monkeypatch):
    _goal(tmp_path / "handoff")
    _proposal(tmp_path / "proposals.jsonl")
    monkeypatch.setattr(loopback.config, "PROPOSALS_PATH", tmp_path / "proposals.jsonl")
    run = Mock(side_effect=AssertionError("host script execution forbidden"))
    monkeypatch.setattr(loopback.subprocess, "run", run)
    result = loopback.run_auto_loopback_sync()
    assert result["ok"] and (tmp_path / "auto_loopback_watermark.json").is_file()
    run.assert_not_called()


def _legacy_wire_receipt():
    return {"id": "legacy-receipt", "action": "acknowledgeJobAction", "cardType": "scheduledPulse",
            "cardId": "scheduled-pulse/aidata-digest", "timestamp": "2026-12-05T00:00:00Z", "revision": 1,
            "itemRef": 'aidata-digest:item-goal-x|[{"controlID":"decision","value":"Approve"}]'}


@pytest.mark.parametrize("backing", ["actions", "ledger", "spec"])
def test_metadata_free_legacy_wire_blocker_never_promotes(tmp_path, provider, backing):
    actions = tmp_path / "actions.jsonl"
    root = tmp_path / "handoff"
    if backing == "actions":
        actions.write_text('malformed line\n' + json.dumps({"id": "item-goal-x", "source": "GTT Blocker",
                                                         "title": "GTT 阻塞：goal-x（2 项阻塞）", "ref": "goal-x"}) + '\n')
    else:
        (root / "goal-x").mkdir(parents=True)
        (root / "goal-x" / f"{backing}.md").write_text("# Existing goal\n")
    path, cursor = tmp_path / "proposals.jsonl", tmp_path / "cursor.json"
    event = _legacy_wire_receipt()
    result = event_bridge.process_user_events([event], proposals_path=path, provider=provider,
                                             cursor_path=cursor, job_actions_path=actions, handoff_roots=[root])
    assert result["resolved"] == 1 and result["promoted"] == result["errors"] == 0
    provider.promote_proposal.assert_not_called()
    provider.sync_status.assert_not_called()
    assert not path.exists()
    assert "legacy-receipt" in json.loads(cursor.read_text())["consumed"][0]
    replay = event_bridge.process_user_events([event], proposals_path=path, provider=provider,
                                             cursor_path=cursor, job_actions_path=actions, handoff_roots=[root])
    assert replay["ignored"] == 1 and replay["resolved"] == 0


def test_legacy_wire_lookup_defaults_do_not_read_host_state(tmp_path, provider, monkeypatch):
    root = tmp_path / "handoff"
    _goal(root)
    actions = tmp_path / "Library/Application Support/AIDash/jobs/aidata-digest/actions.jsonl"
    actions.parent.mkdir(parents=True)
    actions.write_text(json.dumps({"id": "item-goal-x", "source": "GTT Blocker"}) + '\n')
    monkeypatch.setattr(event_bridge, "HOME", tmp_path)
    monkeypatch.setattr(event_bridge.config, "GTT_HANDOFF_ROOTS", [root])
    result = event_bridge.process_user_events([_legacy_wire_receipt()], proposals_path=tmp_path / "proposals.jsonl", provider=provider)
    assert result["promoted"] == 1 and result["resolved"] == 0
    provider.promote_proposal.assert_called_once()


def test_large_roi_report_and_tail_goal_completion(tmp_path, monkeypatch):
    goal = _goal(tmp_path / "handoff", evidence="commit=abcdef1")
    ledger = goal / "ledger.md"
    text = ledger.read_text()
    text = text.replace("## Events\n", "## Events\n" + "- 2026-12-05T00:00:00Z | EVT=PROGRESS | Long-running goal evidence\n" * 1500)
    ledger.write_text(text)
    assert ledger.stat().st_size > 70 * 1024
    path = tmp_path / "proposals.jsonl"
    _proposal(path)
    roi = {"padding": "large report data " * 220_000,
           "low_roi_proposals": [{"skill": "fixture", "consecutive_breaches": 2}]}
    report, contract, queue = tmp_path / "skills-roi.json", tmp_path / "contract.py", tmp_path / "evolution.jsonl"
    report.write_text(json.dumps({"diagnostics": roi}))
    assert report.stat().st_size > 100 * 1024
    contract.touch()

    def run(argv, **kwargs):
        assert "enqueue-evolution" in argv
        unwrapped = Path(argv[argv.index("--from-roi-report") + 1])
        assert json.loads(unwrapped.read_text()) == roi
        output = Path(argv[argv.index("--queue-path") + 1])
        output.write_text(json.dumps(roi["low_roi_proposals"][0]) + '\n')
        return SimpleNamespace(returncode=0, stdout='{"ok": true, "enqueued_count": 1}')

    runner = Mock(side_effect=run)
    monkeypatch.setattr(loopback.subprocess, "run", runner)
    result = loopback.run_auto_loopback_sync(handoff_root=tmp_path / "handoff", proposals_path=path,
                                           watermark_path=tmp_path / "state/watermark.json", roi_report_path=report,
                                           story_pool_script=tmp_path / "missing-story.py", skill_contract_script=contract,
                                           evolution_queue_path=queue)
    assert result["goals_completed_verified"] == result["proposals_resolved"] == 1
    assert read_latest_records(path)["goal-x"]["status"] == "resolved"
    assert result["skill_evolution"]["enqueued_count"] == 1
    assert json.loads(queue.read_text())["skill"] == "fixture"
    assert not any("unreadable" in warning for warning in result["warnings"])
    runner.assert_called_once()


def test_oversized_ledger_is_rejected_not_partially_verified(tmp_path):
    goal = _goal(tmp_path / "handoff")
    with (goal / "ledger.md").open("a") as handle:
        handle.write("- More evidence\n" * 80_000)
        handle.write("- 2026-12-05T01:00:00Z | EVT=GOAL_CANCELLED | cancelled\n")
    _proposal(tmp_path / "proposals.jsonl")
    result = _pulse(tmp_path)
    assert result["goals_completed_verified"] == result["proposals_resolved"] == 0
    assert any("completion evidence unreadable" in warning for warning in result["warnings"])
    assert read_latest_records(tmp_path / "proposals.jsonl")["goal-x"]["status"] == "pending"


def test_auto_loopback_skips_unreadable_external_handoff_root(monkeypatch, tmp_path):
    _goal(tmp_path / "handoff")
    _proposal(tmp_path / "proposals.jsonl")
    monkeypatch.setattr(loopback.config, "is_external_dir_readable", lambda _p: False)
    result = _pulse(tmp_path)
    assert result["ok"] is True
    assert result["goals_scanned"] == 0
    assert result["story_candidates"] == {}

