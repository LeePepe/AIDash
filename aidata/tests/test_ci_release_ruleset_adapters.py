from pathlib import Path

import pytest
from adapters import github_ci, github_ruleset, release_tf


class _CompletedProcess:
    returncode = 0
    stdout = "{}"


@pytest.mark.unit
@pytest.mark.parametrize(
    ("repo", "expected"),
    [
        ("owner/repo", ["gh", "api", "repos/owner/repo/actions/runs?per_page=100"]),
        (
            "msft.ghe.com/org/repo",
            [
                "gh",
                "api",
                "--hostname",
                "msft.ghe.com",
                "repos/org/repo/actions/runs?per_page=100",
            ],
        ),
    ],
)
def test_github_ci_api_routes_github_and_ghe_repositories(monkeypatch, repo, expected):
    calls = []
    monkeypatch.setattr(github_ci.shutil, "which", lambda _name: "/usr/bin/gh")
    monkeypatch.setattr(
        github_ci.subprocess,
        "run",
        lambda args, **_kwargs: (calls.append(args) or _CompletedProcess()),
    )

    assert github_ci._gh_api(repo, "actions/runs?per_page=100") == {}
    assert calls == [expected]


@pytest.mark.unit
def test_github_ci_collect_degrades_to_zero_without_repositories(monkeypatch):
    monkeypatch.setattr(github_ci, "GITHUB_CI_REPOS", ())
    monkeypatch.setattr(
        github_ci,
        "_evidence_runs",
        lambda: pytest.fail("empty config must not load evidence"),
    )
    monkeypatch.setattr(
        github_ci,
        "write_raw_snapshot",
        lambda *_args, **_kwargs: pytest.fail("empty config must not write a snapshot"),
    )

    assert github_ci.collect() == 0


@pytest.mark.unit
def test_github_ci_collect_reuses_completed_cached_jobs_without_refetching(monkeypatch):
    monkeypatch.setattr(github_ci, "GITHUB_CI_REPOS", ("LeePepe/AIDash",))
    monkeypatch.setattr(github_ci, "_evidence_runs", list)
    cached_raw = [
        {
            "record_type": "workflow_run",
            "run_id": 101,
            "repo_key": "LeePepe/AIDash",
            "workflow_name": "CI",
            "workflow_category": "ci_build",
            "status": "completed",
            "conclusion": "success",
            "created_at": "2026-12-04T00:00:00Z",
            "updated_at": "2026-12-04T00:05:00Z",
        },
        {
            "record_type": "job_run",
            "job_id": 1001,
            "run_id": 101,
            "repo_key": "LeePepe/AIDash",
            "job_name": "build + test",
            "status": "completed",
            "conclusion": "success",
        },
    ]
    monkeypatch.setattr(github_ci, "read_raw", lambda _source: cached_raw)

    api_calls: list[tuple[str, str]] = []

    def fake_gh_api(repo: str, suffix: str):
        api_calls.append((repo, suffix))
        if suffix == "actions/runs?per_page=100":
            return {
                "workflow_runs": [
                    {
                        "id": 101,
                        "name": "CI",
                        "event": "push",
                        "head_branch": "main",
                        "head_sha": "sha101",
                        "status": "completed",
                        "conclusion": "success",
                        "created_at": "2026-12-04T00:00:00Z",
                        "updated_at": "2026-12-04T00:05:00Z",
                    },
                    {
                        "id": 102,
                        "name": "CI",
                        "event": "pull_request",
                        "head_branch": "feat/x",
                        "head_sha": "sha102",
                        "status": "completed",
                        "conclusion": "failure",
                        "created_at": "2026-12-05T00:00:00Z",
                        "updated_at": "2026-12-05T00:03:00Z",
                    },
                ]
            }
        if suffix == "actions/runs/102/jobs?per_page=100":
            return {
                "jobs": [
                    {
                        "id": 1002,
                        "name": "pytest",
                        "status": "completed",
                        "conclusion": "failure",
                        "labels": ["ubuntu-latest"],
                        "steps": [{"name": "Run pytest", "conclusion": "failure"}],
                    }
                ]
            }
        pytest.fail(f"Unexpected _gh_api call: {(repo, suffix)}")

    monkeypatch.setattr(github_ci, "_gh_api", fake_gh_api)
    written: list[dict] = []
    monkeypatch.setattr(
        github_ci,
        "write_raw_snapshot",
        lambda _source, records: written.extend(records) or len(records),
    )

    assert github_ci.collect() == 4
    assert api_calls == [
        ("LeePepe/AIDash", "actions/runs?per_page=100"),
        ("LeePepe/AIDash", "actions/runs/102/jobs?per_page=100"),
    ]
    job_ids = [r["job_id"] for r in written if r["record_type"] == "job_run"]
    assert job_ids == [1001, 1002]


