import sqlite3
from pathlib import Path

import pytest
from adapters import gtt_ledger, gtt_receipt, workspace_hygiene


@pytest.mark.unit
def test_gtt_ledger_normalizes_events_with_content_uid(monkeypatch):
    raw = [{
        "machine_id": "mac-mini",
        "goal_id": "demo",
        "record_type": "ledger",
        "content": (
            "# Goal: demo\n"
            "| task | status |\n"
            "| tk1 | done |\n"
            "- 2026-10-28T01:00:00+08:00 | EVT=DONE | id=E1 task=tk1 "
            "ref=PR#12 note=finished\n"
        ),
    }]
    captured = {}
    monkeypatch.setattr(gtt_ledger, "read_raw", lambda _source: raw)

    def capture(source, table, ddl, rows, columns):
        captured[table] = (rows, columns)
        return len(rows)

    monkeypatch.setattr(gtt_ledger, "write_clean", capture)
    assert gtt_ledger.normalize() == 1
    digest = __import__("hashlib").sha256(
        b"- 2026-10-28T01:00:00+08:00 | EVT=DONE | id=E1 task=tk1 ref=PR#12 note=finished"
    ).hexdigest()
    assert captured["gtt_event"][0][0]["event_uid"] == f"mac-mini:demo:E1:{digest}"
    assert captured["gtt_event"][0][0]["pr_number"] == 12


@pytest.mark.unit
def test_gtt_ledger_pipe_fields_and_resolved_blocker(monkeypatch):
    raw = [{
        "machine_id": "mac-mini", "goal_id": "demo", "record_type": "ledger",
        "content": (
            "## Tasks\n| Task | Status |\n| --- | --- |\n| tk1 | done |\n"
            "- 2026-10-28T01:00:00+08:00 | EVT=TASK_BLOCKED | id=E1 | task=tk1 | blocker_class=ci\n"
            "- 2026-10-28T02:00:00+08:00 | EVT=RESOLVED | id=E2 | note=repo=handoff\n"
        ),
    }]
    captured = {}
    monkeypatch.setattr(gtt_ledger, "read_raw", lambda _source: raw)
    def capture(_source, table, _ddl, rows, _columns):
        captured[table] = rows
        return len(rows)
    monkeypatch.setattr(gtt_ledger, "write_clean", capture)
    assert gtt_ledger.normalize() == 2
    assert captured["gtt_event"][0]["task_id"] == "tk1"
    goal = captured["goal"][0]
    assert goal["static_header_status"] == "done"
    assert goal["derived_actual_status"] == "in_progress"
    assert captured["gtt_event"][0]["blocker_class"] == "ci"


@pytest.mark.unit
def test_gtt_ledger_normalizes_offset_machine_and_active_blockers(monkeypatch):
    raw = [{
        "machine_id": "MAC-MINI",
        "goal_id": "demo",
        "record_type": "ledger",
        "content": (
            "- **状态**: in_progress\n"
            "- 2026-10-28T01:00:00+0800 | EVT=TASK_BLOCKED | id=E1 | task=tk1\n"
            "- 2026-10-28T02:00:00+0800 | EVT=RESOLVED | id=E2 | task=tk1\n"
        ),
    }]
    captured = {}
    monkeypatch.setattr(gtt_ledger, "read_raw", lambda _source: raw)
    monkeypatch.setattr(
        gtt_ledger, "write_clean",
        lambda _source, table, _ddl, rows, _columns: captured.setdefault(table, rows) or len(rows),
    )
    gtt_ledger.normalize()
    assert captured["goal"][0]["machine_id"] == "mac-mini"
    assert captured["goal"][0]["static_header_status"] == "active"
    assert captured["goal"][0]["task_blocked_count"] == 0
    assert captured["gtt_event"][0]["ts"].endswith("+08:00")


