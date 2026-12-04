"""Unit tests for bookmark-cursor mail_inbox and work_teams_bridge adapters (DSH Mechanism 4)."""

from __future__ import annotations

import json
import logging
import subprocess
from pathlib import Path
from typing import Any

import pytest
from adapters import mail_inbox, work_teams_bridge


@pytest.fixture
def isolated_watermarks(monkeypatch: pytest.MonkeyPatch) -> dict[str, Any]:
    store: dict[str, Any] = {}
    for mod in (mail_inbox, work_teams_bridge):
        monkeypatch.setattr(mod, "get_watermark", lambda key, _s=store: _s.get(key))
        monkeypatch.setattr(mod, "set_watermark", lambda key, val, _s=store: _s.__setitem__(key, val))
    return store


@pytest.mark.unit
def test_mail_inbox_pull_cursor_redaction_and_reply_idempotency(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    isolated_watermarks: dict[str, Any],
) -> None:
    drop_dir = tmp_path / "mail-drop"
    drop_dir.mkdir(parents=True)
    shard = drop_dir / "2026-11-11.jsonl"
    shard.write_text(
        "\n".join(
            [
                json.dumps(
                    {
                        "id": "m1",
                        "message_id": "msg-001",
                        "received_at": "2026-11-11T01:00:00Z",
                        "sender": "alice@corp.example.com",
                        "subject": "Urgent: please review architecture spec @tianpei",
                        "snippet": "Token is sk-1234567890abcdefghijklmnop and needs action",
                    }
                ),
                json.dumps(
                    {
                        "id": "m2",
                        "message_id": "msg-002",
                        "received_at": "2026-11-11T02:00:00Z",
                        "sender": "bob@newsletter.example.com",
                        "subject": "Weekly digest newsletter",
                        "snippet": "General FYI summary",
                    }
                ),
            ]
        )
        + "\n",
        encoding="utf-8",
    )

    raw_store: list[dict[str, Any]] = []
    monkeypatch.setattr(mail_inbox, "MAIL_INBOX_DROP_DIR", drop_dir)
    monkeypatch.setattr(mail_inbox, "MAIL_INBOX_ENABLE_JXA", False)
    monkeypatch.setattr(
        mail_inbox,
        "write_raw",
        lambda _source, records: raw_store.extend(records) or len(list(records)),
    )
    monkeypatch.setattr(mail_inbox, "read_raw", lambda _source: list(raw_store))

    captured_clean: dict[str, list[dict[str, Any]]] = {}

    def _capture_mail_clean(_src: str, table: str, _ddl: str, rows: list[dict[str, Any]], _cols: Any) -> int:
        captured_clean[table] = list(rows)
        return len(rows)

    monkeypatch.setattr(mail_inbox, "write_clean", _capture_mail_clean)

    # First collect ingests both records and advances cursor
    written = mail_inbox.collect()
    assert written == 2
    assert len(raw_store) == 2
    assert "<REDACTED>" in raw_store[0]["snippet_preview"]
    assert "sk-1234567890" not in raw_store[0]["snippet_preview"]
    assert raw_store[0]["sender_domain"] == "corp.example.com"
    assert raw_store[0]["has_mention"] == 1
    assert raw_store[0]["is_todo"] == 1
    assert raw_store[0]["priority"] == "high"

    # Second collect with no new messages returns 0 (no replay on restart)
    assert mail_inbox.collect() == 0

    # Pull with explicit --after cursor returns only strictly newer items
    first_cursor = raw_store[0]["cursor"]
    after_first = mail_inbox.pull(after=first_cursor, drop_dir=drop_dir)
    assert [item["item_id"] for item in after_first["items"]] == ["msg-002"]

    # Mark msg-001 as replied via reply --key; verify idempotency and normalize reflection
    ack1 = mail_inbox.reply(key="mail:msg-001", note="handled by agent")
    assert ack1["ok"] is True
    assert ack1["duplicate"] is False
    ack2 = mail_inbox.reply(key="mail:msg-001")
    assert ack2["duplicate"] is True

    assert mail_inbox.normalize() == 2
    rows_by_id = {row["item_id"]: row for row in captured_clean["mail_inbox_item"]}
    assert rows_by_id["msg-001"]["replied"] == 1
    assert rows_by_id["msg-002"]["replied"] == 0

    # Out-of-order / late-arriving older shard record (timestamp < current cursor) is still ingested once
    late_shard = drop_dir / "2026-11-10-late.jsonl"
    late_shard.write_text(
        json.dumps(
            {
                "id": "m0",
                "message_id": "msg-000",
                "received_at": "2026-11-11T00:30:00Z",
                "sender": "late@corp.example.com",
                "subject": "Urgent: delayed sync message @tianpei",
                "snippet": "Needs review",
            }
        )
        + "\n",
        encoding="utf-8",
    )
    assert mail_inbox.collect() == 1
    assert any(r["item_id"] == "msg-000" for r in raw_store)
    assert mail_inbox.collect() == 0

    # Verify per-shard cursors + raw-key persistence prevent replay even if ingested_keys cache is evicted
    isolated_watermarks["mail_inbox"]["ingested_keys"] = []
    assert mail_inbox.collect() == 0

    # Late-arriving older message appended to the SAME existing shard is still ingested once
    with shard.open("a", encoding="utf-8") as fh:
        fh.write(
            json.dumps(
                {
                    "id": "m-same-shard-late",
                    "message_id": "msg-000-same-shard",
                    "received_at": "2026-11-11T00:15:00Z",
                    "sender": "same-shard@corp.example.com",
                    "subject": "Urgent: appended late to same shard @tianpei",
                    "snippet": "Action required",
                }
            )
            + "\n"
        )
    assert mail_inbox.collect() == 1
    assert any(r["item_id"] == "msg-000-same-shard" for r in raw_store)
    assert mail_inbox.collect() == 0