@pytest.mark.unit
def test_github_ci_collect_enforces_per_repo_job_cap_and_budget_preserving_prior_runs(
    monkeypatch,
):
    monkeypatch.setattr(
        github_ci,
        "GITHUB_CI_REPOS",
        ("LeePepe/RepoA", "LeePepe/RepoB"),
    )
    monkeypatch.setattr(github_ci, "_MAX_NEW_JOB_FETCHES_PER_REPO", 1)
    monkeypatch.setattr(github_ci, "_COLLECT_BUDGET_SECONDS", 10.0)
    monkeypatch.setattr(github_ci, "_evidence_runs", list)

    cached_raw = [
        {
            "record_type": "workflow_run",
            "run_id": 999,
            "repo_key": "LeePepe/RepoB",
            "workflow_name": "CI",
            "workflow_category": "ci_build",
            "status": "completed",
            "conclusion": "success",
            "created_at": "2026-12-03T00:00:00Z",
            "updated_at": "2026-12-03T00:05:00Z",
        },
        {
            "record_type": "job_run",
            "job_id": 9991,
            "run_id": 999,
            "repo_key": "LeePepe/RepoB",
            "job_name": "cached-repo-b-job",
            "status": "completed",
            "conclusion": "success",
        },
    ]
    monkeypatch.setattr(github_ci, "read_raw", lambda _source: cached_raw)

    clock = {"now": 100.0}
    monkeypatch.setattr(github_ci.time, "monotonic", lambda: clock["now"])

    api_calls: list[tuple[str, str]] = []

    def fake_gh_api(repo: str, suffix: str):
        api_calls.append((repo, suffix))
        if repo == "LeePepe/RepoA" and suffix == "actions/runs?per_page=100":
            return {
                "workflow_runs": [
                    {
                        "id": 201,
                        "name": "CI",
                        "status": "completed",
                        "conclusion": "success",
                        "created_at": "2026-12-05T01:00:00Z",
                        "updated_at": "2026-12-05T01:02:00Z",
                    },
                    {
                        "id": 202,
                        "name": "CI",
                        "status": "completed",
                        "conclusion": "success",
                        "created_at": "2026-12-05T00:00:00Z",
                        "updated_at": "2026-12-05T00:02:00Z",
                    },
                ]
            }
        if repo == "LeePepe/RepoB" and suffix == "actions/runs?per_page=100":
            return {
                "workflow_runs": [
                    {
                        "id": 199,
                        "name": "CI",
                        "status": "completed",
                        "conclusion": "success",
                        "created_at": "2026-12-05T00:30:00Z",
                        "updated_at": "2026-12-05T00:32:00Z",
                    },
                ]
            }
        if repo == "LeePepe/RepoA" and suffix == "actions/runs/202/jobs?per_page=100":
            clock["now"] = 115.0  # exceed deadline after first job fetch in Pass 2
            return {
                "jobs": [
                    {
                        "id": 2011,
                        "name": "repo-a-job",
                        "status": "completed",
                        "conclusion": "success",
                    }
                ]
            }
        pytest.fail(f"Unexpected _gh_api call beyond cap/budget: {(repo, suffix)}")

    monkeypatch.setattr(github_ci, "_gh_api", fake_gh_api)
    written: list[dict] = []
    monkeypatch.setattr(
        github_ci,
        "write_raw_snapshot",
        lambda _source, records: written.extend(records) or len(records),
    )

    assert github_ci.collect() == 6
    assert api_calls == [
        ("LeePepe/RepoA", "actions/runs?per_page=100"),
        ("LeePepe/RepoB", "actions/runs?per_page=100"),
        ("LeePepe/RepoA", "actions/runs/202/jobs?per_page=100"),
    ]
    run_ids = [r["run_id"] for r in written if r["record_type"] == "workflow_run"]
    job_ids = [r["job_id"] for r in written if r["record_type"] == "job_run"]
    assert run_ids == [201, 202, 199, 999]
    assert job_ids == [2011, 9991]


