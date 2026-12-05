"""Read-only capability-radar/v1 projection for both dashboard snapshots.

Only aggregate counts, structured hotspot metadata and scrubbed handoff fields
cross this boundary. Missing observations stay null, including offline work
skills; unattributed telemetry never contributes to confirmed bare chat.
"""

from __future__ import annotations

import json
import os
import re
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

_SCHEMA_VERSION = "capability-radar/v1"
_DEFAULT_CAPABILITY_RADAR_PATH = (
    Path.home() / ".local" / "state" / "workflow-hub" / "capability-radar.json"
)
_PERSONAL_PATH = re.compile(r"/(?:Users|home)/[^/\s\"'<>]+")
_FORBIDDEN_CODE = re.compile(
    r"\b(?:S(?:1[0-2]|[1-9])|M[1-5]|E[1-9][a-z]?|L[0-3]|"
    r"R[1-4](?:_[A-Za-z0-9_]+)?|H[1-5](?:_[A-Za-z0-9_]+)?|"
    r"HZN[1-5](?:_[A-Za-z0-9_]+)?)\b",
    re.ASCII,
)
_ISOLATION_NOTE = "未支持技能归因的采集源已单独隔离，不计入无技能裸聊统计"
_INVENTORY_KEYS = {
    "canonical_global": "layer1_canonical_skills",
    "repo_local": "layer2_repo_local_skills",
    "work_job": "layer3_work_job_skills",
    "host_managed": "layer4_host_managed_skills",
    "linked_collected_tools": "linked_collected_tools",
}


def _mapping(value: Any) -> dict[str, Any]:
    return value if isinstance(value, dict) else {}


def _count(value: Any) -> int | None:
    return value if isinstance(value, int) and not isinstance(value, bool) and value >= 0 else None


def _text(value: Any) -> str | None:
    return _PERSONAL_PATH.sub("~", value) if isinstance(value, str) else None


def _display_text(value: Any) -> str:
    text = _text(value) or ""
    labels = {"S": "技能阶段", "M": "编排层级", "E": "节点", "L": "层级",
              "R": "审查规则", "H": "改进规则", "HZN": "长程规则"}

    def replace(match: re.Match[str]) -> str:
        prefix = re.match(r"[A-Z]+", match.group()).group()
        return f"{labels[prefix]} {match.group()[len(prefix):]}"

    return _FORBIDDEN_CODE.sub(replace, text)


def _unavailable(reason: str) -> dict[str, Any]:
    return {
        "schema_version": _SCHEMA_VERSION,
        "status": "unavailable",
        "generated_at": None,
        "as_of": None,
        "reason": reason,
        "inventory_layers": {
            "canonical_global": {"status": "unavailable", "count": None, "synced_count": None},
            "repo_local": {"status": "unavailable", "count": None, "scanned_repo_count": None},
            "work_job": {"status": "unavailable", "count": None, "reason": reason},
            "host_managed": {"status": "unavailable", "count": None},
            "linked_collected_tools": {"status": "unavailable", "repo_count": None, "note_count": None},
        },
        "workflow_readiness": {
            "status": "unavailable",
            "total_nodes": None,
            "by_lamp": dict.fromkeys(("green", "yellow", "orange", "red")),
            "by_readiness": dict.fromkeys(("closed_loop", "partial", "unmapped_stub")),
            "broken_edges_total": None,
            "broken_edges_open": None,
            "broken_edges": [],
            "sub_workflows_total": None,
            "loops_total": None,
            "loops_backlog": None,
            "topics_count": None,
            "topics_by_coverage": dict.fromkeys(("covered", "workflow_only", "gap")),
        },
        "bare_chat_30d": {
            "status": "unavailable",
            "window_days": 30,
            "window_start": None,
            "window_end": None,
            "measured_sessions": None,
            "confirmed_bare_sessions": None,
            "confirmed_bare_turns": None,
            "confirmed_bare_tokens": None,
            "multica_boilerplate_filtered": None,
            "unattributed_turns": None,
            "unattributed_sessions": None,
            "unattributed_requests": None,
            "isolation_note": _ISOLATION_NOTE,
            "hotspots": [],
        },
    }


