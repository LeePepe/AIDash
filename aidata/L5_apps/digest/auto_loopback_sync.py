"""Verified goal closeout and local-only candidate delivery for unattended pulses."""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from dataclasses import replace
from datetime import datetime, timezone
from pathlib import Path
from typing import Any
from uuid import uuid4

import config

from L5_apps.digest.proposals import (
    append_jsonl_locked,
    jsonl_lock,
    read_all_latest,
    read_latest_records,
)
from L5_apps.digest.todo_sync_provider import (
    TodoSyncProvider,
    resolve_todo_sync_provider,
)

_ACTIVE = {"planning", "in_progress", "accepting", "blocked", "cancelled", "canceled", "superseded", "abandoned"}
_TASK_ACTIVE = {"in_progress", "planned", "ready", "blocked", "in_review", "changes_requested", "handback"}
_OPEN = {"pending", "approved", "in_progress", "todo", "triage", "blocked"}
_EVENT = re.compile(r"^\s*-\s*\d{4}-\d{2}-\d{2}T[^|\n]+\|\s*EVT=(\w+)\b", re.IGNORECASE)
_BAD = re.compile(
    r"V5\s*=\s*FAIL|NOT\s+merged|PR_CHECK_FAILED|WORKFLOW_FAILED|awaiting\s+review|no\s+evidence\s+yet|only\s+an\s+instruction|TODO\s*:|"
    r"(?:do\s+not|don't|never|cannot|must\s+not)\s+(?:record|mark|set|write|claim)|"
    r"(?:outcome|status|result)\s*=\s*(?:superseded|cancelled|canceled|aborted|dropped|abandoned)\b", re.IGNORECASE,
)
_PROOF = re.compile(r"https?://[^\s|]+/pull/\d+|(?<!\w)#\d+\b|\b[0-9a-f]{7,40}\b", re.IGNORECASE)
_ANCHOR = re.compile(r"^\s*(?:[-*]\s*)?(?:\*\*)?(?:Commit(?:\s+SHA)?|Merged\s+PR|PR\s+URL|Merge\s+Commit|Head\s+SHA|SHA|PR)\**\s*[:=]", re.IGNORECASE | re.MULTILINE)
_TIA = re.compile(r"\bTIA-\d+\b", re.IGNORECASE)


def _read(path: Path, limit: int = 1_048_576) -> str:
    """Read complete bounded evidence; reject overflow rather than trust a prefix."""
    if path.is_symlink() or not path.is_file():
        return ""
    with path.open(encoding="utf-8") as handle:
        text = handle.read(limit + 1)
    if len(text) > limit:
        raise ValueError(f"{path.name}: input exceeds read limit")
    return text


def _has_proof(text: str) -> bool:
    return any(not match.group().isdigit() for match in _PROOF.finditer(text))


