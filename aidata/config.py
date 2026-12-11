"""Central config: source paths, layer dirs, layout constants.

Single source of truth for where everything lives. All paths derived from
AIDATA_HOME (this package's parent) and the user's real data locations.
Immutable module-level constants — never mutated at runtime.
"""

# ruff: noqa: RUF100
from __future__ import annotations

import os
import subprocess  # nosec B404 - fixed python probe only
import sys
from pathlib import Path

# ---------------------------------------------------------------------------
# Layer directories (inside this project)
# ---------------------------------------------------------------------------
AIDATA_HOME = Path(__file__).resolve().parent
RAW_DIR = AIDATA_HOME / "L1_collect" / "raw"
CLEAN_DIR = AIDATA_HOME / "L2_normalize" / "clean"
WAREHOUSE_DB = AIDATA_HOME / "L3_merge" / "warehouse.db"
QUERIES_DIR = AIDATA_HOME / "L4_serve" / "queries"
DIGEST_DIR = AIDATA_HOME / "L5_apps" / "digest" / "archive"
SCHEMA_DIR = AIDATA_HOME / "schema"
STATE_FILE = AIDATA_HOME / "state.json"

# ---------------------------------------------------------------------------
# External source locations (read-only). Resolved from HOME so this is portable
# across machines but grounded in the real paths found during design.
# ---------------------------------------------------------------------------
HOME = Path(os.path.expanduser("~"))
ICLOUD_DRIVE_ROOT = HOME / "Library" / "Mobile Documents" / "com~apple~CloudDocs"
AIDASH_ICLOUD_SYNC_DIR = Path(
    os.environ.get("AIDASH_ICLOUD_SYNC_DIR", str(ICLOUD_DRIVE_ROOT / "AIDashSync"))
).expanduser()
ICLOUD_JOBS_DIR = AIDASH_ICLOUD_SYNC_DIR / "jobs"
ICLOUD_SKILLS_MIRROR_DIR = AIDASH_ICLOUD_SYNC_DIR / "skills-mirror"
ICLOUD_TELEMETRY_SHARDS_DIR = AIDASH_ICLOUD_SYNC_DIR / "telemetry-shards"


_ICLOUD_PROBE_CACHE: dict[Path, bool] = {}
_ICLOUD_PROBE_SCRIPT = """
import os
import sys
import tempfile
from pathlib import Path

root = Path(sys.argv[1])
root.mkdir(parents=True, exist_ok=True)
os.listdir(root)
fd, temp_name = tempfile.mkstemp(prefix=".aidash-icloud-probe.", dir=root)
try:
    os.write(fd, b"ok")
    os.fsync(fd)
finally:
    os.close(fd)
temp_path = Path(temp_name)
renamed = root / f"{temp_path.name}.renamed"
try:
    temp_path.replace(renamed)
finally:
    temp_path.unlink(missing_ok=True)
    renamed.unlink(missing_ok=True)
"""


def _probe_icloud_sync_dir(path: Path, timeout_sec: float = 1.5) -> bool:
    """Verify iCloud sync dir supports bounded read + rename without hanging."""
    cached = _ICLOUD_PROBE_CACHE.get(path)
    if cached is not None:
        return cached
    try:
        result = subprocess.run(  # nosec B603
            [sys.executable, "-c", _ICLOUD_PROBE_SCRIPT, str(path)],
            capture_output=True,
            text=True,
            check=False,
            shell=False,
            timeout=timeout_sec,
        )
        ok = result.returncode == 0
    except (OSError, subprocess.SubprocessError):
        ok = False
    _ICLOUD_PROBE_CACHE[path] = ok
    return ok


