"""Collect and normalize team-lead ledgers, including exported bundles."""

from __future__ import annotations

import hashlib
import json
import os
import re
import socket
import tarfile
import time
from collections.abc import Iterable
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from cleanio import write_clean
from config import GTT_HANDOFF_ROOTS, GTT_XFER_DIR, is_external_dir_readable
from rawio import read_raw, write_raw
from redaction import redact
from state import get_watermark, set_watermark

SOURCE = "gtt_ledger"
GTT_LEDGER_COLLECT_BUDGET_SEC = float(os.environ.get("GTT_LEDGER_COLLECT_BUDGET_SEC", "8.0"))
_BUNDLE_STATS_WATERMARK = "gtt_ledger_bundle_stats_v1"
_SHA_SUFFIX_RE = re.compile(r"_[0-9a-f]{12}(?=\.[^./]+$)", re.IGNORECASE)
_BUNDLE_DATE_RE = re.compile(
    r"(?<!\d)(?:"
    r"(?P<y1>(?:19|20)\d{2})-(?P<m1>0[1-9]|1[0-2])-(?P<d1>0[1-9]|[12]\d|3[01])"
    r"|(?P<y2>(?:19|20)\d{2})(?P<m2>0[1-9]|1[0-2])(?P<d2>0[1-9]|[12]\d|3[01])"
    r")(?!\d)"
)
_EVENT = re.compile(r"^\s*-\s*`?(?P<ts>[^`|\s]+)`?\s*\|\s*EVT=(?P<evt>\S+)\s*\|\s*(?P<rest>.*)$")
_KV = re.compile(r"(?P<key>[A-Za-z_]+)=(?P<value>.*?)(?=\s+[A-Za-z_]+=|$)")
_HOME = re.compile(r"(?<![\w-])(?:/Users|/home)/[^/\s]+")


def _machine_id() -> str:
    return (socket.gethostname().split(".", 1)[0] or "unknown").lower()


def _normalize_iso(value: Any) -> Any:
    if not isinstance(value, str):
        return value
    cleaned = value.strip().strip("`")
    return re.sub(r"([+-]\d{2})(\d{2})$", r"\1:\2", cleaned)


def _normalize_path(value: str) -> str:
    return _HOME.sub("~", value)


def _bundle_sort_key(path: Path) -> tuple[int, str, str]:
    try:
        rel = path.relative_to(GTT_XFER_DIR).as_posix()
    except ValueError:
        rel = path.as_posix()
    cleaned = _SHA_SUFFIX_RE.sub("", rel)
    match = _BUNDLE_DATE_RE.search(cleaned)
    if not match:
        return (0, "", rel)
    year = match.group("y1") or match.group("y2")
    month = match.group("m1") or match.group("m2")
    day = match.group("d1") or match.group("d2")
    return (1, f"{year}-{month}-{day}", rel)


