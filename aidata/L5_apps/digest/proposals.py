"""Agent-proposal inbox (§M3, goal ② 需要处理什么 — 待决策 bucket).

An append-only JSONL file (`config.PROPOSALS_PATH`) that autonomous agents
write proposals into for the user to approve. The digest READS pending ones
into the action-inbox card; it never writes here — agents do. This keeps the
"human ↔ agent" decision loop out of the telemetry warehouse (proposals are
state, not measurements).

Record schema (one JSON object per line):
    {
      "id":        "uuid or agent-chosen stable id",   # required
      "ts":        "2026-07-18T04:00:00Z",              # ISO-8601, required
      "agent":     "pm-agent",                          # who proposed, required
      "title":     "立项：把 digest 拆成独立 pane",       # required, one line
      "detail":    "…longer rationale…",                # optional
      "priority":  "high" | "medium" | "low",           # optional, default medium
      "status":    "pending" | "approved" | "dismissed" # optional, default pending
    }

Only `status == "pending"` records surface in the digest. Approval/dismissal
is written back by whatever consumes AIDash's react events (out of scope here);
this module only reads. Malformed lines are skipped, never fatal — a bad
proposal must not break the digest.
"""

from __future__ import annotations

import fcntl
import json
import os
from collections.abc import Iterator
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path

from config import PROPOSALS_PATH

_VALID_PRIORITY = {"high", "medium", "low"}


@dataclass(frozen=True)
class Proposal:
    id: str
    ts: str
    agent: str
    title: str
    detail: str
    priority: str
    status: str
    ref: str = ""
    app_name: str = ""
    event_kind: str = ""
    signature: str = ""
    stack_top_symbol: str = ""
    recommended_layer: str = ""
    verify_cmd: str = ""
    source: str = ""
    scope: str = "personal"
    topic_key: str = ""
    source_uri: str = ""
    why_now: str = ""
    coverage_refs: tuple[str, ...] = ()
    learning_state: str = ""
    revision: int = 1
    next_eligible_at: str = ""
    origin_ref: str = ""
    external_id: str = ""
    source_as_of: str = ""
    pinned: bool = False


def _coerce(obj: dict) -> Proposal | None:
    """Validate one raw record → Proposal, or None if it can't be trusted.

    Requires id/ts/agent/title (non-empty strings). Normalizes priority/status
    to their valid sets with sane defaults. Never raises.
    """
    try:
        pid = str(obj["id"]).strip()
        ts = str(obj["ts"]).strip()
        agent = str(obj["agent"]).strip()
        title = str(obj["title"]).strip()
    except (KeyError, TypeError, AttributeError):
        return None
    if not (pid and ts and agent and title):
        return None
    priority = str(obj.get("priority", "medium")).strip().lower()
    if priority not in _VALID_PRIORITY:
        priority = "medium"
    status = str(obj.get("status", "pending")).strip().lower()
    detail = str(obj.get("detail", "")).strip()
    ref = str(obj.get("ref", "") or "").strip()
    app_name = str(obj.get("app_name", "") or "").strip()
    event_kind = str(obj.get("event_kind", "") or "").strip().lower()
    signature = str(obj.get("signature", "") or "").strip()
    stack_top_symbol = str(obj.get("stack_top_symbol", "") or "").strip()
    recommended_layer = str(obj.get("recommended_layer", "") or "").strip()
    verify_cmd = str(obj.get("verify_cmd", "") or "").strip()
    source = str(obj.get("source", "") or "").strip()
    scope = str(obj.get("scope", "personal") or "personal").strip()
    topic_key = str(obj.get("topic_key", "") or "").strip()
    source_uri = str(obj.get("source_uri", "") or "").strip()
    why_now = str(obj.get("why_now", "") or "").strip()
    raw_cov = obj.get("coverage_refs")
    coverage_refs = (
        tuple(str(x).strip() for x in raw_cov if str(x).strip())
        if isinstance(raw_cov, (list, tuple))
        else ()
    )
    learning_state = str(obj.get("learning_state", "") or "").strip().lower()
    try:
        revision = int(obj.get("revision") or 1)
    except (TypeError, ValueError):
        revision = 1
    next_eligible_at = str(obj.get("next_eligible_at", "") or "").strip()
    origin_ref = str(obj.get("origin_ref", "") or "").strip()
    external_id = str(obj.get("external_id", "") or "").strip()
    source_as_of = str(obj.get("source_as_of", "") or "").strip()
    raw_pinned = obj.get("pinned", False)
    pinned = (
        raw_pinned.strip().lower() in {"1", "true", "yes", "on"}
        if isinstance(raw_pinned, str)
        else bool(raw_pinned)
    )
    return Proposal(
        id=pid,
        ts=ts,
        agent=agent,
        title=title,
        detail=detail,
        priority=priority,
        status=status,
        ref=ref,
        app_name=app_name,
        event_kind=event_kind,
        signature=signature,
        stack_top_symbol=stack_top_symbol,
        recommended_layer=recommended_layer,
        verify_cmd=verify_cmd,
        source=source,
        scope=scope,
        topic_key=topic_key,
        source_uri=source_uri,
        why_now=why_now,
        coverage_refs=coverage_refs,
        learning_state=learning_state,
        revision=revision,
        next_eligible_at=next_eligible_at,
        origin_ref=origin_ref,
        external_id=external_id,
        source_as_of=source_as_of,
        pinned=pinned,
    )


@contextmanager
def jsonl_lock(path: Path) -> Iterator[None]:
    """Shared sidecar protocol for proposal producers, decisions and leases."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.with_suffix(path.suffix + ".lock").open("a", encoding="utf-8") as lock:
        fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(lock.fileno(), fcntl.LOCK_UN)


def append_jsonl_locked(path: Path, record: dict) -> None:
    with path.open("a", encoding="utf-8") as handle:
        handle.write(json.dumps(record, ensure_ascii=False) + "\n")
        handle.flush()
        os.fsync(handle.fileno())


def read_latest_records(path: Path | None = None) -> dict[str, dict]:
    """Return full latest valid records, preserving producer metadata/extras."""
    p = path or PROPOSALS_PATH
    if not p.exists():
        return {}
    by_id: dict[str, dict] = {}
    try:
        text = p.read_text(encoding="utf-8")
    except OSError:
        return {}
    for line in text.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
        except json.JSONDecodeError:
            continue
        if not isinstance(obj, dict):
            continue
        prop = _coerce(obj)
        if prop is not None:
            by_id[prop.id] = obj
    return by_id


def read_all_latest(path: Path | None = None) -> dict[str, Proposal]:
    """Return latest valid Proposal per id across all statuses."""
    return {key: prop for key, record in read_latest_records(path).items() if (prop := _coerce(record)) is not None}


def read_pending(path: Path | None = None) -> list[Proposal]:
    """Return pending proposals (append-only JSONL), newest last.

    Missing file → []. Malformed lines are skipped. De-dupes by id keeping the
    LAST occurrence, so an agent re-appending the same id with an updated status
    (e.g. pending → approved) correctly drops it from the pending set.
    """
    by_id = read_all_latest(path)
    return [
        p
        for p in by_id.values()
        if p.status == "pending"
        and p.learning_state not in {"snoozed", "dismissed", "learned", "approved", "exploring"}
    ]
