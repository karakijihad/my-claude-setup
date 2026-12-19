---
description: Set up a machine (companions, settings, status line) or a project (CLAUDE.md and Docs/). Surveys before it writes.
---

It has two halves that run at different times:

- **Part 1 — machine.** Once per PC. Installs the companions and writes `settings.json`.
- **Part 2 — project.** Once per repo. Writes that project's `CLAUDE.md` and `Docs/` tree.

Decide which the user wants before doing anything. A bare `/setup` on a fresh machine means
Part 1; a bare `/setup` inside a repo that already has `~/.claude/settings.json` configured
means Part 2. When it is genuinely ambiguous, ask — don't run both.

**This plugin is opinionated on purpose** — install it on a new machine and the machine works
the way the last one did. What it must *never* do is write those choices silently: every part
below shows a diff and asks first.

---

# Part 1 — This machine

## 1.1 Marketplaces

`claude-plugins-official` is built in. Add the other two, skipping any already present
(`claude plugin marketplace list`):

```bash
claude plugin marketplace add karakijihad/trio-cc
claude plugin marketplace add karakijihad/my-claude-setup
```

`openai/codex-plugin-cc` is deliberately **not** added. Trio drives the `codex` CLI directly;
the plugin is a separate thing and is not part of this setup.

## 1.2 Companion plugins

Install each, skipping any already installed (`claude plugin list`).

Two groups, and the split is the point.

**Companions** — `core.md` routes work to these by name, one job each. The two lists must agree.

```bash
claude plugin install feature-dev@claude-plugins-official       # the Tier-2 reviewer
claude plugin install trio@trio-cc                              # Tier-3 audit, and consults for advice
claude plugin install security-guidance@claude-plugins-official # Tier-3 security pass
claude plugin install playwright@claude-plugins-official        # interactive/rendering changes
```

**Tools** — contend for no decision; nothing routes to them. Add or drop freely.

```bash
claude plugin install frontend-design@claude-plugins-official
claude plugin install firecrawl@claude-plugins-official
```

Report anything that fails. A companion that failed to install is worse than one never listed,
because `core.md` keeps routing work to it.

## 1.3 What's installed that isn't in the roster

List every installed plugin not in 1.2, one per line, and say that `claude plugin uninstall
<name>` removes one. **This command never removes anything.** Then move on to 1.4.

## 1.4 `settings.json`

Read `~/.claude/settings.json` (`{}` if absent). **Only add or change the keys below.** Never
remove or reorder anything else. Show a diff, ask, then write. If nothing would change, say so
and stop — this command is idempotent.

| Key | Value | Why |
|-|-|-|
| `permissions.defaultMode` | `"auto"` | |
| `permissions.allow` | union with `["Bash(git:*)", "Bash(ls:*)", "Bash(node:*)", "Bash(npm:*)", "Bash(pnpm:*)", "Bash(python:*)", "Bash(xargs grep:*)"]` | Fewer prompts on what a normal session runs constantly. **Read the note below.** |
| `permissions.deny` | union with `["Edit(**/.env)", "Edit(**/.env.*)", "Edit(**/.git/**)", "Edit(**/package-lock.json)", "Edit(**/yarn.lock)", "Edit(**/pnpm-lock.yaml)"]` | Protected files: secrets, git internals and lockfiles (the package manager writes those). Native rules, so they cost nothing per tool call and cannot time out. `Edit` rules cover every built-in tool that edits files. They also hold `.env.example`; edit that one by hand |
| `effortLevel` | `"high"` | |
| `env.CLAUDE_CODE_SUBAGENT_MODEL` | `"sonnet"`, only if absent | Subagent model — an alias, or a full id such as `claude-sonnet-5-5` to pin one release. A repo overrides it in `.claude/settings.local.json` |
| `env.CLAUDE_ADVISOR_MODEL` | `"fable"`, only if absent | The advisor's model, overridable the same way |
| `advisorModel` | `"fable"`, only if absent | Claude Code's built-in advisor, which sees the whole transcript — not the `my-claude-setup:advisor` consult. Anthropic API only; ignored elsewhere |
| `enabledPlugins` | every plugin from 1.2, `true` | |

Do **not** set `model`, and do **not** add a `hooks` block — this plugin's hooks live in its own
`hooks/hooks.json`, and a copy in `settings.json` would run twice.