@pytest.mark.unit
@pytest.mark.parametrize(
    ("outcome", "error_code"),
    [
        (subprocess.CompletedProcess([], 1, stdout="[]", stderr="private-mail-content"), "jxa_exit_nonzero"),
        (subprocess.TimeoutExpired("osascript", 4, output="private-mail-content"), "jxa_timeout"),
        (subprocess.CompletedProcess([], 0, stdout="private-mail-content"), "jxa_invalid_json"),
        (subprocess.CompletedProcess([], 0, stdout=""), "jxa_invalid_json"),
        (subprocess.CompletedProcess([], 0, stdout='{"private-mail-content": true}'), "jxa_invalid_payload"),
        (OSError("private-mail-content"), "jxa_execution_error"),
    ],
    ids=["nonzero-exit", "timeout", "invalid-json", "empty-output", "invalid-shape", "execution-error"],
)
def test_mail_inbox_jxa_failures_report_diagnostics(
    outcome: subprocess.CompletedProcess[str] | Exception,
    error_code: str,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    isolated_watermarks: dict[str, Any],
    caplog: pytest.LogCaptureFixture,
) -> None:
    def run_jxa(*_args: Any, **_kwargs: Any) -> subprocess.CompletedProcess[str]:
        if isinstance(outcome, Exception):
            raise outcome
        return outcome

    monkeypatch.setattr(mail_inbox, "MAIL_INBOX_ENABLE_JXA", True)
    monkeypatch.setattr(mail_inbox.subprocess, "run", run_jxa)
    isolated_watermarks["mail_inbox"] = {"cursor": "saved-cursor"}

    with caplog.at_level(logging.WARNING, logger=mail_inbox.__name__):
        result = mail_inbox.pull(after="saved-cursor", drop_dir=tmp_path, commit_cursor=True)

    assert result["ok"] is True
    assert result["items"] == []
    assert result["next_cursor"] == "saved-cursor"
    assert isolated_watermarks["mail_inbox"] == {"cursor": "saved-cursor"}
    assert result["error_code"] == error_code
    assert result["jxa_warning"]
    assert (mail_inbox.__name__, logging.WARNING, f"{error_code}: {result['jxa_warning']}") in caplog.record_tuples
    assert "private-mail-content" not in caplog.text + json.dumps(result)


@pytest.mark.unit
@pytest.mark.parametrize(("enabled", "records"), [(False, []), (True, []), (True, [{"id": "jxa-1"}])])
def test_mail_inbox_successful_or_disabled_jxa_has_no_warning(
    enabled: bool,
    records: list[dict[str, Any]],
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    isolated_watermarks: dict[str, Any],
    caplog: pytest.LogCaptureFixture,
) -> None:
    def run_jxa(*_args: Any, **_kwargs: Any) -> subprocess.CompletedProcess[str]:
        assert enabled, "Disabled JXA must not invoke osascript"
        return subprocess.CompletedProcess([], 0, stdout=json.dumps(records))

    monkeypatch.setattr(mail_inbox, "MAIL_INBOX_ENABLE_JXA", enabled)
    monkeypatch.setattr(mail_inbox.subprocess, "run", run_jxa)
    result = mail_inbox.pull(after="", drop_dir=tmp_path)

    assert [item["item_id"] for item in result["items"]] == [record["id"] for record in records]
    assert "jxa_warning" not in result
    assert "error_code" not in result
    assert not caplog.records


@pytest.mark.unit
@pytest.mark.parametrize("has_drop", [False, True])
def test_mail_inbox_runner_failure_preserves_drop_records(
    has_drop: bool,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    isolated_watermarks: dict[str, Any],
    caplog: pytest.LogCaptureFixture,
) -> None:
    def failing_runner() -> list[dict[str, Any]]:
        raise RuntimeError("private-mail-content")

    if has_drop:
        (tmp_path / "mail.jsonl").write_text(json.dumps({"id": "drop-1", "subject": "Review release"}) + "\n")
    result = mail_inbox.pull(after="", drop_dir=tmp_path, jxa_runner=failing_runner)

    assert [item["item_id"] for item in result["items"]] == (["drop-1"] if has_drop else [])
    assert result["ok"] is True
    assert result["error_code"] == "jxa_runner_error"
    assert result["jxa_warning"] in caplog.text
    assert "private-mail-content" not in caplog.text + json.dumps(result)