@pytest.mark.unit
def test_github_ruleset_api_routes_ghe_repository(monkeypatch):
    calls = []
    monkeypatch.setattr(github_ruleset.shutil, "which", lambda _name: "/usr/bin/gh")
    monkeypatch.setattr(
        github_ruleset.subprocess,
        "run",
        lambda args, **_kwargs: (calls.append(args) or _CompletedProcess()),
    )

    assert github_ruleset._gh_rules("msft.ghe.com/org/repo") == {}
    assert calls == [[
        "gh",
        "api",
        "--hostname",
        "msft.ghe.com",
        "repos/org/repo/rules/branches/main",
    ]]


@pytest.mark.unit
def test_github_ruleset_collect_degrades_to_zero_without_repositories(monkeypatch):
    monkeypatch.setattr(github_ruleset, "GITHUB_CI_REPOS", ())
    monkeypatch.setattr(
        github_ruleset,
        "write_raw_snapshot",
        lambda *_args, **_kwargs: pytest.fail("empty config must not write a snapshot"),
    )

    assert github_ruleset.collect() == 0


@pytest.mark.unit
def test_github_ruleset_collect_skips_invalid_repository_entries(monkeypatch):
    monkeypatch.setattr(
        github_ruleset,
        "GITHUB_CI_REPOS",
        ("owner/repo/extra/segment",),
    )
    monkeypatch.setattr(
        github_ruleset,
        "write_raw_snapshot",
        lambda *_args, **_kwargs: pytest.fail("invalid config must be skipped"),
    )

    assert github_ruleset.collect() == 0


@pytest.mark.unit
def test_ruleset_repo_path_uses_local_scan_roots_and_last_segment(tmp_path, monkeypatch):
    root = tmp_path / "repo"
    repo_path = root / "repo"
    (repo_path / ".git").mkdir(parents=True)
    monkeypatch.setattr(github_ruleset, "HOME", tmp_path / "home")
    monkeypatch.setattr(github_ruleset, "LOCAL_GIT_SCAN_ROOTS", (root,))

    assert github_ruleset._repo_path("msft.ghe.com/org/repo") == repo_path
    assert github_ruleset._repo_path("msft.ghe.com/org/other") is None


@pytest.mark.unit
def test_github_ci_normalize_separates_run_and_job(monkeypatch):
    raw = [
        {
            "record_type": "workflow_run",
            "run_id": 7,
            "repo_key": "LeePepe/AIDash",
            "workflow_name": "CI",
            "workflow_category": "ci_build",
            "head_sha": "abc",
            "status": "completed",
            "conclusion": "failure",
            "created_at": "2026-10-28T00:00:00Z",
        },
        {
            "record_type": "job_run",
            "job_id": 8,
            "run_id": 7,
            "repo_key": "LeePepe/AIDash",
            "job_name": "tests",
            "status": "completed",
            "conclusion": "failure",
            "failure_category": "build_or_test_failure",
        },
    ]
    monkeypatch.setattr(github_ci, "read_raw", lambda _source: raw)
    captured = {}

    def capture(source, table, ddl, rows, columns):
        captured[table] = (rows, columns)
        return len(rows)

    monkeypatch.setattr(github_ci, "write_clean", capture)
    assert github_ci.normalize() == 2
    assert captured["workflow_run"][0][0]["run_id"] == 7
    assert captured["job_run"][0][0]["job_id"] == 8