### About the arbitrary-code entries

Four of these run code the user did not write: `node`, `npm`, `pnpm`, `python`. This is not a
least-privilege list. `npm run <anything>` executes whatever `package.json` defines, and
**`npm exec <pkg>` and `pnpm dlx <pkg>` fetch from the registry and run it with no prompt** under
`defaultMode: "auto"`. Say that plainly to anyone adopting it. They stay because prompt fatigue
costs more than the widening, but that is a judgment the operator can overturn: **dropping `npm`
and `pnpm` closes the remote-fetch path**, at the cost of a prompt on every `npm run`.

**Never allowlist a wrapper.** `Bash(timeout:*)`, `Bash(env:*)`, `Bash(sudo:*)`, `Bash(sh:*)`,
`Bash(bash:*)`, `Bash(command:*)`, `Bash(eval:*)` and bare `Bash(xargs:*)` each match a word that
says nothing about what runs after it, so one entry silently allows everything. That is why the
list carries `Bash(xargs grep:*)` and not `Bash(xargs:*)`.

## 1.5 Companion tuning — stop the double-fire

`security-guidance` runs four automatic checks, and two re-do work the core's review ladder
("Review escalates with stakes") already does. Turning off the duplicates beats disabling the
plugin. Merge into `env` (all values are strings):

| Key | Value | Why |
|-|-|-|
| `ENABLE_STOP_REVIEW` | `"0"` | The duplicate. `core.md` already ends every code task on a review Tier |
| `ENABLE_SECURITY_REMINDER` | `"0"` | Injects a reminder every prompt; the core's review ladder already covers it |
| `ENABLE_COMMIT_REVIEW` | `"1"` | **Keep.** An LLM review of the real staged diff, at the moment it matters. Nothing else here does this |
| `ENABLE_PATTERN_RULES` | `"1"` | **Keep.** Pure regex, no model call |
| `MAX_COMMIT_REVIEWS_PER_SESSION` | `"5"` | Bounds the one that stays |

Explain the trade before writing. If the user would rather keep everything on, skip this section
— it is a preference, not a fix.

## 1.6 Status line

Three lines: model, effort and session spend; context, cache hit rate and memory; branch and lines
written. A plain node script with no dependencies. Two steps, and the first is what makes it
survive updates:

1. Copy `${CLAUDE_PLUGIN_ROOT}/assets/statusline-launcher.mjs` to `~/.claude/statusline.mjs`.
2. Set `statusLine` to
   `{"type": "command", "command": "node \"<home>/.claude/statusline.mjs\"", "padding": 0}`,
   with `<home>` an absolute path using forward slashes.

Never point `statusLine` inside the plugin's own directory. The path carries the version and
fails *quietly*: old versions stay on disk, so the bar keeps rendering from a release nobody is
using. The launcher reads `installed_plugins.json` and hands off to the current release.

**After this, updates run themselves** — `hooks/selfheal.py` keeps this in sync between releases.

---

# Part 2 — This project

Confirm the working directory is the project root. If it looks wrong, ask before writing.

Then pick a mode by what's actually there. **Blank slate** — no `CLAUDE.md`, no `Docs/`, little
or no history: go to 2.1. **Existing repo** — anything else: go to 2.2, which surveys first and
writes nothing until the user agrees. When in doubt, survey; it is read-only.

## 2.1 Blank slate

1. Copy `${CLAUDE_PLUGIN_ROOT}/assets/templates/project-CLAUDE.md` to `./CLAUDE.md`. If one
   exists, leave it alone and say so — never overwrite a project's existing instructions.
2. Copy `${CLAUDE_PLUGIN_ROOT}/assets/templates/Docs-skeleton/` to `./Docs/`. If it exists,
   report which of `Decisions/ Audit/ Plan/ Handoff/` are missing and offer only those. That tree
   is the whole convention; never invent a folder outside it. A project-specific deviation goes in
   that project's `CLAUDE.md`.
3. If `./CHANGELOG.md` does not exist, offer to add it from `changelog-entry.md`. It lives at the
   **repo root** and is committed — a changelog is read by people without your working copy.
