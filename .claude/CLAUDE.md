# my-claude-setup

> Conventions for working **on** this repo. Not the config the plugin ships — that lives in
> `hooks/core.md` and `skills/`.
>
> Rules and traps only. Every "why" is in `CHANGELOG.md` and belongs there, not here. This file
> loads into every session in this repo, so a paragraph of history costs more than it teaches.

## Project

A Claude Code plugin. A small always-resident rule core, six protocol skills loaded on demand,
hooks, two agents, two commands. Published as its own marketplace.

It sets a rail — how to plan, which companion owns which decision, what a review must clear — and
it is not a place to carry expertise a companion already owns. Growth here is the failure mode.

## Key files

| Path | The rule |
|---|---|
| `hooks/core.md` | The resident core, and the only copy of it. Paid every session — additions must earn it. |
| `hooks/session-start.py` | Wraps the core with git context and notices. The reviewer notice is conditional on `enabledPlugins`: a review that never happened must not read like one that did. |
| `hooks/session-start.sh` | Dispatcher. Two fallbacks; the last (no Python *and* no jq) restates policy deliberately reduced, never mirrored. |
| `hooks/guard.sh`, `hooks/lib-parse.sh` | All PreToolUse blocking. `guard.sh` dispatches on which field is present; `lib-parse.sh` holds the payload parsing it shares. |
| `hooks/budget.sh` | Doc line budgets. **The ratchet is the design** — warn once, again only if an edit worsens it. A hook that re-warns on the corrective edit gets ignored. Keyed on file *names*, which is why `project-docs` makes `INDEX.md` and `phase-*.md` normative. |
| `hooks/context-watch.sh` | PostToolBatch. Heads-up once near the handoff budget, then a handoff directive per 5% crossing past it; silent below. Reads the state file `statusline.mjs` writes — no hook payload carries `context_window`. Silent for subagents. Exit 0 always. |
| `hooks/onboarding.py` | One-time first-run check. Must never nag a user already set up. Reads settings as **`utf-8-sig`** — a BOM makes a healthy config look absent. |
| `hooks/selfheal.py` | The update path. Python does what is deterministic; the session does what needs judgement. Never overwrites a user's value. |
| `hooks/py.sh` | Interpreter resolver. Every Python entry point goes through it. |
| `assets/statusline-launcher.mjs` | The stable path `settings.json` points at. The plugin's own directory is version-pinned, and pointing there fails *silently* — old versions stay cached, so the bar renders from a dead release. |
| `assets/statusline.mjs` | The status line, and the only component the harness hands `context_window` to. Writes the context state file as a side effect. |
| `skills/*/SKILL.md` | The `description:` is the router (see Gotchas). Resident in **every** session — budget like `core.md`, ~30–70 tokens, naming trigger situations rather than topic vocabulary. A skill holds what *this setup decides differently*; generic best practice is the model's job already. |
| `skills/security-protocol/` | Escalation and agent/MCP tool authority only. Security expertise belongs to the `security-guidance` companion. |
| `agents/` | `worker` and `advisor`. **They exist for `effort: high`** — the Agent tool passes `model` but not effort, and a card without `effort` inherits the session's. Model stays off both cards so a call-site model wins. |
| `tests/suite.sh` | The whole suite. Outside `hooks/` because `hooks/` is what ships; still `cd`s there. |
| `.claude-plugin/` | Bump `version` on release, add the `CHANGELOG.md` section in the same commit. Each bullet's **bold lead** is what users see on update — write it to stand alone. |

## Gotchas

- **Never invoke `python3` directly** — anywhere. On Windows it is usually a 0-byte Store alias
  that exits 9009. Route through `hooks/py.sh`.
- **Hooks fail open.** A hook that errors exits 0. Exit 2 blocks the call, and `guard.sh` is the
  only sanctioned use. The report contract is prose in `agent-protocol`; the orchestrator is the
  check.
- **Match the harness's JSON contract exactly.** Output is read from
  `hookSpecificOutput.additionalContext` **with `hookEventName` set**. Anything else — including a
  bare top-level `additionalContext` — is discarded silently: valid JSON, exit 0, nothing
  injected. Emit exactly one shape; hedging double-injects.
- **A skill's `description:` is the routing mechanism.** If a protocol stops firing, fix the
  description — don't add a hook.
- **`.gitattributes` must keep `* text=auto eol=lf`** — CRLF kills a shebang, and the marketplace
  scanner wants `eol=lf` on every eol rule.
- **`hooks.json` paths are `${CLAUDE_PLUGIN_ROOT}`-relative**, never `~/.claude/`. Commands already
  run under `"shell": "bash"` — don't prefix `bash`.
- **Don't ship personal config.** No absolute paths, no `enabledPlugins`. Model defaults ship only
  as values the user can override (`CLAUDE_CODE_SUBAGENT_MODEL`, `CLAUDE_ADVISOR_MODEL`).

## Verifying a change

```bash
bash tests/suite.sh --changed       # only the sections covering your working-tree changes
bash tests/suite.sh context-watch   # one section, ~60s — use this while iterating
bash tests/suite.sh                 # all sections; exit 0 means every assertion passed
```

A full run takes minutes (process spawn dominates on Windows). The suite takes an atomic lock, so
a second concurrent run refuses rather than colliding.

## Tests

**What earns a test:** what plausible defect would make it fail, what would that defect cost, and
does an existing test already catch it? Reuse or replace a case before adding one.
`testing-protocol` holds the three classes — safety keeps everything, contracts get one case per
path, advisory gets four. The advisory sections are the ones that grow; cut those first, safety
never.

- **Never put a literal destructive string in a test file** — `guard.sh` inspects the command that
  invokes it. Assemble it at runtime. Same for value-shaped secrets: `guard.sh` scans the staged
  diff on commit.
- **Redirect stdin from `/dev/null`** — `session-start.py` drains stdin and will hang otherwise.
- **Don't assert against a reimplementation of the thing you're testing.** Drive the real script,
  and assert the consumer's contract, not the producer's output.
- **Guard `mktemp`, and stay inside it.** `TMP=$(mktemp -d) && cp ...` does not stop the script,
  and `$TMP/../thing` is the shared temp root.
- **Strip ANSI before matching status-line output** — a label and its number are never adjacent in
  the raw bytes.
- **Use synthetic payload values, never a real model id.**

## CI

GitHub Actions (`.github/workflows/test.yml`) runs the suite on ubuntu-latest **and**
windows-latest, plus a CRLF check. It is not run on every change. Match a run by SHA:
`gh run list -c <sha> -L 5`. A green ubuntu run proves the logic; only Windows proves the plugin.

## Docs

The whole `Docs/` tree is gitignored (`/Docs/`, root-anchored): working evidence, some of it
private. Committing it is a legitimate choice, but write it into *that* project's `CLAUDE.md`
under a `Docs policy` heading, or the next session re-adds the line. The plugin's own templates
live in `assets/templates/Docs-skeleton/` for that reason. `CHANGELOG.md` is the exception: repo
root, committed.
