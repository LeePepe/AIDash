"""Tests for the action-inbox aggregator (§M3, 需要处理什么).

Hermetic: serve.run_query is monkeypatched, proposals/log readers injected.
Covers bucket aggregation, per-bucket quotas, priority sort, and degradation.
"""

import os
import time

import pytest
from L5_apps.digest import inbox as inbox_mod
from L5_apps.digest.inbox import build_inbox
from L5_apps.digest.proposals import Proposal


@pytest.fixture
def fake_queries(monkeypatch):
    """Monkeypatch serve.run_query for the two inbox SQL queries."""
    def _run(name, params=None):
        if name == "inbox/stalled-prs":
            return ([("6750052", "cookie sync fix", 480.0, "b1", "WorkspaceA"),
                     ("6805136", "screenshot crash", 745.0, "b2", "WorkspaceA")],
                    ["pr_id", "title", "age_hours", "source_branch", "repo"])
        if name == "inbox/pending-issues":
            return ([("ABC-297", "Swift 6 migration", "blocked", "high"),
                     ("MY-1", "plain todo", "todo", "medium")],
                    ["identifier", "title", "status", "priority"])
        return ([], [])
    monkeypatch.setattr(inbox_mod.serve, "run_query", _run)


def _no_logs(_path):
    return ""


def _no_proposals():
    return []


@pytest.mark.unit
def test_learning_export_preserves_producer_metadata_after_linear_transfer(tmp_path):
    import json

    from L5_apps.digest import event_bridge
    from L5_apps.digest.todo_sync_provider import LinearTodoSyncProvider

    proposals = tmp_path / "proposals.jsonl"
    record = {
        "id": "learning-topic", "ts": "2026-11-12T00:00:00Z", "agent": "knowledge-digest",
        "title": "What is the uncovered mechanism?", "detail": "Concrete cited evidence", "priority": "high",
        "status": "pending", "source": "Learning", "scope": "personal", "learning_state": "proposed",
        "ref": "learning-topic://topic", "origin_ref": "learning-topic://topic", "topic_key": "topic",
        "revision": 3, "why_now": "A real coverage gap", "source_uri": "https://example.test/article",
        "coverage_refs": ["concepts/prior.md"], "evidence": "commit abc123", "freshness": "7d CST · observed 2026-11-11",
        "window_cst": "7d", "source_as_of": "2026-11-11", "sample_size": 2, "coverage_status": "partial",
    }
    proposals.write_text(json.dumps(record) + "\n", encoding="utf-8")
    script = tmp_path / "linear.py"
    script.write_text("# fixture only")
    statuses = []
    provider = LinearTodoSyncProvider(script_path=script,
        idea_runner=lambda *_: (0, "TIA-123"), status_runner=lambda ident, state: statuses.append((ident, state)) or 0)
    item = inbox_mod.InboxItem(record["title"], "high", "待决策", ref=record["ref"], category="decision", source="Learning")
    actions = inbox_mod.build_job_actions([item], proposals_path=proposals, provider=provider, sync_triage=True)
    action = actions[0]
    assert action["ref"] == "linear://TIA-123"
    assert action["revision"] == 4
    for key in ("topic_key", "origin_ref", "why_now", "source_uri", "coverage_refs", "evidence", "freshness", "scope", "source_as_of", "sample_size"):
        assert action[key] == record[key]
    transferred = json.loads(proposals.read_text().splitlines()[-1])
    assert transferred["learning_state"] == "transferred"
    assert transferred["source"] == "Learning"
    assert transferred["why_now"] == record["why_now"]
    cached = inbox_mod.build_job_actions([inbox_mod.InboxItem(record["title"], "high", "计划", ref="linear://TIA-123", source="Linear")], proposals_path=proposals)[0]
    assert cached["topic_key"] == "topic" and cached["source"] == "Learning"
    result = event_bridge.process_user_events([{
        "id": "decision-after-transfer", "revision": action["revision"], "action": "acknowledgeJobAction",
        "cardType": "scheduledPulse", "cardId": "scheduled-pulse/aidata-digest",
        "itemRef": 'aidata-digest:linear-TIA-123|[{"controlID":"decision","value":"Approve"}]',
    }], proposals_path=proposals, provider=provider, local_todos_path=tmp_path / "todos.jsonl")
    assert result["promoted"] == 1
    assert statuses == [("TIA-123", "Todo")]
    assert event_bridge.read_all_latest(proposals)[record["id"]].learning_state == "approved"