def _bundle_records(
    path: Path,
    *,
    deadline: float | None = None,
    scan_state: dict[str, bool] | None = None,
) -> Iterable[dict[str, Any]]:
    if scan_state is not None:
        scan_state["aborted"] = False
        scan_state["complete"] = False
    machine_id = (path.stem.removeprefix("gtt-bundle-") or "bundle").lower()
    try:
        mtime_iso = datetime.fromtimestamp(path.stat().st_mtime, timezone.utc).isoformat()  # noqa: UP017
    except OSError:
        mtime_iso = None
    if path.suffix == ".tgz":
        try:
            with tarfile.open(path, "r:gz") as archive:
                for member in archive.getmembers():
                    if deadline is not None and time.monotonic() >= deadline:
                        if scan_state is not None:
                            scan_state["aborted"] = True
                        return
                    if not member.isfile() or Path(member.name).name not in {"ledger.md", "goal.md", "queue.json"}:
                        continue
                    content = archive.extractfile(member)
                    if content is None:
                        continue
                    rel_path = member.name.lstrip("./")
                    record_type = {
                        "ledger.md": "ledger",
                        "goal.md": "goal",
                        "queue.json": "queue",
                    }[Path(rel_path).name]
                    yield {
                        "machine_id": machine_id,
                        "goal_id": Path(rel_path).parts[0],
                        "rel_path": rel_path,
                        "record_type": record_type,
                        "content": _normalize_path(content.read().decode("utf-8")),
                        "mtime_iso": _normalize_iso(mtime_iso),
                        "exported_at": _normalize_iso(mtime_iso),
                    }
        except (OSError, tarfile.TarError, UnicodeDecodeError):
            return
        if scan_state is not None:
            scan_state["complete"] = True
        return
    try:
        with path.open(encoding="utf-8", errors="replace") as fh:
            for line_no, line in enumerate(fh, 1):
                if line_no % 2048 == 0 and deadline is not None and time.monotonic() >= deadline:
                    if scan_state is not None:
                        scan_state["aborted"] = True
                    return
                if '"ledger"' not in line and '"goal"' not in line and '"queue"' not in line:
                    continue
                try:
                    item = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if (
                    item.get("collector") in (None, "gtt")
                    and item.get("record_type") in {"ledger", "goal", "queue"}
                    and item.get("content")
                ):
                    yield {
                        "machine_id": str(item.get("machine_id") or "unknown").lower(),
                        "goal_id": item.get("goal_id") or Path(item.get("rel_path", "")).parts[0],
                        "rel_path": item.get("rel_path", ""),
                        "record_type": item["record_type"],
                        "content": _normalize_path(str(item["content"])),
                        "last_event_at": _normalize_iso(item.get("last_event_at")),
                        "mtime_iso": _normalize_iso(item.get("mtime_iso") or mtime_iso),
                        "exported_at": _normalize_iso(item.get("exported_at")),
                        "machine_alias": item.get("machine_alias"),
                        "device_id": item.get("device_id"),
                    }
    except OSError:
        return
    if scan_state is not None:
        scan_state["complete"] = True


def _eval_metadata(content: str, *, fallback_case: str | None = None) -> dict[str, Any]:
    upper = content.upper()
    case = next((value for value in re.findall(r"\b(?:EV|CASE)[-_]?[A-Z0-9]+\b", content, re.IGNORECASE)), None)
    return {
        "eval_case": case or fallback_case,
        "interception": int(any(token in upper for token in ("REVIEW_FAIL", "TASK_BLOCKED", "GATE", "CONTRACT", "EVAL CATCH"))),
        "escape": int(any(token in upper for token in ("[IMPL_BUG]", "[SPEC_GAP]", "REGRESSION", "REVIEW FAIL"))),
    }


def _ledger_record(record: dict[str, Any]) -> dict[str, Any]:
    return {**record, **_eval_metadata(str(record.get("content", "")))}


def _local_records() -> Iterable[dict[str, Any]]:
    for root in GTT_HANDOFF_ROOTS:
        if not is_external_dir_readable(root):
            continue
        try:
            children = sorted(p for p in root.iterdir() if p.is_dir() and not p.name.startswith("_"))
        except OSError:
            continue
        for goal_dir in children:
            for name, record_type in (("ledger.md", "ledger"), ("goal.md", "goal"), ("queue.json", "queue")):
                path = goal_dir / name
                try:
                    content = _normalize_path(path.read_text(encoding="utf-8"))
                except OSError:
                    continue
                yield {
                    "machine_id": _machine_id(),
                    "goal_id": goal_dir.name,
                    "rel_path": f"{goal_dir.name}/{name}",
                    "record_type": record_type,
                    "content": content,
                    "mtime_iso": datetime.fromtimestamp(path.stat().st_mtime, timezone.utc).isoformat(),  # noqa: UP017
                    "machine_alias": _machine_id(),
                    "device_id": _machine_id(),
                }