@pytest.mark.unit
def test_ruleset_normalize_keeps_repo_and_gate_grains(monkeypatch):
    raw = [
        {"repo_key": "LeePepe/AIDash", "repo_name": "AIDash"},
        {"workflow_gate_key": "LeePepe/AIDash:ci.yml", "repo_key": "LeePepe/AIDash",
         "workflow_file": "ci.yml"},
    ]
    monkeypatch.setattr(github_ruleset, "read_raw", lambda _source: raw)
    captured = {}
    def capture(source, table, ddl, rows, columns):
        captured[table] = rows
        return len(rows)

    monkeypatch.setattr(github_ruleset, "write_clean", capture)
    assert github_ruleset.normalize() == 2
    assert len(captured["repo"]) == 1
    assert len(captured["workflow_gate"]) == 1


@pytest.mark.unit
def test_release_normalize_deduplicates_delivery_uid(monkeypatch):
    raw = [
        {"delivery_uid": "repo:1", "repo_key": "LeePepe/VitalStride",
         "workflow_name": "TestFlight", "head_sha": "a",
         "delivery_outcome": "noop_skipped", "started_at": "2026-01-01"},
        {"delivery_uid": "repo:1", "repo_key": "LeePepe/VitalStride",
         "workflow_name": "TestFlight", "head_sha": "b",
         "delivery_outcome": "uploaded_unverified_asc", "started_at": "2026-01-01"},
    ]
    monkeypatch.setattr(release_tf, "read_raw", lambda _source: raw)
    captured = {}
    def capture(source, table, ddl, rows, columns):
        captured[table] = rows
        return len(rows)

    monkeypatch.setattr(release_tf, "write_clean", capture)
    assert release_tf.normalize() == 1
    assert captured["delivery"][0]["head_sha"] == "b"


@pytest.mark.unit
def test_new_tables_are_present_in_warehouse_schema():
    schema = Path(__file__).parents[1] / "schema" / "warehouse.sql"
    text = schema.read_text(encoding="utf-8")
    for table in (
        "dim_workflow_gate",
        "fact_ci_workflow_run",
        "fact_ci_job_run",
        "fact_release_delivery",
    ):
        assert f"CREATE TABLE IF NOT EXISTS {table}" in text


@pytest.mark.unit
@pytest.mark.parametrize(
    ("name", "expected"),
    [
        ("codex-review-target", "ai_review_gate"),
        ("TestFlight", "release_tf"),
        ("nightly cron", "cron_bot"),
        ("CI", "ci_build"),
    ],
)
def test_github_ci_categories(name, expected):
    assert github_ci._category(name, None) == expected


@pytest.mark.unit
def test_github_ci_failure_category_prefers_build_test_and_runner_capacity():
    assert github_ci._failure_category("App target runner", "failure", "swift test") == (
        "build_or_test_failure"
    )
    assert github_ci._failure_category("CI", "timed_out", "Simulator boot timeout") == (
        "runner_capacity_or_sim"
    )
    assert github_ci._failure_category("review", "failure", "require-tests gate") == (
        "true_positive_gate"
    )


@pytest.mark.unit
def test_release_classification_covers_success_and_failure_paths():
    run = {"conclusion": "success", "head_sha": "new"}
    steps = [
        {"name": "Archive", "conclusion": "success"},
        {"name": "Upload to TestFlight", "conclusion": "success"},
        {"name": "Move last-released tag", "conclusion": "success"},
    ]
    assert release_tf._release_classification(steps, run, "old")[0] == "uploaded_verified"
    assert release_tf._release_classification(
        [{"name": "ASC secret preflight", "conclusion": "failure"}],
        {"conclusion": "failure", "head_sha": "new"},
        "old",
    )[0] == "failed_config"
    assert release_tf._release_classification(
        [{"name": "Archive", "conclusion": "failure"}],
        {"conclusion": "failure", "head_sha": "new"},
        "old",
    )[0] == "failed_signing_or_upload"