@pytest.mark.unit
def test_transfer_does_not_overwrite_newer_owner_decision(tmp_path):
    import json

    from L5_apps.digest.proposals import append_jsonl_locked, jsonl_lock
    from L5_apps.digest.todo_sync_provider import LinearTodoSyncProvider

    proposals = tmp_path / "proposals.jsonl"
    record = {"id": "learning-topic", "ts": "2026-11-12T00:00:00Z", "agent": "knowledge-digest",
        "title": "Explore one question", "detail": "Concrete evidence", "priority": "high", "status": "pending",
        "ref": "learning-topic://topic", "topic_key": "topic", "source": "Learning", "scope": "personal", "revision": 1}
    proposals.write_text(json.dumps(record) + "\n")
    newer = {**record, "revision": 2, "status": "learned", "learning_state": "learned", "outcome": "owner_reported"}
    script = tmp_path / "linear.py"
    script.write_text("# fixture only")

    def promoted(*_):
        with jsonl_lock(proposals):
            append_jsonl_locked(proposals, newer)
        return 0, "TIA-123"

    provider = LinearTodoSyncProvider(script_path=script, idea_runner=promoted)
    item = inbox_mod.InboxItem(record["title"], "high", "待决策", ref=record["ref"], source="Learning")
    assert inbox_mod.build_job_actions([item], proposals_path=proposals, provider=provider, sync_triage=True) == []
    assert json.loads(proposals.read_text().splitlines()[-1]) == newer


@pytest.mark.unit
def test_aggregates_stalls_and_issues(fake_queries):
    items = build_inbox(0.0, proposals_reader=_no_proposals, log_reader=_no_logs)
    buckets = {it.bucket for it in items}
    assert "卡顿" in buckets
    titles = " ".join(it.title for it in items)
    assert "PR 卡 20 天" in titles          # 480h → 20 days
    assert "ABC-297" in titles              # blocked issue


@pytest.mark.unit
def test_blocked_is_high_todo_is_medium_or_planned(fake_queries):
    items = build_inbox(0.0, proposals_reader=_no_proposals, log_reader=_no_logs)
    wsa = next(it for it in items if "ABC-297" in it.title)
    assert wsa.priority == "high" and wsa.bucket == "卡顿"
    todo = [it for it in items if "plain todo" in it.title]
    if todo:
        assert todo[0].bucket == "计划"


@pytest.mark.unit
def test_proposals_surface_as_decisions(fake_queries):
    def _props():
        return [Proposal("p1", "t", "pm-agent", "立项 X", "", "high", "pending")]
    items = build_inbox(0.0, proposals_reader=_props, log_reader=_no_logs)
    dec = [it for it in items if it.bucket == "待决策"]
    assert dec and "pm-agent" in dec[0].title and dec[0].priority == "high"


@pytest.mark.unit
def test_downgrade_finding_over_threshold(fake_queries):
    items = build_inbox(3403.0, proposals_reader=_no_proposals, log_reader=_no_logs)
    find = [it for it in items if it.bucket == "发现"]
    assert find and "$3403" in find[0].title


@pytest.mark.unit
def test_downgrade_finding_below_threshold_absent(fake_queries):
    items = build_inbox(100.0, proposals_reader=_no_proposals, log_reader=_no_logs)
    assert not [it for it in items if it.bucket == "发现"]


@pytest.mark.unit
def test_error_logs_become_high_stalls(fake_queries):
    def _log(path):
        return "2026-07-18 push failed" if "push" in str(path) else ""
    items = build_inbox(0.0, proposals_reader=_no_proposals, log_reader=_log)
    errs = [it for it in items if "报错" in it.title]
    assert errs and errs[0].priority == "high"


