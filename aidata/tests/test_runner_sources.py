"""Guard against the runner drifting out of sync with config.SOURCES (T0).

The 04:00 cron chain (scripts/aidata_digest_run.sh) keeps an *explicit*
`SOURCES="..."` collect list — explicit on purpose, so the collect order and
per-source budget stay controllable. The failure mode that motivated this test:
7 new L1 sources were added to config.SOURCES but the hardcoded runner list was
never updated, so cron silently never collected them.

This test parses the SOURCES= line out of the shell script and asserts its set
equals config.SOURCES, so any newly-added source that is not also wired into the
runner fails CI instead of silently missing the daily collect.
"""

import json
import os
import re
import shlex
import subprocess
import sys
from datetime import timezone
from pathlib import Path
from typing import Optional

import config

RUNNER = Path(__file__).resolve().parent.parent / "scripts" / "aidata_digest_run.sh"


def _runner_sources() -> set[str]:
    """Extract the source names from the runner's SOURCES="..." assignment."""
    text = RUNNER.read_text()
    match = re.search(r'^SOURCES="([^"]*)"', text, re.MULTILINE)
    assert match is not None, f"no SOURCES=... line found in {RUNNER}"
    return set(match.group(1).split())


def test_runner_sources_match_config() -> None:
    assert _runner_sources() == set(config.SOURCES)


def _run_isolated_digest_chain(
    tmp_path,
    *,
    producer_present=True,
    report=None,
    producer_exit_code=0,
    agent_retro_present=False,
    capability_radar_present=True,
    capability_radar_exit_code=0,
    advisory_exit_code=0,
    fail_query=None,
):
    home, root, bin_dir = tmp_path / "home", tmp_path / "aidata", tmp_path / "bin"
    home.mkdir()
    root.mkdir()
    bin_dir.mkdir()
    # Every external source, consumer and producer is fixture-owned. Only the
    # actual snapshot module and shell orchestration under test run unchanged.
    python = bin_dir / "python3"
    python.write_text(
        '#!/bin/bash\n'
        'if [[ "$1" == "-m" && "$2" == "L5_apps.digest.event_bridge" ]]; then\n'
        + f'  {shlex.quote(sys.executable)} -c \'import json, os, sys; from pathlib import Path; '
        'log = Path(os.environ["AIDASH_JOB_OUTPUT_DIR"]) / "stage-order.jsonl"; '
        'log.parent.mkdir(parents=True, exist_ok=True); '
        'fh = log.open("a", encoding="utf-8"); '
        'fh.write(json.dumps({"step": "event_bridge", "argv": sys.argv[1:]}) + "\\n"); '
        'fh.close()\' "$@"\n'
        '  exit 0\n'
        'fi\n'
        'if [[ "$1" == "-m" && ( "$2" == "L5_apps.digest.skills_roi_snapshot" || "$2" == "L5_apps.digest.agent_efficiency_snapshot" || "$2" == "L5_apps.digest.work_status_snapshot" ) ]]; then\n'
        + f'  {shlex.quote(sys.executable)} -c \'import json, os, sys; from pathlib import Path; '
        'log = Path(os.environ["AIDASH_JOB_OUTPUT_DIR"]) / "stage-order.jsonl"; '
        'log.parent.mkdir(parents=True, exist_ok=True); '
        'fh = log.open("a", encoding="utf-8"); '
        'fh.write(json.dumps({"step": sys.argv[2], "argv": sys.argv[1:]}) + "\\n"); '
        'fh.close()\' "$@"\n'
        'fi\n'
        + f'exec {shlex.quote(sys.executable)} "$@"\n'
    )
    python.chmod(0o755)
    (root / "cli.py").write_text(
        'import json, os, sys\nfrom pathlib import Path\n'
        'log = Path(os.environ["AIDASH_JOB_OUTPUT_DIR"]) / "stage-order.jsonl"\n'
        'with log.open("a", encoding="utf-8") as fh:\n'
        '    fh.write(json.dumps({"step": "cli", "argv": sys.argv[1:]}) + "\\n")\n'
    )
    (root / "serve.py").write_text(
        'import os\n'
        'def run_query(name, params=None):\n'
        '    if os.environ.get("FIXTURE_FAIL_QUERY") == name:\n'
        '        raise RuntimeError(f"simulated query failure: {name}")\n'
        '    if name == "skills/daily":\n'
        '        return ([("2026-11-11", "claude_attribution", "team-lead", 2, 1), '
        '("2026-11-11", "claude_skill_tool", "team-lead", 2, 1)], '
        '["day", "source", "skill", "n", "sessions"])\n'
        '    return ([], [])\n'
    )
    (root / "adapters").mkdir(exist_ok=True)
    (root / "adapters" / "__init__.py").write_text("")
    (root / "adapters" / "session_work.py").write_text(
        'import json, os\nfrom pathlib import Path\n'
        'def collect(**kwargs):\n'
        '    log = Path(os.environ["AIDASH_JOB_OUTPUT_DIR"]) / "stage-order.jsonl"\n'
        '    with log.open("a", encoding="utf-8") as fh:\n'
        '        fh.write(json.dumps({"step": "adapters.session_work.collect"}) + "\\n")\n'
        '    return 1\n'
    )
    if agent_retro_present:
        (root / "adapters" / "agent_retro.py").write_text(
            'import json, os\nfrom pathlib import Path\n'
            'def collect(*, snapshot_path=None, **kwargs):\n'
            '    snap = json.loads(Path(snapshot_path).read_text(encoding="utf-8"))\n'
            '    log = Path(os.environ["AIDASH_JOB_OUTPUT_DIR"]) / "stage-order.jsonl"\n'
            '    with log.open("a", encoding="utf-8") as fh:\n'
            '        fh.write(json.dumps({"step": "adapters.agent_retro.collect", "observations": len(snap.get("scan", {}).get("observations", []))}) + "\\n")\n'
            '    return len(snap.get("scan", {}).get("observations", []))\n'
        )
    ar_script = root / "agent_retro_fixture.py"
    if agent_retro_present:
        ar_script.write_text(
            'import json, os, sys\nfrom pathlib import Path\n'
            'log = Path(os.environ["AIDASH_JOB_OUTPUT_DIR"]) / "stage-order.jsonl"\n'
            'cmd = sys.argv[1]\n'
            'with log.open("a", encoding="utf-8") as fh:\n'
            '    fh.write(json.dumps({"step": f"agent_retro.{cmd}", "argv": sys.argv[1:]}) + "\\n")\n'
            'if cmd == "collect":\n'
            '    out_idx = sys.argv.index("--output") + 1\n'
            '    Path(sys.argv[out_idx]).write_text(json.dumps({"schema": "agent-retro-collect/v1", "ok": True, "scan": {"version_watermark": {"current": "v8@abc1234", "target_skill_watermarks": {"team-lead": {"version": "v19@1a2b3c4"}}}, "observations": [{"metric": "R3_m1_inline_overwork", "layer": "role", "upstream_skill": "team-lead", "count": 1, "fix_bucket": "post_fix", "evidence": ["s1: ok"]}]}}), encoding="utf-8")\n'
            '    print(json.dumps({"ok": True}))\n'
            'elif cmd == "horizon":\n'
            '    print(json.dumps({"schema": "agent-retro-horizon/v1", "ok": True, "observations": [{"metric": "HZN1_context_carry_tax", "layer": "horizon", "upstream_skill": "agent-retro", "count": 2, "fix_bucket": "post_fix", "evidence": ["s1: carry_byte_turns=80000"]}]}))\n'
        )
    cr_script = root / "capability_radar_fixture.py"
    if capability_radar_present:
        cr_script.write_text(
            'import json, os, sys\nfrom pathlib import Path\n'
            'log = Path(os.environ["AIDASH_JOB_OUTPUT_DIR"]) / "stage-order.jsonl"\n'
            'with log.open("a", encoding="utf-8") as fh:\n'
            '    fh.write(json.dumps({"step": "capability_radar", "argv": sys.argv[1:]}) + "\\n")\n'
            'raise SystemExit(int(os.environ.get("FIXTURE_CAPABILITY_RADAR_EXIT", "0")))\n',
            encoding="utf-8",
        )
    fixture = Path(__file__).parent / "fixtures" / "skills_roi_report.json"
    report_file = root / "producer-report.json"
    report_file.write_text(json.dumps(report) if report is not None else fixture.read_text())
    engine = root / "retro.py"
    if producer_present:
        engine.write_text(
            'import json, os, sys\nfrom pathlib import Path\n'
            'log = Path(os.environ["AIDASH_JOB_OUTPUT_DIR"]) / "retro-invocations.jsonl"\n'
            'with log.open("a", encoding="utf-8") as fh:\n'
            '    fh.write(json.dumps({"argv": sys.argv[1:], "disable_mirror": os.environ.get("AIDASH_DISABLE_ICLOUD_MIRROR"), "icloud_dir": os.environ.get("AIDASH_ICLOUD_SYNC_DIR")}) + "\\n")\n'
            'if sys.argv[1] == "skill-roi":\n'
            '    print(Path(os.environ["FIXTURE_REPORT"]).read_text())\n'
            '    raise SystemExit(int(os.environ["FIXTURE_PRODUCER_EXIT"]))\n'
            'if sys.argv[1] in {"agent-efficiency", "discover"}:\n'
            '    raise SystemExit(int(os.environ.get("FIXTURE_ADVISORY_EXIT", "0")))\n'
        )
    vault = root / "vault.py"
    vault.write_text(
        'import json, os, sys\nfrom pathlib import Path\n'
        'args_file = Path(os.environ["AIDASH_JOB_OUTPUT_DIR"]) / "learning-topics-args.json"\n'
        'args_file.write_text(json.dumps(sys.argv[1:]))\n'
    )
    state = root / "job" / "state.json"
    state.parent.mkdir()
    state.write_text(json.dumps({"jobID": "aidata-digest", "schedulerField": "preserve-me"}))
    py_paths = [str(root), str(RUNNER.parent.parent)]
    env = {
        **os.environ, "HOME": str(home), "AIDATA_HOME": str(root),
        "AIDASH_JOB_STATE_FILE": str(state), "AIDASH_JOB_OUTPUT_DIR": str(state.parent),
        "AIDASH_ICLOUD_SYNC_DIR": str(tmp_path / "icloud"),
        "RETRO_ENGINE": str(engine), "AGENT_RETRO_SCRIPT": str(ar_script),
        "CAPABILITY_RADAR_SCRIPT": str(cr_script), "DIGEST_VAULT_SCRIPT": str(vault),
        "FIXTURE_REPORT": str(report_file), "FIXTURE_PRODUCER_EXIT": str(producer_exit_code),
        "FIXTURE_CAPABILITY_RADAR_EXIT": str(capability_radar_exit_code),
        "FIXTURE_ADVISORY_EXIT": str(advisory_exit_code),
        "FIXTURE_FAIL_QUERY": str(fail_query or ""),
        "PATH": str(bin_dir) + os.pathsep + os.environ["PATH"],
        "PYTHONPATH": os.pathsep.join(py_paths),
    }
    proc = subprocess.run(["bash", str(RUNNER)], env=env, capture_output=True, text=True, timeout=30, check=False)
    return proc, json.loads((state.parent / "skills-roi.json").read_text()), json.loads(state.read_text()), state.parent


