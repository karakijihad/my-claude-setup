---
name: planning-protocol
description: >
  Use before work that breaks into ordered phases or won't fit one context window, when the
  user asks for a plan or roadmap, and when resuming against a plan file in Docs/Plan/.
---

# Planning Protocol

Where a plan lives and its line budgets: `project-docs`. This skill covers when to write one,
what it may say, and how to execute it.

## When to offer

Both must hold: the work breaks into **ordered phases** (N can't start until N-1 is done) and
it **won't fit one context window**. **Four phases is the tripwire.** At four, offer unless you
can name why it all fits one window — counting phases is checkable, predicting context is not.
Don't offer for work under ~50 lines, pure research, a single commit, or work that already has
a plan file — extend that one.

## The offer

Stop before the first edit. Name the phases in one sentence, then ask. No pitch.

> "This is four ordered phases — schema, migration, API, UI — and it won't fit one
> context. Plan file first, or straight in?"

Declined → proceed, no second mention. Re-offer **once**, only on a concrete overrun: more
phases than estimated, or a phase that spills the context. A second decline is final.

## What a plan says

A guide, not a specification. A phase says where the work stands and what "done" looks like.

- **Cite, don't copy.** `src/auth/token.ts:40-88`, not the function pasted in — no inline
  implementation, nothing a reader could get from `git log`. The file is the source of truth
  and the plan goes stale the moment it disagrees.
- **A phase is a handful of lines**: scope in, scope out, exit criteria, rollback. If it needs
  three paragraphs, it is two phases. Scope-out is what stops the plan growing; exit criteria
  cite evidence (`file:line`, test output, a screenshot path), never "it works"; rollback is
  written before you need it.
- Status vocabulary is fixed, in the header: `not-started` · `in-progress` ·
  `awaiting-review` · `green` · `blocked`.

`INDEX.md` opens with the resumption header:

```markdown
Phase: 2 of 4 — migration · status: in-progress
Verified: phase 1 green — schema at `db/schema.sql:1-88`, migration test passing
Scouted: YYYY-MM-DD @ a1b2c3d — phase 2 re-checked, no drift
Next: backfill script, then the API cutover
Updated: YYYY-MM-DD
```

Directly under it, verbatim — a pointer, never a copy of the scouting rules below:

```markdown
> Before starting any phase, scout it against the codebase first — brief and skip
> condition in `my-claude-setup:planning-protocol`, "Executing". The plan is older than the code.
```

**This overrides `superpowers:writing-plans` on document shape.** Take its scope check,
right-sizing, no-placeholders rule and self-review. Not "assume the engineer has zero context"
or inline code per step — those build a standalone document, wrong for a file read across
many sessions.

## Executing

Read the header and **verify its "Verified" claims against current code**, then work only the
current phase. A phase doesn't start until the phases it depends on are green. Closing one:
record evidence per exit criterion, update the header, commit.

**Scout each phase before starting it.** Dispatch an `Explore` agent scoped to that phase,
asking four things and nothing else:

1. Do the named paths and symbols still exist, at the cited lines?
2. Do the phase's assumptions still hold?
3. Has any of this phase already been done?
4. Has adjacent work appeared that it must now account for?

A scout that reviews or proposes is a phase being redesigned by an agent that cannot see the
plan. Exception: a phase naming two or three concrete files.

Reconcile before the first edit — rewrite the phase to match, then stamp `Scouted: <date> @
<sha> — <drift, or "no drift">`. Drift that changes scope-out, ordering, or whether the phase
is still needed goes to the user in a line. **Skip the scout when `HEAD` still equals the
stamped sha and the tree is clean of changes you didn't make**; resuming days later always
scouts.