@pytest.mark.unit
def test_quota_prevents_stall_wall(monkeypatch):
    # 20 stalled PRs must not crowd out a pending decision.
    def _run(name, params=None):
        if name == "inbox/stalled-prs":
            return ([(str(i), f"pr{i}", 200.0 + i, "b", "R") for i in range(20)],
                    ["pr_id", "title", "age_hours", "source_branch", "repo"])
        return ([], [])
    monkeypatch.setattr(inbox_mod.serve, "run_query", _run)

    def _props():
        return [Proposal("p1", "t", "a", "decide me", "", "high", "pending")]
    items = build_inbox(0.0, proposals_reader=_props, log_reader=_no_logs)
    stalls = [it for it in items if it.bucket == "卡顿"]
    decisions = [it for it in items if it.bucket == "待决策"]
    assert len(stalls) <= 5              # quota caps stalls
    assert decisions                     # decision still present


@pytest.mark.unit
def test_degrades_when_query_raises(monkeypatch):
    def _boom(name, params=None):
        raise RuntimeError("db gone")
    monkeypatch.setattr(inbox_mod.serve, "run_query", _boom)
    # Must not raise; buckets that failed are just empty.
    items = build_inbox(0.0, proposals_reader=_no_proposals, log_reader=_no_logs)
    assert isinstance(items, list)


@pytest.mark.unit
def test_sorted_high_before_medium(fake_queries):
    items = build_inbox(3403.0, proposals_reader=_no_proposals, log_reader=_no_logs)
    prios = [inbox_mod._PRIO_RANK[it.priority] for it in items]
    assert prios == sorted(prios)        # non-decreasing priority rank


def test_retro_signals_surface_and_build_inbox(monkeypatch):
    queries = {
        "retro/gtt_scorecard": (
            [
                ("goal-1", "blocked", 2),
                ("goal-1", "blocked", 2),
                ("goal-2", "active", 1),
            ],
            ["goal_id", "actual_status", "task_blocked_count"],
        ),
        "retro/ci_health_and_noise": (
            [("repo-a", 3), ("repo-b", 1)],
            ["repo_key", "config_noise_job_count"],
        ),
        "retro/workspace_hygiene_reclaim": (
            [("repo-a", 2), ("repo-b", 1)],
            ["repo_key", "reclaimable_count"],
        ),
    }

    def run_query(name, params=None):
        return queries.get(name, ([], []))

    monkeypatch.setattr(inbox_mod.serve, "run_query", run_query)

    signals = inbox_mod._retro_signals()
    titles = " ".join(item.title for item in signals)
    assert "GTT 阻塞：goal-1（2 项阻塞）" in titles
    assert "CI 配置噪音 4 次（如 repo-a）" in titles
    assert "3 个已合并洁净 Worktree" in titles
    assert len([item for item in signals if item.ref == "goal-1"]) == 1

    items = build_inbox(
        proposals_reader=_no_proposals, log_reader=_no_logs)
    assert any("GTT 阻塞" in item.title for item in items)


def test_retro_signals_degrade_cleanly(monkeypatch):
    def run_query(name, params=None):
        if name == "retro/gtt_scorecard":
            raise RuntimeError("missing table")
        if name == "retro/ci_health_and_noise":
            return ([], [])
        raise ValueError("unavailable")

    monkeypatch.setattr(inbox_mod.serve, "run_query", run_query)

    assert inbox_mod._retro_signals() == []
    assert inbox_mod.build_inbox(
        proposals_reader=_no_proposals, log_reader=_no_logs) == []


@pytest.mark.unit
def test_inbox_skips_done_goals_and_preserves_proposal_ref(monkeypatch):
    def run_query(name, params=None):
        if name == "retro/gtt_scorecard":
            return ([("done-goal", "done", 4), ("open-goal", "blocked", 1)],
                    ["goal_id", "actual_status", "task_blocked_count"])
        return ([], [])

    monkeypatch.setattr(inbox_mod.serve, "run_query", run_query)
    signals = inbox_mod._retro_signals()
    assert all("done-goal" not in item.title for item in signals)

    items = inbox_mod._proposals(
        lambda: [Proposal("proposal://p1", "t", "agent", "title", "", "high", "pending")]
    )
    assert items[0].ref == "proposal://p1"


