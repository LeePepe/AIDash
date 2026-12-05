#!/bin/bash
# aidata-digest cron runner (ADR-12). Prepared, NOT auto-installed.
#
# Runs the full digest chain for "yesterday" (CST): collect fresh source data,
# normalize each source, rebuild the warehouse, then build + archive + push the
# digest. The AIDash push is best-effort and non-fatal — the local md archive is
# always written first, so a push failure never loses the digest (ADR-16/23).
#
# The Hermes cron job (scripts/aidata_digest_cron.py) invokes this at 04:00 CST.
# `collect` must run before `digest`; this script chains them so the single job
# is self-contained.
#
# ⚠️ DUAL MAINTENANCE: cron actually executes ~/.hermes/scripts/aidata_digest_run.sh,
# which is an independent COPY of this file (not a symlink). After editing this
# one you MUST sync it:
#     cp aidata/scripts/aidata_digest_run.sh ~/.hermes/scripts/aidata_digest_run.sh
# Forgetting this is why an edit here can appear to have no effect.
set -uo pipefail

AIDATA_HOME="${AIDATA_HOME:-$HOME/Development/AIDash/aidata}"
cd "$AIDATA_HOME" || { echo "aidata home not found: $AIDATA_HOME" >&2; exit 1; }

# CST (Asia/Shanghai) "today" — digest reports on the CST day before this.
TODAY="$(TZ=Asia/Shanghai date +%Y-%m-%d)"
JOB_STATE_FILE="${AIDASH_JOB_STATE_FILE:-$HOME/Library/Application Support/AIDash/jobs/aidata-digest/state.json}"
JOB_OUTPUT_DIR="${AIDASH_JOB_OUTPUT_DIR:-$(dirname "$JOB_STATE_FILE")}"
SKILLS_ROI_FILE="$JOB_OUTPUT_DIR/skills-roi.json"
AGENT_EFFICIENCY_FILE="$JOB_OUTPUT_DIR/agent-efficiency.json"
WORK_STATUS_FILE="$JOB_OUTPUT_DIR/work-status.json"
CHAIN_START_TS="$(date +%s)"

_TIMEOUT_BIN="$(command -v timeout || command -v gtimeout || true)"
ICLOUD_STEP_TIMEOUT="${ICLOUD_STEP_TIMEOUT:-15}"
run_bounded() {
  if [ -n "$_TIMEOUT_BIN" ]; then
    "$_TIMEOUT_BIN" "$ICLOUD_STEP_TIMEOUT" "$@"
  else
    "$@"
  fi
}

sync_job_artifacts() {
  [ "${AIDASH_DISABLE_ICLOUD_MIRROR:-0}" = "1" ] && return 0
  local job_output_dir="$1" state_file="$2" job_id="$3"
  local cloud_docs="$HOME/Library/Mobile Documents/com~apple~CloudDocs"
  local sync_root="${AIDASH_ICLOUD_SYNC_DIR:-$cloud_docs/AIDashSync}"
  if [ -z "${AIDASH_ICLOUD_SYNC_DIR:-}" ]; then
    [ ! -d "$cloud_docs" ] && return 0
    run_bounded python3 -c "import config, sys; raise SystemExit(0 if config.resolve_icloud_sync_dir() is not None else 1)" >/dev/null 2>&1 || return 0
  fi
  local target_dir="$sync_root/jobs/$job_id"
  if ! run_bounded mkdir -p "$target_dir" 2>/dev/null; then
    return 1
  fi
  local name source tmp sync_rc=0
  for name in state.json actions.jsonl skills-roi.json agent-efficiency.json work-status.json; do
    source="$job_output_dir/$name"
    [ "$name" = "state.json" ] && source="$state_file"
    [ -f "$source" ] || continue
    tmp=""
    if tmp="$(run_bounded mktemp "$target_dir/.${name}.XXXXXX" 2>/dev/null)" \
      && run_bounded cp "$source" "$tmp" 2>/dev/null \
      && run_bounded mv -f "$tmp" "$target_dir/$name" 2>/dev/null; then
      continue
    fi
    if [ -n "$tmp" ]; then
      run_bounded rm -f "$tmp" >/dev/null 2>&1 || true
    fi
    if ! run_bounded sh -c 'cat "$1" > "$2"' _ "$source" "$target_dir/$name" 2>/dev/null; then
      sync_rc=1
    fi
  done
  return "$sync_rc"
}