def test_digest_runner_exports_real_full_report_and_disjoint_daily_grains(tmp_path):
    proc, snapshot, state, job_dir = _run_isolated_digest_chain(tmp_path)
    assert proc.returncode == 0, proc.stdout + proc.stderr
    report = json.loads((Path(__file__).parent / "fixtures" / "skills_roi_report.json").read_text())
    assert snapshot["diagnostics"] == report
    assert snapshot["source_as_of"] == report["source_as_of"]
    assert snapshot["sample_size"] == 4
    assert snapshot["coverage_status"] == "healthy"
    assert snapshot["diagnostics"]["S10_skill_roi_ranking"][0]["roi_score"] is None
    assert len(snapshot["skills_daily"]) == 2
    assert {row["source"] for row in snapshot["skills_daily"]} == {"claude_attribution", "claude_skill_tool"}
    assert state["schedulerField"] == "preserve-me"
    assert state["stages"][2]["status"] == "ok"
    assert state["stages"][2]["sourceAsOf"] == report["source_as_of"]
    cloud_job_dir = tmp_path / "icloud" / "jobs" / "aidata-digest"
    assert json.loads((cloud_job_dir / "state.json").read_text()) == state
    assert json.loads((cloud_job_dir / "skills-roi.json").read_text()) == snapshot
    assert (cloud_job_dir / "agent-efficiency.json").is_file()
    assert (job_dir / "work-status.json").is_file()
    assert (cloud_job_dir / "work-status.json").is_file()
    assert json.loads((cloud_job_dir / "work-status.json").read_text())["contract"] == "aidash-work-status/v1"
    assert not list(job_dir.glob(".skills-roi-report.*"))
    invocations = [
        json.loads(line)
        for line in (job_dir / "retro-invocations.jsonl").read_text(encoding="utf-8").splitlines()
    ]
    assert len(invocations) == 3
    assert all(item["disable_mirror"] == "1" for item in invocations)
    assert all(item["icloud_dir"] == str(job_dir / ".icloud-staging") for item in invocations)
    skill_roi_call = next(item for item in invocations if item["argv"][0] == "skill-roi")
    assert "--warehouse-db" in skill_roi_call["argv"]
    assert "--no-icloud-mirror" in skill_roi_call["argv"]


def test_digest_runner_wires_agent_retro_collect_horizon_and_merge_before_snapshots(tmp_path):
    runner_text = RUNNER.read_text(encoding="utf-8")
    ar_pos = runner_text.find("adapters.agent_retro")
    sw_pos = runner_text.find("adapters.session_work")
    cr_pos = runner_text.find('"$CAPABILITY_RADAR_SCRIPT" --profile auto --write-state')
    roi_snap_pos = runner_text.find("L5_apps.digest.skills_roi_snapshot")
    loopback_pos = runner_text.find("L5_apps.digest.event_bridge --auto-loopback --harvest-jev")
    eff_snap_pos = runner_text.find("L5_apps.digest.agent_efficiency_snapshot")
    ws_snap_pos = runner_text.find("L5_apps.digest.work_status_snapshot")
    assert ar_pos != -1, "aidata_digest_run.sh must invoke adapters.agent_retro"
    assert sw_pos != -1, "aidata_digest_run.sh must invoke adapters.session_work"
    assert cr_pos != -1, "aidata_digest_run.sh must invoke CAPABILITY_RADAR_SCRIPT --profile auto --write-state"
    assert loopback_pos != -1, "aidata_digest_run.sh must invoke L5_apps.digest.event_bridge --auto-loopback --harvest-jev"
    assert ws_snap_pos != -1, "aidata_digest_run.sh must invoke L5_apps.digest.work_status_snapshot"
    assert ar_pos < sw_pos < cr_pos < roi_snap_pos < loopback_pos < eff_snap_pos < ws_snap_pos

    proc, _, state, job_dir = _run_isolated_digest_chain(tmp_path, agent_retro_present=True)
    assert proc.returncode == 0, proc.stdout + proc.stderr
    assert "[aidata-digest]   ! capability-radar refresh warning" not in proc.stdout
    assert state["stages"][2]["status"] == "ok"
    assert not list(job_dir.glob(".agent-retro-*"))

    steps = [
        json.loads(line)
        for line in (job_dir / "stage-order.jsonl").read_text(encoding="utf-8").splitlines()
    ]
    ar_collect_idx = next(i for i, item in enumerate(steps) if item["step"] == "agent_retro.collect")
    ar_horizon_idx = next(i for i, item in enumerate(steps) if item["step"] == "agent_retro.horizon")
    adapter_idx = next(i for i, item in enumerate(steps) if item["step"] == "adapters.agent_retro.collect")
    sw_adapter_idx = next(i for i, item in enumerate(steps) if item["step"] == "adapters.session_work.collect")
    post_sw_merge_idx = next(
        i for i, item in enumerate(steps)
        if i > sw_adapter_idx and item["step"] == "cli" and item["argv"] == ["merge"]
    )
    cr_idx = next(i for i, item in enumerate(steps) if item["step"] == "capability_radar")
    roi_snap_idx = next(
        i for i, item in enumerate(steps) if item["step"] == "L5_apps.digest.skills_roi_snapshot"
    )
    auto_loopback_idx = next(
        i for i, item in enumerate(steps)
        if item["step"] == "event_bridge"
        and "--auto-loopback" in item["argv"]
        and "--harvest-jev" in item["argv"]
    )
    eff_snap_idx = next(
        i for i, item in enumerate(steps) if item["step"] == "L5_apps.digest.agent_efficiency_snapshot"
    )
    ws_snap_idx = next(
        i for i, item in enumerate(steps) if item["step"] == "L5_apps.digest.work_status_snapshot"
    )
    consume_learning_idx = next(
        i for i, item in enumerate(steps)
        if item["step"] == "event_bridge" and "--consume-learning" in item["argv"]
    )
    digest_idx = next(
        i for i, item in enumerate(steps)
        if item["step"] == "cli" and item["argv"] and item["argv"][0] == "digest"
    )
    assert (
        ar_collect_idx
        < ar_horizon_idx
        < adapter_idx
        < sw_adapter_idx
        < post_sw_merge_idx
        < cr_idx
        < roi_snap_idx
        < auto_loopback_idx
        < eff_snap_idx
        < ws_snap_idx
        < consume_learning_idx
        < digest_idx
    )
    assert steps[cr_idx]["argv"] == ["--profile", "auto", "--write-state"]
    assert "--roi-report" in steps[auto_loopback_idx]["argv"]
    assert steps[adapter_idx]["observations"] == 2


def test_digest_runner_capability_radar_refresh_warns_and_fails_open(tmp_path, monkeypatch):
    outside_marker = tmp_path / "outside-sentinel-ran.txt"
    outside_sentinel_script = tmp_path / "outside_capability_radar_sentinel.py"
    outside_sentinel_script.write_text(
        f"from pathlib import Path\nPath({str(outside_marker)!r}).write_text('escaped', encoding='utf-8')\nraise SystemExit(99)\n",
        encoding="utf-8",
    )
    monkeypatch.setenv("CAPABILITY_RADAR_SCRIPT", str(outside_sentinel_script))

    for slug, kwargs, expect_invoked in (
        ("nonzero_exit", {"capability_radar_present": True, "capability_radar_exit_code": 1}, True),
        ("missing_script", {"capability_radar_present": False}, False),
    ):
        sub_dir = tmp_path / slug
        sub_dir.mkdir()
        proc, snapshot, state, job_dir = _run_isolated_digest_chain(sub_dir, **kwargs)
        assert proc.returncode == 0, proc.stdout + proc.stderr
        assert not outside_marker.exists()
        assert "[aidata-digest]   ! capability-radar refresh warning" in proc.stdout
        assert snapshot["coverage_status"] == "healthy"
        assert (job_dir / "skills-roi.json").is_file()
        assert (job_dir / "work-status.json").is_file()
        work_status = json.loads((job_dir / "work-status.json").read_text(encoding="utf-8"))
        assert work_status["contract"] == "aidash-work-status/v1"
        assert state["status"] == "idle"
        assert state["lastResult"] == "success"
        assert state["lastExitCode"] == 0
        assert state["stages"][2]["id"] == "retro_roi"
        assert state["stages"][2]["status"] == "ok"
        steps = [
            json.loads(line)
            for line in (job_dir / "stage-order.jsonl").read_text(encoding="utf-8").splitlines()
        ]
        cr_steps = [item for item in steps if item["step"] == "capability_radar"]
        if expect_invoked:
            assert len(cr_steps) == 1
            assert cr_steps[0]["argv"] == ["--profile", "auto", "--write-state"]
        else:
            assert cr_steps == []


def test_digest_runner_optional_telemetry_timeout_skips_without_failing_overall_state(tmp_path, monkeypatch):
    outside_marker = tmp_path / "outside-sentinel-ran.txt"
    outside_sentinel_script = tmp_path / "outside_capability_radar_sentinel.py"
    outside_sentinel_script.write_text(
        f"from pathlib import Path\nPath({str(outside_marker)!r}).write_text('escaped', encoding='utf-8')\nraise SystemExit(99)\n",
        encoding="utf-8",
    )
    monkeypatch.setenv("CAPABILITY_RADAR_SCRIPT", str(outside_sentinel_script))

    proc, _, state, job_dir = _run_isolated_digest_chain(tmp_path)
    # Re-run with gtt_ledger, gtt_receipt, and bot_tl failing in cli.py collect while required sources succeed.
    cli_py = tmp_path / "aidata" / "cli.py"
    cli_py.write_text(
        'import json, os, sys\nfrom pathlib import Path\n'
        'log = Path(os.environ["AIDASH_JOB_OUTPUT_DIR"]) / "stage-order.jsonl"\n'
        'with log.open("a", encoding="utf-8") as fh:\n'
        '    fh.write(json.dumps({"step": "cli", "argv": sys.argv[1:]}) + "\\n")\n'
        'if sys.argv[1:3] == ["collect", "--source"] and sys.argv[3] in {"gtt_ledger", "gtt_receipt", "bot_tl"}:\n'
        '    raise SystemExit(124)\n',
        encoding="utf-8",
    )
    env = {
        **os.environ,
        "HOME": str(tmp_path / "home"),
        "AIDATA_HOME": str(tmp_path / "aidata"),
        "AIDASH_JOB_STATE_FILE": str(job_dir / "state.json"),
        "AIDASH_JOB_OUTPUT_DIR": str(job_dir),
        "AIDASH_DISABLE_ICLOUD_MIRROR": "1",
        "RETRO_ENGINE": str(tmp_path / "aidata" / "retro.py"),
        "AGENT_RETRO_SCRIPT": str(tmp_path / "aidata" / "agent_retro_fixture.py"),
        "CAPABILITY_RADAR_SCRIPT": str(tmp_path / "aidata" / "capability_radar_fixture.py"),
        "DIGEST_VAULT_SCRIPT": str(tmp_path / "aidata" / "vault.py"),
        "FIXTURE_REPORT": str(tmp_path / "aidata" / "producer-report.json"),
        "FIXTURE_PRODUCER_EXIT": "0",
        "FIXTURE_CAPABILITY_RADAR_EXIT": "0",
        "PATH": str(tmp_path / "bin") + os.pathsep + os.environ["PATH"],
        "PYTHONPATH": str(RUNNER.parent.parent),
    }
    proc = subprocess.run(["bash", str(RUNNER)], env=env, capture_output=True, text=True, timeout=30, check=False)
    state = json.loads((job_dir / "state.json").read_text(encoding="utf-8"))
    assert proc.returncode == 0, proc.stdout + proc.stderr
    assert not outside_marker.exists()
    assert state["status"] == "idle"
    assert state["lastResult"] == "success"
    assert state["lastExitCode"] == 0
    assert state["stages"][0]["id"] == "collect"
    assert state["stages"][0]["status"] == "ok"
    assert state["stages"][0]["detail"] == "33 源成功 · 3 可选跳过"

    # Required-source failure must still mark collect as warning/降级 and overall state as failed.
    cli_py.write_text(
        'import sys\n'
        'if sys.argv[1:3] == ["collect", "--source"] and sys.argv[3] == "raven":\n'
        '    raise SystemExit(1)\n',
        encoding="utf-8",
    )
    proc_req = subprocess.run(["bash", str(RUNNER)], env=env, capture_output=True, text=True, timeout=30, check=False)
    state_req = json.loads((job_dir / "state.json").read_text(encoding="utf-8"))
    assert proc_req.returncode == 1
    assert state_req["status"] == "failed"
    assert state_req["lastResult"] == "failure"
    assert state_req["stages"][0]["status"] == "warning"
    assert "1 降级" in state_req["stages"][0]["detail"]