@pytest.mark.unit
def test_gtt_ledger_strips_markdown_backticks_from_event_timestamp(monkeypatch):
    raw = [{
        "machine_id": "mac-mini",
        "goal_id": "demo",
        "record_type": "ledger",
        "content": (
            "# Goal: demo\n"
            "- `2026-11-18T15:40:00+08:00` | EVT=SPEC_READY | id=E1 | note=clean\n"
        ),
    }]
    captured = {}
    monkeypatch.setattr(gtt_ledger, "read_raw", lambda _source: raw)
    monkeypatch.setattr(
        gtt_ledger, "write_clean",
        lambda _source, table, _ddl, rows, _columns: captured.setdefault(table, rows) or len(rows),
    )
    gtt_ledger.normalize()
    assert captured["gtt_event"][0]["ts"] == "2026-11-18T15:40:00+08:00"
    assert captured["goal"][0]["created_at"] == "2026-11-18T15:40:00+08:00"


@pytest.mark.unit
def test_gtt_receipt_accepts_bundle_style_record(monkeypatch):
    raw = [{
        "machine_id": "macbook",
        "goal_id": "demo",
        "record_type": "receipt",
        "rel_path": "demo/receipts/writer-r1.md",
        "content": "- **Status**: completed\n- **Role / Model**: writer / gpt-5.6-luna\n"
                   "Commit/head: abcdef1234567\nTimestamp: 2026-10-28T01:00:00+08:00\n",
    }]
    captured = {}
    monkeypatch.setattr(gtt_receipt, "read_raw", lambda _source: raw)
    monkeypatch.setattr(gtt_receipt, "_profiles", list)

    def capture(source, table, ddl, rows, columns):
        captured[table] = rows
        return len(rows)

    monkeypatch.setattr(gtt_receipt, "write_clean", capture)
    assert gtt_receipt.normalize() == 1
    assert captured["task_run"][0]["goal_uid"] == "macbook:demo"
    assert captured["task_run"][0]["round_no"] == 1
    assert captured["task_run"][0]["receipt_uid"] == "macbook:demo/receipts/writer-r1.md"


@pytest.mark.unit
def test_gtt_receipt_normalize_writes_real_sqlite_with_quoted_escape(monkeypatch, tmp_path):
    import cleanio

    raw = [{
        "machine_id": "macbook",
        "goal_id": "demo",
        "record_type": "receipt",
        "rel_path": "demo/receipts/reviewer-r1.md",
        "skills_used": '["team-lead", "aidash-metrics"]',
        "content": (
            "- **Status**: failed\n"
            "- **Role / Model**: code_reviewer / gemini-4-argon\n"
            "- **Verdict**: FAIL\n"
            "- **Findings**: [IMPL_BUG] EV-001 gate catch\n"
            "Timestamp: 2026-10-28T01:00:00+08:00\n"
        ),
    }]
    monkeypatch.setattr(gtt_receipt, "read_raw", lambda _source: raw)
    monkeypatch.setattr(gtt_receipt, "_profiles", list)
    monkeypatch.setattr(cleanio, "CLEAN_DIR", tmp_path)
    monkeypatch.setattr(cleanio, "clean_path", lambda source: tmp_path / f"{source}.db")
    assert gtt_receipt.normalize() == 1
    with sqlite3.connect(tmp_path / "gtt_receipt.db") as conn:
        row = conn.execute(
            'SELECT skills_used, eval_case, interception, "escape" FROM task_run'
        ).fetchone()
    assert row == ('["aidash-metrics", "team-lead"]', "EV-001", 1, 1)


