"""Best-effort iCloud Drive token shard export and pull.

The iCloud Drive directory is a local filesystem boundary only.  Each device
publishes one atomic JSONL snapshot; normalization deduplicates records by the
stable record UID before L3 consumes the clean database. Copilot has no clean
adapter, and kimi_prompts stores text provenance, not usage: read their native
assistant_usage_events and wire usage.record events read-only instead. Kimi's
token_counting.turn_recorded is a context estimate, not billable token usage.
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import socket
import sqlite3
import subprocess  # nosec B404 - fixed executable, no shell
import sys
import tempfile
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

from cleanio import write_clean
from config import (
    HOME,
    ICLOUD_DRIVE_ROOT,
    ICLOUD_TOKEN_SYNC_DIR,
    KIMI_SESSIONS_DIR,
    clean_path,
    resolve_icloud_sync_dir,
)
from rawio import read_raw, write_raw_snapshot

SOURCE = "icloud_token_sync"
_CST_OFFSET_HOURS = 8
_SAFE_NAME = re.compile(r"[^A-Za-z0-9._-]+")

_CLEAN_DDL = """
CREATE TABLE device_token_usage (
    record_uid TEXT PRIMARY KEY,
    device_id TEXT NOT NULL,
    machine_alias TEXT NOT NULL,
    cst_day TEXT NOT NULL,
    hour_bucket TEXT NOT NULL,
    cli TEXT NOT NULL,
    model TEXT NOT NULL,
    input_tokens INTEGER NOT NULL,
    output_tokens INTEGER NOT NULL,
    cache_read INTEGER NOT NULL,
    cache_write INTEGER NOT NULL,
    total_tokens INTEGER NOT NULL,
    invocations INTEGER NOT NULL,
    updated_at TEXT NOT NULL
)
"""
_CLEAN_COLS = (
    "record_uid", "device_id", "machine_alias", "cst_day", "hour_bucket",
    "cli", "model", "input_tokens", "output_tokens", "cache_read",
    "cache_write", "total_tokens", "invocations", "updated_at",
)


def _record_uid(device_id: str, cst_day: str, hour_bucket: str, cli: str, model: str) -> str:
    value = "|".join((device_id, cst_day, hour_bucket, cli, model))
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def local_device_id() -> str:
    """Return the stable local device key used for merge backfill."""
    return _device_identity()[0]


def _device_identity() -> tuple[str, str]:
    hostname = os.environ.get("AIDATA_MACHINE_ID") or socket.gethostname() or "unknown-device"
    device_id = _SAFE_NAME.sub("-", hostname).strip(".-")[:96] or "unknown-device"
    alias = os.environ.get("AIDATA_MACHINE_ALIAS")
    if not alias:
        try:
            result = subprocess.run(
                ["scutil", "--get", "ComputerName"],
                capture_output=True, text=True, check=False, shell=False,
            )
            alias = result.stdout.strip() if result.returncode == 0 else ""
        except OSError:
            alias = ""
    alias = (alias or hostname).strip()[:128] or device_id
    return device_id, alias


def _cst_parts(value: Any, epoch_seconds: bool = False) -> tuple[str, str] | None:
    try:
        if epoch_seconds:
            stamp = datetime.fromtimestamp(float(value), timezone.utc)
        elif isinstance(value, (int, float)):
            stamp = datetime.fromtimestamp(float(value) / 1000, timezone.utc)
        else:
            stamp = datetime.fromisoformat(str(value).replace("Z", "+00:00"))
            if stamp.tzinfo is None:
                stamp = stamp.replace(tzinfo=timezone.utc)
        shifted = stamp.astimezone(timezone.utc) + timedelta(hours=_CST_OFFSET_HOURS)
        return shifted.date().isoformat(), shifted.strftime("%Y-%m-%dT%H:00:00+08:00")
    except (TypeError, ValueError, OverflowError, OSError):
        return None


def _kimi_rows(device_id: str, alias: str) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    for path in KIMI_SESSIONS_DIR.glob("**/wire.jsonl"):
        try:
            with path.open(encoding="utf-8", errors="replace") as handle:
                for line in handle:
                    try:
                        record = json.loads(line)
                    except json.JSONDecodeError:
                        continue
                    if not isinstance(record, dict) or record.get("type") != "usage.record":
                        continue
                    if record.get("usageScope") not in (None, "turn"):
                        continue
                    usage = record.get("usage")
                    parts = _cst_parts(record.get("time"))
                    if not parts or not isinstance(usage, dict) or not usage:
                        continue
                    item = {
                        "input_tokens": usage.get("inputOther"),
                        "output_tokens": usage.get("output"),
                        "cache_read": usage.get("inputCacheRead"),
                        "cache_write": usage.get("inputCacheCreation"),
                    }
                    try:
                        rows.append(_usage(device_id, alias, parts, "kimi", record.get("model"), item))
                    except (TypeError, ValueError, OverflowError):
                        continue
        except OSError:
            continue
    return rows


def _clean_rows(source: str, device_id: str, alias: str) -> list[dict[str, Any]]:
    if source == "kimi_prompts":
        return _kimi_rows(device_id, alias)
    db = HOME / ".copilot" / "session-store.db" if source == "copilot" else clean_path(source)
    if not db.exists():
        return []
    rows: list[dict[str, Any]] = []
    try:
        conn = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
        try:
            tables = {row[0] for row in conn.execute("SELECT name FROM sqlite_master WHERE type='table'")}
            table_name = {
                "raven": "req", "claude_jsonl": "turn", "state_db": "session",
                "copilot": "assistant_usage_events",
            }.get(source)
            if table_name not in tables:
                return []
            columns = {row[1] for row in conn.execute(f"PRAGMA table_info({table_name})")}
            if source == "copilot":
                selected = [name for name in (
                    "created_at", "model", "copilot_usage_model", "input_tokens", "output_tokens",
                    "cache_read_tokens", "cache_write_tokens",
                ) if name in columns]
                if "created_at" not in columns:
                    return []
                for row in conn.execute(f"SELECT {', '.join(selected)} FROM assistant_usage_events"):
                    item = dict(zip(selected, row))
                    parts = _cst_parts(item.get("created_at"))
                    if not parts:
                        continue
                    model = item.get("copilot_usage_model") or item.get("model")
                    try:
                        cache_read = int(item.get("cache_read_tokens") or 0)
                        cache_write = int(item.get("cache_write_tokens") or 0)
                        raw_input = int(item.get("input_tokens") or 0)
                        uncached_input = max(0, raw_input - cache_read - cache_write)
                        item["input_tokens"] = uncached_input
                        item["cache_read"] = cache_read
                        item["cache_write"] = cache_write
                        item["total_tokens"] = uncached_input + int(item.get("output_tokens") or 0)
                        rows.append(_usage(device_id, alias, parts, "copilot", model, item))
                    except (TypeError, ValueError, OverflowError):
                        continue
            elif source == "raven":
                selected = [name for name in ("ts", "client", "model_canon", "model", "input_tokens", "output_tokens", "cache_read", "cache_write", "total_tokens") if name in columns]
                for row in conn.execute(f"SELECT {', '.join(selected)} FROM req"):
                    item = dict(zip(selected, row))
                    parts = _cst_parts(item.get("ts"))
                    if parts:
                        rows.append(_usage(device_id, alias, parts, item.get("client") or "raven", item.get("model_canon") or item.get("model"), item))
            elif source == "claude_jsonl":
                selected = [name for name in ("ts", "role", "model", "input_tokens", "output_tokens", "cache_read", "cache_creation") if name in columns]
                for row in conn.execute(f"SELECT {', '.join(selected)} FROM turn"):
                    item = dict(zip(selected, row))
                    if item.get("role") not in (None, "assistant"):
                        continue
                    parts = _cst_parts(item.get("ts"))
                    if parts:
                        item["cache_write"] = item.get("cache_creation")
                        rows.append(_usage(device_id, alias, parts, "claude-code", item.get("model"), item))
            else:
                selected = [name for name in ("started_at", "source", "model", "input_tokens", "output_tokens", "cache_read_tokens", "cache_write_tokens") if name in columns]
                for row in conn.execute(f"SELECT {', '.join(selected)} FROM session"):
                    item = dict(zip(selected, row))
                    parts = _cst_parts(item.get("started_at"), epoch_seconds=True)
                    if parts:
                        item["cache_read"] = item.get("cache_read_tokens")
                        item["cache_write"] = item.get("cache_write_tokens")
                        rows.append(_usage(device_id, alias, parts, "hermes", item.get("model"), item))
        finally:
            conn.close()
    except (OSError, sqlite3.Error):
        return []
    return rows


def _usage(device_id: str, alias: str, parts: tuple[str, str], cli: Any, model: Any, item: dict[str, Any]) -> dict[str, Any]:
    cst_day, hour_bucket = parts
    cli_value = str(cli or "unknown")
    model_value = str(model or "unknown")
    input_tokens = int(item.get("input_tokens") or 0)
    output_tokens = int(item.get("output_tokens") or 0)
    cache_read = int(item.get("cache_read") or 0)
    cache_write = int(item.get("cache_write") or 0)
    total = int(item.get("total_tokens") or (input_tokens + output_tokens))
    return {
        "record_uid": _record_uid(device_id, cst_day, hour_bucket, cli_value, model_value),
        "device_id": device_id, "machine_alias": alias, "cst_day": cst_day,
        "hour_bucket": hour_bucket, "cli": cli_value, "model": model_value,
        "input_tokens": input_tokens, "output_tokens": output_tokens,
        "cache_read": cache_read, "cache_write": cache_write,
        "total_tokens": total, "invocations": 1,
        "updated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
    }


def _aggregate(rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    grouped: dict[str, dict[str, Any]] = {}
    for row in rows:
        key = row["record_uid"]
        if key not in grouped:
            grouped[key] = dict(row)
            continue
        current = grouped[key]
        for field in (
            "input_tokens", "output_tokens", "cache_read", "cache_write",
            "total_tokens", "invocations",
        ):
            current[field] += int(row[field] or 0)
        current["updated_at"] = max(current["updated_at"], row["updated_at"])
    return sorted(grouped.values(), key=lambda row: row["record_uid"])


_EXPORT_SUBPROCESS_SCRIPT = """
import os
import sys
import tempfile
from pathlib import Path