echo "[aidata-digest] $(date) — chain start (report_date=$TODAY)"

# Destructive worktree cleanup is intentionally not part of the digest chain.
# Operators may run git-gc separately after reviewing its receipt.

# Stage 1: L1 collect — per-source with a wall-clock budget so no single slow/hung source
# (e.g. multica_run's per-issue CLI walk, or an az SSO stall) blocks the whole
# chain. Each source is incremental (watermarks), so a timed-out source resumes
# next run; the digest still builds from whatever landed.
STAGE1_START="$(date +%s)"
COLLECT_OK=0
COLLECT_FAIL=0
COLLECT_SKIP=0
PER_SOURCE_TIMEOUT="${PER_SOURCE_TIMEOUT:-300}"
OPTIONAL_TELEMETRY_TIMEOUT="${OPTIONAL_TELEMETRY_TIMEOUT:-45}"
OPTIONAL_TELEMETRY_SOURCES="gtt_ledger gtt_receipt bot_tl"
is_optional_telemetry_source() {
  case " $OPTIONAL_TELEMETRY_SOURCES " in
    *" $1 "*) return 0 ;;
    *) return 1 ;;
  esac
}
# Order matters: the GitHub sources (github_repo radar, github_pr) are fast `gh
# api` calls but were previously LAST, so on a slow night the per-source budget
# accumulated and they got starved (Mac asleep / earlier source hung) — leaving
# the radar stale and PR counts empty. Move them ahead of the slow/optional
# sources so a daily snapshot is reliably captured. github_pr is new (feeds the
# 开了N个PR line); without it the chain never collects GitHub PRs.
#
# This explicit list MUST equal config.SOURCES (asserted by
# tests/test_runner_sources.py so a newly-added source can never silently miss
# the 04:00 cron again). Ordering: multica_* grouped, then the fast GitHub
# snapshot, then the cheap DB/memory sources, then the slower/optional new L1
# sources (news, aidash_events, local_git, browser_history, gecko) last so their
# per-source budget can't starve the reliable snapshot sources.
SOURCES="raven claude_jsonl claude_prompts codex_prompts kimi_prompts multica_issue linear_issue multica_run multica_comment claude_job github_repo github_pr pr_cache ado_pr state_db icloud_token_sync hermes_tools copilot_cli hermes_messages memory_claude memory_hermes_db memory_hermes_md news aidash_events local_git browser_history gecko gtt_ledger gtt_receipt bot_tl workspace_hygiene github_ci github_ruleset release_tf mail_inbox work_teams_bridge"
for src in $SOURCES; do
  SRC_BUDGET="$PER_SOURCE_TIMEOUT"
  if is_optional_telemetry_source "$src"; then
    SRC_BUDGET="$OPTIONAL_TELEMETRY_TIMEOUT"
  fi
  echo "[aidata-digest]   collect $src (budget ${SRC_BUDGET}s)"
  if [ -n "$_TIMEOUT_BIN" ]; then
    if "$_TIMEOUT_BIN" "$SRC_BUDGET" python3 cli.py collect --source "$src"; then
      COLLECT_OK=$((COLLECT_OK + 1))
    elif is_optional_telemetry_source "$src"; then
      COLLECT_SKIP=$((COLLECT_SKIP + 1))
      echo "[aidata-digest]   ! $src optional telemetry timed out/skipped — using prior data"
    else
      COLLECT_FAIL=$((COLLECT_FAIL + 1))
      echo "[aidata-digest]   ! $src collect timed out/failed — using prior data"
    fi
  else
    if python3 cli.py collect --source "$src"; then
      COLLECT_OK=$((COLLECT_OK + 1))
    elif is_optional_telemetry_source "$src"; then
      COLLECT_SKIP=$((COLLECT_SKIP + 1))
      echo "[aidata-digest]   ! $src optional telemetry skipped — using prior data"
    else
      COLLECT_FAIL=$((COLLECT_FAIL + 1))
      echo "[aidata-digest]   ! $src collect failed — using prior data"
    fi
  fi
done
if ! run_bounded python3 -c "from adapters.cloud_sync import export_local_telemetry_shards; export_local_telemetry_shards()"; then
  echo "[aidata-digest]   ! iCloud telemetry export warning"
fi
STAGE1_DUR=$(( $(date +%s) - STAGE1_START ))
STAGE1_STATUS=$([ "$COLLECT_FAIL" -eq 0 ] && echo "ok" || echo "warning")
STAGE1_RC=$([ "$COLLECT_FAIL" -eq 0 ] && echo 0 || echo 1)

