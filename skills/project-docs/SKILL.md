---
name: project-docs
description: >
  Use when a session runs long with work unfinished or resumes one that did, when recording a
  decision or an audit's adjudication, and when setting up a project's Docs tree or deciding
  whether it is committed.
---

# Per-Project Docs

**Write down what git cannot reconstruct. Nothing else.**

```
Docs/
├── Decisions/YYYY-MM-DD.md     why, and what was rejected
├── Audit/claude|codex/DATE/    the adjudication, and what the auditor reported
├── Plan/<topic>/INDEX.md       + phase-N-<slug>.md — in-flight only
├── Plan/BACKLOG.md             identified, not yet planned
├── Handoff/DATE/<slug>.md      where the work stood; you pass its path on
└── CODEMAP.md                  optional, for a repo too large to hold in one head
CHANGELOG.md                    at the repo root, committed, release-facing
```

That is the whole tree; anything else a project must keep goes in its own `CLAUDE.md`.

- **`Decisions/`** — the decision, the constraint that forced it, and *the option you
  rejected*. A diff shows the road taken; nothing shows the road refused, and that is what
  gets re-litigated six months later.
- **`Audit/`** — findings **plus** adjudication. The refutations are the point: a commit
  never shows which findings were argued down and why. **An audit is not a decision.**
- **`Plan/`** — the only forward-looking tree. **Delete a plan when its work lands**, never
  `Plan/archive/`: a plan kept past its work reads as live to the next session.
- **`Handoff/`** — one per piece of work, deleted when that work lands. Nothing reads one
  automatically; you hand its path to the next session.
- **`CODEMAP.md`** — permitted on two conditions: **roles, not histories**, and a **named
  regeneration trigger** in the file. A budget keeps a map short; only a trigger keeps it true.

## Plan documents

The names are normative: `budget.sh` keys its table on them. Work too small for an index stays
one file, `Plan/YYYY-MM-DD-<topic>.md`. When and how to plan: `planning-protocol`.

| File | Owns | Must not own |
|-|-|-|
| `INDEX.md` | resumption header · phase table with status, evidence ref, what each still owes · locked decisions as one-liners | narrative history, a "what landed" section, phase detail |
| `phase-N.md` | current scope, exit criteria, rollback | superseded scope, backlog, anything another phase owns |
| `BACKLOG.md` | open items, five lines each: what · why deferred · the trigger · one ref | a `Closed` section, a `History` section |

**An index over budget is carrying a chronicle; a phase over budget is too large** — split it,
each half with its own exit criterion. A backlog entry that lands is deleted in that pass.
**Superseded scope is deleted**, one line surviving in the index's locked decisions — not
struck through, not under an "original ruling" heading.

## Handoff

At each natural break, ask: does what the objective still needs fit cleanly in what is left,
or is this session carrying enough stale output, dead ends and spent detail that a fresh one
would do the rest better? When it is the second — **write the handoff, give the operator its
path, and say to start a new session.** One line, then stop.

> Handoff written to `Docs/Handoff/2026-09-11/auth-migration.md` — start a new session and
> paste that path.

Deciding late is the only way to get this wrong: too early costs minutes, too late cannot be
done at all. You cannot do the rest yourself — `/compact` is not available to the model and no
hook output resets a conversation, so don't spawn `claude -p` to fake it. Write one also when
the operator says to stop, when a phase lands with more to go, and when handing off to a person.

**Resuming from one:** reconcile it against the repo before acting — `git status`, the suite,
the plan file. Where they disagree the repo is right; a handoff is what the last session
believed, not what is true. Say in one line where the work actually stands, then continue from
its `Next:` — a handoff exists so the new session picks the work up, not so it reports on it.

**Shape:** `assets/templates/handoff.md`, at `Docs/Handoff/<YYYY-MM-DD>/<slug>.md`. The folder
is normative because `budget.sh` keys on it. Labelled lines and bullets, no headings
— a handoff is read at a glance or it is not read. Omit no field; an empty one is information.

- **Every `Done` line names what proves it.** "Added tests" is not an entry; "added four
  notification tests, 40 pass" is. And **say what you did *not* do** — usually the line that
  stops the next session assuming the obvious step already happened.
- **`Review Tier` is not optional.** Without it a resumed session either re-reviews
  finished work or commits work that never had its Tier-2 pass, and the second is silent.

## Sizing

Line budgets live in each template's header and nowhere else; `budget.sh` warns, never blocks.
Decision entries: decision · why · rejected alternative · mechanism as file and function, 1–2
sentences each. Changelog entries: one line per item, no narrative. **Reject** pasted commit
messages, audit findings inlined whole, a paragraph per file touched, and any "session
history" section.

## Local by default

**`Docs/` is gitignored** — the whole tree, including subfolders that don't exist yet:

```gitignore
# Project docs — local by default, whole tree including subfolders added later
/Docs/
```

Traps: it **does not untrack** files already committed (`git rm --cached -r -- Docs/` fixes
that and deletes them from the remote on the next push — never run it unprompted); it is **not
a privacy remediation**, since anything pushed is in history; and on Windows and macOS it also
matches `docs/`, where published doc sites live.

In a monorepo, one anchored line per package (`/packages/foo/Docs/`).

**Committing `Docs/` is a legitimate choice — it just has to be written down**, in the
project's `CLAUDE.md`, or the next session helpfully re-adds the rule:

```md
## Docs policy

`Docs/` is versioned in this repo on purpose. Do not add `/Docs/` to `.gitignore`.
```

## Templates

In `${CLAUDE_PLUGIN_ROOT}/assets/templates/`: `project-CLAUDE.md`, `decision-entry.md`,
`plan-index.md`, `plan-phase.md`, `backlog.md`, `codemap.md`, `changelog-entry.md`, `handoff.md`
— each named for the file it becomes — and `Docs-skeleton/`, copied wholesale to
`<project>/Docs/`. `/setup` places `project-CLAUDE.md` and `Docs-skeleton/`; the rest are
written on first use, because unfilled boilerplate is the first thing to go stale.

**Already have `Doclog/`?** Same tree, older name. Keep it. New projects get `Decisions/`.
