# my-claude-setup

A rail for how Claude Code works, packaged as a plugin.

It adds no capabilities. It decides how the ones you have get used: when to plan, which companion
plugin owns which decision, what a review must clear before work is called done, and where a
project's documents live. It is for people who run long Claude Code sessions on real repositories
and want those decisions made the same way every session, on every machine.

```
/plugin marketplace add karakijihad/my-claude-setup
/plugin install my-claude-setup@my-claude-setup
```

Then **restart Claude Code**. Installing a plugin mid-session fires no `SessionStart`, so nothing
happens until you do.

## What you get on first session

- **The resident core**, a short rule core injected at every session start: brevity, code
  discipline, the fast path for small changes, the review ladder, the companion roster. Six
  protocol skills load later, on demand.
- **Hooks that guard and remind**: destructive commands and secret-bearing commits are blocked,
  oversized project docs are flagged, and context fill is reported.
- **A first-run notice**, for up to three sessions. It lists what is missing (companion plugins,
  recommended settings) and offers to walk you through it with `/my-claude-setup:setup`. It runs
  nothing without your agreement and stops once there is nothing to fix. Delete
  `~/.claude/.my-claude-setup-onboarded` to see it again.

## Requirements

| Requirement | Needed by | Check |
|-|-|-|
| Claude Code | everything; a release with the `PostToolBatch` hook event (`context-watch`) | `claude --version` |
| bash | every hook (`"shell": "bash"`). On Windows that is Git for Windows | `bash --version` |
| Python 3 or `jq` | parsing hook payloads. Without both, `guard.sh` skips its checks and says so on stderr, and session start emits only a reduced core | `jq --version` |
| Git | branch context, the staged-diff secret scan | `git --version` |
| Node.js | the status line only (optional) | `node --version` |

**Windows:** `python3` is usually a 0-byte Microsoft Store alias that exits 9009, and installing
Python does not displace it (the installers ship `python.exe` and `py.exe`, not `python3.exe`).
Every Python entry point goes through `hooks/py.sh`, which *runs* `python3`, `python` and `py -3`
and uses the first that works, so the plugin is unaffected.

## What it does

### Hooks

Four hooks, registered in `hooks/hooks.json`. All fail open: a hook that errors exits 0. Only
`guard.sh` ever blocks (exit 2).

| Hook | Event | What it does |
|-|-|-|
| `session-start.sh` | SessionStart | Injects the core, git branch, first-run notice and model settings; seeds `.claude/settings.local.json` (see Privacy); after a plugin update, repairs the status-line pointer and reports what changed. Falls back to a reduced core if Python is missing |
| `guard.sh` | PreToolUse | Blocks destructive commands (recursive deletes, force-push, hard reset, `DROP TABLE`, `curl \| sh`, commits that skip git hooks), writes to `.env*`, lockfiles and `.git/`, and scans the **staged diff** on commit for secrets |
| `budget.sh` | PostToolUse | Warns when a file under `Docs/` outgrows its budget. Ratcheted: speaks on the first crossing, again only if an edit makes it worse. Never blocks |
| `context-watch.sh` | PostToolBatch | One heads-up near the handoff budget, then a handoff directive past it, repeated per further 5% of the window. Reads the state file the status line writes, so it needs the status line. Silent for subagents |

The core ends every code-modifying task on one of three review Tiers, and skipping one needs a
stated reason:

| Tier | Reviewer | Fires when |
|-|-|-|
| **1** | Claude re-reads its own diff | One file, under ~50 lines, nothing sensitive |
| **2** | `feature-dev:code-reviewer`, a fresh agent | Default for any real change |
| **3** | `trio`: Codex audits, Claude adjudicates | Auth, secrets, payments, migrations, deletion; more than 5 files; a release; or reviewer and diff disagree |

### Skills

Six protocol skills, loaded when their description matches the situation: `project-docs`
(the `Docs/` convention, budgets, handoff), `planning-protocol`, `agent-protocol` (the brief and
the report), `testing-protocol`, `git-protocol`, and `security-protocol` (escalation and
agent/MCP tool authority; security expertise belongs to the `security-guidance` companion).