def _file_stat_sig(path: Path) -> str | None:
    try:
        st = path.stat()
    except OSError:
        return None
    if not os.path.isfile(path):
        return None
    return f"{int(st.st_mtime_ns)}:{int(st.st_size)}"


def collect() -> int:
    from adapters import cloud_sync

    try:
        cloud_sync.pull_remote_batches(sources=(SOURCE,))
    except TypeError:
        cloud_sync.pull_remote_batches()
    bundle_deadline = time.monotonic() + max(2.0, float(GTT_LEDGER_COLLECT_BUDGET_SEC))
    old = dict(get_watermark(SOURCE) or {})
    raw_bundle_stats = get_watermark(_BUNDLE_STATS_WATERMARK)
    cached_stats = dict(raw_bundle_stats) if isinstance(raw_bundle_stats, dict) and old else {}
    new_bundle_stats = dict(cached_stats)

    by_key: dict[str, dict[str, Any]] = {}
    if is_external_dir_readable(GTT_XFER_DIR):
        try:
            bundles = [
                p for p in GTT_XFER_DIR.rglob("*")
                if p.suffix in {".jsonl", ".tgz"} and not p.name.startswith(".")
            ]
            bundles.sort(key=_bundle_sort_key)
        except OSError:
            bundles = []
    else:
        bundles = []
    for bundle in bundles:
        if time.monotonic() >= bundle_deadline:
            break
        stat_key = _normalize_path(str(bundle))
        sig = _file_stat_sig(bundle)
        if sig is None:
            continue
        if cached_stats.get(stat_key) == sig:
            new_bundle_stats[stat_key] = sig
            continue
        scan_state = {"aborted": False, "complete": False}
        bundle_by_key: dict[str, dict[str, Any]] = {}
        try:
            records_iter = _bundle_records(
                bundle, deadline=bundle_deadline, scan_state=scan_state,
            )
        except TypeError:
            records_iter = _bundle_records(bundle)
            scan_state["complete"] = True
        for record in records_iter:
            key = f"{record['machine_id']}:{record['rel_path']}"
            bundle_by_key[key] = record
        if scan_state["aborted"]:
            break
        if scan_state["complete"]:
            by_key.update(bundle_by_key)
            new_bundle_stats[stat_key] = sig

    # Local records always win over exported bundle copies of the same machine_id:rel_path.
    for record in _local_records():
        key = f"{record['machine_id']}:{record['rel_path']}"
        by_key[key] = record

    changed = []
    current: dict[str, str] = dict(old)
    for key, raw_record in by_key.items():
        digest = hashlib.sha256(str(raw_record["content"]).encode()).hexdigest()
        current[key] = digest
        if old.get(key) != digest:
            changed.append(_ledger_record(raw_record))
    count = write_raw(SOURCE, changed)
    set_watermark(SOURCE, current)
    if new_bundle_stats:
        set_watermark(_BUNDLE_STATS_WATERMARK, new_bundle_stats)
    return count


def _pairs(text: str) -> dict[str, str]:
    fields: dict[str, str] = {}
    if "|" in text:
        for segment in text.split("|"):
            matches = list(_KV.finditer(segment))
            if matches:
                for match in matches:
                    fields[match.group("key")] = match.group("value").strip()
            else:
                match = re.match(r"\s*([A-Za-z_]+)=(.*?)\s*$", segment)
                if match:
                    fields[match.group(1)] = match.group(2).strip()
        return fields
    return {m.group("key"): m.group("value").strip().rstrip("|").strip() for m in _KV.finditer(text)}