# Stage 2: L2 normalize & L3 merge
STAGE2_START="$(date +%s)"
STAGE2_RC=0
python3 cli.py normalize || STAGE2_RC=$?
if [ "$STAGE2_RC" -eq 0 ]; then
  python3 cli.py merge || STAGE2_RC=$?
fi
STAGE2_DUR=$(( $(date +%s) - STAGE2_START ))
STAGE2_STATUS=$([ "$STAGE2_RC" -eq 0 ] && echo "ok" || echo "failed")

# Stage 3: Compute M1-M5 Agent Efficiency, S1-S12 Skill ROI, and L4 Retro Signals
STAGE3_START="$(date +%s)"
STAGE3_RC=0
STAGE3_STEP_TIMEOUT="${STAGE3_STEP_TIMEOUT:-180}"
RETRO_ENGINE="${RETRO_ENGINE:-$HOME/Development/user-skills/skills/retro-loop/scripts/retro_story_engine.py}"
AGENT_RETRO_SCRIPT="${AGENT_RETRO_SCRIPT:-$HOME/Development/user-skills/skills/agent-retro/scripts/agent_retro.py}"
CAPABILITY_RADAR_SCRIPT="${CAPABILITY_RADAR_SCRIPT:-$HOME/Development/user-skills/skills/workflow-hub/scripts/capability_radar.py}"
run_stage3_step() {
  if [ -n "$_TIMEOUT_BIN" ]; then
    "$_TIMEOUT_BIN" "$STAGE3_STEP_TIMEOUT" "$@"
  else
    "$@"
  fi
}
mkdir -p "$JOB_OUTPUT_DIR"
ICLOUD_STAGING_DIR="$JOB_OUTPUT_DIR/.icloud-staging"
mkdir -p "$ICLOUD_STAGING_DIR"
ROI_REPORT="$(mktemp "$JOB_OUTPUT_DIR/.skills-roi-report.XXXXXX")" || exit 1
AR_SNAP="$(mktemp "$JOB_OUTPUT_DIR/.agent-retro-snapshot.XXXXXX")" || { rm -f "$ROI_REPORT"; exit 1; }
AR_HORIZON="$(mktemp "$JOB_OUTPUT_DIR/.agent-retro-horizon.XXXXXX")" || { rm -f "$ROI_REPORT" "$AR_SNAP"; exit 1; }
AR_WATERMARK="$(mktemp "$JOB_OUTPUT_DIR/.agent-retro-watermark.XXXXXX")" || { rm -f "$ROI_REPORT" "$AR_SNAP" "$AR_HORIZON"; exit 1; }
ROI_RC=1
trap 'rm -f "$ROI_REPORT" "$AR_SNAP" "$AR_HORIZON" "$AR_WATERMARK"' EXIT
if [ -f "$AGENT_RETRO_SCRIPT" ]; then
  AR_COLLECT_OK=0
  run_stage3_step python3 "$AGENT_RETRO_SCRIPT" collect --days 7 --output "$AR_SNAP" --watermark-file "$AR_WATERMARK" --json >/dev/null \
    && AR_COLLECT_OK=1 \
    || { echo "[aidata-digest]   ! agent-retro collect warning"; STAGE3_RC=1; }
  run_stage3_step python3 "$AGENT_RETRO_SCRIPT" horizon --days 7 --fast --json >"$AR_HORIZON" \
    || { echo "[aidata-digest]   ! agent-retro horizon warning"; STAGE3_RC=1; }
  if python3 - "$AR_SNAP" "$AR_HORIZON" "$AR_COLLECT_OK" <<'AR_MERGE_EOF'
import json
import sys
from pathlib import Path

snap_path, hz_path, collect_ok = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3] == "1"
snap = {}
if collect_ok and snap_path.is_file() and snap_path.stat().st_size > 0:
    try:
        loaded = json.loads(snap_path.read_text(encoding="utf-8"))
        if isinstance(loaded, dict):
            snap = loaded
    except (OSError, ValueError):
        snap = {}
hz_obs = []
if hz_path.is_file() and hz_path.stat().st_size > 0:
    try:
        hz_doc = json.loads(hz_path.read_text(encoding="utf-8"))
        if isinstance(hz_doc, dict):
            raw_obs = hz_doc.get("observations")
            if not isinstance(raw_obs, list):
                raw_obs = hz_doc.get("horizon")
            if isinstance(raw_obs, list):
                hz_obs = [row for row in raw_obs if isinstance(row, dict)]
    except (OSError, ValueError):
        hz_obs = []