@pytest.mark.unit
def test_gtt_receipt_maps_hyphenated_role_and_failure(monkeypatch):
    raw = [{
        "machine_id": "MACBOOK",
        "goal_id": "demo",
        "record_type": "receipt",
        "rel_path": "demo/receipts/demo-writer-escalated-r1.md",
        "content": (
            "- **Task**: TK1\n"
            "- **Role / Model**: writer-escalated / gpt\n"
            "- **Outcome**: FAILED_CHECK\n"
            "- **Updated**: 2026-10-28T01:00:00+0800\n"
        ),
    }]
    captured = {}
    monkeypatch.setattr(gtt_receipt, "read_raw", lambda _source: raw)
    monkeypatch.setattr(gtt_receipt, "_profiles", list)
    monkeypatch.setattr(
        gtt_receipt, "write_clean",
        lambda _source, table, _ddl, rows, _columns: captured.setdefault(table, rows) or len(rows),
    )
    gtt_receipt.normalize()
    row = captured["task_run"][0]
    assert row["task_id"] == "demo"
    assert row["role_name"] == "writer_escalated"
    assert row["machine_id"] == "macbook"
    assert row["status"] == "failed" and row["v5_verdict"] == "FAIL"


@pytest.mark.unit
def test_profiles_have_fallback_roles(monkeypatch):
    monkeypatch.setattr(gtt_receipt, "GTT_RUNTIME_PROFILES_YAML", Path("/missing/profiles.yaml"))
    roles = gtt_receipt._profiles()
    assert any(row["role_name"] == "writer" and row["cli_tool"] == "copilot"
               for row in roles)


@pytest.mark.unit
def test_herdr_json_envelope_paths(monkeypatch):
    class Result:
        stdout = '{"result":{"panes":[{"cwd":"/tmp/worktrees/a"}],'
        stdout += '"workspaces":[{"worktree":{"checkout_path":"/tmp/worktrees/b"}}]}}'

    monkeypatch.setattr(workspace_hygiene.shutil, "which", lambda _name: "/usr/bin/herdr")
    monkeypatch.setattr(workspace_hygiene.subprocess, "run",
                        lambda args, **kwargs: Result())
    paths = workspace_hygiene._herdr_panes()
    assert Path("/tmp/worktrees/a").resolve() in paths
    assert Path("/tmp/worktrees/b").resolve() in paths


@pytest.mark.unit
def test_workspace_hygiene_f01_guard():
    assert workspace_hygiene._safe_to_reclaim("worktree", 0, 1, 0, 0) == (1, None)
    assert workspace_hygiene._safe_to_reclaim("worktree", 2, 1, 0, 0)[0] == 0
    assert workspace_hygiene._safe_to_reclaim("worktree", 0, 0, 0, 0)[0] == 0
    assert workspace_hygiene._safe_to_reclaim("worktree", 0, 1, 1, 0)[0] == 0
    assert workspace_hygiene._safe_to_reclaim("worktree", 0, 1, 0, 1)[0] == 0
    assert workspace_hygiene._safe_to_reclaim("repo", 0, 1, 0, 0)[0] == 0