@pytest.mark.unit
def test_stalled_pr_older_than_thirty_days_is_not_actionable(monkeypatch):
    def run_query(name, params=None):
        if name == "inbox/stalled-prs":
            return ([
                ("old", "old PR", 31 * 24, "b", "R"),
                ("fresh", "fresh PR", 20 * 24, "b", "R"),
            ], ["pr_id", "title", "age_hours", "source_branch", "repo"])
        return ([], [])

    monkeypatch.setattr(inbox_mod.serve, "run_query", run_query)
    items = build_inbox(0.0, proposals_reader=_no_proposals, log_reader=_no_logs)
    titles = " ".join(item.title for item in items)
    assert "old PR" not in titles
    assert "fresh PR" in titles


@pytest.mark.unit
def test_old_cron_log_line_is_not_actionable(tmp_path):
    log = tmp_path / "cron-errors.log"
    log.write_text("2026-10-01T04:00:00Z — old failure\n", encoding="utf-8")
    old = time.time() - 8 * 24 * 60 * 60
    os.utime(log, (old, old))
    assert inbox_mod._default_log_reader(log) == ""


@pytest.mark.unit
def test_recent_embedded_cron_timestamp_is_actionable(tmp_path):
    from datetime import datetime, timedelta, timezone

    recent_iso = (datetime.now(timezone.utc) - timedelta(days=1)).strftime("%Y-%m-%dT%H:%M:%SZ")  # noqa: UP017 - Python 3.9 compatibility
    log = tmp_path / "cron-errors.log"
    log.write_text(f"{recent_iso} — recent failure\n", encoding="utf-8")
    old = time.time() - 8 * 24 * 60 * 60
    os.utime(log, (old, old))
    assert "recent failure" in inbox_mod._default_log_reader(log)


@pytest.mark.unit
def test_pending_issues_emits_canonical_linear_ref_for_tia_items(monkeypatch):
    def run_query(name, params=None):
        if name == "inbox/pending-issues":
            return (
                [
                    ("TIA-90", "Voice todo from VoxPocket", "todo", "high"),
                    ("MY-12", "Legacy multica todo", "todo", "medium"),
                ],
                ["identifier", "title", "status", "priority"],
            )
        return ([], [])

    monkeypatch.setattr(inbox_mod.serve, "run_query", run_query)
    items = inbox_mod._pending_issues()
    assert len(items) == 2
    assert items[0].ref == "linear://TIA-90"
    assert items[1].ref == "MY-12"


@pytest.mark.unit
def test_mail_and_work_watch_signals_surface_in_build_inbox(tmp_path, monkeypatch):
    import sqlite3

    monkeypatch.setattr(inbox_mod.serve, "run_query", lambda *_a, **_k: ([], []))
    teams_db = tmp_path / "work_teams_bridge.db"
    with sqlite3.connect(teams_db) as conn:
        conn.execute(
            "CREATE TABLE work_teams_item ("
            "item_id TEXT, cursor TEXT, dedup_key TEXT, channel_kind TEXT, "
            "sender_alias TEXT, title_preview TEXT, summary_preview TEXT, "
            "has_mention INTEGER, needs_reply INTEGER, priority TEXT, replied INTEGER)"
        )
        conn.execute(
            "INSERT INTO work_teams_item VALUES "
            "('wt-1', '20261111T040000Z#wt-1', 'teams:wt-1', 'teams_mention', "
            "'alice', 'Please review Q4 architecture', 'Need sign-off', 1, 1, 'high', 0), "
            "('wt-2', '20261111T030000Z#wt-2', 'teams:wt-2', 'teams_mention', "
            "'bob', 'Already replied thread', 'Done', 1, 1, 'high', 1)"
        )

    mail_db = tmp_path / "mail_inbox.db"
    with sqlite3.connect(mail_db) as conn:
        conn.execute(
            "CREATE TABLE mail_inbox_item ("
            "item_id TEXT, cursor TEXT, dedup_key TEXT, sender_domain TEXT, "
            "subject_preview TEXT, snippet_preview TEXT, has_mention INTEGER, "
            "is_todo INTEGER, priority TEXT, replied INTEGER)"
        )
        conn.execute(
            "INSERT INTO mail_inbox_item VALUES "
            "('m-1', '20261111T050000Z#m-1', 'mail:m-1', 'corp.example.com', "
            "'Action required: approve release', 'Urgent todo', 0, 1, 'high', 0)"
        )

    items = build_inbox(
        0.0,
        proposals_reader=_no_proposals,
        log_reader=_no_logs,
        mail_db_path=mail_db,
        teams_db_path=teams_db,
        personal_only=False,
    )
    refs = [it.ref for it in items]
    titles = " | ".join(it.title for it in items)
    assert "teams:wt-1" in refs
    assert "teams:wt-2" not in refs
    assert "mail:m-1" in refs
    assert "[Teams @我] alice" in titles
    assert "[邮件待办] corp.example.com" in titles