def _run_job_wrapper(
    script_name: str,
    tmp_path: Path,
    fixture_body: str,
    *,
    exit_code: int = 0,
    state_path: Optional[Path] = None,  # noqa: UP045 - Python 3.9 gate
):
    script = Path(__file__).resolve().parent.parent / "scripts" / script_name
    fixture = tmp_path / "fixture.py"
    fixture.write_text(fixture_body, encoding="utf-8")
    state = state_path or (tmp_path / "state.json")
    env = {
        **os.environ,
        "HOME": str(tmp_path / "home"),
        "AIDASH_JOB_STATE_FILE": str(state),
        "AIDASH_ICLOUD_SYNC_DIR": str(tmp_path / "icloud"),
        "PATH": "/usr/bin:/bin",
        "FIXTURE_EXIT": str(exit_code),
        "CALLS_FILE": str(tmp_path / "calls.txt"),
    }
    if script_name == "daily_learning_run.sh":
        env["DIGEST_VAULT_SCRIPT"] = str(fixture)
    else:
        env["LINEAR_BOT_BRIDGE_SCRIPT"] = str(fixture)
    proc = subprocess.run(["bash", str(script)], check=False, env=env, capture_output=True, text=True, timeout=30)
    payload = json.loads(state.read_text(encoding="utf-8")) if state.is_file() else None
    return proc, payload


def _run_teams_digest_wrapper(
    tmp_path: Path,
    *,
    deliver_output: str,
    deliver_exit: int = 0,
    read_output: str = "",
    read_exit: int = 0,
):
    script = Path(__file__).resolve().parent.parent / "scripts" / "teams_digest_run.sh"
    fake_node = tmp_path / "node"
    cli_script = tmp_path / "cli.js"
    deliver_file = tmp_path / "deliver.txt"
    read_file = tmp_path / "read.txt"
    calls_file = tmp_path / "calls.txt"
    deliver_file.write_text(deliver_output, encoding="utf-8")
    read_file.write_text(read_output, encoding="utf-8")
    cli_script.write_text("// fixture\n", encoding="utf-8")
    fake_node.write_text(
        "#!/bin/bash\n"
        "printf '%s\\n' \"$@\" >> \"$CALLS_FILE\"\n"
        "if [[ \" $* \" == *\" --deliver-self-meeting \"* ]]; then\n"
        "  cat \"$DELIVER_FILE\"\n"
        f"  exit {deliver_exit}\n"
        "fi\n"
        "cat \"$READ_FILE\"\n"
        f"exit {read_exit}\n",
        encoding="utf-8",
    )
    fake_node.chmod(0o755)
    state = tmp_path / "jobs" / "teams-digest" / "state.json"
    env = {
        **os.environ,
        "HOME": str(tmp_path / "home"),
        "AIDASH_JOB_STATE_FILE": str(state),
        "AIDASH_JOB_OUTPUT_DIR": str(state.parent),
        "TEAMS_DIGEST_CLI_SCRIPT": str(cli_script),
        "NODE_BIN": str(fake_node),
        "DELIVER_FILE": str(deliver_file),
        "READ_FILE": str(read_file),
        "CALLS_FILE": str(calls_file),
        "PATH": "/usr/bin:/bin",
    }
    proc = subprocess.run(["bash", str(script)], check=False, env=env, capture_output=True, text=True, timeout=30)
    payload = json.loads(state.read_text(encoding="utf-8")) if state.is_file() else None
    calls = calls_file.read_text(encoding="utf-8").splitlines() if calls_file.is_file() else []
    return proc, payload, calls


def test_teams_digest_wrapper_runs_deliver_self_meeting_and_parses_4_stages(tmp_path: Path):
    output = """[Stage 1/4] Auth Check: passed\n[Stage 2/4] Unread Sync: 3 unread\n[Stage 3/4] Jev & Draft: draft ready\n[Stage 4/4] Self-Meeting Delivery: delivered\n"""
    proc, state, calls = _run_teams_digest_wrapper(tmp_path, deliver_output=output)
    assert proc.returncode == 0, proc.stdout + proc.stderr
    assert calls[-1] == "--deliver-self-meeting"
    assert [stage["id"] for stage in state["stages"]] == [
        "auth_check", "unread_sync", "jev_draft", "self_meeting_delivery"
    ]
    assert all(stage["status"] == "passed" for stage in state["stages"])
    assert all(f"- [Stage {index}/4]" in state["overviewMd"] for index in range(1, 5))


def test_teams_digest_wrapper_falls_back_to_read_only_when_deliver_flag_unsupported(tmp_path: Path):
    unsupported = "only `run --read-only` is supported\n"
    readonly = "[Stage 1/4] Auth Check: passed\n[Stage 2/4] Unread Sync: passed\n"
    proc, state, calls = _run_teams_digest_wrapper(
        tmp_path, deliver_output=unsupported, deliver_exit=2, read_output=readonly
    )
    assert proc.returncode == 0, proc.stdout + proc.stderr
    assert calls[-1] == "--read-only"
    assert "- Compatibility fallback: --read-only" in state["overviewMd"]
    assert state["lastResult"] == "succeeded"


def test_teams_digest_wrapper_preserves_nonzero_exit_and_failed_state(tmp_path: Path):
    output = "[Stage 1/4] Auth Check: failed\n"
    proc, state, calls = _run_teams_digest_wrapper(tmp_path, deliver_output=output, deliver_exit=7)
    assert proc.returncode == 7
    assert calls[-1] == "--deliver-self-meeting"
    assert state["lastResult"] == "failed"
    assert state["stages"][0]["status"] == "failed"


def test_daily_learning_wrapper_falls_back_when_linear_option_is_unsupported(tmp_path: Path):
    proc, state = _run_job_wrapper(
        "daily_learning_run.sh",
        tmp_path,
        """import sys
if '--propose-linear' in sys.argv:
    print('error: unrecognized arguments: --propose-linear', file=sys.stderr)
    raise SystemExit(2)
print('fallback proposal complete')
""",
    )
    assert proc.returncode == 0, proc.stdout + proc.stderr
    assert state["id"] == state["jobID"] == "daily-learning"
    assert state["lastResult"] == "succeeded"
    assert "AIDash-only; Linear unsupported" in state["overviewMd"]
    assert "fallback proposal complete" in state["overviewMd"]


def test_daily_learning_does_not_fallback_for_unrelated_failure(tmp_path: Path):
    proc, state = _run_job_wrapper(
        "daily_learning_run.sh",
        tmp_path,
        """from pathlib import Path
import os, sys
count = Path(os.environ['CALLS_FILE'])
count.write_text(str(int(count.read_text()) + 1) if count.exists() else '1')
print('unknown option: --other-flag', file=sys.stderr)
raise SystemExit(2)
""",
    )
    assert proc.returncode == 2
    assert state["lastResult"] == "failed"
    assert (tmp_path / "calls.txt").read_text() == "1"


def test_linear_bot_bridge_wrapper_preserves_nonzero_exit_and_state(tmp_path: Path):
    proc, state = _run_job_wrapper(
        "linear_bot_bridge_run.sh",
        tmp_path,
        """import os
print('bridge failed')
raise SystemExit(int(os.environ['FIXTURE_EXIT']))
""",
        exit_code=7,
    )
    assert proc.returncode == 7
    assert state["id"] == state["jobID"] == "linear-bot-bridge"
    assert state["lastResult"] == "failed"
    assert "bridge failed" in state["overviewMd"]


def test_linear_bot_bridge_preserves_pretty_structured_output(tmp_path: Path):
    proc, state = _run_job_wrapper(
        "linear_bot_bridge_run.sh",
        tmp_path,
        """import json
print(json.dumps({'scanned': 2, 'triggered': 1}, indent=2))
""",
    )
    assert proc.returncode == 0
    assert '"scanned": 2' in state["overviewMd"]
    assert '"triggered": 1' in state["overviewMd"]


def test_wrapper_reports_state_write_failure_and_cleans_temp(tmp_path: Path):
    state_target = tmp_path / "state-target"
    state_target.mkdir()
    proc, _ = _run_job_wrapper(
        "linear_bot_bridge_run.sh",
        tmp_path,
        "print('upstream succeeded')\n",
        state_path=state_target,
    )
    assert proc.returncode != 0
    assert not list(tmp_path.glob(".state-target.*.tmp"))


def test_digest_runner_proposes_three_learning_topics_to_linear_and_aidash(tmp_path):
    proc, _, state, job_dir = _run_isolated_digest_chain(tmp_path)
    assert proc.returncode == 0, proc.stdout + proc.stderr
    assert json.loads((job_dir / "learning-topics-args.json").read_text()) == [
        "discover-topics", "--top", "3", "--propose-aidash", "--propose-linear", "--no-materialize",
    ]
    learning_stage = state["stages"][3]
    assert learning_stage["id"] == "learning_topics"
    assert learning_stage["status"] == "ok"
    assert learning_stage["detail"] == "每日 3 题候选 → Linear & AIDash"


def test_digest_runner_failed_producer_preserves_report_but_never_claims_healthy(tmp_path):
    proc, snapshot, state, _ = _run_isolated_digest_chain(tmp_path, producer_exit_code=1)
    assert proc.returncode != 0
    assert snapshot["coverage_status"] == "error"
    assert snapshot["diagnostics"]["S2_gate_catch"]["sample_size"] == 4
    assert "retro producer exited 1" in snapshot["errors"]
    assert state["stages"][2]["status"] == "warning"


def test_digest_runner_missing_or_partial_producer_is_not_healthy(tmp_path):
    missing = tmp_path / "missing"
    partial = tmp_path / "partial"
    missing.mkdir()
    partial.mkdir()
    for directory, kwargs, expected in ((missing, {"producer_present": False}, "missing"),
                                        (partial, {"report": {"ok": True}}, "error")):
        proc, snapshot, state, _ = _run_isolated_digest_chain(directory, **kwargs)
        assert proc.returncode != 0
        assert snapshot["coverage_status"] == expected
        assert snapshot["errors"]
        assert snapshot["source_as_of"] is None
        assert snapshot["skills_daily"] == []
        assert state["stages"][2]["status"] == "warning"
        assert state["lastExitCode"] != 0


def test_digest_runner_advisory_retro_warnings_do_not_fail_healthy_snapshots(tmp_path):
    proc, snapshot, state, _ = _run_isolated_digest_chain(tmp_path, advisory_exit_code=2)
    assert proc.returncode == 0, proc.stdout + proc.stderr
    assert "! agent-efficiency auto-propose warning" in proc.stdout
    assert "! retro discover warning" in proc.stdout
    assert snapshot["coverage_status"] == "healthy"
    assert state["status"] == "idle"
    assert state["lastResult"] == "success"
    assert state["lastExitCode"] == 0
    assert state["stages"][2]["id"] == "retro_roi"
    assert state["stages"][2]["status"] == "ok"


def test_digest_runner_snapshot_failures_mark_stage3_warning_and_fail_overall_state(tmp_path):
    for slug, failing_query, warning_text in (
        ("agent_eff", "retro/agent_role_efficiency", "! agent-efficiency snapshot warning"),
        ("work_status", "retro/goal_session_work_stream", "! work-status snapshot warning"),
    ):
        sub_dir = tmp_path / slug
        sub_dir.mkdir()
        proc, snapshot, state, _ = _run_isolated_digest_chain(sub_dir, fail_query=failing_query)
        assert proc.returncode == 1
        assert warning_text in proc.stdout
        assert snapshot["coverage_status"] == "healthy"
        assert state["status"] == "failed"
        assert state["lastResult"] == "failure"
        assert state["lastExitCode"] == 1
        assert state["stages"][2]["id"] == "retro_roi"
        assert state["stages"][2]["status"] == "warning"