@pytest.mark.unit
def test_work_teams_bridge_cursor_and_reply_idempotency(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    isolated_watermarks: dict[str, Any],
) -> None:
    drop_dir = tmp_path / "work-teams-drop"
    drop_dir.mkdir(parents=True)
    shard = drop_dir / "work-teams-2026-11-11.jsonl"
    shard.write_text(
        "\n".join(
            [
                json.dumps(
                    {
                        "item_id": "wt-101",
                        "created_at": "2026-11-11T03:00:00Z",
                        "channel_kind": "teams_mention",
                        "thread_ref": "teams://thread/101",
                        "sender_alias": "pm_lead@company.example.com",
                        "title": "@tianpei Please sign off on release readiness",
                        "summary": "Bearer secretTokenValue1234567890 in thread",
                        "has_mention": True,
                        "needs_reply": True,
                        "priority": "high",
                    }
                ),
                json.dumps(
                    {
                        "item_id": "wt-102",
                        "created_at": "2026-11-11T04:00:00Z",
                        "channel_kind": "ado_reminder",
                        "thread_ref": "ado://pr/8899",
                        "sender_alias": "ado-bot",
                        "title": "ADO PR #8899 review reminder",
                        "summary": "Waiting on your approval",
                        "has_mention": False,
                        "needs_reply": True,
                        "priority": "high",
                    }
                ),
            ]
        )
        + "\n",
        encoding="utf-8",
    )

    raw_store: list[dict[str, Any]] = []
    monkeypatch.setattr(work_teams_bridge, "WORK_TEAMS_DROP_DIR", drop_dir)
    monkeypatch.setattr(
        work_teams_bridge,
        "write_raw",
        lambda _source, records: raw_store.extend(records) or len(list(records)),
    )
    monkeypatch.setattr(work_teams_bridge, "read_raw", lambda _source: list(raw_store))

    captured_clean: dict[str, list[dict[str, Any]]] = {}

    def _capture_teams_clean(_src: str, table: str, _ddl: str, rows: list[dict[str, Any]], _cols: Any) -> int:
        captured_clean[table] = list(rows)
        return len(rows)

    monkeypatch.setattr(work_teams_bridge, "write_clean", _capture_teams_clean)

    assert work_teams_bridge.collect() == 2
    assert len(raw_store) == 2
    assert "<REDACTED>" in raw_store[0]["summary_preview"]
    assert "<REDACTED>@company.example.com" in raw_store[0]["sender_alias"]
    assert work_teams_bridge.collect() == 0

    first_cursor = raw_store[0]["cursor"]
    delta = work_teams_bridge.pull(after=first_cursor, drop_dir=drop_dir)
    assert [item["item_id"] for item in delta["items"]] == ["wt-102"]

    reply_res = work_teams_bridge.reply(key="teams:wt-101", note="replied on Work PC")
    assert reply_res["ok"] is True
    assert reply_res["duplicate"] is False
    assert work_teams_bridge.reply(key="teams:wt-101")["duplicate"] is True

    assert work_teams_bridge.normalize() == 2
    rows_by_id = {row["item_id"]: row for row in captured_clean["work_teams_item"]}
    assert rows_by_id["wt-101"]["replied"] == 1
    assert rows_by_id["wt-102"]["replied"] == 0

    # Late-arriving older shard record (created_at < current cursor) is still ingested once
    late_shard = drop_dir / "work-teams-2026-11-10-late.jsonl"
    late_shard.write_text(
        json.dumps(
            {
                "item_id": "wt-100",
                "created_at": "2026-11-11T01:00:00Z",
                "channel_kind": "teams_reply",
                "thread_ref": "teams://thread/100",
                "sender_alias": "late_colleague",
                "title": "Delayed sync thread",
                "summary": "Waiting on reply",
                "has_mention": False,
                "needs_reply": True,
                "priority": "high",
            }
        )
        + "\n",
        encoding="utf-8",
    )
    assert work_teams_bridge.collect() == 1
    assert any(r["item_id"] == "wt-100" for r in raw_store)
    assert work_teams_bridge.collect() == 0

    # Verify per-shard cursors + raw-key persistence prevent replay even if ingested_keys cache is evicted
    isolated_watermarks["work_teams_bridge"]["ingested_keys"] = []
    assert work_teams_bridge.collect() == 0

    # Late-arriving older message appended to the SAME existing shard is still ingested once
    with shard.open("a", encoding="utf-8") as fh:
        fh.write(
            json.dumps(
                {
                    "item_id": "wt-099-same-shard",
                    "created_at": "2026-11-11T00:45:00Z",
                    "channel_kind": "teams_mention",
                    "thread_ref": "teams://thread/099",
                    "sender_alias": "same_shard_colleague",
                    "title": "@tianpei Late append in same shard",
                    "summary": "Needs reply",
                    "has_mention": True,
                    "needs_reply": True,
                    "priority": "high",
                }
            )
            + "\n"
        )
    assert work_teams_bridge.collect() == 1
    assert any(r["item_id"] == "wt-099-same-shard" for r in raw_store)
    assert work_teams_bridge.collect() == 0