if not snap and not hz_obs:
    raise SystemExit(1)
scan = snap.get("scan")
if not isinstance(scan, dict):
    scan = {}
    snap["scan"] = scan
obs = scan.get("observations")
if not isinstance(obs, list):
    obs = []
    scan["observations"] = obs
existing_metrics = {str(row.get("metric") or "") for row in obs if isinstance(row, dict)}
for row in hz_obs:
    metric = str(row.get("metric") or "")
    if metric and metric not in existing_metrics:
        obs.append(row)
        existing_metrics.add(metric)
snap_path.write_text(json.dumps(snap, ensure_ascii=False), encoding="utf-8")
AR_MERGE_EOF
  then
    if run_stage3_step python3 -c 'import adapters.agent_retro as ar, sys; ar.collect(snapshot_path=sys.argv[1])' "$AR_SNAP" >/dev/null; then
      run_stage3_step python3 cli.py merge >/dev/null \
        || { echo "[aidata-digest]   ! agent-retro warehouse merge warning"; STAGE3_RC=1; }
    else
      echo "[aidata-digest]   ! agent-retro adapter collect warning"
      STAGE3_RC=1
    fi
  else
    echo "[aidata-digest]   ! agent-retro combined snapshot empty"
    STAGE3_RC=1
  fi
fi
SW_NEED_MERGE=0
if run_stage3_step python3 -c 'import adapters.session_work as sw; sw.collect()' >/dev/null; then
  SW_NEED_MERGE=1
else
  echo "[aidata-digest]   ! session-work adapter collect warning"
fi
if [ "$SW_NEED_MERGE" -eq 1 ]; then
  run_stage3_step python3 cli.py merge >/dev/null \
    || { echo "[aidata-digest]   ! session-work warehouse merge warning"; STAGE3_RC=1; }
fi
if [ -f "$RETRO_ENGINE" ]; then
  run_stage3_step env AIDASH_DISABLE_ICLOUD_MIRROR=1 AIDASH_ICLOUD_SYNC_DIR="$ICLOUD_STAGING_DIR" \
    python3 "$RETRO_ENGINE" agent-efficiency --auto-propose >/dev/null \
    || echo "[aidata-digest]   ! agent-efficiency auto-propose warning"
  ROI_RC=0
  run_stage3_step env AIDASH_DISABLE_ICLOUD_MIRROR=1 AIDASH_ICLOUD_SYNC_DIR="$ICLOUD_STAGING_DIR" \
    python3 -c '
import importlib.util, json, subprocess, sys
from pathlib import Path