@pytest.mark.unit
def test_ruleset_helpers_parse_workflow_metadata(tmp_path):
    workflow = tmp_path / "review.yml"
    workflow.write_text("name: Review Gate\ntimeout-minutes: 17\n", encoding="utf-8")
    assert github_ruleset._yaml_value(workflow.read_text(), "name") == "Review Gate"
    assert github_ruleset._yaml_value(
        "on:\n  workflow_call:\n    inputs:\n      timeout-minutes:\n        type: number\n",
        "timeout-minutes",
    ) is None
    assert github_ruleset._workflow_category(workflow, workflow.read_text()) == "ai_review_gate"
    assert github_ruleset._required_checks(
        {"required_status_checks": {"contexts": ["Review Gate"]}}
    ) == (1, {"Review Gate"})


@pytest.mark.unit
def test_ruleset_helpers_parse_branch_rule_parameters():
    rules = [
        {
            "type": "required_status_checks",
            "parameters": {
                "strict_required_status_checks_policy": True,
                "required_status_checks": [
                    {"context": "build + test (macOS 26)"},
                    {"context": "codex-review-target"},
                ],
            },
        }
    ]
    assert github_ruleset._required_checks(rules) == (
        1,
        {"build + test (macOS 26)", "codex-review-target"},
    )


@pytest.mark.unit
def test_retro_queries_encode_grain_and_null_rules():
    root = Path(__file__).parents[1] / "L4_serve" / "queries" / "retro"
    hygiene = (root / "workspace_hygiene_reclaim.sql").read_text(encoding="utf-8")
    release = (root / "tf_release_deliveries.sql").read_text(encoding="utf-8")
    ci = (root / "ci_health_and_noise.sql").read_text(encoding="utf-8")
    assert "MAX(snapshot_date)" in hygiene
    assert "delivery_outcome != 'noop_skipped'" in release
    assert "event_trigger IS r.event_trigger" in ci


@pytest.mark.unit
def test_github_ci_collect_ranks_failures_before_per_repo_cap_and_retries_deferred_jobs(
    monkeypatch,
):
    monkeypatch.setattr(github_ci, "GITHUB_CI_REPOS", ("LeePepe/AIDash",))
    monkeypatch.setattr(github_ci, "_MAX_JOB_FETCHES_PER_REPO", 1)
    monkeypatch.setattr(github_ci, "_evidence_runs", list)
    monkeypatch.setattr(github_ci, "get_watermark", lambda _src: {})
    saved_wm = {}
    monkeypatch.setattr(github_ci, "set_watermark", lambda _src, wm: saved_wm.update(wm))

    raw_store = [
        {
            "record_type": "workflow_run",
            "run_id": 302,
            "repo_key": "LeePepe/AIDash",
            "workflow_name": "CI",
            "workflow_category": "ci_build",
            "status": "completed",
            "conclusion": "success",
            "jobs_sampled": False,
            "run_attempt": 1,
            "created_at": "2026-12-05T01:00:00Z",
            "updated_at": "2026-12-05T01:05:00Z",
        },
        {
            "record_type": "job_run",
            "job_id": 3020,
            "run_id": 302,
            "repo_key": "LeePepe/AIDash",
            "job_name": "build",
            "status": "completed",
            "conclusion": "success",
        },
    ]
    monkeypatch.setattr(github_ci, "read_raw", lambda _src: list(raw_store))

    def capture_snapshot(_src, recs):
        raw_store.clear()
        raw_store.extend(recs)
        return len(recs)

    monkeypatch.setattr(github_ci, "write_raw_snapshot", capture_snapshot)

    job_calls = []

    def fake_gh_api(repo, suffix):
        if suffix == "actions/runs?per_page=100":
            return {
                "workflow_runs": [
                    {
                        "id": 302,
                        "name": "CI",
                        "status": "completed",
                        "conclusion": "success",
                        "run_attempt": 1,
                        "created_at": "2026-12-05T01:00:00Z",
                        "updated_at": "2026-12-05T01:05:00Z",
                    },
                    {
                        "id": 301,
                        "name": "CI",
                        "status": "completed",
                        "conclusion": "failure",
                        "run_attempt": 1,
                        "created_at": "2026-12-05T00:00:00Z",
                        "updated_at": "2026-12-05T00:05:00Z",
                    },
                ]
            }
        job_calls.append(suffix)
        if suffix == "actions/runs/301/jobs?per_page=100":
            return {
                "jobs": [
                    {
                        "id": 3010,
                        "name": "failed-job",
                        "status": "completed",
                        "conclusion": "failure",
                    }
                ]
            }
        if suffix == "actions/runs/302/jobs?per_page=100":
            return {
                "jobs": [
                    {
                        "id": 3020,
                        "name": "build",
                        "status": "completed",
                        "conclusion": "success",
                    }
                ]
            }
        return {"jobs": []}

    monkeypatch.setattr(github_ci, "_gh_api", fake_gh_api)

    # First pass: failure run 301 is prioritized over newer success run 302 under cap=1;
    # deferred run 302 keeps jobs_sampled=False so its incomplete job_run 3020 is retried next pass.
    assert github_ci.collect() == 4
    assert job_calls == ["actions/runs/301/jobs?per_page=100"]
    assert "LeePepe/AIDash:301" in saved_wm["completed_runs"]
    assert "LeePepe/AIDash:302" not in saved_wm["completed_runs"]

    # Second pass even with empty watermark: 301 is cached from raw (completed + jobs_sampled != False),
    # while deferred 302 (jobs_sampled=False) is NOT cached and gets retried now!
    monkeypatch.setattr(github_ci, "get_watermark", lambda _src: {})
    assert github_ci.collect() == 4
    assert job_calls == [
        "actions/runs/301/jobs?per_page=100",
        "actions/runs/302/jobs?per_page=100",
    ]
    assert "LeePepe/AIDash:302" in saved_wm["completed_runs"]