def resolve_icloud_sync_dir(explicit: Path | None = None) -> Path | None:
    """Resolve an iCloud sync directory without touching a test host's iCloud."""
    if os.environ.get("AIDASH_DISABLE_ICLOUD_MIRROR") == "1":
        return None
    if explicit is not None:
        return Path(explicit).expanduser()
    configured = os.environ.get("AIDASH_ICLOUD_SYNC_DIR")
    if configured:
        return Path(configured).expanduser()
    if os.environ.get("PYTEST_CURRENT_TEST"):
        return None
    if not ICLOUD_DRIVE_ROOT.exists():
        return None
    probe_timeout = float(os.environ.get("AIDASH_ICLOUD_PROBE_TIMEOUT_SEC", "1.5"))
    if not _probe_icloud_sync_dir(AIDASH_ICLOUD_SYNC_DIR, timeout_sec=probe_timeout):
        return None
    return AIDASH_ICLOUD_SYNC_DIR


_EXTERNAL_DIR_PROBE_CACHE: dict[Path, bool] = {}
_EXTERNAL_DIR_PROBE_SCRIPT = (
    "import os, sys\n"
    "with os.scandir(sys.argv[1]) as it:\n"
    "    next(it, None)\n"
)


def _resolves_to_external_volume(path: Path) -> bool:
    """Return True if path or its symlink target lives under /Volumes/."""
    raw = str(path)
    if raw == "/Volumes" or raw.startswith("/Volumes/"):
        return True
    try:
        resolved = os.path.realpath(raw)
        return resolved == "/Volumes" or resolved.startswith("/Volumes/")
    except OSError:
        return False


def is_external_dir_readable(path: Path, *, timeout_sec: float | None = None) -> bool:
    """Bound directory-enumeration probes on /Volumes/* so macOS TCC stalls fail fast.

    When launched under a LaunchAgent without Removable Volumes TCC consent,
    `opendir` / `open` on `/Volumes/*` (or a symlink targeting `/Volumes/*`)
    blocks for the kernel approval watchdog (~120s) before failing with EINTR.
    Probing once per external root in a short-lived subprocess turns that
    multi-minute stall into a bounded (<2s) negative cache hit.
    """
    expanded = Path(path).expanduser()
    if not _resolves_to_external_volume(expanded):
        try:
            return expanded.is_dir()
        except OSError:
            return False
    cache_key = expanded
    try:
        cache_key = Path(os.path.realpath(str(expanded)))
    except OSError:
        cache_key = expanded
    cached = _EXTERNAL_DIR_PROBE_CACHE.get(cache_key)
    if cached is not None:
        return cached
    probe_timeout = (
        float(timeout_sec)
        if timeout_sec is not None
        else float(os.environ.get("AIDATA_EXTERNAL_DIR_PROBE_TIMEOUT_SEC", "1.5"))
    )
    try:
        result = subprocess.run(  # nosec B603
            [sys.executable, "-c", _EXTERNAL_DIR_PROBE_SCRIPT, str(cache_key)],
            capture_output=True,
            text=True,
            check=False,
            shell=False,
            timeout=max(0.2, probe_timeout),
        )
        ok = result.returncode == 0
    except (OSError, subprocess.SubprocessError):
        ok = False
    _EXTERNAL_DIR_PROBE_CACHE[cache_key] = ok
    return ok


def icloud_sync_available(sync_dir: Path | None = None) -> bool:
    """Return whether iCloud sync is enabled for this process."""
    return resolve_icloud_sync_dir(sync_dir) is not None


GTT_HANDOFF_ROOTS = (
    HOME / "Development" / "handoff",
    HOME / "Development" / "handoffs",
)
GTT_XFER_DIR = HOME / "Development" / "handoff" / "_box-xfer"
PRMON_WATCH_DIR = HOME / "Development" / "handoff" / "_watch" / "prmon"
CLAUDE_QUOTA_CACHE = HOME / ".config" / "claude" / "gtt-weekly-remaining-pct.json"
AIDATA_SYNC_STORAGE_ACCOUNT = ""
AIDATA_SYNC_CONTAINER = "telemetry-raw"
AIDATA_SYNC_PREFIX = "aidata-sync/v1"
GTT_RUNTIME_PROFILES_YAML = (
    HOME / "Development" / "user-skills" / "skills" / "team-lead"
    / "references" / "runtime-profiles.yaml"
)
WORKTREES_ROOT = HOME / "Development" / "worktrees"