def _verified_goal(goal: Path) -> tuple[str, set[str]] | None:
    ledger = _read(goal / "ledger.md")
    if not ledger:
        return None
    header = re.split(r"(?m)^##\s+", ledger, maxsplit=1)[0]
    for line in header.splitlines():
        match = re.match(r"\s*(?:-\s*)?(?:status|goal_status|状态)\s*:\s*([\w]+)", line.replace("`", "").replace("**", ""), re.IGNORECASE)
        if match and match[1].lower() in _ACTIVE:
            return None
    section, events, rows = "", [], []
    has_events = bool(re.search(r"(?m)^##\s+Events\b", ledger))
    for line in ledger.splitlines():
        if line.startswith("## "):
            section = line[3:].strip().lower()
        elif (section.startswith("events") or not has_events) and _EVENT.match(line):
            events.append(line)
        elif section.startswith("tasks") and line.strip().startswith("|"):
            rows.append([cell.strip().strip("`*").lower() for cell in line.strip().strip("|").split("|")])
    status_col = next((row.index("status") for row in rows if "status" in row), 4)
    if any(len(row) > status_col and row[status_col] in _TASK_ACTIVE for row in rows):
        return None
    queue_path = goal / "queue.json"
    queue_text = _read(queue_path, limit=16_777_216)
    if queue_path.exists() and not queue_text:
        return None
    if queue_text:
        queue = json.loads(queue_text)
        if not isinstance(queue, dict) or str(queue.get("status", "")).lower() in _ACTIVE:
            return None
        tasks = queue.get("tasks") or []
        if not isinstance(tasks, list) or any(not isinstance(task, dict) or str(task.get("status", "")).lower() in _TASK_ACTIVE for task in tasks):
            return None
    terminal = [line for line in events if _EVENT.match(line)[1].upper().startswith("GOAL_")]
    if not terminal or _EVENT.match(terminal[-1])[1].upper() != "GOAL_DONE" or _BAD.search(terminal[-1]):
        return None
    proof_lines = [line for line in events if _EVENT.match(line)[1].upper() in {"GOAL_DONE", "DONE", "PR_MONITOR"}
                   and not _BAD.search(line) and ("EVT=PR_MONITOR" not in line.upper() or "PR_MERGED" in line.upper())]
    proof_lines.extend(" | ".join(row) for row in rows if len(row) > status_col and row[status_col] == "done")
    verified = any(_has_proof(line) and not _BAD.search(line) for line in proof_lines)
    receipt_dir = goal / "receipts"
    receipt_files = sorted(receipt_dir.glob("*.md"))[:20] if receipt_dir.is_dir() and not receipt_dir.is_symlink() else []
    final_report = goal / "FINAL_REPORT.md"
    for receipt in [final_report, *receipt_files]:
        text = _read(receipt)
        if not text or _BAD.search(text):
            continue
        positive = receipt.name == "FINAL_REPORT.md" or _ANCHOR.search(text) or re.search(r"(?m)^\s*(?:-\s*)?V5\s*=\s*PASS\s*$", text)
        if positive and _has_proof(text):
            verified = True
    if not verified:
        return None
    return goal.name, {ident.upper() for ident in _TIA.findall(header + "\n" + terminal[-1])}