def load_capability_radar_summary(
    capability_radar_path: Path | None = None,
    *,
    reference_now: datetime | None = None,
) -> dict[str, Any]:
    """Validate and project an explicit source or a hermetic, overrideable default."""
    if capability_radar_path is None:
        if os.environ.get("CAPABILITY_RADAR_PATH"):
            capability_radar_path = Path(os.environ["CAPABILITY_RADAR_PATH"]).expanduser()
        elif os.environ.get("PYTEST_CURRENT_TEST"):
            return _unavailable("hermetic_test_default")
        else:
            capability_radar_path = _DEFAULT_CAPABILITY_RADAR_PATH
    try:
        source = json.loads(capability_radar_path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return _unavailable("source_unavailable")
    if not isinstance(source, dict) or source.get("schema_version") != _SCHEMA_VERSION:
        return _unavailable("invalid_schema")
    if any(not isinstance(source.get(key), dict) for key in (
        "coverage_and_freshness", "inventory", "nodes_and_edges", "topic_join_matrix", "bare_chat_gaps",
    )):
        return _unavailable("invalid_schema")
    generated_at = source.get("generated_at")
    if not isinstance(generated_at, str):
        return _unavailable("invalid_generated_at")
    try:
        generated = datetime.fromisoformat(generated_at.replace("Z", "+00:00"))  # noqa: FURB162 - hook Python 3.9
        if generated.tzinfo is None:
            generated = generated.replace(tzinfo=timezone.utc)  # noqa: UP017
    except ValueError:
        return _unavailable("invalid_generated_at")
    now = reference_now if reference_now is not None else datetime.now(timezone.utc)  # noqa: UP017
    if now.tzinfo is None:
        now = now.replace(tzinfo=timezone.utc)  # noqa: UP017
    status = "stale" if (now - generated).total_seconds() > 7 * 86400 else "observed"
    result = _unavailable("source_stale" if status == "stale" else "")
    result.update(status=status, generated_at=generated_at, as_of=generated_at,
                  reason="source_stale" if status == "stale" else None)
    coverage = source["coverage_and_freshness"]
    inventory = source["inventory"]

    def section_status(section: dict[str, Any], coverage_key: str) -> str:
        state = section.get("collection_status") or _mapping(coverage.get(coverage_key)).get("status")
        return "stale" if state == "observed" and status == "stale" else (_text(state) or "unavailable")

    for target, key in _INVENTORY_KEYS.items():
        section = _mapping(inventory.get(key))
        projected = result["inventory_layers"][target]
        projected["status"] = section_status(section, key)
        available = projected["status"] in {"observed", "stale", "partial"}
        for count_key in projected.keys() - {"status", "reason", "synced_count"}:
            projected[count_key] = _count(section.get(count_key)) if available else None
        if target == "canonical_global":
            skills = section.get("skills")
            projected["synced_count"] = (
                sum(skill["cli_mirror_synced"] for skill in skills)
                if available and isinstance(skills, list)
                and len(skills) == projected["count"]
                and all(isinstance(skill, dict) and isinstance(skill.get("cli_mirror_synced"), bool)
                        for skill in skills)
                else None
            )
        if target == "work_job":
            projected["reason"] = _text(section.get("reason")) or _text(
                _mapping(coverage.get(key)).get("reason")
            )

    graph = source["nodes_and_edges"]
    summary = _mapping(graph.get("summary_counts"))
    workflow = result["workflow_readiness"]
    workflow["status"] = section_status({}, "workflow_nodes_catalog")
    if workflow["status"] in {"observed", "stale", "partial"}:
        for key in ("total_nodes", "broken_edges_total", "broken_edges_open", "sub_workflows_total"):
            workflow[key] = _count(summary.get(key))
        workflow["loops_total"] = _count(summary.get("self_evolution_loops_total"))
        workflow["loops_backlog"] = _count(summary.get("self_evolution_loops_backlog"))
        for key, source_key in (("by_lamp", "by_lamp"), ("by_readiness", "by_internal_readiness")):
            workflow[key] = {name: _count(_mapping(summary.get(source_key)).get(name))
                             for name in workflow[key]}
        edges = graph.get("broken_edges")
        workflow["broken_edges"] = [
            {key: _display_text(edge.get(key)) for key in (
                "edge_id", "edge_spec", "owned_paths", "acceptance_gate", "probe_status",
            )}
            for edge in (edges if isinstance(edges, list) else []) if isinstance(edge, dict)
        ]
    topics = source["topic_join_matrix"]
    if section_status({}, "m2_domain_map") in {"observed", "stale", "partial"}:
        workflow["topics_count"] = _count(topics.get("topic_count"))
        workflow["topics_by_coverage"] = {
            key: _count(_mapping(topics.get("summary_by_coverage")).get(key))
            for key in workflow["topics_by_coverage"]
        }

    bare = source["bare_chat_gaps"]
    chat = result["bare_chat_30d"]
    chat["status"] = section_status(bare, "aidata_warehouse")
    if chat["status"] in {"observed", "stale", "partial"}:
        chat["window_start"] = _text(bare.get("window_start"))
        chat["window_end"] = _text(bare.get("window_end"))
        confirmed = _mapping(bare.get("confirmed_bare_sessions"))
        for key, source_key in {
            "measured_sessions": "measured_sessions_in_window",
            "confirmed_bare_sessions": "session_count",
            "confirmed_bare_turns": "turn_count",
            "confirmed_bare_tokens": "total_tokens",
            "multica_boilerplate_filtered": "multica_boilerplate_filtered",
        }.items():
            chat[key] = _count(confirmed.get(source_key))
        unattributed = _mapping(bare.get("unattributed_telemetry"))
        for key, source_key in {
            "unattributed_turns": "unattributed_turn_count",
            "unattributed_sessions": "unattributed_session_count",
            "unattributed_requests": "unattributed_request_count",
        }.items():
            chat[key] = _count(unattributed.get(source_key))
        hotspots = bare.get("hotspots")
        chat["hotspots"] = [
            {
                **{key: _text(hotspot.get(key)) for key in ("bucket_id", "bucket_kind", "mapped_topic_id")},
                **{key: _count(hotspot.get(key)) for key in (
                    "session_count", "turn_count", "total_tokens", "bound_skills_count",
                )},
                **{key: hotspot.get(key) if isinstance(hotspot.get(key), bool) else None
                   for key in ("hits_weak_node", "orthogonal_candidate_signal")},
            }
            for hotspot in (hotspots if isinstance(hotspots, list) else []) if isinstance(hotspot, dict)
        ]
    return result