@pytest.mark.unit
def test_inbox_surfaces_skill_roi_proposals_and_retro_signals(monkeypatch):
    def run_query(name, params=None):
        if name == "retro/skill_roi_diagnostics":
            return (
                [("my-designer", 0.32, 0.75, 0.50)],
                ["skill", "roi_score", "unpracticed_rate", "r1_pass_rate"],
            )
        return ([], [])

    monkeypatch.setattr(inbox_mod.serve, "run_query", run_query)
    signals = inbox_mod._retro_signals()
    assert any(it.ref == "skill-roi://my-designer" and "ROI 偏低" in it.title for it in signals)

    props = inbox_mod._proposals(
        lambda: [
            Proposal(
                "skill-roi-my-designer",
                "2026-11-11T00:00:00Z",
                "retro-loop",
                "[Skill ROI] 优化 my-designer",
                "detail",
                "high",
                "pending",
                ref="skill-roi://my-designer",
            )
        ]
    )
    assert props[0].ref == "skill-roi://my-designer"


@pytest.mark.unit
def test_personal_only_filter_strips_bing_flightbook_and_maps_learning_four_domains(monkeypatch):
    monkeypatch.setattr(
        inbox_mod.serve,
        "run_query",
        lambda name, params=None: (
            [
                ("TIA-10", "[Bing] Work search pipeline", "todo", "high"),
                ("TIA-11", "[FlightBook] Work travel bot", "blocked", "high"),
                ("TIA-12", "Personal AIDash 4-domain UI", "in_progress", "medium"),
            ],
            ["identifier", "title", "status", "priority"],
        )
        if name == "inbox/pending-issues"
        else ([], []),
    )
    learning_prop = Proposal(
        "learning-jp-mixed-script-line-breaking",
        "2026-11-12T00:00:00Z",
        "knowledge-digest",
        "日文/CJK 与拉丁文混排中，字体回退与行首行末禁则如何共同避免断行错误？",
        "为什么现在学：repos/awesome-cjk-design-md · 来源依据：https://github.com/kzhrknt/awesome-design-md-jp",
        "medium",
        "pending",
        ref="learning-topic://jp-mixed-script-line-breaking",
        source="Learning",
        scope="personal",
        topic_key="jp-mixed-script-line-breaking",
    )
    items = build_inbox(0.0, proposals_reader=lambda: [learning_prop], log_reader=_no_logs)
    titles = " | ".join(it.title for it in items)
    assert "[Bing]" not in titles
    assert "[FlightBook]" not in titles
    assert "Personal AIDash 4-domain UI" in titles
    assert any(it.source == "Learning" and it.bucket == "待决策" for it in items)

    actions = inbox_mod.build_job_actions(items, proposals_path=None)
    by_id = {a["id"]: a for a in actions}
    assert "learning-jp-mixed-script-line-breaking" in by_id
    l_act = by_id["learning-jp-mixed-script-line-breaking"]
    assert l_act["source"] == "Learning"
    assert l_act["domain"] == "decisions"
    assert l_act["status"] == "triage"
    assert l_act["controls"][0]["options"] == ["Approve", "Snooze 7d", "Done", "Dismiss"]
    assert by_id["linear-TIA-12"]["domain"] == "planned"