@pytest.mark.unit
def test_run_merge_wires_p0_tables(tmp_path, monkeypatch):
    import config
    import merge

    warehouse = tmp_path / "warehouse.db"
    clean = tmp_path / "clean"
    clean.mkdir()
    monkeypatch.setattr(config, "WAREHOUSE_DB", warehouse)
    monkeypatch.setattr(config, "CLEAN_DIR", clean)
    monkeypatch.setattr(merge, "WAREHOUSE_DB", warehouse)
    monkeypatch.setattr(merge, "SCHEMA_DIR", Path(config.SCHEMA_DIR))
    for source, ddl, table, row in (
        ("gtt_ledger", "CREATE TABLE goal (goal_uid TEXT, machine_id TEXT, goal_id TEXT, title TEXT, owner TEXT, coordinator_bot TEXT, tl_agent TEXT, tl_model TEXT, contract_sha TEXT, static_header_status TEXT, derived_actual_status TEXT, is_status_drifted INTEGER, task_total_count INTEGER, task_done_count INTEGER, task_blocked_count INTEGER, created_at TEXT, last_event_at TEXT, ledger_sha256 TEXT)", "goal", ("m:g", "m", "g", None, None, None, None, None, None, "unknown", "in_progress", 1, 0, 0, 0, None, None, "x")),
        ("gtt_ledger", "CREATE TABLE gtt_event (event_uid TEXT, goal_uid TEXT, machine_id TEXT, goal_id TEXT, line_no INTEGER, event_id TEXT, ts TEXT, evt_type TEXT, task_id TEXT, actor_from TEXT, actor_to TEXT, ref_artifact TEXT, head_sha TEXT, pr_number INTEGER, model_id TEXT, contract_sha TEXT, is_bot_bypass INTEGER, blocker_class TEXT, note_preview TEXT)", "gtt_event", ("m:g:none:deadbeef", "m:g", "m", "g", 1, "none", "2026-01-01", "READY", None, None, None, None, None, None, None, None, 0, None, None)),
        ("gtt_receipt", "CREATE TABLE model_role (role_model_key TEXT, role_name TEXT, tier TEXT, cli_tool TEXT, model_id TEXT, vendor TEXT, is_escalated INTEGER)", "model_role", ("r", "writer", "standard", "copilot", "gpt", "openai", 0)),
        ("gtt_receipt", "CREATE TABLE task_run (receipt_uid TEXT, goal_uid TEXT, machine_id TEXT, goal_id TEXT, task_id TEXT, role_name TEXT, round_no INTEGER, agent_name TEXT, cli_tool TEXT, model_id TEXT, vendor TEXT, status TEXT, v5_verdict TEXT, head_sha TEXT, receipt_sha256 TEXT, completed_at TEXT)", "task_run", ("r", "m:g", "m", "g", "t", "writer", 1, None, "copilot", "gpt", None, "completed", None, None, "x", None)),
        ("workspace_hygiene", "CREATE TABLE hygiene_snapshot (snapshot_date TEXT, machine_id TEXT, entity_type TEXT, canonical_path TEXT, repo_key TEXT, goal_id TEXT, branch_name TEXT, head_sha TEXT, is_dirty INTEGER, dirty_count INTEGER, is_merged_to_default INTEGER, has_active_pane INTEGER, has_implicit_dep INTEGER, safe_to_reclaim INTEGER, reclaim_block_reason TEXT)", "hygiene_snapshot", ("2026-01-01", "m", "worktree", "/tmp/w", "local:w", None, "main", "h", 0, 0, 1, 0, 0, 1, None)),
        ("workspace_hygiene", "CREATE TABLE repo (repo_key TEXT, owner TEXT, repo_name TEXT, domain_group TEXT, local_main_path TEXT, default_branch TEXT, head_sha TEXT, is_dirty INTEGER, dirty_count INTEGER, has_agents_md INTEGER, has_layer_map INTEGER, has_verify_script INTEGER, has_design_contract INTEGER, shared_ci_pinned_sha TEXT, ruleset_strict INTEGER, updated_at TEXT)", "repo", ("local:w", "local", "w", None, "/tmp/w", "main", "h", 0, 0, 1, 1, 1, 0, None, 1, "2026-01-01")),
    ):
        db = clean / f"{source}.db"
        conn = sqlite3.connect(db)
        conn.execute(ddl)
        conn.execute(f"INSERT INTO {table} VALUES ({','.join('?' for _ in row)})", row)
        conn.commit()
        conn.close()
    counts = merge.run_merge()
    assert counts["dim_goal"] == 1
    assert counts["fact_gtt_task_run"] == 1
    assert counts["fact_workspace_hygiene_snapshot"] == 1
    assert counts["dim_repo"] == 1