RAVEN_DB = HOME / "Library" / "Application Support" / "raven" / "raven.db"
CLAUDE_PROJECTS_DIR = HOME / ".claude" / "projects"
CLAUDE_JOBS_DIR = HOME / ".claude" / "jobs"
CLAUDE_PR_CACHE = HOME / ".claude" / "gh-pr-status-cache.json"
CLAUDE_MEMORY_DIR = (
    HOME / ".claude" / "projects" / f"-Users-{HOME.name}" / "memory"
)
HERMES_MEMORY_DB = HOME / ".hermes" / "memory_store.db"
HERMES_MEMORY_MD_DIR = HOME / ".hermes" / "memories"
MULTICA_CONFIG = HOME / ".multica" / "config.json"

# iCloud Drive token shards. The environment override is test-friendly and the
# local config hook below remains the only place for machine-specific paths.
ICLOUD_TOKEN_SYNC_DIR = Path(os.environ.get(
    "AIDATA_ICLOUD_TOKEN_SYNC_DIR",
    str(HOME / "Library" / "Mobile Documents" / "com~apple~CloudDocs"
        / "AIDash" / "token-sync" / "v1"),
))

# Collected-tools stockpile (save-tool skill): one Markdown note per tool, each
# carrying a github.com/owner/repo URL. This is the CURATED watchlist for the
# GitHub tool-radar source (github_repo). Scanning the folder keeps the radar
# auto-synced with the stockpile — add a repo note → it's tracked next run. Read
# -only; the adapter degrades to empty when the folder is absent (ADR-23).
# Portable default; override in config_local.py if your stockpile lives elsewhere.
COLLECTED_TOOLS_DIR = HOME / "Development" / "Personal" / "collected-tools"

# local_git source — the roots we walk for `.git` repos to aggregate MY own
# commit activity (the "coding process" GitHub PRs never capture). Scoped to
# ~/Development (NOT all of ~) so we skip huge/irrelevant trees (Library,
# node_modules elsewhere) and keep the walk fast + bounded. A tuple so more
# roots can be added; each is walked depth-limited and degrades to skip when
# absent (ADR-23). The scanned-for author email is read live from
# `git config --global user.email`, never hard-coded here.
LOCAL_GIT_SCAN_ROOTS = (
    HOME / "Development",
)

# Hermes per-session store (EXT-5, ADR-7). L2-only source (not merged): the
# digest queries its clean DB directly, like the memory_* sources.
HERMES_STATE_DB = HOME / ".hermes" / "state.db"

# Codex session logs (codex_prompts source) — one JSONL per session under a
# YYYY/MM/DD tree. L2-only. Each file's FIRST record is `session_meta`, whose
# `originator` says who drove the session: `codex-tui`/`Codex Desktop` = me at
# a keyboard, `multica-agent-sdk`/`codex_exec` = automation. That field is what
# splits the source into "my prompts" (body kept) and "machine prompts"
# (hash + prefix only) — see the adapter docstring. Degrades to 0 when absent.
CODEX_SESSIONS_DIR = HOME / ".codex" / "sessions"

# Kimi Code session logs (kimi_prompts source) — the real event log lives at
# sessions/<workdir>/<session>/agents/<agent>/wire.jsonl, where every
# `turn.prompt` carries an explicit `origin.kind` (user / system_trigger /
# injection / ...). That single field is the cleanest human-vs-machine
# discriminator of any source here. NOT `user-history/` — that is a
# shell-history-style buffer with no timestamp or session id (it does preserve
# slash commands as typed, its one advantage). L2-only; degrades to 0 when
# Kimi is not installed (ADR-23).
KIMI_SESSIONS_DIR = HOME / ".kimi-code" / "sessions"