@pytest.mark.unit
def test_retro_signals_never_emits_zero_blocked_items(monkeypatch):
    def run_query(name, params=None):
        if name == "retro/gtt_scorecard":
            return (
                [
                    ("goal-stale-blocked", "blocked", 0),
                    ("goal-null-blocked", "blocked", None),
                    ("goal-real-blocked", "blocked", 2),
                ],
                ["goal_id", "actual_status", "task_blocked_count"],
            )
        return ([], [])

    monkeypatch.setattr(inbox_mod.serve, "run_query", run_query)
    signals = inbox_mod._retro_signals()
    titles = " | ".join(item.title for item in signals)
    assert "0 项阻塞" not in titles
    assert "goal-stale-blocked" not in titles
    assert "goal-null-blocked" not in titles
    assert "GTT 阻塞：goal-real-blocked（2 项阻塞）" in titles


@pytest.mark.unit
def test_proposals_ttl_filters_stale_auto_diagnostics_but_keeps_fresh_and_pinned(monkeypatch):
    from datetime import datetime, timezone

    now = datetime(2026, 12, 4, 8, 0, 0, tzinfo=timezone.utc)  # noqa: UP017
    monkeypatch.setattr(inbox_mod.serve, "run_query", lambda *_a, **_k: ([], []))

    proposals = [
        Proposal(
            "stale-retro-1",
            "2026-11-10T00:00:00Z",
            "retro-loop",
            "24 天前陈旧复盘提案",
            "stale",
            "high",
            "pending",
            ref="retro://stale-retro-1",
            source_as_of="2026-11-10",
        ),
        Proposal(
            "stale-learning-1",
            "2026-11-12T00:00:00Z",
            "knowledge-digest",
            "22 天前陈旧知识提案",
            "stale learning",
            "high",
            "pending",
            ref="learning-topic://stale-learning-1",
            source="Learning",
        ),
        Proposal(
            "pinned-retro-1",
            "2026-11-01T00:00:00Z",
            "retro-loop",
            "人工置顶的长期提案",
            "pinned",
            "high",
            "pending",
            ref="retro://pinned-retro-1",
            pinned=True,
        ),
        Proposal(
            "fresh-retro-1",
            "2026-11-28T00:00:00Z",
            "retro-loop",
            "6 天内新鲜复盘提案",
            "fresh",
            "high",
            "pending",
            ref="retro://fresh-retro-1",
            source_as_of="2026-11-28",
        ),
        Proposal(
            "fresh-learning-1",
            "2026-12-01T00:00:00Z",
            "knowledge-digest",
            "3 天内新鲜学习提案",
            "fresh learning",
            "medium",
            "pending",
            ref="learning-topic://fresh-learning-1",
            source="Learning",
        ),
    ]

    items = build_inbox(
        0.0,
        proposals_reader=lambda: proposals,
        log_reader=_no_logs,
        now=now,
    )
    decisions = [it for it in items if it.bucket == "待决策"]
    refs = [it.ref for it in decisions]
    assert "retro://stale-retro-1" not in refs
    assert "learning-topic://stale-learning-1" not in refs
    assert refs == [
        "retro://pinned-retro-1",
        "retro://fresh-retro-1",
        "learning-topic://fresh-learning-1",
    ]


@pytest.mark.unit
def test_proposals_coerce_preserves_source_as_of_and_pinned(tmp_path):
    import json

    from L5_apps.digest.proposals import read_pending

    proposals_file = tmp_path / "proposals.jsonl"
    proposals_file.write_text(
        json.dumps(
            {
                "id": "prop-meta-1",
                "ts": "2026-11-01T00:00:00Z",
                "agent": "retro-loop",
                "title": "Pinned proposal",
                "source_as_of": "2026-12-01",
                "pinned": True,
            },
            ensure_ascii=False,
        )
        + "\n",
        encoding="utf-8",
    )
    loaded = read_pending(proposals_file)
    assert len(loaded) == 1
    assert loaded[0].source_as_of == "2026-12-01"
    assert loaded[0].pinned is True


