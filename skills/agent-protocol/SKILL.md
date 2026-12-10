---
name: agent-protocol
description: >
  Use before dispatching any agent, and when assessing what one reported back.
---

# Agent Protocol

**Dispatch.** Send parallel agents in a single message, one per file set. Never edit a file an
agent holds: the merge has no git behind it.

**Type, model, effort.** Code, research and test runs go to `my-claude-setup:worker`; advice
to `my-claude-setup:advisor`, which never writes code. `general-purpose` has no effort of its
own; don't delegate to it. The session-start line names both models and what to pass; the Agent
tool's `model` takes only an alias and overrides the id in settings, so the worker usually goes
out with none. Both cards run at effort high, fixed. A job that needs a stronger model: ask the
operator first. A model the operator names applies to that dispatch only; one they want from
now on goes into `.claude/settings.local.json`. Announce each dispatch in one line, model and
effort included.

## The brief

Every dispatched agent gets all six fields. A missing field is how an agent invents scope.

```markdown
**Goal:** [one sentence — the outcome, not the steps]
**Files you may touch:** [explicit list; no globs]
**Files you must not touch:** [the sets held by sibling agents, and anything shared]
**Acceptance criterion:** [what makes this done, stated so it can fail]
**Verify with:** [the exact command, copy-pasteable]
**Report with:** [the block below — say "verbatim"]
```

Read-only agents (`Explore`, reviewers, `trio:trio-lens`) take the brief minus the two
file-list fields.

## The report

```markdown
- **Status:** done | partial | blocked
- **Changed:** [each file created, modified or deleted]
- **Verify output:** [paste it — the command's actual output]
- **Assumptions:** [decisions made without asking; "none" is a valid answer]
```

`done` requires pasted verify output; couldn't run it is `partial`, needing something you
don't have is `blocked`. Nothing enforces this shape but you.

## Reading reports

Read each report's verify output before dispatching anything that depends on it. `Changed:
none` is the agent's own claim — `git status` costs nothing. Non-trivial assumptions go to the
user before the commit, not after.

With a written plan, `superpowers:subagent-driven-development` owns the execution loop.