engine_path, wh_db, out_path = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
src_text = engine_path.read_text(encoding="utf-8", errors="ignore")
if "def compute_skill_roi" in src_text:
    spec = importlib.util.spec_from_file_location("retro_story_engine_stage3", engine_path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    rep = mod.compute_skill_roi(warehouse_db=wh_db, mirror_icloud_roi=False)
    if hasattr(mod, "_queue_recommendations") and hasattr(mod, "DEFAULT_PROPOSALS_PATH"):
        cands = rep.get("low_roi_proposals", [])
        queued = mod._queue_recommendations(cands, mod.DEFAULT_PROPOSALS_PATH)
        rep.update(auto_proposed=queued, proposals_written=len(queued), proposals_skipped=len(cands) - len(queued))
    out_path.write_text(json.dumps(rep, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
else:
    proc = subprocess.run(
        [sys.executable, str(engine_path), "skill-roi", "--warehouse-db", str(wh_db), "--auto-propose", "--no-icloud-mirror"],
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.stdout:
        out_path.write_text(proc.stdout, encoding="utf-8")
    raise SystemExit(proc.returncode)
' "$RETRO_ENGINE" "$AIDATA_HOME/L3_merge/warehouse.db" "$ROI_REPORT" \
    || { ROI_RC=$?; echo "[aidata-digest]   ! skill-roi auto-propose warning (rc=$ROI_RC)"; }
  [ -s "$ROI_REPORT" ] || STAGE3_RC=1
  run_stage3_step env AIDASH_DISABLE_ICLOUD_MIRROR=1 AIDASH_ICLOUD_SYNC_DIR="$ICLOUD_STAGING_DIR" \
    python3 "$RETRO_ENGINE" discover >/dev/null \
    || echo "[aidata-digest]   ! retro discover warning"
else
  echo "[aidata-digest]   ! retro engine missing"
  STAGE3_RC=1
fi
if [ -f "$CAPABILITY_RADAR_SCRIPT" ]; then
  run_stage3_step python3 "$CAPABILITY_RADAR_SCRIPT" --profile auto --write-state >/dev/null \
    || echo "[aidata-digest]   ! capability-radar refresh warning"
else
  echo "[aidata-digest]   ! capability-radar refresh warning"
fi
if ! run_stage3_step python3 -m L5_apps.digest.skills_roi_snapshot --report "$ROI_REPORT" --output "$SKILLS_ROI_FILE" --producer-exit-code "$ROI_RC"; then
  echo "[aidata-digest]   ! skills-roi snapshot failed"
  STAGE3_RC=1
fi
run_stage3_step python3 -m L5_apps.digest.event_bridge --auto-loopback --harvest-jev --roi-report "$ROI_REPORT" >/dev/null \
  || echo "[aidata-digest]   ! auto-loopback sync warning"
run_stage3_step python3 -m L5_apps.digest.agent_efficiency_snapshot --output "$AGENT_EFFICIENCY_FILE" \
  || { echo "[aidata-digest]   ! agent-efficiency snapshot warning"; STAGE3_RC=1; }
run_stage3_step python3 -m L5_apps.digest.work_status_snapshot --output "$WORK_STATUS_FILE" \
  || { echo "[aidata-digest]   ! work-status snapshot warning"; STAGE3_RC=1; }
STAGE3_DUR=$(( $(date +%s) - STAGE3_START ))
STAGE3_STATUS=$([ "$STAGE3_RC" -eq 0 ] && echo "ok" || echo "warning")

# Stage 4: Three Daily Learning Topic Candidates → Linear & AIDash (--no-materialize)
STAGE4_START="$(date +%s)"
STAGE4_RC=0
DIGEST_VAULT_SCRIPT="${DIGEST_VAULT_SCRIPT:-$HOME/Development/user-skills/skills/knowledge-digest/scripts/digest_vault.py}"
if [ -f "$DIGEST_VAULT_SCRIPT" ]; then
  python3 "$DIGEST_VAULT_SCRIPT" discover-topics --top 3 --propose-aidash --propose-linear --no-materialize >/dev/null \
    || { echo "[aidata-digest]   ! discover-topics warning"; STAGE4_RC=1; }
else
  echo "[aidata-digest]   ! digest vault missing"
  STAGE4_RC=1
fi
python3 -m L5_apps.digest.event_bridge --consume-learning >/dev/null \
  || { echo "[aidata-digest]   ! approved learning queue consumer blocked"; STAGE4_RC=1; }
STAGE4_DUR=$(( $(date +%s) - STAGE4_START ))
STAGE4_STATUS=$([ "$STAGE4_RC" -eq 0 ] && echo "ok" || echo "warning")

# Stage 5: L5 build + archive (必成) + best-effort AIDash push (非阻塞)
STAGE5_START="$(date +%s)"
STAGE5_RC=0
python3 cli.py digest --date "$TODAY" --llm --aidash || STAGE5_RC=$?
STAGE5_DUR=$(( $(date +%s) - STAGE5_START ))
STAGE5_STATUS=$([ "$STAGE5_RC" -eq 0 ] && echo "ok" || echo "failed")

TOTAL_DUR=$(( $(date +%s) - CHAIN_START_TS ))
FINAL_RC=0
if [ "$STAGE1_RC" -ne 0 ] || [ "$STAGE2_RC" -ne 0 ] || [ "$STAGE3_RC" -ne 0 ] || [ "$STAGE4_RC" -ne 0 ] || [ "$STAGE5_RC" -ne 0 ]; then
  FINAL_RC=1
fi

# Write structured 5-stage receipt into ~/Library/Application Support/AIDash/jobs/aidata-digest/state.json
python3 - "$JOB_STATE_FILE" "$TODAY" "$FINAL_RC" "$TOTAL_DUR" \
  "$STAGE1_STATUS" "$STAGE1_DUR" "$COLLECT_OK" "$COLLECT_FAIL" \
  "$STAGE2_STATUS" "$STAGE2_DUR" \
  "$STAGE3_STATUS" "$STAGE3_DUR" \
  "$STAGE4_STATUS" "$STAGE4_DUR" \
  "$STAGE5_STATUS" "$STAGE5_DUR" "$SKILLS_ROI_FILE" "$COLLECT_SKIP" <<'PYEOF' || true
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

(
    state_path_raw,
    report_date,
    final_rc_s,
    total_dur_s,
    s1_st,
    s1_dur,
    col_ok,
    col_fail,
    s2_st,
    s2_dur,
    s3_st,
    s3_dur,
    s4_st,
    s4_dur,
    s5_st,
    s5_dur,
    skills_snapshot_path,
    col_skip,
) = sys.argv[1:19]

state_path = Path(state_path_raw)
state_path.parent.mkdir(parents=True, exist_ok=True)
now_iso = datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")
final_rc = int(final_rc_s)
total_dur = int(total_dur_s)
try:
    existing = json.loads(state_path.read_text(encoding="utf-8")) if state_path.exists() else {}
except (OSError, json.JSONDecodeError):
    existing = {}
if not isinstance(existing, dict):
    existing = {}
try:
    roi_snapshot = json.loads(Path(skills_snapshot_path).read_text(encoding="utf-8"))
except (OSError, ValueError):
    roi_snapshot = {}

stages = [
    {
        "id": "collect",
        "title": "① 个人源采集",
        "status": s1_st,
        "exitCode": 0 if s1_st == "ok" else 1,
        "durationSec": int(s1_dur),
        "sourceAsOf": report_date,
        "detail": (
            f"{col_ok} 源成功"
            + (f" · {col_skip} 可选跳过" if int(col_skip) > 0 else "")
            + (f" · {col_fail} 降级" if int(col_fail) > 0 else "")
        ),
    },
    {
        "id": "normalize_merge",
        "title": "② L2/L3 入仓",
        "status": s2_st,
        "exitCode": 0 if s2_st == "ok" else 1,
        "durationSec": int(s2_dur),
        "sourceAsOf": report_date,
        "detail": "幂等合并完成" if s2_st == "ok" else "入仓异常",
    },
    {
        "id": "retro_roi",
        "title": "③ Retro/ROI",
        "status": s3_st,
        "exitCode": 0 if s3_st == "ok" else 1,
        "durationSec": int(s3_dur),
        "sourceAsOf": roi_snapshot.get("source_as_of") or "unknown",
        "detail": "M1-M5 & S1-S12 · " + str(roi_snapshot.get("coverage_status", "unknown")),
    },
    {
        "id": "learning_topics",
        "title": "④ 学习寻题",
        "status": s4_st,
        "exitCode": 0 if s4_st == "ok" else 1,
        "durationSec": int(s4_dur),
        "sourceAsOf": report_date,
        "detail": "每日 3 题候选 → Linear & AIDash",
    },
    {
        "id": "digest_push",
        "title": "⑤ Brief 投递",
        "status": s5_st,
        "exitCode": 0 if s5_st == "ok" else 1,
        "durationSec": int(s5_dur),
        "sourceAsOf": report_date,
        "detail": "已归档并推送" if s5_st == "ok" else "投递失败",
    },
]
pass_cnt = sum(1 for st in stages if st["status"] == "ok")
overview_md = (
    f"最近脉搏 ({report_date})：{pass_cnt}/5 阶段通过，总耗时 {total_dur}s。"
    f"采集 {col_ok} 个数据源，完成 L2/L3 星型入仓、Skills ROI (S1-S12) 诊断、每日新学习选题去重与 Brief/Actionable 投递。"
)

doc = dict(existing)
doc.update({
    "id": existing.get("id", "aidata-digest"),
    "jobID": existing.get("jobID", "aidata-digest"),
    "status": "idle" if final_rc == 0 else "failed",
    "lastResult": "success" if final_rc == 0 else "failure",
    "lastRunAt": now_iso,
    "lastExitCode": final_rc,
    "durationSec": total_dur,
    "sourceAsOf": report_date,
    "overviewMd": overview_md,
    "stages": stages,
})
tmp = state_path.with_suffix(".json.tmp")
tmp.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
tmp.replace(state_path)
PYEOF
if ! sync_job_artifacts "$JOB_OUTPUT_DIR" "$JOB_STATE_FILE" "aidata-digest"; then
  echo "[aidata-digest]   ! iCloud job artifact mirror warning"
fi

echo "[aidata-digest] $(date) — chain done (rc=$FINAL_RC, duration=${TOTAL_DUR}s)"
exit "$FINAL_RC"
