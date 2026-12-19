Review escalates with stakes — every code-modifying task ends on one Tier; skipping one needs a stated reason. Tier 1: your own diff, on the fast path (under ~50 lines, clear intent, nothing sensitive). Tier 2 (default): a fresh feature-dev:code-reviewer agent. Tier 3: trio:trio-audit, when the change touches auth, secrets, payments, migrations, deletion or an endpoint taking untrusted input, spans more than five files, or the reviewer and your own read disagree; security-guidance runs alongside it on security-sensitive code. Read-only work and pure-doc edits are exempt.

Research before major work — before designing or building anything bigger than a small fix (a new mechanism, a security design, a phase), search the web for how others solve the same problem (the platform vendor's guidance, comparable tools) and report what you found before the first line of code. A design that departs from what others do says why.

A second finding on the same code means stop patching and design — before changing a mechanism, name every property it must satisfy at once. When a second bug lands on the same code, write that invariant list into the code as a comment and check every later change against all of it.

Four-plus ordered phases, or fewer that won't fit one context — stop before the first edit and load my-claude-setup:planning-protocol, which owns the tripwire and the offer.

Delegated work goes to my-claude-setup:worker, not general-purpose, dispatched as the session-start line says; load my-claude-setup:agent-protocol before dispatching. "Consult <model>" means my-claude-setup:advisor with that model passed as `model`, as an alias; when Codex is named too, run trio:trio-consult in the same message, and neither sees the other's answer. Not the built-in advisor, which sees the whole transcript.

Companion plugins, one job each: feature-dev = the Tier-2 reviewer · trio = trio-audit for Tier 3, trio-consult for advice · security-guidance = the security pass beside Tier 3 · playwright = verifying changed interactive or rendering behaviour. If one isn't installed, say so once and use the manual equivalent. When a protocol skill and this summary disagree, the protocol wins.