def _private_write(path: Path, doc: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.chmod(path.parent, 0o700)
    staging = path.parent / f".{path.name}.{uuid4().hex}"
    try:
        with os.fdopen(os.open(staging, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w", encoding="utf-8") as handle:
            json.dump(doc, handle, ensure_ascii=False)
            handle.write("\n")
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(staging, path)
    finally:
        staging.unlink(missing_ok=True)


def _invoke(script: Path, args: list[str], warnings: list[str], timeout: int = 60) -> dict:
    if not script.is_file():
        warnings.append(f"{script.name}: script missing")
        return {"status": "script_missing"}
    try:
        proc = subprocess.run([sys.executable, str(script), *args], capture_output=True, text=True, timeout=timeout, check=False)
        doc = json.loads(proc.stdout or "{}")
        if not isinstance(doc, dict):
            raise TypeError("expected object")
        if proc.returncode or doc.get("ok") is False or doc.get("status") == "db_not_found":
            warnings.append(f"{script.name}: {args[0]} failed or unavailable (exit={proc.returncode})")
        return doc
    except (OSError, subprocess.SubprocessError, ValueError, TypeError):
        warnings.append(f"{script.name}: {args[0]} unavailable or invalid response")
        return {"status": "unavailable"}


def _close_goals(root: Path, proposals: Path, watermark: Path, provider: TodoSyncProvider | None, sync: bool, result: dict) -> None:
    goals = []
    for goal in sorted(root.iterdir()) if config.is_external_dir_readable(root) else []:
        if goal.is_symlink() or not goal.is_dir() or goal.name.startswith(("_", ".")):
            continue
        result["goals_scanned"] += 1
        try:
            verified = _verified_goal(goal)
        except (OSError, ValueError, TypeError):
            verified = None
            result["warnings"].append(f"{goal.name}: completion evidence unreadable")
        if verified:
            goals.append(verified)
    result["goals_completed_verified"] = len(goals)
    watermark.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.chmod(watermark.parent, 0o700)
    with jsonl_lock(watermark):
        os.chmod(watermark.with_suffix(watermark.suffix + ".lock"), 0o600)
        saved = json.loads(_read(watermark, limit=16_777_216) or "{}")
        completed = saved.setdefault("completed_goals", {})
        stamp = datetime.now(timezone.utc).isoformat(timespec="seconds")  # noqa: UP017
        with jsonl_lock(proposals):
            records, props = read_latest_records(proposals), read_all_latest(proposals)
            for goal_id, ledger_ids in goals:
                entry = completed.setdefault(goal_id, {"ts": stamp, "proposals_resolved": [], "linear_synced": []})
                issue_ids = set(ledger_ids)
                for prop in props.values():
                    rec = records[prop.id]
                    refs = [prop.ref, prop.origin_ref]
                    ids = {ident.upper() for ident in _TIA.findall(prop.external_id + " " + prop.ref)}
                    matched = (prop.id in {goal_id, f"goal-{goal_id}", f"proposal-{goal_id}"}
                               or any(ref.removeprefix("gtt://").removeprefix("proposal://").removeprefix("retro://").strip("/") == goal_id for ref in refs)
                               or str(rec.get("goal_id") or "").strip() == goal_id or bool(ids & ledger_ids))
                    if not matched:
                        continue
                    issue_ids.update(ids)
                    if prop.status not in _OPEN:
                        continue
                    append_jsonl_locked(proposals, {**rec, "ts": stamp, "status": "resolved", "outcome": "auto_goal_done",
                                                   "resolved_by_goal": goal_id, "revision": prop.revision + 1})
                    if prop.id not in entry["proposals_resolved"]:
                        entry["proposals_resolved"].append(prop.id)
                    result["resolved_proposal_ids"].append(prop.id)
                    # Keep the in-memory latest view in step with appended records.
                    props[prop.id] = replace(prop, status="resolved")
                _private_write(watermark, {"schema": "aidash-auto-loopback-watermark/v1", **saved})
                if sync and provider is not None and provider.is_enabled():
                    for ident in sorted(issue_ids - set(entry["linear_synced"])):
                        try:
                            rc = provider.sync_status(ident, "done")
                        except (OSError, subprocess.SubprocessError):
                            rc = 1
                        if rc == 0:
                            entry["linear_synced"].append(ident)
                            result["linear_done_synced"].append(ident)
                            _private_write(watermark, {"schema": "aidash-auto-loopback-watermark/v1", **saved})
                        else:
                            result["warnings"].append(f"{ident}: done sync failed")
    result["proposals_resolved"] = len(result["resolved_proposal_ids"])


def run_auto_loopback_sync(
    *, handoff_root: Path | None = None, proposals_path: Path | None = None,
    watermark_path: Path | None = None, story_pool_script: Path | None = None,
    skill_contract_script: Path | None = None, roi_report_path: Path | None = None,
    harvest_jev: bool = False, sync_linear_done: bool = False, provider: TodoSyncProvider | None = None,
    story_pool_path: Path | None = None, story_watermark_path: Path | None = None,
    evolution_queue_path: Path | None = None, jev_db_path: Path | None = None,
    jev_state_file: Path | None = None, skill_repo: Path | None = None,
) -> dict[str, Any]:
    """Fail-open pulse; close existing proposals and deliver local candidates only."""
    testing = bool(os.environ.get("PYTEST_CURRENT_TEST"))
    proposals = Path(proposals_path or config.PROPOSALS_PATH).expanduser()
    root = Path(handoff_root or os.environ.get("AIDASH_HANDOFF_ROOT") or (proposals.parent / "handoff" if testing else config.HOME / "Development" / "handoff")).expanduser()
    watermark = Path(watermark_path or os.environ.get("AIDASH_AUTO_LOOPBACK_WATERMARK") or (proposals.parent if testing else config.HOME / ".aidash-state") / "auto_loopback_watermark.json").expanduser()
    skills = config.HOME / "Development" / "user-skills" / "skills"
    story = Path(story_pool_script or os.environ.get("STORY_CANDIDATE_POOL_SCRIPT") or (proposals.parent / "missing-story.py" if testing else skills / "story-craft" / "scripts" / "story_candidate_pool.py")).expanduser()
    contract = Path(skill_contract_script or os.environ.get("SKILL_CONTRACT_SCRIPT") or (proposals.parent / "missing-contract.py" if testing else skills / "skill-contract" / "scripts" / "skill_contract.py")).expanduser()
    report = roi_report_path or os.environ.get("AIDASH_SKILL_ROI_REPORT")
    if report is None and not testing:
        report = next((path for path in [config.HOME / ".aidash-state" / "skill_roi_latest.json",
                      config.HOME / "Library/Application Support/AIDash/jobs/aidata-digest/skills-roi.json",
                      config.HOME / "Library/Application Support/AIDash/snapshots/skills-roi.json"] if path.is_file()), None)
    result = {"ok": True, "schema": "aidash-auto-loopback-sync/v1", "goals_scanned": 0,
              "goals_completed_verified": 0, "proposals_resolved": 0, "resolved_proposal_ids": [],
              "linear_done_synced": [], "story_candidates": {}, "skill_evolution": {}, "jev_harvest": {}, "warnings": []}
    warnings = result["warnings"]
    try:
        active_provider = provider or (resolve_todo_sync_provider() if sync_linear_done else None)
        _close_goals(root, proposals, watermark, active_provider, sync_linear_done, result)
    except (OSError, ValueError, TypeError):
        warnings.append("goal closeout unavailable; retry next pulse")
    if config.is_external_dir_readable(root):
        story_args = ["ingest-completed-goals", "--handoff-root", str(root), "--json"]
        for flag, value in [("--pool-path", story_pool_path), ("--watermark-path", story_watermark_path)]:
            if value is not None:
                story_args.extend([flag, str(value)])
        result["story_candidates"] = _invoke(story, story_args, warnings)
        if result["story_candidates"].get("auto_publish") is not False:
            warnings.append("story candidates: local-only auto_publish=False contract not confirmed")
    if report is not None:
        staging = watermark.parent / f".roi-loopback-{uuid4().hex}.json"
        try:
            report_path = Path(report).expanduser()
            doc = json.loads(_read(report_path, limit=16_777_216) or "{}")
            if isinstance(doc, dict) and isinstance(doc.get("diagnostics"), dict) and not any(key in doc for key in ("low_roi_proposals", "skills")):
                doc = doc["diagnostics"]
                _private_write(staging, doc)
                report_path = staging
            args = ["enqueue-evolution", "--from-roi-report", str(report_path), "--json"]
            for flag, value in [("--queue-path", evolution_queue_path), ("--repo", skill_repo)]:
                if value is not None:
                    args.extend([flag, str(value)])
            actionable = isinstance(doc, dict) and (doc.get("low_roi_proposals") or any(
                isinstance(row, dict) and (row.get("degraded") or int(row.get("consecutive_breaches") or 0) >= 2) for row in (doc.get("skills") or [])))
            result["skill_evolution"] = _invoke(contract, args, warnings) if actionable else {"ok": True, "enqueued_count": 0, "status": "no_actionable_entries"}
        except (OSError, ValueError, TypeError):
            warnings.append("skill evolution: ROI report unreadable")
        finally:
            staging.unlink(missing_ok=True)
    if harvest_jev:
        args = ["auto-harvest-jev", "--all", "--json"]
        for flag, value in [("--db-path", jev_db_path), ("--state-file", jev_state_file), ("--repo", skill_repo)]:
            if value is not None:
                args.extend([flag, str(value)])
        result["jev_harvest"] = _invoke(contract, args, warnings, timeout=90)
    return result