# Chrome browsing history (browser_history source) — the local SQLite the
# browser writes visits into. L2-only source (not merged): the digest can
# query its clean DB directly for a domain-level "what did I look up / which
# AI tools did I use" signal. Read STRICTLY read-only + immutable (Chrome holds
# a lock while running; immutable=1 bypasses it — verified: a plain mode=ro open
# raises "database is locked", the immutable open reads fine, no Full Disk
# Access / TCC prompt for Chrome's own profile). Only Chrome — Safari's
# History.db needs FDA (verified: authorization denied) and is deliberately
# out of scope. Privacy red line is stricter here than any other source: urls
# may carry tokens in query strings / internal hostnames, so the adapter keeps
# only scheme://host/path (query + fragment dropped) and a redacted title
# preview, and degrades to 0 when Chrome is not installed (ADR-23).
CHROME_HISTORY_DB = (
    HOME / "Library" / "Application Support" / "Google" / "Chrome"
    / "Default" / "History"
)

# gecko screen-time tracker (gecko source) — the local SQLite the macOS menu-bar
# app writes one row per app-focus session into. L2-only source (NOT merged): the
# clean DB is queried directly for an "attention / time-allocation" signal (which
# apps held focus, for how long) — the one dimension no other L1 source captures.
# READ MODE differs from browser_history ON PURPOSE: gecko writes in WAL mode, so
# it is opened with a PLAIN mode=ro (immutable=False). An immutable open reads only
# the base file and MISSES rows still in the -wal file (verified: immutable saw an
# empty table, plain mode=ro read all live rows) — the OPPOSITE of Chrome, which
# needs immutable=1 to bypass its write lock. Privacy red line matches
# browser_history: URLs are reduced to host+path (query/fragment dropped) before
# raw/, window/tab titles are redacted, and `synced_at` is never read. Degrades to
# 0 when gecko is not installed (ADR-23).
GECKO_DB = HOME / "Library" / "Application Support" / "ai.hexly.gecko" / "gecko.sqlite"

# multica CLI binary (falls back to PATH lookup if this exact path is absent)
MULTICA_BIN = "/opt/homebrew/bin/multica"

# Linear sync script and team key (linear_issue source). Degrades to 0 when
# the script or Linear credentials are absent (ADR-23).
LINEAR_SYNC_SCRIPT = (
    HOME / "Development" / "user-skills" / "skills" / "team-lead"
    / "scripts" / "linear-sync.py"
)
LINEAR_TEAM_KEY = "TIA"
LINEAR_UPDATED_WINDOW_DAYS = 14

# Pluggable Todo/Issue Sync Provider settings (TodoSyncProvider v1):
#   "auto"   — use Linear when linear-sync.py is available, else local-only
#   "local"  — standalone local-only mode (persists to LOCAL_TODOS_PATH)
#   "linear" — Linear SSOT mode via LINEAR_SYNC_SCRIPT
TODO_SYNC_CONFIG_PATH = HOME / ".config" / "aidash" / "todo-sync.json"
TODO_SYNC_PROVIDER = "auto"
LOCAL_TODOS_PATH = AIDATA_HOME / "L5_apps" / "digest" / "state" / "local_todos.jsonl"

# DSH Mechanism 4 bookmark-cursor dropbox & Mail.app ingestion (mail_inbox + work_teams_bridge).
# Both default to ~/.aidash-state/* drop directories and degrade to 0 when empty/absent (ADR-23).
# MAIL_INBOX_ENABLE_JXA stays False by default so scheduled runs never trigger macOS Mail.app
# Automation TCC prompts unless opted in via config_local.py.
MAIL_INBOX_DROP_DIR = HOME / ".aidash-state" / "mail-inbox-drop"
MAIL_INBOX_ENABLE_JXA = False
WORK_TEAMS_DROP_DIR = HOME / ".aidash-state" / "work-teams-drop"

