#!/bin/bash
# SessionStart dispatcher.
#
# The core rules are emitted by session-start.py, because building a large
# multi-line JSON string in bash is a quoting minefield. But a missing Python
# would then cost the session *every* resident rule — a worse failure than the
# old CLAUDE.md had, which loaded regardless of interpreters. So: try Python,
# and fall back to a compact core rather than emitting nothing.

DIR="${0%/*}"; [ "$DIR" = "$0" ] && DIR="."

if OUT=$(. "$DIR/py.sh" "$DIR/session-start.py" 2>/dev/null) && [ -n "$OUT" ]; then
  printf '%s\n' "$OUT"
  exit 0
fi

# No Python. jq can still JSON-escape the real policy from the same core.md that
# session-start.py reads, so the full core survives on any machine with either
# tool — and the text below is not a second copy to keep in sync.
if command -v jq >/dev/null 2>&1 && [ -r "$DIR/core.md" ]; then
  if OUT=$(jq -Rs '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: .}}' < "$DIR/core.md" 2>/dev/null) \
     && [ -n "$OUT" ]; then
    printf '%s\n' "$OUT"
    exit 0
  fi
fi

# Neither interpreter. This is the only place the policy is restated, and it is
# deliberately reduced — keep it short rather than trying to mirror core.md.
printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"Brevity: lead with the outcome; readable beats terse. Code discipline: write the minimum that solves the problem; every changed line traces to the request. Confirm first on anything hard to reverse. Under ~50 lines with clear intent (the fast path): implement, verify, review your own diff, commit. Review escalates with stakes: Tier 1 your own diff on the fast path, Tier 2 a fresh reviewer agent by default, Tier 3 an independent Codex audit when the change touches auth, secrets, payments, migrations, or deletion, or spans more than five files. Evidence before assertions. Ordered phases that will not fit one context: ask whether to write a plan first before the first edit. Delegated work goes to my-claude-setup:worker, not general-purpose. Protocol skills load on demand: my-claude-setup:security-protocol, testing-protocol, git-protocol, agent-protocol, planning-protocol, project-docs. (Python was unavailable, so this is the reduced core — install Python 3 for the full rules.)"}}'
exit 0