@pytest.mark.unit
@pytest.mark.parametrize(
    ("rel_path", "content", "expected_role"),
    [
        (
            "aidash-hpl/receipts/T1-r10.md",
            "- **Role / Model**: `steering (inline mode)` (`aidash_hpl_goal_tl_r1`) / `magpie/group/steering`\n",
            "steering",
        ),
        (
            "aidash-main/receipts/TK1-prm-r1.md",
            "- **Role**: pr merge monitor\n- **Agent**: TK1-prm-r1\n",
            "pr_monitor",
        ),
        (
            "m2-rename/receipts/T1-m2-r1.md",
            "- **Role**: M2-Dispatcher (`m2-personal-r1`)\n",
            "m2",
        ),
        (
            "m3-hub/receipts/T1-m3-r1.md",
            "- **Role**: personal-m2-assistant (`m3_assistant`)\n",
            "m3",
        ),
        (
            "design-eco/receipts/explore-r1.md",
            "- **Role**: string, sendable { case accent, onaccent }\n- **Model**: mai-code-2-flash\n",
            "explorer",
        ),
        (
            "multica-clean/receipts/exp6-explorer-r1.md",
            "- **Role**: assistant\n- **Agent**: worker.explorer\n",
            "explorer",
        ),
        (
            "strata/receipts/TK3-reviewer-r1.md",
            "- **Role**: " + ("long markdown prose with review and design words " * 4) + "\n",
            "reviewer",
        ),
        (
            "ui-demo/receipts/v01-des-r1.md",
            "- **Role**: assistant\n- **Model**: magpie/group/designer\n",
            "designer",
        ),
    ],
)
def test_gtt_receipt_normalizes_prose_and_inline_roles_to_canonical_set(
    monkeypatch, rel_path, content, expected_role,
):
    raw = [{
        "machine_id": "mac-mini",
        "goal_id": "demo-goal",
        "record_type": "receipt",
        "rel_path": rel_path,
        "content": content,
    }]
    captured: dict[str, list[dict]] = {}
    monkeypatch.setattr(gtt_receipt, "read_raw", lambda _source: raw)
    monkeypatch.setattr(gtt_receipt, "_profiles", list)
    monkeypatch.setattr(
        gtt_receipt,
        "write_clean",
        lambda _source, table, _ddl, rows, _columns: captured.setdefault(table, rows) or len(rows),
    )
    assert gtt_receipt.normalize() == 1
    role_name = captured["task_run"][0]["role_name"]
    assert role_name == expected_role
    assert role_name in gtt_receipt._CANONICAL_ROLES