# Models that have NO published price, and so are deliberately measured in
# TOKENS ONLY — `cost_usd` stays NULL for their rows, on purpose.
#
# Pricing is a fact, not a guess. Inventing a rate for an unpriced model would
# be strictly worse than the NULL: it turns an honest gap into a precise-looking
# wrong number that flows into every cost-attribution card and never trips a
# data-quality gate again. A NULL is visible; a fabricated dollar figure is not.
#
# `test_no_tokens_without_cost` exempts exactly these names, and a sibling test
# asserts their token counts are still populated — the exemption is about a
# MISSING PRICE, never about missing usage. Keep this list narrow: a NEW
# unpriced model SHOULD fail that gate loudly rather than quietly join the
# exempt set. Remove a name here the moment a real price is known.
UNPRICED_MODELS: tuple[str, ...] = (
    "gpt-5.6-terra",
    "gpt-5.6-luna",
    "gpt-6.1-sol",
    "gpt-6.1-terra",
    "gpt-6-luna",
    "gemini-4-argon",
    "gemini-4-carbon",
    "microsoft-decision-1",
)

# Workspaces the digest collects from (ADR-5 / EXT-2): an explicit allow-list of
# (uuid, friendly_name); the friendly name is used verbatim in the digest's
# per-workspace breakdown. Each workspace keeps its OWN watermark (ADR-19) —
# never a shared global cursor. Deliberately an allow-list, not "all workspaces":
# only the ones whose activity belongs in the personal digest are listed.
#
# Empty by default so this file carries no machine-specific identifiers; the
# real list comes from config_local.py (see the bottom of this file).
MULTICA_WORKSPACES: tuple[tuple[str, str], ...] = ()

# Window (in days) for the multica_issue updated_since re-read (ADR-19 / EXT-3).
# Re-fetching recently-updated issues catches OLD issues completed recently,
# which the old monotonic number>watermark strategy missed forever.
MULTICA_UPDATED_WINDOW_DAYS = 14

# ---------------------------------------------------------------------------
# Azure DevOps — work PR source (EXT-4, ADR-6/22).
# The tracked repo lives on an ADO *Server* instance, whose createdBy.id is a
# DIFFERENT namespace from the AAD object id returned by
# `az ad signed-in-user show` (verified 2026-07-11: the AAD id does NOT match,
# and filtering by it yields zero PRs). We therefore query by email and
# double-filter on the immutable ADO-native creator descriptor — honoring
# ADR-22's intent (filter on an immutable id, never display name) while working
# on ADO Server.
#
# Empty by default: these are per-machine, per-account identifiers and MUST NOT
# be committed. Set them in config_local.py (see the bottom of this file). With
# them unset the ado_pr source degrades to a no-op (ADR-23).
# ---------------------------------------------------------------------------
ADO_ORG = ""
ADO_PROJECT = ""
ADO_REPO = ""
ADO_CREATOR_EMAIL = ""
ADO_CREATOR_ID = ""

# GitHub PRs (github_pr source) — my personal-project PRs live on GitHub, not
# ADO. `gh pr list --author @me` is run per repo (reuses existing gh auth). The
# digest's "开了 N 个 PR" line unions these with ado_pr. A repo that errors/has
# no PRs simply contributes nothing (ADR-23).
#
# Empty by default (this repo is public — the repo list is personal). Set your
# own in config_local.py; unset ⇒ the github_pr source is a no-op.
GITHUB_PR_REPOS: tuple[str, ...] = ()

# Repositories sampled for Actions runs, governance, and release delivery.
# Keep the tracked default public and identity-free; a local override may
# replace this tuple with the operator's current monitoring set.
# Tracked defaults stay identity-free. Deployment operators may set the
# personal allowlist in ignored config_local.py.
GITHUB_CI_REPOS: tuple[str, ...] = ()