def test_digest_runner_stage3_calls_compute_skill_roi_directly_bypassing_15kb_cli_cap(tmp_path):
    fixture = json.loads((Path(__file__).parent / "fixtures" / "skills_roi_report.json").read_text())
    large_report = dict(fixture)
    large_report["low_roi_proposals"] = [
        {"id": "prop-direct-1", "title": "Optimize skill", "detail": "x" * 18000}
    ]

    proc, _, _, job_dir = _run_isolated_digest_chain(tmp_path)
    assert proc.returncode == 0, proc.stdout + proc.stderr

    engine = tmp_path / "aidata" / "retro.py"
    engine.write_text(
        "import json, os, sys\n"
        "from pathlib import Path\n"
        f"LARGE_REPORT = {json.dumps(large_report)!r}\n"
        "DEFAULT_PROPOSALS_PATH = Path(os.environ['AIDASH_JOB_OUTPUT_DIR']) / 'proposals.jsonl'\n"
        "def compute_skill_roi(warehouse_db=None, mirror_icloud_roi=False, **kwargs):\n"
        "    return json.loads(LARGE_REPORT)\n"
        "def _queue_recommendations(cands, path):\n"
        "    return list(cands)\n"
        "if __name__ == '__main__':\n"
        "    if sys.argv[1] == 'skill-roi':\n"
        "        print(json.dumps({'summary': True, 'ok': True, 'window_days': 30, 'low_roi_proposals': []}))\n"
        "        raise SystemExit(0)\n"
        "    raise SystemExit(0)\n",
        encoding="utf-8",
    )
    env = {
        **os.environ,
        "HOME": str(tmp_path / "home"),
        "AIDATA_HOME": str(tmp_path / "aidata"),
        "AIDASH_JOB_STATE_FILE": str(job_dir / "state.json"),
        "AIDASH_JOB_OUTPUT_DIR": str(job_dir),
        "AIDASH_ICLOUD_SYNC_DIR": str(tmp_path / "icloud"),
        "RETRO_ENGINE": str(engine),
        "AGENT_RETRO_SCRIPT": str(tmp_path / "aidata" / "agent_retro_fixture.py"),
        "CAPABILITY_RADAR_SCRIPT": str(tmp_path / "aidata" / "capability_radar_fixture.py"),
        "DIGEST_VAULT_SCRIPT": str(tmp_path / "aidata" / "vault.py"),
        "FIXTURE_CAPABILITY_RADAR_EXIT": "0",
        "PATH": str(tmp_path / "bin") + os.pathsep + os.environ["PATH"],
        "PYTHONPATH": os.pathsep.join([str(tmp_path / "aidata"), str(RUNNER.parent.parent)]),
    }
    proc2 = subprocess.run(["bash", str(RUNNER)], env=env, capture_output=True, text=True, timeout=30, check=False)
    assert proc2.returncode == 0, proc2.stdout + proc2.stderr
    snapshot = json.loads((job_dir / "skills-roi.json").read_text(encoding="utf-8"))
    state = json.loads((job_dir / "state.json").read_text(encoding="utf-8"))
    assert snapshot["coverage_status"] == "healthy"
    assert "summary" not in snapshot["diagnostics"]
    assert snapshot["diagnostics"]["proposals_written"] == 1
    assert snapshot["diagnostics"]["proposals_skipped"] == 0
    assert state["stages"][2]["status"] == "ok"


def test_digest_runner_sync_job_artifacts_falls_back_to_cat_and_tolerates_unwritable_icloud(tmp_path):
    proc, _, _, job_dir = _run_isolated_digest_chain(tmp_path)
    assert proc.returncode == 0, proc.stdout + proc.stderr

    # 1) Simulate mktemp failing inside target_dir while existing files remain writable via cat > target
    cloud_job_dir = tmp_path / "icloud" / "jobs" / "aidata-digest"
    assert (cloud_job_dir / "state.json").is_file()
    fake_mktemp = tmp_path / "bin" / "mktemp"
    fake_mktemp.write_text(
        '#!/bin/bash\n'
        'if [[ "$1" == *"/icloud/jobs/aidata-digest/"* ]]; then exit 1; fi\n'
        'exec /usr/bin/mktemp "$@"\n',
        encoding="utf-8",
    )
    fake_mktemp.chmod(0o755)

    (job_dir / "state.json").write_text(
        json.dumps({"jobID": "aidata-digest", "schedulerField": "updated-via-cat"}),
        encoding="utf-8",
    )
    env = {
        **os.environ,
        "HOME": str(tmp_path / "home"),
        "AIDATA_HOME": str(tmp_path / "aidata"),
        "AIDASH_JOB_STATE_FILE": str(job_dir / "state.json"),
        "AIDASH_JOB_OUTPUT_DIR": str(job_dir),
        "AIDASH_ICLOUD_SYNC_DIR": str(tmp_path / "icloud"),
        "RETRO_ENGINE": str(tmp_path / "aidata" / "retro.py"),
        "AGENT_RETRO_SCRIPT": str(tmp_path / "aidata" / "agent_retro_fixture.py"),
        "CAPABILITY_RADAR_SCRIPT": str(tmp_path / "aidata" / "capability_radar_fixture.py"),
        "DIGEST_VAULT_SCRIPT": str(tmp_path / "aidata" / "vault.py"),
        "FIXTURE_REPORT": str(tmp_path / "aidata" / "producer-report.json"),
        "FIXTURE_PRODUCER_EXIT": "0",
        "FIXTURE_CAPABILITY_RADAR_EXIT": "0",
        "PATH": str(tmp_path / "bin") + os.pathsep + os.environ["PATH"],
        "PYTHONPATH": os.pathsep.join([str(tmp_path / "aidata"), str(RUNNER.parent.parent)]),
    }
    proc_cat = subprocess.run(["bash", str(RUNNER)], env=env, capture_output=True, text=True, timeout=30, check=False)
    assert proc_cat.returncode == 0, proc_cat.stdout + proc_cat.stderr
    assert "! iCloud job artifact mirror warning" not in proc_cat.stdout
    synced_state = json.loads((cloud_job_dir / "state.json").read_text(encoding="utf-8"))
    assert synced_state["schedulerField"] == "updated-via-cat"

    # 2) Simulate completely unwritable iCloud directory (e.g. macOS TCC Operation not permitted)
    locked_icloud = tmp_path / "locked_icloud"
    locked_icloud.mkdir()
    locked_icloud.chmod(0o500)
    try:
        env["AIDASH_ICLOUD_SYNC_DIR"] = str(locked_icloud / "AIDashSync")
        proc_tcc = subprocess.run(["bash", str(RUNNER)], env=env, capture_output=True, text=True, timeout=30, check=False)
        assert proc_tcc.returncode == 0, proc_tcc.stdout + proc_tcc.stderr
        assert "! iCloud job artifact mirror warning" in proc_tcc.stdout
    finally:
        locked_icloud.chmod(0o755)

    # 3) When AIDASH_ICLOUD_SYNC_DIR is unset and resolve_icloud_sync_dir() returns None,
    # default iCloud mirroring skips cleanly without warning even if cloud_docs directory exists.
    default_cloud_docs = tmp_path / "home" / "Library" / "Mobile Documents" / "com~apple~CloudDocs"
    default_cloud_docs.mkdir(parents=True, exist_ok=True)
    default_cloud_docs.chmod(0o500)
    try:
        env_default = {k: v for k, v in env.items() if k != "AIDASH_ICLOUD_SYNC_DIR"}
        proc_default_skip = subprocess.run(
            ["bash", str(RUNNER)], env=env_default, capture_output=True, text=True, timeout=30, check=False
        )
        assert proc_default_skip.returncode == 0, proc_default_skip.stdout + proc_default_skip.stderr
        assert "! iCloud job artifact mirror warning" not in proc_default_skip.stdout
    finally:
        default_cloud_docs.chmod(0o755)