@pytest.mark.unit
def test_gtt_ledger_collect_keeps_latest_line_and_chronological_bundles(monkeypatch, tmp_path):
    import json

    from adapters import cloud_sync

    xfer = tmp_path / "xfer"
    handoff = tmp_path / "handoff"
    handoff.mkdir()
    watermarks: dict = {}
    written: list[dict] = []

    undated = xfer / "azure/d1/batch.jsonl"
    undated_sha = xfer / "azure/d1/batch_20261231abcd.jsonl"
    older = xfer / "azure/d1/2026-10-27/batch.jsonl"
    newer = xfer / "azure/d1/2026-10-28/20261028T010203_deadbeef1234.jsonl"
    for target in (undated, older, newer):
        target.parent.mkdir(parents=True, exist_ok=True)

    monkeypatch.setattr(gtt_ledger, "GTT_XFER_DIR", xfer)
    monkeypatch.setattr(gtt_ledger, "GTT_HANDOFF_ROOTS", (handoff,))
    monkeypatch.setattr(gtt_ledger, "GTT_LEDGER_COLLECT_BUDGET_SEC", 3.5)
    monkeypatch.setattr(gtt_ledger, "get_watermark", watermarks.get)
    monkeypatch.setattr(gtt_ledger, "set_watermark", watermarks.__setitem__)
    monkeypatch.setattr(
        gtt_ledger,
        "write_raw",
        lambda _source, rows: written.extend(rows) or len(rows),
    )

    assert sorted([newer, older, undated], key=gtt_ledger._bundle_sort_key) == [
        undated, older, newer,
    ]
    assert gtt_ledger._bundle_sort_key(undated_sha)[0] == 0

    def ledger_line(content: str) -> str:
        return json.dumps({
            "collector": "gtt",
            "record_type": "ledger",
            "machine_id": "d1",
            "goal_id": "g1",
            "rel_path": "g1/ledger.md",
            "content": content,
        }) + "\n"

    undated.write_text(ledger_line("# v0 undated\n"), encoding="utf-8")
    older.write_text(
        ledger_line("# v1 early\n") + ledger_line("# v1 latest\n"),
        encoding="utf-8",
    )
    newer.write_text(
        ledger_line("# v2 early\n") + ("{}\n" * 2049) + ledger_line("# v2 final\n"),
        encoding="utf-8",
    )

    mono = [100.0]
    step = [1.0]

    def fake_monotonic() -> float:
        current = mono[0]
        mono[0] += step[0]
        return current

    def slow_pull(**_kwargs) -> int:
        mono[0] += 15.0
        return 0

    monkeypatch.setattr(gtt_ledger.time, "monotonic", fake_monotonic)
    monkeypatch.setattr(cloud_sync, "pull_remote_batches", slow_pull)

    orig_bundle_records = gtt_ledger._bundle_records
    scanned_paths: list[Path] = []

    def tracked_bundle_records(path: Path, **kwargs):
        scanned_paths.append(path)
        return orig_bundle_records(path, **kwargs)

    monkeypatch.setattr(gtt_ledger, "_bundle_records", tracked_bundle_records)

    # Pass 1: scans undated -> older (latest line wins), then aborts mid-way through >2048-line newer.
    assert gtt_ledger.collect() == 1
    assert scanned_paths == [undated, older, newer]
    assert [row["content"] for row in written] == ["# v1 latest\n"]
    stats_pass1 = watermarks["gtt_ledger_bundle_stats_v1"]
    assert gtt_ledger._normalize_path(str(undated)) in stats_pass1
    assert gtt_ledger._normalize_path(str(older)) in stats_pass1
    assert gtt_ledger._normalize_path(str(newer)) not in stats_pass1

    # Pass 2: skips cached undated + older, completes newer and emits v2 final without stale rollback.
    scanned_paths.clear()
    step[0] = 0.01
    assert gtt_ledger.collect() == 1
    assert scanned_paths == [newer]
    assert [row["content"] for row in written] == ["# v1 latest\n", "# v2 final\n"]
    assert gtt_ledger._normalize_path(str(newer)) in watermarks["gtt_ledger_bundle_stats_v1"]

    # Pass 3: all unchanged bundles are skipped via gtt_ledger_bundle_stats_v1.
    scanned_paths.clear()
    assert gtt_ledger.collect() == 0
    assert scanned_paths == []


