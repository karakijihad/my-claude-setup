---
name: testing-protocol
description: >
  Use before writing or modifying tests or test infrastructure, and before claiming any
  non-trivial change is verified.
---

# Testing & Verification Protocol

## Where TDD takes over

`superpowers:test-driven-development` (no production code without a failing test first) applies
from **Tier 2 upward** — work that earns an independent reviewer earns a failing test first.
On the **fast path** — under ~50 lines, clear intent, nothing sensitive — TDD is not invoked:
run the code, confirm it works, commit. Two skills disagreeing on one change means the Tier is
wrong, not that either is broken.

A test is **required** at any Tier for: a bug fix (a regression test that fails without the
fix), anything touching auth, payments or data persistence, and public API surface.

## What earns a test

What plausible defect would make this test fail, what would it cost, and does an existing test
already catch it? A scenario you can describe is not a reason on its own. Reuse or replace a
case before adding one; verifying something once does not oblige a permanent regression test.

- **Safety** — blocks a destructive command, scans for a secret, preserves user settings,
  deletes files. Keep every distinct failure mechanism, known regression, and the
  counterexamples proving it doesn't over-block. Never trimmed to hit a line target.
- **Contracts** — output a consumer reads, a registration, a fallback, a file one component
  writes and another reads. One case per supported path and per materially different failure.
- **Advisory** — a reminder, a warning's wording, display formatting. Four cases: it works,
  it stays quiet when it should, it fails gracefully, and any state transition that matters.

When a suite outgrows the thing it tests, cut advisory first and safety never.

## Verification

Run the strongest check that covers what changed and paste its output. UI changes: Playwright —
assert DOM state and zero console errors. Say what you could not verify, and why.

## Categories

Group tests into named categories, one per feature or component, each runnable alone, with a map
from source files to categories so a change selects its own. Run the categories your change
touches; add a category or case only when a requirement changes and it clears the bar above.