def test_export_work_teams_digest_script_redacts_and_writes_jsonl(tmp_path: Path) -> None:
    import json
    import subprocess
    import sys

    exporter = Path(__file__).resolve().parent.parent / "scripts" / "export_work_teams_digest.py"
    input_file = tmp_path / "raw-teams.json"
    out_dir = tmp_path / "drop"
    input_file.write_text(
        json.dumps(
            [
                {
                    "item_id": "msg-501",
                    "created_at": "2026-11-11T06:00:00Z",
                    "channel_kind": "teams_mention",
                    "sender": "lead.user@corp.example.com",
                    "title": "@tianpei Check deployment",
                    "summary": "Use sk-1234567890abcdefghijklmnop and ghp_1234567890abcdefghijkl and token=abcdefghijkl1234567890",
                }
            ]
        ),
        encoding="utf-8",
    )
    proc = subprocess.run(
        [
            sys.executable,
            str(exporter),
            "--input",
            str(input_file),
            "--out-dir",
            str(out_dir),
            "--shard-name",
            "test-shard.jsonl",
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    payload = json.loads(proc.stdout)
    assert payload["ok"] is True
    assert payload["exported"] == 1
    shard_text = (out_dir / "test-shard.jsonl").read_text(encoding="utf-8")
    record = json.loads(shard_text.strip())
    assert record["item_id"] == "msg-501"
    assert record["dedup_key"] == "teams:msg-501"
    assert "<REDACTED>@corp.example.com" in record["sender_alias"]
    assert "sk-1234567890" not in record["summary"]
    assert "ghp_1234567890" not in record["summary"]
    assert "abcdefghijkl1234567890" not in record["summary"]





def _load_self_heal_module():
    import importlib.util

    path = Path(__file__).resolve().parents[1] / "scripts" / "aidata_telemetry_self_heal.py"
    spec = importlib.util.spec_from_file_location("aidata_telemetry_self_heal", path)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _telemetry_fixture(tmp_path: Path):
    mod = _load_self_heal_module()
    root = tmp_path / "aidata"
    shared = tmp_path / "shared"
    vault = tmp_path / "vault"
    raw = root / "L1_collect" / "raw" / "raven"
    raw.mkdir(parents=True)
    (root / "state.json").write_text(json.dumps({"raven": 1795020000000}))
    (raw / "2026-11-19.jsonl").write_text(
        json.dumps({"id": "request-1", "timestamp": 1795020000000, "model": "model-a", "input_tokens": 10, "output_tokens": 5}) + "\n"
    )
    (vault).mkdir()
    (vault / "topic-ledger.json").write_text(json.dumps({"topics": [{"topic_key": "topic-a", "learning_state": "learned", "revision": 4}]}))
    state_dir = root / "L5_apps" / "digest" / "state"
    state_dir.mkdir(parents=True)
    (state_dir / "learning-topics-state.json").write_text(json.dumps({"topics": {"topic-a": {"topic_key": "topic-a", "learning_state": "proposed", "revision": 1}}}))
    (state_dir / "proposals.jsonl").write_text(json.dumps({"id": "learning-topic-topic-a", "topic_key": "topic-a", "status": "pending", "learning_state": "proposed", "revision": 1}) + "\n")
    (root.parent / "Apps" / "AIDashApp" / "Sources" / "Telemetry").mkdir(parents=True)
    telemetry_dir = root.parent / "Apps" / "AIDashApp" / "Sources" / "Telemetry"
    (telemetry_dir / "AIDashTelemetryCoordinator.swift").write_text("enum AIDashTelemetryAction { case briefing_viewed } establishedEnabled")
    (telemetry_dir / "AIDashTelemetryPreferences.swift").write_text("consent establishedEnabled")
    (telemetry_dir / "AIDashTelemetryFactory.swift").write_text("AzureBlobPrivacyPolicy")
    (root / "adapters").mkdir()
    (root / "adapters" / "product_blob.py").write_text("AZURE_CORE_COLLECT_TELEMETRY = 'false'\ndef _preflight(): pass\n# privacy allowlist\n")
    for rel in ("sdks/swift", "sdks/web", "sdks/python", "docs/architecture"):
        (shared / rel).mkdir(parents=True)
    (shared / "sdks/swift" / "Telemetry.swift").write_text("telemetry consent privacy")
    (shared / "sdks/web" / "telemetry.ts").write_text("export const telemetry = true")
    (shared / "sdks/python" / "telemetry.py").write_text("def emit_event(): pass")
    (shared / "docs/architecture/tech-context.md").write_text("telemetry contract privacy")
    return mod, root, shared, vault


def _healer_that_builds_tables(root: Path):
    def healer(aidata_home, sources, *, need_merge):
        clean = aidata_home / "L2_normalize" / "clean"
        clean.mkdir(parents=True, exist_ok=True)
        db = clean / "raven.db"
        with __import__("sqlite3").connect(db) as conn:
            conn.execute("CREATE TABLE req (request_id TEXT PRIMARY KEY, ts INTEGER, cost_usd REAL)")
            conn.execute("INSERT INTO req VALUES ('request-1', 1795020000000, 0.1)")
        warehouse = aidata_home / "L3_merge" / "warehouse.db"
        warehouse.parent.mkdir(parents=True, exist_ok=True)
        with __import__("sqlite3").connect(warehouse) as conn:
            conn.execute("CREATE TABLE fact_request (request_id TEXT, ts INTEGER, cst_day TEXT, cost_usd REAL)")
            conn.execute("INSERT INTO fact_request VALUES ('request-1', 1795020000000, '2026-11-19', 0.1)")
        return [{"action": "normalize_source", "source": "raven", "ok": True}, {"action": "merge_warehouse", "ok": True}]
    return healer


def test_loop6a_heals_with_injected_real_commands_and_is_idempotent(tmp_path: Path) -> None:
    from datetime import datetime

    mod, root, shared, vault = _telemetry_fixture(tmp_path)
    first = mod.inspect_and_self_heal(
        aidata_home=root,
        shared_telemetry_dir=shared,
        vault_dir=vault,
        core_sources=("raven",),
        now=datetime(2026, 11, 19, 12, tzinfo=timezone.utc),  # noqa: UP017 - Python 3.9 gate
        dry_run=True,
    )
    assert first["has_delta"]
    assert not (root / "L2_normalize").exists()
    healed = mod.inspect_and_self_heal(
        aidata_home=root,
        shared_telemetry_dir=shared,
        vault_dir=vault,
        core_sources=("raven",),
        normalize_merge_healer=_healer_that_builds_tables(root),
        now=datetime(2026, 11, 19, 12, tzinfo=timezone.utc),  # noqa: UP017 - Python 3.9 gate
    )
    assert healed["status"] == "SKIPPED_NO_DELTA"
    assert healed["delta_count"] == 0
    assert healed["has_delta"] is False
    assert healed["healed_count"] >= 2
    assert healed["residual_unhealable_items"] == []
    state = json.loads((root / "L5_apps/digest/state/learning-topics-state.json").read_text())
    assert state["topics"]["topic-a"]["learning_state"] == "learned"
    proposal = json.loads((root / "L5_apps/digest/state/proposals.jsonl").read_text().splitlines()[-1])
    assert proposal["status"] == "dismissed"
    assert proposal["outcome"] == "reconciled_from_ledger"
    assert proposal["exploration_authorized"] is False
    again = mod.inspect_and_self_heal(aidata_home=root, shared_telemetry_dir=shared, vault_dir=vault, core_sources=("raven",), now=datetime(2026, 11, 19, 12, tzinfo=timezone.utc))  # noqa: UP017 - Python 3.9 gate
    assert again["status"] == "SKIPPED_NO_DELTA"
    assert (vault / "topic-ledger.json").read_text().count("topic-a") == 1


def test_loop6a_failed_normalize_is_residual_and_never_fabricates_rows(tmp_path: Path) -> None:
    mod, root, shared, vault = _telemetry_fixture(tmp_path)
    result = mod.inspect_and_self_heal(
        aidata_home=root,
        shared_telemetry_dir=shared,
        vault_dir=vault,
        core_sources=("raven",),
        normalize_merge_healer=lambda *_args, **_kwargs: [{"action": "normalize_source", "source": "raven", "ok": False}],
    )
    assert result["has_delta"]
    assert any(item["kind"] == "self_heal_failed" for item in result["residual_anomalies"])
    assert not (root / "L2_normalize").exists()


def test_loop6a_streams_all_shards_and_respects_source_grain(tmp_path: Path) -> None:
    mod = _load_self_heal_module()
    raw = tmp_path / "raw"
    raw.mkdir()
    lines = [{"id": f"request-{i}", "timestamp": 1795020000000} for i in range(5001)]
    lines.append({"id": "request-0", "timestamp": 1795020000000})
    (raw / "2026-11-19.jsonl").write_text("\n".join(json.dumps(item) for item in lines) + "\n")
    report = mod._scan_raw_shards(raw, pk_fields=("id",))
    assert report["relevant_record_count"] == 5002
    assert report["duplicate_pk_count"] == 0
    later = raw / "2026-11-20.jsonl"
    later.write_text(json.dumps({"id": "request-5001", "timestamp": 1795020000000}) + "\n")
    report = mod._scan_raw_shards(raw, pk_fields=("id",))
    assert report["duplicate_pk_count"] == 0
    copilot = tmp_path / "copilot_cli"
    copilot.mkdir()
    (copilot / "2026-11-20.jsonl").write_text(json.dumps({"event_id": "tool-only"}) + "\n")
    assert mod._scan_raw_shards(copilot, pk_fields=("event_id",))["relevant_record_count"] == 0


def test_loop6a_jev_boundaries_and_missing_match_do_not_suppress(tmp_path: Path) -> None:
    mod, root, shared, vault = _telemetry_fixture(tmp_path)
    collected = mod.inspect_and_self_heal(aidata_home=root, shared_telemetry_dir=shared, vault_dir=vault, core_sources=("raven",), dry_run=True)
    captured_questions = {}

    def decision(prob, route, match):
        def _fn(**kwargs):
            captured_questions.update(kwargs.get("questions") or {})
            return {"answers": {"actionable_probability": {"noul": prob}, "delivery_route": {"choice": route}, "delivery_route_match": {"noul": match}}}
        return _fn

    assert mod.evaluate_jev_decision(collected, jev_fn=decision(0.70, "ignore", 0.50))["actionable"] is False
    assert set(captured_questions["delivery_route"]["criteria"]) == {"dual_zone_issue", "autopilot_trigger", "ignore"}
    assert len(captured_questions["urgency_score"]["criteria"]) == 4
    assert mod.evaluate_jev_decision(collected, jev_fn=decision(0.70, "ignore", None))["actionable"] is True
    assert mod.evaluate_jev_decision(collected, jev_fn=decision(0.71, "autopilot_trigger", 0.90))["route"] == "autopilot_trigger"
    assert mod.evaluate_jev_decision(collected, jev_fn=lambda **_: None)["actionable"] is True


def test_loop6a_fixture_mode_is_closed_and_dual_zone_is_bounded(tmp_path: Path) -> None:
    mod = _load_self_heal_module()
    fixture = {"aidata_home": str(tmp_path / "aidata"), "shared_telemetry_dir": str(tmp_path / "shared"), "vault_dir": str(tmp_path / "vault")}
    result = mod.inspect_and_self_heal(fixture_json=fixture, dry_run=True, core_sources=("raven",))
    assert result["raw"]["fixture_mode"] is True
    assert result["dual_zone_verification"]["ok"]
    assert result["dual_zone_verification"]["human_zone_lines"] <= 15
    assert ("/" + "Users/") not in result["dual_zone_markdown"]
    assert "127.0.0.1" not in result["dual_zone_markdown"]


def test_loop6a_autopilot_reconciles_schedule_with_trigger_update() -> None:
    mod = _load_self_heal_module()
    calls = []
    trigger_reads = 0
    def runner(args, **kwargs):
        nonlocal trigger_reads
        calls.append(list(args))
        if args[:2] == ["autopilot", "list"]:
            return subprocess.CompletedProcess(args, 0, json.dumps({"autopilots": [{"id": "ap-1", "title": mod.AUTOPILOT_TITLE}]}), "")
        if args[:2] == ["autopilot", "trigger-list"]:
            trigger_reads += 1
            trigger = {"id": "tr-1", "kind": "schedule", "cron_expression": mod.AUTOPILOT_CRON if trigger_reads > 1 else "0 0 * * *", "timezone": mod.AUTOPILOT_TIMEZONE if trigger_reads > 1 else "UTC", "enabled": trigger_reads > 1}
            return subprocess.CompletedProcess(args, 0, json.dumps({"triggers": [trigger]}), "")
        return subprocess.CompletedProcess(args, 0, "{}", "")
    result = mod.sync_autopilot(server_url="https://example.invalid", workspace_id="workspace", agent_id="agent", subscriber_id="owner", runner=runner)
    assert result["ok"]
    assert any(call[:3] == ["autopilot", "trigger-update", "ap-1"] and "--enabled=true" in call for call in calls)


def test_loop6a_actual_dict_watermarks_and_raw_grains(tmp_path: Path) -> None:
    mod = _load_self_heal_module()
    root = tmp_path / "aidata"
    state = {
        "raven": 1795020000000,
        "copilot_cli": {"schema_version": 2, "seen": {"event-1": "2026-11-19"}},
        "claude_jsonl": {"~/transcript.jsonl": 12},
        "gtt_ledger": {"machine:goal/ledger.md": "digest"},
        "gtt_receipt": {"machine:goal/receipts/task-r1.md": "digest"},
    }
    (root / "L1_collect/raw/raven").mkdir(parents=True)
    (root / "L1_collect/raw/copilot_cli").mkdir(parents=True)
    (root / "L1_collect/raw/claude_jsonl").mkdir(parents=True)
    (root / "L1_collect/raw/gtt_ledger").mkdir(parents=True)
    (root / "L1_collect/raw/gtt_receipt").mkdir(parents=True)
    (root / "state.json").write_text(json.dumps(state))
    (root / "L1_collect/raw/raven/2026-11-19.jsonl").write_text(json.dumps({"id": "r1", "timestamp": 1795020000000}) + "\n")
    (root / "L1_collect/raw/copilot_cli/2026-11-19.jsonl").write_text(
        json.dumps({"event_id": "event-1", "skill": "team-lead", "timestamp": "2026-11-19T00:00:00Z"}) + "\n"
        + json.dumps({"event_id": "ref-1", "skill": "team-lead", "kind": "reference_hit", "timestamp": "2026-11-19T00:00:00Z"}) + "\n"
    )
    (root / "L1_collect/raw/claude_jsonl/2026-11-19.jsonl").write_text(
        json.dumps({"uuid": "turn-1", "timestamp": "2026-11-19T00:00:00Z"}) + "\n"
        + json.dumps({"uuid": "turn-1", "turn_uuid": "turn-1", "_kind": "reference_hit", "timestamp": "2026-11-19T00:00:00Z"}) + "\n"
    )
    (root / "L1_collect/raw/gtt_ledger/2026-11-19.jsonl").write_text(json.dumps({"machine_id": "machine", "rel_path": "goal/ledger.md", "record_type": "ledger", "content": "- 2026-11-19T00:00:00Z | EVT=READY | ok"}) + "\n")
    (root / "L1_collect/raw/gtt_receipt/2026-11-19.jsonl").write_text(json.dumps({"machine_id": "machine", "rel_path": "goal/receipts/task-r1.md", "record_type": "receipt", "content": "done"}) + "\n")
    audit = mod.watermark_and_shard_audit(root, core_sources=mod.CORE_SOURCES)
    assert not any(item["kind"] == "watermark_regression_or_missing" for item in audit["anomalies"])
    assert audit["sources"]["gtt_ledger"]["relevant_record_count"] == 1
    assert audit["sources"]["gtt_receipt"]["relevant_record_count"] == 1
    assert audit["sources"]["claude_jsonl"]["relevant_record_count"] == 1
    assert audit["sources"]["copilot_cli"]["relevant_record_count"] == 1


def test_loop6a_dismissed_missing_state_and_corrupt_history_preserve_source(tmp_path: Path) -> None:
    mod = _load_self_heal_module()
    root = tmp_path / "aidata"
    vault = tmp_path / "vault"
    vault.mkdir()
    ledger_bytes = json.dumps({"topics": {"topic-dismissed": {"learning_state": "dismissed", "revision": 2, "aliases": ["legacy-topic"]}}}, ensure_ascii=False).encode()
    (vault / "topic-ledger.json").write_bytes(ledger_bytes)
    proposals = root / "L5_apps/digest/state/proposals.jsonl"
    proposals.parent.mkdir(parents=True)
    # Omit trailing newline on last record to verify append inserts a separating newline without corrupting JSONL
    proposals.write_text(
        "{malformed historical line}\n"
        + json.dumps({"id": "p1", "ref": "learning-topic://legacy-topic", "learning_state": "proposed", "status": "pending", "revision": 2})
        + "\n"
        + json.dumps({"id": "unrelated-topic-dismissed", "topic_key": "other-topic-dismissed", "learning_state": "proposed", "status": "pending", "revision": 1})
    )
    audit = mod.cross_file_state_audit(root, vault_dir=vault)
    assert audit["drifted_topics"]
    assert audit["drifted_topics"][0]["proposal_ids"] == ["p1"]
    result = mod._default_reconcile_learning_drift(root, vault_dir=vault, drifted_topics=audit["drifted_topics"])
    assert any(item["ok"] for item in result)
    assert (vault / "topic-ledger.json").read_bytes() == ledger_bytes
    state = json.loads((root / "L5_apps/digest/state/learning-topics-state.json").read_text())
    assert state["topics"]["topic-dismissed"]["learning_state"] == "dismissed"
    parsed_lines = [json.loads(ln) for ln in proposals.read_text().splitlines() if ln.startswith("{") and "malformed" not in ln]
    proposal = [p for p in parsed_lines if p["id"] == "p1"][-1]
    unrelated = [p for p in parsed_lines if p["id"] == "unrelated-topic-dismissed"][-1]
    assert proposal["status"] == "dismissed"
    assert proposal["learning_state"] == "dismissed"
    assert proposal["exploration_authorized"] is False
    assert unrelated["status"] == "pending"
    assert unrelated["learning_state"] == "proposed"
    assert "{malformed historical line}" in proposals.read_text()
    second = mod.cross_file_state_audit(root, vault_dir=vault)
    assert not any(item["kind"] == "learning_topic_state_drift" for item in second["anomalies"])


def test_loop6a_normalize_rc0_stderr_error_blocks_merge(tmp_path: Path) -> None:
    mod = _load_self_heal_module()
    root = tmp_path / "aidata"
    root.mkdir()
    (root / "cli.py").write_text(
        "import pathlib, sys\n"
        "pathlib.Path('calls.log').open('a').write(' '.join(sys.argv[1:]) + '\\n')\n"
        "if sys.argv[1] == 'normalize': print('  [normalize] raven ERROR: adapter failed', file=sys.stderr)\n"
    )
    actions = mod._default_normalize_and_merge_healer(root, ["raven"], need_merge=True)
    assert actions[0]["ok"] is False
    assert actions[-1]["error"] == "normalize_failed_no_merge"
    assert not (root / "calls.log").read_text().endswith("merge\n") if (root / "calls.log").exists() else True


def test_loop6a_jev_low_probability_is_always_false() -> None:
    mod = _load_self_heal_module()
    collected = {"delta_count": 1, "severity": "high", "residual_anomalies": [{"kind": "x", "severity": "high"}]}
    result = mod.evaluate_jev_decision(
        collected,
        jev_fn=lambda **_: {"answers": {"actionable_probability": {"noul": 0.12}, "delivery_route": {"choice": "dual_zone_issue"}, "delivery_route_match": {"noul": 0.99}}},
    )
    assert result["actionable"] is False
    assert result["route"] == "ignore"


def test_loop6a_pipeline_unchanged_watermark_skips_jev_and_delivery(tmp_path: Path, monkeypatch) -> None:
    mod = _load_self_heal_module()
    state_file = tmp_path / "watermarks.json"
    state_file.write_text(json.dumps({mod.LOOP_ID: {"watermark": "loop-telemetry-aidata-self-heal:stable"}}))
    collected = {"has_delta": True, "watermark": "loop-telemetry-aidata-self-heal:stable", "healed_items": [], "residual_unhealable_items": [{"kind": "gap", "severity": "high"}]}
    monkeypatch.setattr(mod, "inspect_and_self_heal", lambda **_: collected)
    called = {"jev": 0, "delivery": 0}
    result = mod.run_loop_pipeline(state_path=state_file, jev_fn=lambda **_: called.__setitem__("jev", 1), runner=lambda *args, **kwargs: called.__setitem__("delivery", 1))
    assert result["status"] == "SKIPPED_NO_DELTA"
    assert called == {"jev": 0, "delivery": 0}


def test_loop6a_strict_verifier_rejects_path_cli_and_non_chinese_upper_zone() -> None:
    mod = _load_self_heal_module()
    private_path = "/" + "Users/private/path"
    text = "<!-- multica-cursor:loop-telemetry-aidata-self-heal-2026-11-19 -->\n\n**一句话结论**：检查\n\n- [ ] 1. python3 " + private_path + "\n\n" + mod._DETAILS_OPEN + "\n<pre>{}</pre>\n</details>\n"
    result = mod.verify_dual_zone_markdown(text)
    codes = {item["code"] for item in result["violations"]}
    assert {"human-zone-cli-command", "human-zone-path"} <= codes


def test_loop6a_layer2_routes_snapshot_recursion_fallback_and_dry_run(tmp_path: Path, monkeypatch) -> None:
    mod = _load_self_heal_module()
    monkeypatch.setattr(mod, "_load_optional_helper", lambda *_: None)
    state_file = tmp_path / "watermarks.json"

    def collected(route: str):
        return {
            "has_delta": True,
            "watermark": f"{mod.LOOP_ID}:evidence-{route}",
            "delta_count": 1,
            "severity": "high",
            "title": "巡检告警",
            "cursor": f"{mod.LOOP_ID}-2026-11-19",
            "dual_zone_markdown": mod.render_dual_zone_markdown(tldr="发现需要处理的异常", items=[{"what": "检查遥测链路", "why": "恢复稳定性"}], cursor=f"{mod.LOOP_ID}-2026-11-19", ai_payload={"kind": "bounded"}),
            "residual_unhealable_items": [{"kind": "coverage_gap", "severity": "high"}],
            "healed_items": [],
        }

    def issue_runner(args, **kwargs):
        calls.append(list(args))
        if args[:2] == ["issue", "list"]:
            return subprocess.CompletedProcess(args, 0, json.dumps({"issues": []}), "")
        if args[:2] == ["issue", "create"]:
            return subprocess.CompletedProcess(args, 0, "{}", "")
        return subprocess.CompletedProcess(args, 0, "{}", "")

    calls = []
    monkeypatch.setattr(mod, "inspect_and_self_heal", lambda **_: collected("dual_zone_issue"))
    dual = mod.run_loop_pipeline(state_path=state_file, server_url="https://example.invalid", workspace_id="workspace", owner_id="owner", jev_fn=lambda **_: {"answers": {"actionable_probability": {"noul": 0.9}, "delivery_route": {"choice": "dual_zone_issue"}, "delivery_route_match": {"noul": 0.9}}}, runner=issue_runner)
    assert dual["ok"] and dual["status"] == "ACTION_TAKEN"
    assert json.loads(state_file.read_text())[mod.LOOP_ID]["watermark"] == dual["watermark"]

    calls.clear()
    autopilot_state = tmp_path / "autopilot-watermarks.json"
    def autopilot_runner(args, **kwargs):
        calls.append(list(args))
        if args[:2] == ["autopilot", "list"]:
            return subprocess.CompletedProcess(args, 0, json.dumps({"autopilots": [{"id": "ap-1", "title": mod.AUTOPILOT_TITLE}]}), "")
        if args[:3] == ["autopilot", "trigger", "ap-1"]:
            return subprocess.CompletedProcess(args, 0, "{}", "")
        return subprocess.CompletedProcess(args, 0, "{}", "")

    monkeypatch.setattr(mod, "inspect_and_self_heal", lambda **_: collected("autopilot_trigger"))
    triggered = mod.run_loop_pipeline(state_path=autopilot_state, server_url="https://example.invalid", workspace_id="workspace", jev_fn=lambda **_: {"answers": {"actionable_probability": {"noul": 0.9}, "delivery_route": {"choice": "autopilot_trigger"}, "delivery_route_match": {"noul": 0.9}}}, runner=autopilot_runner)
    assert triggered["ok"]
    assert ["autopilot", "trigger", "ap-1", "--output", "json"] in calls
    saved_after_trigger = json.loads(autopilot_state.read_text())[mod.LOOP_ID]
    assert saved_after_trigger["watermark"] == ""
    assert saved_after_trigger["pending_autopilot_watermark"] == triggered["watermark"]
    snapshot = Path(triggered["delivery"]["snapshot"])
    assert snapshot.is_file() and snapshot.stat().st_mode & 0o777 == 0o600
    assert not any(call[:2] == ["autopilot", "update"] or call[:2] == ["autopilot", "create"] for call in calls)

    # Child run --from-autopilot sharing the SAME state_path must NOT be swallowed by watermark dedup:
    # it consumes pending_autopilot_watermark, materializes Dual-Zone issue, and commits final watermark.
    calls.clear()
    child = mod.run_loop_pipeline(state_path=autopilot_state, from_autopilot=True, server_url="https://example.invalid", workspace_id="workspace", owner_id="owner", jev_fn=lambda **_: {"answers": {"actionable_probability": {"noul": 0.9}, "delivery_route": {"choice": "autopilot_trigger"}, "delivery_route_match": {"noul": 0.9}}}, runner=issue_runner)
    assert child["ok"] and child["status"] == "ACTION_TAKEN" and child["route"] == "dual_zone_issue"
    assert any(call[:2] == ["issue", "create"] for call in calls)
    saved_after_child = json.loads(autopilot_state.read_text())[mod.LOOP_ID]
    assert saved_after_child["watermark"] == child["watermark"]
    assert saved_after_child["pending_autopilot_watermark"] == ""
    assert mod.run_loop_pipeline(state_path=autopilot_state, from_autopilot=True, server_url="https://example.invalid", workspace_id="workspace", owner_id="owner", jev_fn=lambda **_: {"answers": {"actionable_probability": {"noul": 0.9}, "delivery_route": {"choice": "autopilot_trigger"}, "delivery_route_match": {"noul": 0.9}}}, runner=issue_runner)["status"] == "SKIPPED_NO_DELTA"

    calls.clear()
    monkeypatch.setattr(mod, "inspect_and_self_heal", lambda **_: collected("autopilot_trigger"))
    guarded = mod.run_loop_pipeline(state_path=tmp_path / "guarded.json", from_autopilot=True, server_url="https://example.invalid", workspace_id="workspace", owner_id="owner", jev_fn=lambda **_: {"answers": {"actionable_probability": {"noul": 0.9}, "delivery_route": {"choice": "autopilot_trigger"}, "delivery_route_match": {"noul": 0.9}}}, runner=issue_runner)
    assert guarded["ok"] and guarded["route"] == "dual_zone_issue"
    assert not any(call[:2] == ["autopilot", "trigger"] for call in calls)

    calls.clear()
    monkeypatch.setattr(mod, "inspect_and_self_heal", lambda **_: collected("autopilot_trigger"))
    fallback = mod.run_loop_pipeline(state_path=tmp_path / "fallback.json", server_url="https://example.invalid", workspace_id="workspace", owner_id="owner", jev_fn=lambda **_: {"answers": {"actionable_probability": {"noul": 0.9}, "delivery_route": {"choice": "autopilot_trigger"}, "delivery_route_match": {"noul": 0.9}}}, runner=lambda args, **kwargs: subprocess.CompletedProcess(args, 0, json.dumps({"autopilots": []}) if args[:2] == ["autopilot", "list"] else json.dumps({"issues": []}) if args[:2] == ["issue", "list"] else "{}", ""))
    assert fallback["ok"] and fallback["route"] == "dual_zone_issue"

    def failed_runner(args, **kwargs):
        return subprocess.CompletedProcess(args, 1, "", "failed")

    failed = mod.run_loop_pipeline(state_path=tmp_path / "failed.json", server_url="https://example.invalid", workspace_id="workspace", owner_id="owner", jev_fn=lambda **_: {"answers": {"actionable_probability": {"noul": 0.9}, "delivery_route": {"choice": "dual_zone_issue"}, "delivery_route_match": {"noul": 0.9}}}, runner=failed_runner)
    assert failed["ok"] is False and failed["status"] == "DELIVERY_FAILED"
    assert not (tmp_path / "failed.json").exists()

    dry_state = tmp_path / "dry.json"
    snapshot_mtime = snapshot.stat().st_mtime_ns
    dry = mod.run_loop_pipeline(state_path=dry_state, dry_run=True, server_url="https://example.invalid", workspace_id="workspace", owner_id="owner", jev_fn=lambda **_: {"answers": {"actionable_probability": {"noul": 0.9}, "delivery_route": {"choice": "dual_zone_issue"}, "delivery_route_match": {"noul": 0.9}}}, runner=failed_runner)
    assert dry["ok"] and not dry_state.exists()
    assert snapshot.stat().st_mtime_ns == snapshot_mtime


def test_loop6a_sqlite_daily_cost_days_reads_stored_generated_cst_day(tmp_path: Path) -> None:
    import sqlite3

    mod = _load_self_heal_module()
    warehouse_db = tmp_path / "warehouse.db"
    with sqlite3.connect(warehouse_db) as conn:
        conn.execute(
            """
            CREATE TABLE fact_request (
                request_id TEXT PRIMARY KEY,
                ts INTEGER NOT NULL,
                cost_usd REAL,
                cst_day TEXT GENERATED ALWAYS AS (
                    strftime('%Y-%m-%d', ts / 1000, 'unixepoch', '+8 hours')
                ) STORED
            )
            """
        )
        conn.execute("INSERT INTO fact_request (request_id, ts, cost_usd) VALUES ('r1', 1794931200000, 0.05)")
        conn.execute("INSERT INTO fact_request (request_id, ts, cost_usd) VALUES ('r2', 1795017600000, 0.12)")
    assert mod._sqlite_daily_cost_days(warehouse_db) == 2


def test_loop6a_gtt_receipt_canonical_pk_aligns_case_insensitive_machine_id(tmp_path: Path) -> None:
    import sqlite3

    mod = _load_self_heal_module()
    root = tmp_path / "aidata"
    raw_dir = root / "L1_collect" / "raw" / "gtt_receipt"
    raw_dir.mkdir(parents=True)
    (root / "state.json").write_text(json.dumps({"gtt_receipt": {"macmini:goal-a/receipts/TK1-r1.md": "digest-1"}}))
    (raw_dir / "2026-10-29.jsonl").write_text(
        json.dumps({"machine_id": "MacMini", "goal_id": "goal-a", "rel_path": "goal-a/receipts/TK1-r1.md", "record_type": "receipt", "content": "old"}) + "\n",
        encoding="utf-8",
    )
    (raw_dir / "2026-11-20.jsonl").write_text(
        json.dumps({"machine_id": "macmini", "goal_id": "goal-a", "rel_path": "goal-a/receipts/TK1-r1.md", "record_type": "receipt", "content": "new"}) + "\n",
        encoding="utf-8",
    )
    clean_db = root / "L2_normalize" / "clean" / "gtt_receipt.db"
    clean_db.parent.mkdir(parents=True)
    with sqlite3.connect(clean_db) as conn:
        conn.execute("CREATE TABLE task_run (receipt_uid TEXT PRIMARY KEY)")
        conn.execute("INSERT INTO task_run VALUES ('macmini:goal-a/receipts/TK1-r1.md')")
    warehouse_db = root / "L3_merge" / "warehouse.db"
    warehouse_db.parent.mkdir(parents=True)
    with sqlite3.connect(warehouse_db) as conn:
        conn.execute("CREATE TABLE fact_gtt_task_run (receipt_uid TEXT PRIMARY KEY)")
        conn.execute("INSERT INTO fact_gtt_task_run VALUES ('macmini:goal-a/receipts/TK1-r1.md')")

    raw_audit = mod.watermark_and_shard_audit(root, core_sources=("gtt_receipt",))
    assert raw_audit["sources"]["gtt_receipt"]["unique_pk_count"] == 1
    assert raw_audit["sources"]["gtt_receipt"]["duplicate_pk_count"] == 1
    assert raw_audit["sources"]["gtt_receipt"]["duplicate_shards"] == ["2026-10-29.jsonl", "2026-11-20.jsonl"]
    wh_audit = mod.zero_table_and_warehouse_audit(root, raw_audit=raw_audit, core_sources=("gtt_receipt",))
    assert wh_audit["ok"] is True
    assert wh_audit["tables"]["gtt_receipt"]["clean_lagging"] is False


def test_loop6a_deduplicates_cross_shard_pks_preserves_aux_lines_and_skips_no_delta(tmp_path: Path) -> None:
    import sqlite3
    from datetime import datetime

    mod, root, shared, vault = _telemetry_fixture(tmp_path)
    raven_raw = root / "L1_collect" / "raw" / "raven"
    claude_raw = root / "L1_collect" / "raw" / "claude_jsonl"
    claude_raw.mkdir(parents=True, exist_ok=True)
    state = json.loads((root / "state.json").read_text(encoding="utf-8"))
    state["claude_jsonl"] = {"~/session.jsonl": 128}
    (root / "state.json").write_text(json.dumps(state), encoding="utf-8")

    # Cross-shard duplicates across 2026-10-21.jsonl and 2026-11-13.jsonl
    (raven_raw / "2026-10-21.jsonl").write_text(
        json.dumps({"id": "request-1", "timestamp": 1795010000000, "model": "old-model"}) + "\n"
        + json.dumps({"id": "request-keep-old", "timestamp": 1795000000000, "model": "m"}) + "\n",
        encoding="utf-8",
    )
    (raven_raw / "2026-11-13.jsonl").write_text(
        json.dumps({"id": "request-1", "timestamp": 1795020000000, "model": "new-model"}) + "\n",
        encoding="utf-8",
    )
    if (raven_raw / "2026-11-19.jsonl").exists():
        (raven_raw / "2026-11-19.jsonl").unlink()

    (claude_raw / "2026-10-21.jsonl").write_text(
        json.dumps({"uuid": "turn-dup", "timestamp": "2026-10-21T01:00:00Z", "stop_reason": None}) + "\n"
        + json.dumps({"_kind": "reference_hit", "hit_uid": "hit-1", "turn_uuid": "turn-dup", "skill": "team-lead", "timestamp": "2026-10-21T01:00:00Z"}) + "\n",
        encoding="utf-8",
    )
    (claude_raw / "2026-11-13.jsonl").write_text(
        json.dumps({"uuid": "turn-dup", "timestamp": "2026-11-13T01:00:00Z", "stop_reason": "end_turn"}) + "\n"
        + json.dumps({"_kind": "script_call", "call_uid": "call-1", "turn_uuid": "turn-dup", "skill": "team-lead", "timestamp": "2026-11-13T01:00:00Z"}) + "\n",
        encoding="utf-8",
    )

    def build_clean_and_warehouse(aidata_home: Path, sources, *, need_merge: bool):
        assert set(sources) >= {"raven", "claude_jsonl"}
        assert need_merge is True
        clean = aidata_home / "L2_normalize" / "clean"
        clean.mkdir(parents=True, exist_ok=True)
        with sqlite3.connect(clean / "raven.db") as conn:
            conn.execute("CREATE TABLE req (request_id TEXT PRIMARY KEY, ts INTEGER, cost_usd REAL)")
            conn.execute("INSERT INTO req VALUES ('request-1', 1795020000000, 0.1)")
            conn.execute("INSERT INTO req VALUES ('request-keep-old', 1795000000000, 0.1)")
        with sqlite3.connect(clean / "claude_jsonl.db") as conn:
            conn.execute("CREATE TABLE turn (turn_uuid TEXT PRIMARY KEY, ts TEXT)")
            conn.execute("INSERT INTO turn VALUES ('turn-dup', '2026-11-13T01:00:00Z')")
        wh = aidata_home / "L3_merge" / "warehouse.db"
        wh.parent.mkdir(parents=True, exist_ok=True)
        with sqlite3.connect(wh) as conn:
            conn.execute(
                """
                CREATE TABLE fact_request (
                    request_id TEXT PRIMARY KEY,
                    ts INTEGER NOT NULL,
                    cst_day TEXT GENERATED ALWAYS AS (strftime('%Y-%m-%d', ts / 1000, 'unixepoch', '+8 hours')) STORED
                )
                """
            )
            conn.execute("INSERT INTO fact_request (request_id, ts) VALUES ('request-1', 1795020000000)")
            conn.execute("INSERT INTO fact_request (request_id, ts) VALUES ('request-keep-old', 1795000000000)")
            conn.execute("CREATE TABLE fact_turn (turn_uuid TEXT PRIMARY KEY, ts TEXT)")
            conn.execute("INSERT INTO fact_turn VALUES ('turn-dup', '2026-11-13T01:00:00Z')")
        return [
            {"action": "normalize_source", "source": "raven", "ok": True},
            {"action": "normalize_source", "source": "claude_jsonl", "ok": True},
            {"action": "merge_warehouse", "ok": True},
        ]

    now = datetime(2026, 11, 14, 4, tzinfo=timezone.utc)  # noqa: UP017 - Python 3.9 gate
    precheck = mod.inspect_and_self_heal(
        aidata_home=root,
        shared_telemetry_dir=shared,
        vault_dir=vault,
        core_sources=("raven", "claude_jsonl"),
        now=now,
        auto_heal=False,
    )
    dup_anomalies = [a for a in precheck["audits"]["watermark_and_shard_audit"]["anomalies"] if a["kind"] == "cross_shard_duplicate_pk"]
    assert len(dup_anomalies) == 2
    assert all(a["healable"] is True for a in dup_anomalies)

    called = {"jev": 0, "delivery": 0}
    pipeline = mod.run_loop_pipeline(
        aidata_home=root,
        shared_telemetry_dir=shared,
        vault_dir=vault,
        state_path=tmp_path / "watermarks.json",
        now=now,
        force=True,
        core_sources=("raven", "claude_jsonl"),
        normalize_merge_healer=build_clean_and_warehouse,
        jev_fn=lambda **_: called.__setitem__("jev", 1),
        runner=lambda *args, **kwargs: called.__setitem__("delivery", 1),
    )
    assert pipeline["ok"] is True
    assert pipeline["status"] == "SKIPPED_NO_DELTA"
    assert pipeline["has_delta"] is False
    assert pipeline["delta_count"] == 0
    assert pipeline["healed_count"] >= 5
    assert called == {"jev": 0, "delivery": 0}

    healed = mod.inspect_and_self_heal(
        aidata_home=root,
        shared_telemetry_dir=shared,
        vault_dir=vault,
        core_sources=("raven", "claude_jsonl"),
        now=now,
        normalize_merge_healer=build_clean_and_warehouse,
    )
    assert healed["residual_anomalies"] == []
    assert healed["delta_count"] == 0
    assert healed["has_delta"] is False
    assert healed["status"] == "SKIPPED_NO_DELTA"

    # Verify Last-Write-Wins kept newer record and preserved auxiliary reference_hit / script_call lines
    raven_old = [json.loads(line) for line in (raven_raw / "2026-10-21.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()]
    raven_new = [json.loads(line) for line in (raven_raw / "2026-11-13.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()]
    assert [r["id"] for r in raven_old] == ["request-keep-old"]
    assert len(raven_new) == 1 and raven_new[0]["id"] == "request-1" and raven_new[0]["model"] == "new-model"

    claude_old = [json.loads(line) for line in (claude_raw / "2026-10-21.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()]
    claude_new = [json.loads(line) for line in (claude_raw / "2026-11-13.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()]
    assert len(claude_old) == 1 and claude_old[0]["_kind"] == "reference_hit"
    assert len(claude_new) == 2
    assert any(r.get("uuid") == "turn-dup" and r.get("stop_reason") == "end_turn" for r in claude_new)
    assert any(r.get("_kind") == "script_call" for r in claude_new)


def test_loop6a_concrete_non_boilerplate_residual_alerts_pass_dual_zone_verification(tmp_path: Path) -> None:
    from datetime import datetime

    mod, root, shared, vault = _telemetry_fixture(tmp_path)
    raven_raw = root / "L1_collect" / "raw" / "raven"
    (raven_raw / "2026-10-21.jsonl").write_text(
        json.dumps({"id": "request-1", "timestamp": 1795010000000}) + "\n",
        encoding="utf-8",
    )
    (raven_raw / "2026-11-19.jsonl").write_text(
        json.dumps({"id": "request-1", "timestamp": 1795020000000}) + "\n",
        encoding="utf-8",
    )
    # Run with auto_heal=False so anomalies stay residual, plus inject duplicate kind for dedup verification
    result = mod.inspect_and_self_heal(
        aidata_home=root,
        shared_telemetry_dir=shared,
        vault_dir=vault,
        core_sources=("raven",),
        now=datetime(2026, 11, 25, 12, tzinfo=timezone.utc),  # noqa: UP017 - >48h stale on 2026-11-19.jsonl
        auto_heal=False,
    )
    assert result["status"] == "RESIDUAL_ANOMALIES_FOUND"
    assert result["dual_zone_verification"]["ok"] is True, result["dual_zone_verification"]
    md = result["dual_zone_markdown"]
    assert "检查网关请求异常" not in md
    assert "核对数仓或消费端状态" not in md
    assert "raven" in md
    assert "fact_request" in md or "clean/raven.db::req" in md
    assert "2026-10-21.jsonl" in md or "2026-11-19.jsonl" in md
    # Verify grouping deduplicates identical (source, kind) in BOTH action items and summary, plus L3 shard retention (SPEC-4)
    sample_dups = [
        {"source": "gtt_receipt", "kind": "l2_clean_lagging_table", "table": "clean/gtt_receipt.db::task_run", "shards": ["2026-11-20.jsonl"], "clean_rows": 1565, "expected_rows": 2014, "missing_rows": 449},
        {"source": "gtt_receipt", "kind": "l2_clean_lagging_table", "table": "clean/gtt_receipt.db::task_run", "shards": ["2026-11-20.jsonl"], "clean_rows": 1565, "expected_rows": 2014, "missing_rows": 449},
        {"source": "gtt_receipt", "kind": "l3_warehouse_zero_or_lagging_table", "table": "fact_gtt_task_run", "shards": ["2026-11-20.jsonl"], "fact_rows": 1553, "expected_rows": 1565, "missing_rows": 12},
    ]
    duped_items = mod._build_human_action_items(sample_dups)
    duped_summary = mod._build_residual_summary(sample_dups, healed_count=1)
    assert len(duped_items) == 2
    assert "clean/gtt_receipt.db::task_run" in duped_items[0]["what"]
    assert "1,565/2,014" in duped_items[0]["what"]
    assert "2026-11-20.jsonl" in duped_items[0]["what"]
    assert "449" in duped_items[0]["why"]
    assert "warehouse.db::fact_gtt_task_run" in duped_items[1]["what"]
    assert "1,553/1,565" in duped_items[1]["what"]
    assert "2026-11-20.jsonl" in duped_items[1]["what"]
    assert "12" in duped_items[1]["why"]
    assert "剩余 2 项硬故障待处理" in duped_summary
    assert "2026-11-20.jsonl" in duped_summary
    assert "449" in duped_summary
    assert "12" in duped_summary


def test_loop6a_lock_coordinated_compaction_and_redaction_edge_cases(tmp_path: Path, monkeypatch) -> None:
    import threading

    import rawio

    mod = _load_self_heal_module()
    root = tmp_path / "aidata"
    raw_dir = root / "L1_collect" / "raw" / "raven"
    raw_dir.mkdir(parents=True)
    monkeypatch.setattr(rawio, "raw_source_dir", lambda source: root / "L1_collect" / "raw" / source)

    (raw_dir / "2026-10-21.jsonl").write_text(
        json.dumps({"id": "dup-1", "timestamp": 1795010000000, "v": 1}) + "\n",
        encoding="utf-8",
    )
    (raw_dir / "2026-11-13.jsonl").write_text(
        json.dumps({"id": "dup-1", "timestamp": 1795020000000, "v": 2}) + "\n",
        encoding="utf-8",
    )

    # Interleaving check: start compaction holding .source.lock, concurrently invoke write_raw,
    # and assert both the Last-Write-Wins winner AND the newly appended record survive intact.
    append_done = threading.Event()
    errors: list[Exception] = []

    def concurrent_writer() -> None:
        try:
            rawio.write_raw("raven", [{"id": "new-live-append", "timestamp": 1795030000000, "v": 3}], shard_date="2026-11-13")
        except Exception as exc:  # noqa: BLE001
            errors.append(exc)
        finally:
            append_done.set()

    with mod._raw_source_lock(raw_dir, timeout=5.0):
        worker = threading.Thread(target=concurrent_writer)
        worker.start()
        assert not append_done.wait(timeout=0.05)
    # Lock released: now run deduplicator and wait for writer
    dedup_res = mod._default_deduplicate_raw_shards(root, ["raven"])
    worker.join(timeout=5.0)
    assert not errors
    assert dedup_res[0]["ok"] is True
    all_ids = {
        json.loads(line)["id"]
        for shard in sorted(raw_dir.glob("*.jsonl"))
        for line in shard.read_text(encoding="utf-8").splitlines()
        if line.strip()
    }
    assert all_ids == {"dup-1", "new-live-append"}

    # Damaged older shard attribution (SPEC-2): corrupt 2026-10-21.jsonl alongside healthy 2026-11-19.jsonl
    (raw_dir / "2026-10-21.jsonl").write_text("{corrupt-json-line\n", encoding="utf-8")
    (raw_dir / "2026-11-19.jsonl").write_text(json.dumps({"id": "ok-1", "timestamp": 1795020000000}) + "\n", encoding="utf-8")
    (root / "state.json").write_text(json.dumps({"raven": 1795020000000}), encoding="utf-8")
    audit = mod.watermark_and_shard_audit(root, core_sources=("raven",))
    dmg = [a for a in audit["anomalies"] if a["kind"] == "raw_coverage_incomplete"]
    assert len(dmg) == 1
    assert dmg[0]["shards"] == ["2026-10-21.jsonl"]
    assert "2026-10-21.jsonl" in dmg[0]["detail"]
    assert "2026-11-19.jsonl" not in dmg[0]["detail"]

    # Privacy account redaction including space-containing and Unicode/CJK home paths (STD-2) + 7-digit decimal count preservation vs hex SHA scrubbing (SPEC-3)
    synthetic_path = "/" + "Users/example-operator/private/warehouse.db"
    unicode_unix_path = "/" + "Users/Example测试/私有目录/state.json"
    unicode_win_path = "C:\\Users\\Win测试账号\\私有目录\\state.json"
    quoted_unix_space = "'/" + "Users/Jane Operator/Library/Application Support/secret.db'"
    quoted_win_space = '"C:\\Users\\Example Operator\\private\\state.json"'
    unquoted_win_space = "C:\\Users\\Win Space User\\secret\\state.json"
    items = mod._build_human_action_items(
        [
            {
                "source": "raven",
                "kind": "cross_shard_duplicate_pk",
                "table": "fact_request",
                "shards": ["2026-10-21.jsonl"],
                "duplicate_count": 1000000,
                "detail": f"路径 {synthetic_path} 与 {unicode_unix_path} 与 {unicode_win_path} 与 {quoted_unix_space} 与 {quoted_win_space} 与 {unquoted_win_space} 提交 a1b2c3d4e5f60",
            }
        ]
    )
    rendered = mod.render_dual_zone_markdown(
        tldr=f"测试 {synthetic_path} 与 {unicode_unix_path} 与 {unicode_win_path} 与 {quoted_unix_space} 与 {quoted_win_space} 与 {unquoted_win_space} 快照 a1b2c3d4e5f60 计数 1,000,000 条",
        items=items,
        cursor="loop-telemetry-aidata-self-heal-2026-11-20",
        ai_payload={"ok": False},
    )
    upper = rendered.split(mod._DETAILS_OPEN, 1)[0]
    for forbidden_token in ("example-operator", "Example测试", "Win测试账号", "私有目录", "Jane", "Example", "Operator", "Win Space User", "Application Support", "secret.db", "private", "a1b2c3d4e5f60"):
        assert forbidden_token not in upper
    assert "1,000,000" in upper
    assert mod.verify_dual_zone_markdown(rendered)["ok"] is True

    # Byte-exact preservation of retained invalid-UTF-8 auxiliary lines during compaction (STD-3)
    claude_raw = root / "L1_collect" / "raw" / "claude_jsonl"
    claude_raw.mkdir(parents=True, exist_ok=True)
    raw_aux_invalid_bytes = b'{"_kind":"reference_hit","hit_uid":"h1","raw_blob":"\xff\xfe"}\n'
    (claude_raw / "2026-10-21.jsonl").write_bytes(
        (json.dumps({"uuid": "u-dup", "timestamp": "2026-10-21T00:00:00Z"}) + "\n").encode("utf-8")
        + raw_aux_invalid_bytes
    )
    (claude_raw / "2026-11-13.jsonl").write_bytes(
        (json.dumps({"uuid": "u-dup", "timestamp": "2026-11-13T00:00:00Z"}) + "\n").encode("utf-8")
    )
    compact_res = mod._default_deduplicate_raw_shards(root, ["claude_jsonl"])
    assert compact_res[0]["ok"] is True
    assert compact_res[0]["removed_duplicates"] == 1
    assert (claude_raw / "2026-10-21.jsonl").read_bytes() == raw_aux_invalid_bytes
    claude_audit = mod.watermark_and_shard_audit(root, core_sources=("claude_jsonl",))
    claude_cov = [a for a in claude_audit["anomalies"] if a["kind"] == "raw_coverage_incomplete"]
    assert len(claude_cov) == 1 and claude_cov[0]["shards"] == ["2026-10-21.jsonl"]