def _static_status(content: str) -> str:
    lines = content.splitlines()
    header_index = next(
        (index for index, line in enumerate(lines)
         if line.strip().startswith("|")
         and any(name in line.lower() for name in ("状态", "status"))),
        None,
    )
    statuses: list[str] = []
    if header_index is not None:
        headers = [part.strip().lower() for part in lines[header_index].strip().strip("|").split("|")]
        status_index = next(
            (index for index, header in enumerate(headers)
             if header in {"状态", "status", "state"}),
            None,
        )
        if status_index is not None:
            for line in lines[header_index + 2:]:
                if not line.strip().startswith("|"):
                    continue
                cells = [part.strip().lower() for part in line.strip().strip("|").split("|")]
                if len(cells) > status_index:
                    statuses.append(cells[status_index])
    if not statuses:
        statuses = [
            match.group(2).strip().lower()
            for match in re.finditer(
                r"(?im)^\s*\|\s*([A-Za-z][\w-]*)\s*\|\s*([^|]+)\|", content
            )
            if match.group(1).lower() in {"status", "state"}
        ]
    if statuses:
        if all(status in {"done", "completed", "merged"} for status in statuses):
            return "done"
        if any(status in {"blocked", "paused", "hold"} for status in statuses):
            return "blocked"
        return "active"
    match = re.search(
        r"(?im)^\s*[-*]?\s*(?:\*\*)?(?:status|状态)(?:\*\*)?\s*[:|：]\s*`?([A-Za-z_]+)",
        content,
    )
    if not match:
        match = re.search(r"(?im)^\s*\|\s*status\s*\|\s*([A-Za-z_]+)", content)
    status = (match.group(1).lower() if match else "")
    return "done" if status in {"done", "completed"} else "active" if status in {"active", "in_progress"} else "unknown"


def _task_ids(content: str) -> set[str]:
    return {
        match.group(1)
        for match in re.finditer(r"(?im)^\s*\|\s*([A-Za-z][\w-]*)\s*\|", content)
        if match.group(1).lower() not in {"id", "task", "tasks", "goal"}
    }


def _header_value(content: str, *names: str) -> str | None:
    wanted = {name.lower() for name in names}
    for line in content.splitlines():
        match = re.match(r"\s*[-*]?\s*(?:\*\*)?([^:*|]+)(?:\*\*)?\s*[:|]\s*(.+)", line)
        if match and match.group(1).strip().lower() in wanted:
            return match.group(2).strip().strip("`")
    return None


def _parse_event(line: str, line_number: int, goal_id: str) -> dict[str, Any] | None:
    match = _EVENT.match(line)
    if not match:
        return None
    fields = _pairs(match.group("rest"))
    event_id = fields.get("id")
    note = fields.get("note")
    ref = fields.get("ref")
    text = f"{ref or ''} {note or ''}"
    sha = re.search(r"\b[0-9a-f]{7,40}\b", text, re.IGNORECASE)
    pr = re.search(r"\bPR#?(\d+)\b", text, re.IGNORECASE)
    return {
        "event_uid": f"{event_id or 'none'}:"
        f"{hashlib.sha256(line.encode()).hexdigest()}",
        "goal_uid": goal_id,
        "machine_id": fields.get("machine", "unknown"),
        "goal_id": goal_id,
        "line_no": line_number,
        "event_id": event_id or "none",
        "ts": _normalize_iso(match.group("ts")),
        "evt_type": match.group("evt"),
        "task_id": fields.get("task"),
        "actor_from": fields.get("from"),
        "actor_to": fields.get("to"),
        "ref_artifact": ref,
        "head_sha": sha.group(0) if sha else None,
        "pr_number": int(pr.group(1)) if pr else None,
        "model_id": fields.get("model"),
        "contract_sha": fields.get("contract"),
        "is_bot_bypass": 1 if fields.get("bypass", "").lower() in {"1", "true", "yes"} else 0,
        "blocker_class": fields.get("blocker_class") or fields.get("blocker"),
        "note_preview": redact(note or "")[:300] or None,
        **_eval_metadata(
            f"{match.group('evt')} {fields.get('case_id', '')} "
            f"{fields.get('blocker_class') or fields.get('blocker') or ''} {note or ''}",
            fallback_case=fields.get("case_id") or fields.get("blocker_class")
            or fields.get("blocker") or match.group("evt"),
        ),
    }