target = Path(sys.argv[1])
target_dir = target.parent
target_dir.mkdir(parents=True, exist_ok=True)
payload = sys.stdin.buffer.read()
fd, temporary = tempfile.mkstemp(prefix=".token_usage.", dir=target_dir)
try:
    with os.fdopen(fd, "wb") as handle:
        handle.write(payload)
        handle.flush()
        os.fsync(handle.fileno())
    os.chmod(temporary, 0o600)
    os.replace(temporary, target)
finally:
    Path(temporary).unlink(missing_ok=True)
"""

_PULL_SUBPROCESS_SCRIPT = """
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
records = {}
for path in sorted((root / "machines").glob("*/token_usage.jsonl")):
    try:
        with path.open(encoding="utf-8") as handle:
            for line in handle:
                try:
                    value = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if isinstance(value, dict) and isinstance(value.get("record_uid"), str):
                    prev = records.get(value["record_uid"])
                    if prev is None or str(value.get("updated_at", "")) >= str(prev.get("updated_at", "")):
                        records[value["record_uid"]] = value
    except OSError:
        continue
sys.stdout.write(json.dumps(list(records.values()), ensure_ascii=False))
"""


def _is_cloud_docs_path(path: Path) -> bool:
    expanded = path.expanduser()
    try:
        return expanded.is_relative_to(ICLOUD_DRIVE_ROOT)
    except (OSError, ValueError):
        return str(ICLOUD_DRIVE_ROOT) in str(expanded)


def _atomic_export(rows: list[dict[str, Any]], root: Path, *, timeout_sec: float = 5.0) -> None:
    device_id, _ = _device_identity()
    target_dir = root / "machines" / device_id
    target = target_dir / "token_usage.jsonl"
    if _is_cloud_docs_path(root) or os.environ.get("AIDASH_ICLOUD_FORCE_SUBPROCESS") == "1":
        raw_bytes = "".join(
            json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n" for row in rows
        ).encode("utf-8")
        result = subprocess.run(  # nosec B603
            [sys.executable, "-c", _EXPORT_SUBPROCESS_SCRIPT, str(target)],
            input=raw_bytes,
            capture_output=True,
            check=False,
            shell=False,
            timeout=timeout_sec,
        )
        if result.returncode != 0:
            raise OSError(result.stderr.decode("utf-8", errors="replace").strip() or "icloud token export failed")
        return

    target_dir.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix=".token_usage.", dir=target_dir, text=True)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            for row in rows:
                handle.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(temporary, 0o600)
        os.replace(temporary, target)
        directory_fd = os.open(target_dir, os.O_RDONLY | getattr(os, "O_DIRECTORY", 0))
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
    except OSError:
        Path(temporary).unlink(missing_ok=True)
        raise


def _pull(root: Path, *, timeout_sec: float = 5.0) -> list[dict[str, Any]]:
    if _is_cloud_docs_path(root) or os.environ.get("AIDASH_ICLOUD_FORCE_SUBPROCESS") == "1":
        result = subprocess.run(  # nosec B603
            [sys.executable, "-c", _PULL_SUBPROCESS_SCRIPT, str(root)],
            capture_output=True,
            text=True,
            check=False,
            shell=False,
            timeout=timeout_sec,
        )
        if result.returncode != 0:
            raise OSError(result.stderr.strip() or "icloud token pull failed")
        parsed = json.loads(result.stdout or "[]")
        return parsed if isinstance(parsed, list) else []

    records: dict[str, dict[str, Any]] = {}
    try:
        paths = sorted((root / "machines").glob("*/token_usage.jsonl"))
    except OSError:
        return []
    for path in paths:
        try:
            with path.open(encoding="utf-8") as handle:
                for line in handle:
                    try:
                        value = json.loads(line)
                    except json.JSONDecodeError:
                        continue
                    if isinstance(value, dict) and isinstance(value.get("record_uid"), str):
                        previous = records.get(value["record_uid"])
                        if previous is None or str(value.get("updated_at", "")) >= str(previous.get("updated_at", "")):
                            records[value["record_uid"]] = value
        except OSError:
            continue
    return list(records.values())


def collect() -> int:
    """Export local summaries, then pull all available device shards."""
    root = Path(ICLOUD_TOKEN_SYNC_DIR).expanduser()
    try:
        device_id, alias = _device_identity()
        local = []
        for source in ("raven", "claude_jsonl", "state_db", "copilot", "kimi_prompts"):
            local.extend(_clean_rows(source, device_id, alias))
        rows = _aggregate(local)
        op_timeout = float(os.environ.get("AIDATA_ICLOUD_OP_TIMEOUT_SECONDS", "5.0"))
        icloud_disabled = os.environ.get("AIDASH_DISABLE_ICLOUD_MIRROR") == "1"
        if not icloud_disabled and _is_cloud_docs_path(root) and resolve_icloud_sync_dir() is None:
            icloud_disabled = True
        if icloud_disabled:
            return write_raw_snapshot(SOURCE, rows) if rows else 0
        try:
            if rows:
                _atomic_export(rows, root, timeout_sec=op_timeout)
            pulled = _pull(root, timeout_sec=op_timeout) if (_is_cloud_docs_path(root) or root.exists()) else []
        except (OSError, TimeoutError, subprocess.SubprocessError, ValueError):
            return write_raw_snapshot(SOURCE, rows) if rows else 0
        chosen = pulled or rows
        if not chosen:
            return 0
        return write_raw_snapshot(SOURCE, chosen)
    except (OSError, ValueError, sqlite3.Error):
        return 0


def normalize() -> int:
    """Rebuild the clean device-token table, deduplicating by record UID."""
    rows: dict[str, dict[str, Any]] = {}
    for record in read_raw(SOURCE):
        uid = record.get("record_uid")
        if isinstance(uid, str) and uid:
            rows[uid] = {column: record.get(column) for column in _CLEAN_COLS}
    return write_clean(SOURCE, "device_token_usage", _CLEAN_DDL, list(rows.values()), _CLEAN_COLS)