# ---------------------------------------------------------------------------
# AIDash CLI (aidash_events source) — resolves the `aidash` binary the same way
# the L5 digest push does (L5_apps/digest/aidash.resolve_aidash_bin), but kept
# here as shared constants so an L1 adapter never has to import L5 (layer
# boundary). Prefer the FIXED install (`~/.local/bin/aidash`, outside
# DerivedData) so a rebuild can't churn it; fall back to the newest DerivedData
# build (recipe glob — never `which aidash`, which the user rejects). The
# adapter degrades to a no-op when neither resolves (ADR-23).
# ---------------------------------------------------------------------------
AIDASH_BIN_FIXED = str(HOME / ".local" / "bin" / "aidash")
COPILOT_SESSION_DB = HOME / ".copilot" / "session-store.db"

AIDASH_BIN_GLOB = (
    "Library/Developer/Xcode/DerivedData/"
    "AIDash-*/Build/Products/Debug/aidash"
)

# ---------------------------------------------------------------------------
# News feeds (news source) — a key-free, public, layer-through news radar.
# One maintainable list, mirroring COLLECTED_TOOLS_DIR's "config-as-manifest"
# role for github_repo: add/remove a tuple here to change coverage — collect()
# just walks this list, never hard-codes a feed inline.
#
# Each entry: (topic, kind, target, lang, geo)
#   topic   — our stable subject label (the L2 `topic` column; groups items).
#   kind    — how to fetch/parse the feed:
#               "gnews_search"  Google News keyword RSS (target = query text)
#               "gnews_topic"   Google News section RSS (target = TOPIC token)
#               "rss"           generic RSS/Atom over HTTP (target = full URL)
#               "hn_algolia"    Hacker News Algolia JSON (target = full URL)
#   target  — query text / TOPIC token / full URL, per kind.
#   lang/geo— only used by the gnews_* kinds to build hl/gl/ceid; ignored
#             (may be None) for absolute-URL kinds.
#
# Sources are all key-free and were curl-verified http=200 (2026-07-26):
#   Google News RSS search/topic, Hacker News Algolia, arXiv cs.AI RSS.
# ---------------------------------------------------------------------------
NEWS_FEEDS = (
    # ai-tech: Chinese AI headlines + arXiv AI papers + HN front page
    ("ai-tech", "gnews_search", "人工智能", "zh-CN", "CN"),
    ("ai-tech", "rss", "https://export.arxiv.org/rss/cs.AI", None, None),
    ("ai-tech", "hn_algolia",
     "https://hn.algolia.com/api/v1/search?tags=front_page", None, None),
    # hn: Hacker News community front page (points / comments carried as score)
    ("hn", "hn_algolia",
     "https://hn.algolia.com/api/v1/search?tags=front_page", None, None),
    # finance / investing: English business section + Chinese investing keyword
    ("finance", "gnews_topic", "BUSINESS", "en-US", "US"),
    ("finance", "gnews_search", "投资", "zh-CN", "CN"),
    # world: English world section
    ("world", "gnews_topic", "WORLD", "en-US", "US"),
    # china: Chinese "中国" keyword
    ("china", "gnews_search", "中国", "zh-CN", "CN"),
    # us-china relations: Chinese "中美关系" keyword
    ("us-china", "gnews_search", "中美关系", "zh-CN", "CN"),
)

# ---------------------------------------------------------------------------
# Manual-only registry: opt-in sources that are intentionally excluded from the
# normal scheduled collect/normalize pass and are only accepted when an operator
# explicitly names them via `--source`. These sources never feed the default
# L3 merge path.
# ---------------------------------------------------------------------------
MANUAL_SOURCES = (
    "team_audit_snapshot",
)

# Portable local import root for manual bundle imports. Empty by default so the
# manual source is inert until a machine sets a real path in config_local.py.
TEAM_AUDIT_IMPORT_ROOT = ""

# Product telemetry Blob reader. Empty keeps the source disabled; a real
# query-free container URL and the single Owner-allow-listed VoxPocket prefix
# belong only in config_local.py.
PRODUCT_BLOB_CONTAINER_URL = ""
PRODUCT_BLOB_PREFIX = ""

