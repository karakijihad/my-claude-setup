---
name: git-protocol
description: >
  Use before branching, staging, committing, pushing, merging, rebasing, cherry-picking,
  force-pushing, or opening a PR.
---

# Git Protocol

## Branching

- **Commit to the branch already checked out**, usually `main`. Most repos here are
  single-maintainer, where a branch and a PR to yourself is ceremony. Size is not the trigger.
- **Ask before creating a branch, opening a PR, merging, rebasing, tagging, deleting a branch,
  or changing the default branch.** Raise isolation only for a real reason, and name it: others
  pull this branch, the change needs review before it lands, it is experimental, or CI gates
  merges.
- Committing and pushing the work you were asked to do is not on that list. Do it.
- Branch names: `type/short-description`, one concern each. Delete after the merge with
  `git branch -d`; `-D` only for work the user said to discard.

## Before a commit

**No secrets in the diff.** `guard.sh` scans the staged diff for value-shaped secrets, but it
is pattern-based — read the diff yourself. A secret that was ever committed must be rotated,
not just removed.

## CI

CI runs when it is needed, not on every commit or push. When you do check a run, match it by
**commit SHA, never the branch** — a push returns before its run exists, so a branch query
answers with the previous commit's run. Only green passes. Don't poll. A repo records its check
command once in its `CLAUDE.md` under `## CI`.