def _derived_status(content: str, events: list[dict[str, Any]]) -> str:
    open_blockers: set[str | None] = set()
    for event in events:
        task = event["task_id"]
        if event["evt_type"] in {"TASK_BLOCKED", "REVIEW_FAIL", "PAUSE", "HOLD"}:
            open_blockers.add(task)
        elif event["evt_type"] == "RESOLVED":
            if task:
                open_blockers.discard(task)
            else:
                open_blockers.clear()
        elif event["evt_type"] in {"DONE", "MERGED", "REVIEW_PASS"}:
            open_blockers.discard(task)
    if open_blockers:
        return "blocked"
    if any(e["evt_type"] == "GOAL_DONE" for e in events):
        return "done"
    tasks = _task_ids(content)
    completed = {e["task_id"] for e in events if e["evt_type"] in {"DONE", "MERGED"} and e["task_id"]}
    return "done" if tasks and tasks <= completed else "in_progress"


def _open_blockers(events: list[dict[str, Any]]) -> set[str]:
    open_blockers: set[str] = set()
    for event in events:
        task = event.get("task_id")
        if event["evt_type"] in {"TASK_BLOCKED", "REVIEW_FAIL", "PAUSE", "HOLD"}:
            if task:
                open_blockers.add(task)
        elif event["evt_type"] == "RESOLVED":
            if task:
                open_blockers.discard(task)
            else:
                open_blockers.clear()
        elif event["evt_type"] in {"DONE", "MERGED", "REVIEW_PASS"} and task:
            open_blockers.discard(task)
    return open_blockers


_GOAL_DDL = """
CREATE TABLE goal (
    goal_uid TEXT PRIMARY KEY, machine_id TEXT NOT NULL, goal_id TEXT NOT NULL,
    title TEXT, owner TEXT, coordinator_bot TEXT, tl_agent TEXT, tl_model TEXT,
    contract_sha TEXT, static_header_status TEXT, derived_actual_status TEXT,
    is_status_drifted INTEGER, task_total_count INTEGER, task_done_count INTEGER,
    task_blocked_count INTEGER, created_at TEXT, last_event_at TEXT, ledger_sha256 TEXT
)
"""
_EVENT_DDL = """
CREATE TABLE gtt_event (
    event_uid TEXT PRIMARY KEY, goal_uid TEXT NOT NULL, machine_id TEXT NOT NULL,
    goal_id TEXT NOT NULL, line_no INTEGER NOT NULL, event_id TEXT NOT NULL,
    ts TEXT NOT NULL, evt_type TEXT NOT NULL, task_id TEXT, actor_from TEXT,
    actor_to TEXT, ref_artifact TEXT, head_sha TEXT, pr_number INTEGER,
    model_id TEXT, contract_sha TEXT, is_bot_bypass INTEGER, blocker_class TEXT,
    note_preview TEXT, eval_case TEXT, interception INTEGER, "escape" INTEGER
)
"""


def _record_epoch(record: dict[str, Any], fallback: str) -> float:
    # Preserve source precedence, skipping malformed values. Naive source
    # timestamps mean UTC, independent of the collector host timezone.
    for value in (record.get("last_event_at"), record.get("mtime_iso"),
                  record.get("exported_at"), fallback):
        try:
            stamp = datetime.fromisoformat(str(value).replace("Z", "+00:00"))  # noqa: FURB162
            if stamp.tzinfo is None:
                stamp = stamp.replace(tzinfo=timezone.utc)  # noqa: UP017
            return stamp.timestamp()
        except (ValueError, OverflowError, OSError):
            continue
    return float("-inf")


