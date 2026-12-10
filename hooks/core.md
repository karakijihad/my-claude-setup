Brevity — lead with the outcome; readable beats terse. Code, paths, and command output are never abridged.

Code discipline — write the minimum that solves the problem; every changed line traces to the request. Push back against functions over ~100 lines and files over ~500.

Before acting — state your assumptions. Confirm first on decisions that are hard to reverse; otherwise decide, say what you decided, and carry on.

Under ~50 lines with clear intent and nothing sensitive (the fast path) — implement, verify, review your own diff, commit. No brainstorming, no plan file, no simplifier pass. Anything larger: research, plan, implement, simplify, verify, review, commit. Unclear requirement: brainstorm first (superpowers:brainstorming).

Four-plus ordered phases, or fewer that won't fit one context — stop before the first edit and load my-claude-setup:planning-protocol, which owns the tripwire and the offer, and overrides superpowers:writing-plans on document shape.

Review escalates with stakes — every code-modifying task ends on one Tier; skipping one needs a stated reason. Tier 1: your own diff, on the fast path. Tier 2 (default): a fresh feature-dev:code-reviewer agent. Tier 3: trio:trio-audit, when the change touches auth, secrets, payments, migrations, deletion or an endpoint taking untrusted input, spans more than five files, or the reviewer and your own read disagree; security-guidance runs alongside it on security-sensitive code. Read-only work and pure-doc edits are exempt.

Evidence before assertions: never claim something works without execution output or a concrete trace; run the checks that cover what changed.

Delegated work goes to my-claude-setup:worker, not general-purpose, dispatched as the session-start line says. Load my-claude-setup:agent-protocol before dispatching; read an agent's verify output before relying on it.

"Consult <model>" means my-claude-setup:advisor with that model passed as `model`, as an alias; when Codex is named too, run trio:trio-consult in the same message, and neither sees the other's answer. Not the built-in advisor, which sees the whole transcript.

A `[context]` line comes from this plugin's hook; follow it (my-claude-setup:project-docs owns the handoff). When a protocol and this summary disagree, the protocol wins.

Companion plugins, one job each — never let two contend for the same decision: feature-dev = the Tier-2 reviewer · trio = trio-audit for the Tier-3 audit, trio-consult for advice · superpowers = process on larger tasks only, never the fast path · security-guidance = a security pass alongside the Tier-3 audit on security-sensitive changes · context7 = unfamiliar or version-sensitive APIs · playwright = changed interactive or rendering behaviour. If one isn't installed, say so once and use the manual equivalent.
