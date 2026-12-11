"""GitHub Actions workflow and job telemetry.

The adapter deliberately keeps Run and Job as separate grains.  GitHub CLI
failures, missing authentication, and malformed individual records degrade to
an empty snapshot rather than interrupting the daily pipeline.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess  # nosec B404 - fixed read-only gh api calls
import time
from datetime import datetime
from pathlib import Path
from typing import Any

from cleanio import write_clean
from config import GITHUB_CI_REPOS, is_external_dir_readable
from rawio import read_raw, write_raw_snapshot
from state import get_watermark, set_watermark

_default_get_watermark = get_watermark
_default_set_watermark = set_watermark

SOURCE = "github_ci"
_TIMEOUT_S = float(
    os.environ.get(
        "GITHUB_CI_CALL_TIMEOUT_SEC",
        os.environ.get("AIDATA_GITHUB_CI_CALL_TIMEOUT_SECONDS", "15.0"),
    )
)
GITHUB_CI_BUDGET_SEC = float(
    os.environ.get(
        "GITHUB_CI_BUDGET_SEC",
        os.environ.get("AIDATA_GITHUB_CI_BUDGET_SECONDS", "45.0"),
    )
)
_COLLECT_BUDGET_SECONDS = GITHUB_CI_BUDGET_SEC
_MAX_JOB_FETCHES_PER_REPO = int(
    os.environ.get(
        "GITHUB_CI_MAX_JOB_FETCHES_PER_REPO",
        os.environ.get("AIDATA_GITHUB_CI_MAX_JOBS_PER_REPO", "8"),
    )
)
_MAX_NEW_JOB_FETCHES_PER_REPO = _MAX_JOB_FETCHES_PER_REPO
_PERSIST_RESERVE_SEC = 1.0
_ACTIVE_DEADLINE: float | None = None
_EVIDENCE_PATHS = (
    Path("/Users/lee/Development/handoff/retro1027/data/03-ci-runs-evidence.md"),
    Path("/Users/lee/Development/handoff/retro1027/data/04-tf-release-evidence.md"),
)


def _gh_api(repo: str, suffix: str) -> Any:
    if not shutil.which("gh"):
        return None
    parts = repo.split("/")
    if len(parts) == 3:
        host, owner, name = parts
        args = ["gh", "api", "--hostname", host, f"repos/{owner}/{name}/{suffix}"]
    elif len(parts) == 2:
        args = ["gh", "api", f"repos/{repo}/{suffix}"]
    else:
        return None
    call_timeout = float(_TIMEOUT_S)
    if _ACTIVE_DEADLINE is not None:
        remaining = _ACTIVE_DEADLINE - time.monotonic()
        if remaining <= 0:
            return None
        call_timeout = max(0.1, min(call_timeout, remaining))
    try:
        proc = subprocess.run(
            args, capture_output=True, text=True,
            timeout=call_timeout, check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    if proc.returncode != 0 or not proc.stdout.strip():
        return None
    try:
        return json.loads(proc.stdout)
    except json.JSONDecodeError:
        return None


def _seconds(start: str | None, end: str | None) -> int | None:
    if not start or not end:
        return None
    try:
        return max(0, int((datetime.fromisoformat(end)
                            - datetime.fromisoformat(start)).total_seconds()))
    except (TypeError, ValueError):
        return None


def _category(name: str, event: str | None, path: str | None = None) -> str:
    text = " ".join((name, event or "", path or "")).lower()
    if any(token in text for token in ("review", "codex-review", "kimi-review")):
        return "ai_review_gate"
    if "testflight" in text or "release" in text:
        return "release_tf"
    if "stuck-pr" in text or "cron" in text or event == "schedule":
        return "cron_bot"
    return "ci_build"


def _failure_category(job_name: str, conclusion: str | None, step_name: str | None) -> str | None:
    if conclusion not in {"failure", "timed_out", "action_required"}:
        return None
    text = " ".join((job_name, step_name or "")).lower()
    if "secret" in text:
        return "config_drift_missing_secret"
    if "var" in text or "environment" in text or "config" in text:
        return "config_drift_missing_var"
    if any(token in text for token in ("simulator boot", "simulator timeout", "runner capacity",
                                       "runner unavailable", "no space left")):
        return "runner_capacity_or_sim"
    if any(token in text for token in ("app target runner", "swift test", "xcodebuild",
                                       "unit test", "ui test", "build + test", "test failure")):
        return "build_or_test_failure"
    if any(token in text for token in ("review", "lint", "policy", "frontmatter",
                                       "require-tests", "gate")):
        return "true_positive_gate"
    return "build_or_test_failure"


def _evidence_runs() -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = []
    for path in _EVIDENCE_PATHS:
        if not is_external_dir_readable(path.parent):
            continue
        try:
            lines = path.read_text(encoding="utf-8").splitlines()
        except OSError:
            continue
        header: list[str] | None = None
        for line in lines:
            if not line.startswith("|"):
                continue
            cells = [cell.strip() for cell in line.strip("|").split("|")]
            if header is None and any("run id" in cell.lower() for cell in cells):
                header = [cell.lower() for cell in cells]
                continue
            if header is None or not cells or set(cells) <= {"---", ":---"}:
                continue
            if len(cells) != len(header):
                continue
            row = dict(zip(header, cells))
            raw_id = row.get("run id")
            try:
                run_id = int(raw_id or "")
            except ValueError:
                continue
            repo = row.get("repo", "")
            workflow = row.get("workflow", "")
            if not repo or not workflow:
                continue
            conclusion = (row.get("conclusion") or row.get("result") or "").lower() or None
            records.append({
                "record_type": "workflow_run",
                "run_id": run_id,
                "repo_key": repo if "/" in repo else f"LeePepe/{repo}",
                "workflow_name": workflow,
                "workflow_category": _category(workflow, None),
                "event_trigger": None,
                "head_branch": row.get("branch"),
                "head_sha": row.get("sha") or "evidence",
                "status": "completed",
                "conclusion": conclusion,
                "run_attempt": 1,
                "created_at": row.get("timestamp") or row.get("time") or "",
                "updated_at": row.get("timestamp") or row.get("time"),
                "duration_sec": None,
                "html_url": None,
            })
    return records


def _effective_budget_sec() -> float:
    if GITHUB_CI_BUDGET_SEC != 45.0:
        return float(GITHUB_CI_BUDGET_SEC)
    if _COLLECT_BUDGET_SECONDS != 45.0:
        return float(_COLLECT_BUDGET_SECONDS)
    return 45.0


def _effective_max_jobs_per_repo() -> int:
    if _MAX_JOB_FETCHES_PER_REPO != 8:
        return int(_MAX_JOB_FETCHES_PER_REPO)
    if _MAX_NEW_JOB_FETCHES_PER_REPO != 8:
        return int(_MAX_NEW_JOB_FETCHES_PER_REPO)
    return 8


def _job_records_from_payload(
    repo: str, run_id: int, jobs_payload: dict[str, Any]
) -> list[dict[str, Any]]:
    extracted: list[dict[str, Any]] = []
    for job in jobs_payload.get("jobs", []):
        if not isinstance(job, dict) or job.get("id") is None:
            continue
        steps = job.get("steps") or []
        failed_step = next(
            (step.get("name") for step in steps
             if isinstance(step, dict) and step.get("conclusion") not in {None, "success", "skipped"}),
            None,
        )
        extracted.append({
            "record_type": "job_run",
            "job_id": int(job["id"]),
            "run_id": run_id,
            "repo_key": repo,
            "job_name": job.get("name") or "unknown",
            "status": job.get("status") or "unknown",
            "conclusion": job.get("conclusion"),
            "runner_labels": json.dumps(job.get("labels") or []),
            "is_self_hosted": int(any("self-hosted" in str(label).lower()
                                      for label in job.get("labels") or [])),
            "created_at": job.get("created_at"),
            "started_at": job.get("started_at"),
            "completed_at": job.get("completed_at"),
            "queue_wait_sec": _seconds(job.get("created_at"), job.get("started_at")),
            "exec_sec": _seconds(job.get("started_at"), job.get("completed_at")),
            "failed_step_name": failed_step,
            "failure_category": _failure_category(
                str(job.get("name") or ""), job.get("conclusion"), failed_step
            ),
            "error_excerpt": None,
        })
    return extracted


def collect() -> int:
    global _ACTIVE_DEADLINE
    if not GITHUB_CI_REPOS:
        return 0
    budget_sec = max(1.0, _effective_budget_sec())
    max_jobs_per_repo = max(0, _effective_max_jobs_per_repo())
    reserve = min(_PERSIST_RESERVE_SEC, budget_sec * 0.2) if budget_sec > 2.0 else 0.0
    deadline = time.monotonic() + max(0.5, budget_sec - reserve)

    prior_runs: dict[int, dict[str, Any]] = {}
    prior_jobs_by_run_map: dict[int, dict[int, dict[str, Any]]] = {}
    try:
        for record in read_raw(SOURCE):
            if not isinstance(record, dict) or record.get("run_id") is None:
                continue
            rid = int(record["run_id"])
            if record.get("record_type") == "workflow_run":
                prior_runs[rid] = record
            elif record.get("record_type") == "job_run" and record.get("job_id") is not None:
                prior_jobs_by_run_map.setdefault(rid, {})[int(record["job_id"])] = record
            elif record.get("record_type") == "job_run":
                next_idx = -len(prior_jobs_by_run_map.setdefault(rid, {})) - 1
                prior_jobs_by_run_map[rid][next_idx] = record
    except Exception:  # noqa: BLE001 - missing or unreadable raw degrades to cold start
        prior_runs = {}
        prior_jobs_by_run_map = {}
    prior_jobs_by_run: dict[int, list[dict[str, Any]]] = {
        rid: list(job_map.values()) for rid, job_map in prior_jobs_by_run_map.items()
    }

    try:
        raw_wm = (
            get_watermark(SOURCE)
            if (
                not os.environ.get("PYTEST_CURRENT_TEST")
                or get_watermark is not _default_get_watermark
            )
            else {}
        )
    except Exception:  # noqa: BLE001 - unreadable watermark degrades to cold start
        raw_wm = {}
    wm_dict: dict[str, Any] = dict(raw_wm) if isinstance(raw_wm, dict) else {}
    completed_runs: dict[str, str] = (
        dict(wm_dict["completed_runs"])
        if isinstance(wm_dict.get("completed_runs"), dict)
        else {}
    )
    next_completed_runs: dict[str, str] = dict(completed_runs)

    runs_by_id: dict[int, dict[str, Any]] = {}
    jobs_by_run: dict[int, list[dict[str, Any]]] = {}
    live_run_ids: set[int] = set()
    pending_job_fetches: list[tuple[str, int, str, str, str, str | None, dict[str, Any]]] = []

    _ACTIVE_DEADLINE = deadline
    try:
        for repo in GITHUB_CI_REPOS:
            if time.monotonic() >= deadline:
                break
            payload = _gh_api(repo, "actions/runs?per_page=100")
            runs = payload.get("workflow_runs", []) if isinstance(payload, dict) else []
            repo_candidates: list[tuple[str, int, str, str, str, str | None, dict[str, Any]]] = []
            for run in runs:
                if not isinstance(run, dict) or run.get("id") is None:
                    continue
                run_id = int(run["id"])
                live_run_ids.add(run_id)
                status = str(run.get("status") or "unknown")
                conclusion = run.get("conclusion")
                attempt = int(run.get("run_attempt") or 1)
                run_record = {
                    "record_type": "workflow_run",
                    "run_id": run_id,
                    "repo_key": repo,
                    "workflow_name": run.get("name") or run.get("workflow_id") or "unknown",
                    "workflow_category": _category(
                        str(run.get("name") or ""), run.get("event"), run.get("path")
                    ),
                    "event_trigger": run.get("event"),
                    "head_branch": run.get("head_branch"),
                    "head_sha": run.get("head_sha") or "",
                    "status": status,
                    "conclusion": conclusion,
                    "run_attempt": attempt,
                    "created_at": run.get("created_at") or "",
                    "updated_at": run.get("updated_at"),
                    "duration_sec": _seconds(run.get("run_started_at"), run.get("updated_at")),
                    "html_url": run.get("html_url"),
                }
                runs_by_id[run_id] = run_record
                should_sample = (
                    conclusion not in {"success", "skipped"}
                    or run_record["workflow_category"] in {"ci_build", "release_tf"}
                )
                uid = f"{repo}:{run_id}"
                state_sig = f"completed:{attempt}:{conclusion or ''}"
                if not should_sample:
                    if status == "completed":
                        next_completed_runs[uid] = state_sig
                    continue
                prior_run = prior_runs.get(run_id)
                prior_jobs = prior_jobs_by_run.get(run_id, [])
                prior_jobs_all_completed = bool(prior_jobs) and all(
                    str(j.get("status") or "").lower() == "completed" for j in prior_jobs
                )
                prior_run_matches = (
                    isinstance(prior_run, dict)
                    and str(prior_run.get("status") or "").lower() == "completed"
                    and prior_run.get("jobs_sampled") is not False
                    and int(prior_run.get("run_attempt") or 1) == attempt
                    and (prior_run.get("conclusion") or None) == (conclusion or None)
                    and prior_run.get("updated_at") == run_record["updated_at"]
                    and prior_jobs_all_completed
                )
                jobs_by_run[run_id] = list(prior_jobs)
                if status == "completed" and (
                    completed_runs.get(uid) == state_sig or prior_run_matches
                ):
                    next_completed_runs[uid] = state_sig
                    continue
                if status != "completed":
                    next_completed_runs.pop(uid, None)
                repo_candidates.append(
                    (repo, run_id, status, state_sig, uid, conclusion, run_record)
                )

            repo_candidates.sort(
                key=lambda item: (0 if item[5] not in {"success", "skipped"} else 1, -item[1])
            )
            for idx, cand in enumerate(repo_candidates):
                if idx < max_jobs_per_repo:
                    pending_job_fetches.append(cand)
                else:
                    c_status, c_uid, c_rec = cand[2], cand[4], cand[6]
                    next_completed_runs.pop(c_uid, None)
                    if c_status == "completed":
                        c_rec["jobs_sampled"] = False

        pending_job_fetches.sort(
            key=lambda item: (0 if item[5] not in {"success", "skipped"} else 1, -item[1])
        )
        for repo, run_id, status, state_sig, uid, _conclusion, run_rec in pending_job_fetches:
            if time.monotonic() >= deadline:
                next_completed_runs.pop(uid, None)
                if status == "completed":
                    run_rec["jobs_sampled"] = False
                continue
            jobs = _gh_api(repo, f"actions/runs/{run_id}/jobs?per_page=100")
            if isinstance(jobs, dict):
                jobs_by_run[run_id] = _job_records_from_payload(repo, run_id, jobs)
                run_rec.pop("jobs_sampled", None)
                if status == "completed":
                    next_completed_runs[uid] = state_sig
            else:
                next_completed_runs.pop(uid, None)
                if status == "completed":
                    run_rec["jobs_sampled"] = False
    finally:
        _ACTIVE_DEADLINE = None

    records: list[dict[str, Any]] = []
    for run_id, run_rec in runs_by_id.items():
        records.append(run_rec)
        records.extend(jobs_by_run.get(run_id, ()))
    for rid, prev_run in prior_runs.items():
        if rid not in live_run_ids:
            records.append(prev_run)
            live_run_ids.add(rid)
            records.extend(prior_jobs_by_run.get(rid, ()))
    if not records:
        records = _evidence_runs()
    else:
        records.extend(
            record for record in _evidence_runs()
            if record["run_id"] not in live_run_ids
        )
    if not records:
        return 0
    written = write_raw_snapshot(SOURCE, records)
    next_wm = {**wm_dict, "completed_runs": next_completed_runs} if next_completed_runs else wm_dict
    if next_wm != wm_dict and (
        not os.environ.get("PYTEST_CURRENT_TEST")
        or set_watermark is not _default_set_watermark
    ):
        try:
            set_watermark(SOURCE, next_wm)
        except OSError:
            pass
    return written


_RUN_DDL = """CREATE TABLE workflow_run (
    run_id INTEGER PRIMARY KEY, repo_key TEXT NOT NULL, workflow_name TEXT NOT NULL,
    workflow_category TEXT NOT NULL, event_trigger TEXT, head_branch TEXT,
    head_sha TEXT NOT NULL, status TEXT NOT NULL, conclusion TEXT,
    run_attempt INTEGER DEFAULT 1, created_at TEXT NOT NULL, updated_at TEXT,
    duration_sec INTEGER, html_url TEXT
)"""
_JOB_DDL = """CREATE TABLE job_run (
    job_id INTEGER PRIMARY KEY, run_id INTEGER NOT NULL, repo_key TEXT NOT NULL,
    job_name TEXT NOT NULL, status TEXT NOT NULL, conclusion TEXT,
    runner_labels TEXT, is_self_hosted INTEGER, created_at TEXT, started_at TEXT,
    completed_at TEXT, queue_wait_sec INTEGER, exec_sec INTEGER,
    failed_step_name TEXT, failure_category TEXT, error_excerpt TEXT
)"""


def normalize() -> int:
    runs: dict[int, dict[str, Any]] = {}
    jobs: dict[int, dict[str, Any]] = {}
    for record in read_raw(SOURCE):
        if record.get("record_type") == "workflow_run" and record.get("run_id") is not None:
            runs[int(record["run_id"])] = record
        elif record.get("record_type") == "job_run" and record.get("job_id") is not None:
            jobs[int(record["job_id"])] = record
    run_cols = ("run_id", "repo_key", "workflow_name", "workflow_category", "event_trigger",
                "head_branch", "head_sha", "status", "conclusion", "run_attempt",
                "created_at", "updated_at", "duration_sec", "html_url")
    job_cols = ("job_id", "run_id", "repo_key", "job_name", "status", "conclusion",
                "runner_labels", "is_self_hosted", "created_at", "started_at",
                "completed_at", "queue_wait_sec", "exec_sec", "failed_step_name",
                "failure_category", "error_excerpt")
    count = write_clean(SOURCE, "workflow_run", _RUN_DDL, list(runs.values()), run_cols)
    count += write_clean(SOURCE, "job_run", _JOB_DDL, list(jobs.values()), job_cols)
    return count