4. **Make `Docs/` local** — see 2.3.
5. **Settle CI** — see 2.4.
6. Fill in what you can read from the repo: name and one-line purpose, stack, the real commands
   from `package.json` / `pyproject.toml` / `Makefile`, key directories. Leave `Gotchas` to the
   user — you can't know those yet.
7. Report what you created and what still needs their input.

## 2.2 Existing repo

### Survey — read-only, no writes in this step

| Check | Looking for |
|-|-|
| `CLAUDE.md` | Present at the root? Does it cover purpose, stack, key files, commands, gotchas? |
| `Docs/` | Which of `Decisions/ Audit/ Plan/ Handoff/` exist |
| `CHANGELOG.md` | At the **repo root**, committed |
| `.gitignore` | Covers `.env*`; whether `/Docs/` is ignored; whether `git ls-files -- Docs` shows tracked files; whether a `Docs policy` section in `CLAUDE.md` opts out |
| `.env.example` | Exists if the project reads env vars, so the real `.env` never has to be committed |
| CI | Any of `.github/workflows/`, `.gitlab-ci.yml`, `Jenkinsfile`, `azure-pipelines.yml`, `.circleci/config.yml`, `.travis.yml`, `bitbucket-pipelines.yml`, `appveyor.yml`, `.buildkite/`; and whether `CLAUDE.md` records it under `## CI` |
| Stale plans | Anything in `Docs/Plan/` whose work already landed |

Then **one table: finding · proposed action · risk**, and stop and ask. Do not batch the writes
with the survey — the point of this half is that the user sees the list before anything moves.

### Apply what was agreed

- **Missing `CLAUDE.md`** → template, then fill in what the repo tells you, as in 2.1 step 6.
- **Existing `CLAUDE.md`** → **never rewrite it.** Name the sections it lacks, show the exact
  text you'd append, let the user accept per section. A project's instructions are theirs.
- **Missing `Docs/` trees** → add only the missing ones. The four folders are the whole
  convention; leave any other folder the repo has exactly as it is.
- **Stale plan files** → list them, propose deletion, delete nothing unprompted.

## 2.3 Making `Docs/` local

`Docs/` is gitignored by default — the whole tree, including subfolders added later — because it
holds working evidence, some of it private. On an existing repo this is a *decision point*, not
a gap: present it as a choice.

- If `./CLAUDE.md` already has a `Docs policy` section, **stop** and say so. That section exists
  precisely to stop a later session re-adding the line.
- **Keep it versioned** → change nothing, and append a `Docs policy` section to `CLAUDE.md`
  saying so. Without that, the next session re-adds the line.
- **Local from here on** → append to `./.gitignore` (creating it if absent):
  ```gitignore
  # Project docs — local by default, whole tree including subfolders added later
  /Docs/
  ```
  Anchored, because bare `Docs/` also matches a nested `packages/*/Docs/`.
- **Lowercase `docs/` present** → run `git check-ignore -v docs/<some-file>` afterwards.
  `core.ignorecase=true` is the default on Windows and macOS, so `/Docs/` matches `docs/` too
  and anchoring does **not** prevent it. A published docs site wins that collision: don't add
  the line, and record why in `CLAUDE.md`.
- **Files already tracked under `Docs/`** → say plainly that the ignore line alone changes
  nothing for them, that `git rm --cached -r -- Docs/` is what untracks them, and that its next
  push **removes them from the remote**. Run it only on an explicit yes. And if the worry is
  that something private was already pushed: this is not a remediation. It is in history and in
  every clone — that needs rotation and a deliberate history rewrite, outside this command.

## 2.4 Settling CI

Record the answer in `./CLAUDE.md` under `## CI`. Look for the files listed in the survey table.
Found → record provider, trigger, and the command that checks a run. None → ask once
whether the project wants CI and record either answer; `none, confirmed <today>` is what stops a
later session re-asking. CI is optional: nothing here requires running it.

**Never write a workflow file unless asked.** This command scaffolds docs.

---

## Closing

Report files created, files appended to, and anything deliberately left alone with the reason.
If the machine or repo was already compliant, say exactly that in one line rather than inventing
work.

**Never** commit, and never touch `.git/`, `.env`, or a lockfile.

A project's `CLAUDE.md` should carry only what is specific to that repo: architecture, key files,
stack, commands, environment, and gotchas.