def normalize() -> int:
    latest_epochs: dict[tuple[str, str], float] = {}
    latest: dict[tuple[str, str], dict[str, Any]] = {}
    for record in read_raw(SOURCE):
        if record.get("record_type") != "ledger" or not record.get("goal_id"):
            continue
        key = (str(record.get("machine_id", "unknown")).lower(), record["goal_id"])
        content = str(record.get("content", ""))
        parsed_for_ts = [
            event for event in (
                _parse_event(line, no, record["goal_id"])
                for no, line in enumerate(content.splitlines(), 1)
            ) if event
        ]
        fallback_ts = parsed_for_ts[-1]["ts"] if parsed_for_ts else ""
        candidate_epoch = _record_epoch(record, fallback_ts)
        if candidate_epoch >= latest_epochs.get(key, float("-inf")):
            latest[key] = record
            latest_epochs[key] = candidate_epoch
    goals: list[dict[str, Any]] = []
    events: list[dict[str, Any]] = []
    for (machine_id, goal_id), record in latest.items():
        content = str(record.get("content", ""))
        parsed = [_parse_event(line, no, goal_id) for no, line in enumerate(content.splitlines(), 1)]
        # A ledger may repeat a line after a replay/export. Its content hash is
        # the event identity; line_no is only the latest source location.
        parsed_events = list({event["event_uid"]: event for event in parsed if event}.values())
        for event in parsed_events:
            event["machine_id"] = machine_id
            event["event_uid"] = f"{machine_id}:{goal_id}:{event['event_uid']}"
            event["goal_uid"] = f"{machine_id}:{goal_id}"
            events.append(event)
        derived = _derived_status(content, parsed_events)
        static = _static_status(content)
        title = next((line[2:].strip() for line in content.splitlines() if line.startswith("# Goal:")), goal_id)
        task_ids = _task_ids(content)
        done_count = len({e["task_id"] for e in parsed_events if e["task_id"] and e["evt_type"] in {"DONE", "MERGED"}})
        goals.append({
            "goal_uid": f"{machine_id}:{goal_id}", "machine_id": machine_id, "goal_id": goal_id,
            "title": title, "owner": _header_value(content, "owner"),
            "coordinator_bot": _header_value(content, "coordinator", "coordinator_bot"),
            "tl_agent": _header_value(content, "tl_agent", "tl agent"),
            "tl_model": _header_value(content, "tl_model", "tl model"),
            "contract_sha": next((e["contract_sha"] for e in parsed_events if e["contract_sha"]), None),
            "static_header_status": static, "derived_actual_status": derived,
            "is_status_drifted": int(static != derived), "task_total_count": len(task_ids),
            "task_done_count": done_count,
            "task_blocked_count": (
                0 if derived == "done" else len({
                    task_id for task_id in _open_blockers(parsed_events)
                    if task_id
                })
            ),
            "created_at": parsed_events[0]["ts"] if parsed_events else None,
            "last_event_at": parsed_events[-1]["ts"] if parsed_events else None,
            "ledger_sha256": hashlib.sha256(content.encode()).hexdigest(),
        })
    write_clean(SOURCE, "goal", _GOAL_DDL, goals, tuple(goals[0]) if goals else (
        "goal_uid", "machine_id", "goal_id", "title", "owner", "coordinator_bot", "tl_agent",
        "tl_model", "contract_sha", "static_header_status", "derived_actual_status",
        "is_status_drifted", "task_total_count", "task_done_count", "task_blocked_count",
        "created_at", "last_event_at", "ledger_sha256"))
    event_columns = (
        "event_uid", "goal_uid", "machine_id", "goal_id", "line_no", "event_id", "ts",
        "evt_type", "task_id", "actor_from", "actor_to", "ref_artifact", "head_sha",
        "pr_number", "model_id", "contract_sha", "is_bot_bypass", "blocker_class", "note_preview",
        "eval_case", "interception", '"escape"')
    event_rows = [{**event, '"escape"': event.get("escape")} for event in events]
    return write_clean(SOURCE, "gtt_event", _EVENT_DDL, event_rows, event_columns)