@pytest.mark.unit
def test_github_ci_evidence_runs_skips_unreadable_external_volume(monkeypatch, tmp_path):
    evidence = tmp_path / "03-ci-runs-evidence.md"
    evidence.write_text(
        "| Run ID | Repo | Workflow | Conclusion | Timestamp |\n"
        "| --- | --- | --- | --- | --- |\n"
        "| 999 | AIDash | CI | success | 2026-10-27T00:00:00Z |\n",
        encoding="utf-8",
    )
    monkeypatch.setattr(github_ci, "_EVIDENCE_PATHS", (evidence,))
    monkeypatch.setattr(github_ci, "is_external_dir_readable", lambda _p: False)
    assert github_ci._evidence_runs() == []

    monkeypatch.setattr(github_ci, "is_external_dir_readable", lambda _p: True)
    assert len(github_ci._evidence_runs()) == 1


@pytest.mark.unit
def test_release_tf_evidence_runs_skips_unreadable_external_volume(monkeypatch, tmp_path):
    evidence = tmp_path / "04-tf-release-evidence.md"
    evidence.write_text(
        "| Run ID | Repo | Workflow | Conclusion | Timestamp |\n"
        "| --- | --- | --- | --- | --- |\n"
        "| 888 | AIDash | Release | success | 2026-10-27T00:00:00Z |\n",
        encoding="utf-8",
    )
    monkeypatch.setattr(release_tf, "_EVIDENCE_PATH", evidence)
    monkeypatch.setattr(release_tf, "is_external_dir_readable", lambda _p: False)
    assert release_tf._evidence_runs() == []

    monkeypatch.setattr(release_tf, "is_external_dir_readable", lambda _p: True)
    assert len(release_tf._evidence_runs()) == 1


@pytest.mark.unit
def test_github_ci_gh_api_clamps_timeout_to_remaining_deadline(monkeypatch):
    seen_timeouts = []
    monkeypatch.setattr(github_ci.shutil, "which", lambda _name: "/usr/bin/gh")
    monkeypatch.setattr(github_ci.time, "monotonic", lambda: 99.5)
    monkeypatch.setattr(github_ci, "_ACTIVE_DEADLINE", 100.0)
    monkeypatch.setattr(
        github_ci.subprocess,
        "run",
        lambda _args, **kwargs: (seen_timeouts.append(kwargs.get("timeout")) or _CompletedProcess()),
    )
    assert github_ci._gh_api("LeePepe/AIDash", "actions/runs?per_page=100") == {}
    assert len(seen_timeouts) == 1
    assert seen_timeouts[0] == pytest.approx(0.5)