@pytest.mark.unit
def test_gtt_receipt_collect_and_normalize_prevent_stale_overwrite(monkeypatch, tmp_path):
    import json

    from adapters import cloud_sync

    xfer = tmp_path / "xfer"
    handoff = tmp_path / "handoff"
    handoff.mkdir()
    watermarks: dict = {}
    raw_rows: list[dict] = []

    undated = xfer / "azure/d1/batch.jsonl"
    shard = xfer / "icloud/macbook/gtt_receipt-2026-10-28.jsonl"
    undated.parent.mkdir(parents=True, exist_ok=True)
    shard.parent.mkdir(parents=True, exist_ok=True)

    def receipt_line(content: str) -> str:
        return json.dumps({
            "collector": "gtt",
            "record_type": "receipt",
            "machine_id": "d1",
            "goal_id": "g1",
            "rel_path": "g1/receipts/T1-writer-r1.md",
            "content": content,
        }) + "\n"

    undated.write_text(
        receipt_line(
            "- **Status**: in_progress\n"
            "- **Role / Model**: writer / gpt-5.6-luna\n"
            "- **Timestamp**: 2026-10-26T01:00:00Z\n"
        ),
        encoding="utf-8",
    )
    shard.write_text(
        receipt_line(
            "- **Status**: in_progress\n"
            "- **Role / Model**: writer / gpt-5.6-luna\n"
            "- **Timestamp**: 2026-10-28T01:00:00+08:00\n"
        )
        + receipt_line(
            "- **Status**: completed\n"
            "- **Role / Model**: writer / gpt-5.6-luna\n"
            "- **head**: abcdef1\n"
            "- **Timestamp**: 2026-10-28T03:00:00+08:00\n"
        ),
        encoding="utf-8",
    )

    mono = [20.0]
    monkeypatch.setattr(gtt_receipt.time, "monotonic", lambda: mono[0])
    monkeypatch.setattr(
        cloud_sync,
        "pull_remote_batches",
        lambda **_kwargs: mono.__setitem__(0, mono[0] + 15.0) or 0,
    )
    monkeypatch.setattr(gtt_receipt, "GTT_XFER_DIR", xfer)
    monkeypatch.setattr(gtt_receipt, "GTT_HANDOFF_ROOTS", (handoff,))
    monkeypatch.setattr(gtt_receipt, "get_watermark", watermarks.get)
    monkeypatch.setattr(gtt_receipt, "set_watermark", watermarks.__setitem__)
    monkeypatch.setattr(
        gtt_receipt,
        "write_raw",
        lambda _source, rows: raw_rows.extend(rows) or len(rows),
    )

    orig_bundle_records = gtt_receipt._bundle_records
    scanned: list[Path] = []

    def tracked_bundle_records(path: Path, **kwargs):
        scanned.append(path)
        return orig_bundle_records(path, **kwargs)

    monkeypatch.setattr(gtt_receipt, "_bundle_records", tracked_bundle_records)

    assert gtt_receipt.collect() == 1
    assert scanned == [undated, shard]
    assert len(raw_rows) == 1
    assert "2026-10-28T03:00:00+08:00" in raw_rows[0]["content"]

    scanned.clear()
    assert gtt_receipt.collect() == 0
    assert scanned == []
    assert gtt_receipt._normalize_path(str(shard)) in watermarks["gtt_receipt_bundle_stats_v1"]

    # Append out-of-order older and untimed snapshots after the newer 03:00+08:00 raw record.
    raw_rows.extend([
        {
            "machine_id": "d1",
            "goal_id": "g1",
            "record_type": "receipt",
            "rel_path": "g1/receipts/T1-writer-r1.md",
            "content": (
                "- **Status**: failed\n"
                "- **Verdict**: FAIL\n"
                "- **Updated**: 2026-10-28T02:00:00+0800\n"
            ),
        },
        {
            "machine_id": "d1",
            "goal_id": "g1",
            "record_type": "receipt",
            "rel_path": "g1/receipts/T1-writer-r1.md",
            "content": "- **Status**: in_progress\n- **Role / Model**: writer / gpt-5.6-luna\n",
        },
    ])
    captured: dict[str, list[dict]] = {}
    monkeypatch.setattr(gtt_receipt, "read_raw", lambda _source: raw_rows)
    monkeypatch.setattr(gtt_receipt, "_profiles", list)
    monkeypatch.setattr(
        gtt_receipt,
        "write_clean",
        lambda _source, table, _ddl, rows, _columns: captured.__setitem__(table, rows) or len(rows),
    )

    assert gtt_receipt.normalize() == 1
    row = captured["task_run"][0]
    assert row["status"] == "completed"
    assert row["head_sha"] == "abcdef1"
    assert row["completed_at"] == "2026-10-28T03:00:00+08:00"

    # A genuinely newer timestamp still updates task_run.
    raw_rows.append({
        "machine_id": "d1",
        "goal_id": "g1",
        "record_type": "receipt",
        "rel_path": "g1/receipts/T1-writer-r1.md",
        "content": (
            "- **Status**: completed\n"
            "- **Verdict**: PASS\n"
            "- **head**: fedcba9\n"
            "- **Timestamp**: 2026-10-28T04:00:00+08:00\n"
        ),
    })
    assert gtt_receipt.normalize() == 1
    assert captured["task_run"][0]["head_sha"] == "fedcba9"
    assert captured["task_run"][0]["completed_at"] == "2026-10-28T04:00:00+08:00"