### Agents

`my-claude-setup:worker` (delegated work) and `my-claude-setup:advisor` (advice-only second
opinion, never writes code). Both run at `effort: high`, which can only be set on an agent
definition. Neither pins a model, so the model set in Configuration applies.

### Commands

- `/my-claude-setup:setup` — **Part 1, machine:** marketplaces, companions, recommended
  `settings.json` keys, status line. **Part 2, project:** scaffolds `CLAUDE.md` and `Docs/`, or
  surveys an existing repo first. Shows a diff, asks first, idempotent, never rewrites an existing
  `CLAUDE.md`.
- `/my-claude-setup:status` — read-only report of hooks, settings in effect, companions and this
  project's `Docs/`.

## Companion plugins

Optional. Without one, Claude says so once and uses the manual equivalent; missing `feature-dev`
matters most, as Tier 2 then has no agent behind it.
`/my-claude-setup:setup` installs all of them (`trio` from `karakijihad/trio-cc`, the rest from
`claude-plugins-official`). Each has one job, so no two contend for a decision.

| Plugin | Its one job | Fires when |
|-|-|-|
| `feature-dev` | **Tier-2 reviewer**: `code-reviewer`, the ladder's default | Any real change |
| `trio` | **Tier-3 audit**: Codex reviews read-only, Claude adjudicates; `trio-consult` advises before a choice | Auth, secrets, payments, migrations, deletion; more than 5 files; a release |
| `superpowers` | **Process**: brainstorming, writing-plans, TDD, verification | Larger tasks only |
| `security-guidance` | **Tier-3 security pass**, and the security expertise this plugin does not carry | Auth, secrets, credentials, untrusted input |
| `context7` | **Unfamiliar or version-sensitive APIs** | An API you can't verify from the repo |
| `playwright` | **Changed interactive or rendering behaviour** | Not every CSS tweak |

## Configuration

Everything is optional. Set variables under `env` in `~/.claude/settings.json` (or a project's
`.claude/settings.json`), then restart the session. Values take digits only (`50`, not `50%`); a
malformed or zero value silently falls back to the default.

| Variable | Controls | Default |
|-|-|-|
| `CLAUDE_HANDOFF_PCT` | Handoff budget, as a percentage of the context window (1-100) | `50` |
| `CLAUDE_HANDOFF_BUDGET` | The same budget as a token count; wins over the percentage | unset |
| `CLAUDE_HANDOFF_SOFT_PCT` | When the one heads-up fires, as a percentage of the window; ignored at or above the budget | 80% of the budget |
| `CLAUDE_HANDOFF_DOC_TOKENS` | How long a written handoff may be before `budget.sh` warns (4 characters per token) | `5000` |
| `CLAUDE_CODE_SUBAGENT_MODEL` | Subagent model: an alias (`sonnet`) follows releases, a full id pins one. Empty or `ask`: Claude asks first | `sonnet` |
| `CLAUDE_ADVISOR_MODEL` | Model for `my-claude-setup:advisor` consults | `fable` |

Session start writes both model keys into each git repo's `.claude/settings.local.json` (missing
keys only), so a repo can differ from your user settings. `/my-claude-setup:status` prints the
values in effect.

## Status line

![The status line: model and effort, machine memory, session spend, context, session input and output tokens, cache-hit rate, active skill, branch and lines edited](assets/statusline.svg)

Three lines: model, effort, memory and session spend; context, token totals, cache-hit rate and
the last skill invoked; branch and lines edited this session. Plain node, no dependencies. Colour is a signal: context,
cache-hit rate and memory scale green, amber, red.

`/my-claude-setup:setup` copies `assets/statusline-launcher.mjs` to `~/.claude/statusline.mjs` and
points `statusLine` at it. The launcher finds the current release at run time, because pointing at
the plugin's own directory goes stale on every update, quietly. The status line is also the only
component Claude Code hands the context window to, so it writes the state file `context-watch.sh`
reads. Without it, `context-watch.sh` stays silent.