# ---------------------------------------------------------------------------
# Source registry: canonical source names -> whether they feed L3 merge.
# memory_* sources stop at L2 (queried directly), per design.
# ---------------------------------------------------------------------------
SOURCES = (
    "raven",
    "claude_jsonl",
    "multica_issue",
    "linear_issue",
    "multica_run",
    "multica_comment",
    "claude_job",
    "pr_cache",
    "ado_pr",
    "state_db",
    "hermes_tools",
    "copilot_cli",
    "hermes_messages",
    "claude_prompts",
    "codex_prompts",
    "kimi_prompts",
    "memory_claude",
    "memory_hermes_db",
    "memory_hermes_md",
    "github_repo",
    "github_pr",
    "icloud_token_sync",
    "news",
    "aidash_events",
    "local_git",
    "browser_history",
    "gecko",
    "gtt_ledger",
    "gtt_receipt",
    "bot_tl",
    "workspace_hygiene",
    "github_ci",
    "github_ruleset",
    "release_tf",
    "mail_inbox",
    "work_teams_bridge",
)

# Current effective 04:00 runner order. The runner will consume this canonical
# declaration in T009; declaring it here does not activate a new source.
SCHEDULED_SOURCES = (
    "raven",
    "claude_jsonl",
    "claude_prompts",
    "codex_prompts",
    "kimi_prompts",
    "multica_issue",
    "linear_issue",
    "multica_run",
    "multica_comment",
    "claude_job",
    "github_repo",
    "github_pr",
    "pr_cache",
    "ado_pr",
    "state_db",
    "icloud_token_sync",
    "hermes_tools",
    "copilot_cli",
    "hermes_messages",
    "memory_claude",
    "memory_hermes_db",
    "memory_hermes_md",
    "news",
    "aidash_events",
    "local_git",
    "browser_history",
    "gecko",
    "gtt_ledger",
    "gtt_receipt",
    "bot_tl",
    "workspace_hygiene",
    "github_ci",
    "github_ruleset",
    "release_tf",
    "mail_inbox",
    "work_teams_bridge",
)

MERGE_SOURCES = (
    "raven",
    "claude_jsonl",
    "multica_issue",
    "linear_issue",
    "multica_run",
    "claude_job",
    "pr_cache",
    "ado_pr",
    "github_repo",
    "github_pr",
    "gtt_ledger",
    "gtt_receipt",
    "bot_tl",
    "workspace_hygiene",
    "github_ci",
    "github_ruleset",
    "release_tf",
)


def raw_source_dir(source: str) -> Path:
    """Directory where a source's append-only raw shards live."""
    return RAW_DIR / source


def clean_path(source: str) -> Path:
    """Path to a source's normalized SQLite output."""
    return CLEAN_DIR / f"{source}.db"


# Agent-proposal inbox (§M3, goal ② "需要处理什么" — 待决策 bucket).
# An append-only JSONL file that autonomous agents (e.g. a future PM agent)
# write proposals into; the digest reads pending ones into the action inbox for
# the user to approve via AIDash's react model. Kept OUTSIDE the warehouse — it
# is human-facing state, not telemetry. One JSON object per line; see
# L5_apps/digest/proposals.py for the schema.
PROPOSALS_PATH = AIDATA_HOME / "L5_apps" / "digest" / "state" / "proposals.jsonl"
LEARNING_QUEUE_PATH = AIDATA_HOME / "L5_apps" / "digest" / "state" / "learning_queue.jsonl"


# ---------------------------------------------------------------------------
# Machine-local overrides (NOT in version control).
#
# This repo is public, so it carries no account, employer, or workspace
# identifiers — the constants above default to empty and every source that
# needs one degrades to a no-op (ADR-23). Real values live in config_local.py,
# which .gitignore excludes; copy config_local.example.py to get started.
#
# The star-import runs last on purpose: any name it defines rebinds the default
# above it, so a local file only has to state what it overrides.
# ---------------------------------------------------------------------------
try:
    from config_local import *  # noqa: F401,F403  (intentional override hook)
except ImportError:
    pass