## Privacy and data

**No hook or status-line script opens a network connection, and none sends telemetry.**
`/setup` runs `claude plugin` install commands only when you ask it to. Text a hook injects into
the session (the core, the branch name, `[context]` lines) becomes conversation context, which
Claude Code sends to Anthropic like everything else in a session.

**What it reads:** hook payloads (the tool command or file path, the session id);
`~/.claude/settings.json` (`enabledPlugins`, `hooks`, `statusLine`) and
`~/.claude/plugins/installed_plugins.json`; `.git/HEAD` for the branch name (commit messages are
never injected); the staged diff on `git commit` only, to scan for secrets (not stored); free and
total memory and the session transcript, for the last skill invoked (status line).

**What it writes:**

| Path | Written by | Content |
|-|-|-|
| `~/.claude/cache/my-claude-setup/` | status line, `context-watch.sh` | Per-session context state and last-reported band; files older than 7 days pruned |
| `$TMPDIR/my-claude-setup-budget/` | `budget.sh` | One line-count mark per over-budget doc |
| `~/.claude/.my-claude-setup-*` | onboarding, update repair, `py.sh` | Onboarding counter, last seen version, last update report, working Python path |
| `~/.claude/statusline.mjs` | update repair, `/setup` | Copy of the launcher |
| `<repo>/.claude/settings.local.json`, `.git/info/exclude` | session start | The two model keys (missing ones only) and a line excluding that file from git. Git repos only |
| `~/.claude/settings.json` | update repair, `/setup` | Update repair only repoints a `statusLine` pinned inside this plugin's cache; `/setup` edits it after showing a diff |
| `~/.claude/plugins/cache/my-claude-setup/<old version>/` | update repair | Deletes superseded cached releases of this plugin only |

**Subprocesses:** `git diff --cached` (`guard.sh`, on commit), `git check-ignore` and
`git rev-parse --git-path` (`session-start.py`, only when seeding `settings.local.json`).

## Updating

`claude plugin update my-claude-setup`, then restart. The next session reports what changed.

## Uninstall

```
/plugin uninstall my-claude-setup@my-claude-setup
/plugin marketplace remove my-claude-setup
```

That removes the plugin and its hooks. Companions stay (`claude plugin uninstall <name>` removes
them). Safe to delete afterwards: `~/.claude/cache/my-claude-setup/`, `~/.claude/statusline.mjs`,
`~/.claude/.my-claude-setup-*`, `$TMPDIR/my-claude-setup-budget/`, and in each repo the two model
keys in `.claude/settings.local.json` plus its line in `.git/info/exclude`. The `settings.json`
keys `/setup` may have added are listed in `commands/setup.md` Part 1.4-1.6; they are yours to keep
or revert. Files `/setup` Part 2 created in your projects (`CLAUDE.md`, `Docs/`, a `/Docs/` ignore
line) are yours.

## Troubleshooting

- **Nothing happens after install.** Restart Claude Code, then run `/my-claude-setup:status`: each
  hook shows `ok` or `MISSING`. Hooks fail open, so a broken one is silent at runtime.
- **"no working Python 3 interpreter found", or "guard.sh ... checks were SKIPPED".** Install
  Python 3 or `jq`.
- **No `[context]` lines, or a blank status line.** The status line is not installed, or
  `statusLine` does not point at `~/.claude/statusline.mjs`. Run `/my-claude-setup:setup` Part 1.
- **`bad interpreter` or `\r` errors from a hook.** A CRLF checkout. `.gitattributes` pins LF;
  re-clone with that file in place, or run `git add --renormalize .` and re-checkout.

## Contributing and tests

`bash tests/suite.sh` runs everything, `--changed` only the sections your changes touch. CI runs
the suite on ubuntu-latest and windows-latest. Conventions for working on the repo are in
`.claude/CLAUDE.md`; release history is in `CHANGELOG.md`.

## License

MIT, see `LICENSE`.
