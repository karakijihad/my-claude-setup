#!/bin/bash
# Behavioural tests for the whole plugin. No framework — run it, read the last
# line:
#
#   bash tests/suite.sh                 # everything
#   bash tests/suite.sh budget          # only sections whose name contains "budget"
#   bash tests/suite.sh budget "status line"   # several filters, OR'd together
#   bash tests/suite.sh --changed       # only sections covering files changed in
#                                        # the working tree — see the map below
#
# What earns a case, per testing-protocol §4: safety (blocking a destructive
# command, scanning for a secret, preserving a user's settings) keeps every
# distinct failure mechanism; contracts get one case per supported path;
# advisory output gets four — it works, it stays quiet when it should, it fails
# gracefully, and any state transition that matters.

# The suite lives in tests/ but runs from hooks/, and deliberately so: it drives
# the hooks as scripts, and they resolve their own siblings — lib-parse.sh,
# py.sh, core.md — relative to themselves. Everything outside hooks/ is reached
# as ../, which is the repo root.
cd "$(dirname "$0")/../hooks" || exit 1
HOOKS=$PWD
N_OK=0; N_FAIL=0; N_SKIP=0

# One run at a time. Two runs share the temp root and collide. mkdir is atomic,
# so it is the lock. It records its pid, because a run that is killed never
# reaches its trap — on Windows nothing runs on a hard kill — and a lock nobody
# holds would otherwise refuse every run that followed, forever.
SUITE_LOCK="${TMPDIR:-/tmp}/my-claude-setup-suite.lock"
_release_lock() { rm -f "$SUITE_LOCK/pid" 2>/dev/null; rmdir "$SUITE_LOCK" 2>/dev/null; }
if ! mkdir "$SUITE_LOCK" 2>/dev/null; then
  HOLDER=$(cat "$SUITE_LOCK/pid" 2>/dev/null)
  if [ -n "$HOLDER" ] && kill -0 "$HOLDER" 2>/dev/null; then
    printf 'suite: another run (pid %s) holds %s\n' "$HOLDER" "$SUITE_LOCK" >&2
    exit 1
  fi
  printf 'suite: clearing a stale lock left by pid %s\n' "${HOLDER:-unknown}" >&2
  _release_lock
  mkdir "$SUITE_LOCK" 2>/dev/null || { printf 'suite: cannot take %s\n' "$SUITE_LOCK" >&2; exit 1; }
fi
printf '%s' "$$" > "$SUITE_LOCK/pid" 2>/dev/null
trap '_release_lock' EXIT INT TERM

# Section filter. A full run costs minutes because process spawn dominates on
# Windows — `bash -c true` alone can cost over a second under on-launch AV
# scanning — so an agent checking one hook should not pay for the others.
# ONLY holds zero or more substring filters, OR'd: empty means "everything".
ONLY=()
CHANGED_MODE=0
if [ "${1:-}" = "--changed" ]; then
  CHANGED_MODE=1
  shift
else
  ONLY=("$@")
fi

section() {
  [ "${#ONLY[@]}" -eq 0 ] && { echo "$1"; return 0; }
  local pat
  for pat in "${ONLY[@]}"; do
    case "$1" in
      *"$pat"*) echo "$1"; return 0 ;;
    esac
  done
  return 1
}

# ── file → section map (--changed only) ─────────────────────────────────────
# Repo-relative path (or a `dir/*` prefix) => the section-name filter(s) that
# cover it, "|"-separated when a file feeds more than one. Kept by hand — there
# is no way to derive it from the sections themselves, so a new hook or a new
# section needs a row added here too. `__all__` means "run everything": the
# suite's own logic is the one file no narrower slice can vouch for itself.
map_changed_file() {
  case "$1" in
    assets/statusline.mjs)
      echo "status line" ;;
    hooks/session-start.py|hooks/session-start.sh|hooks/core.md)
      echo "session-start|tier-2 reviewer notice" ;;
    hooks/budget.sh)
      echo "budget" ;;
    hooks/selfheal.py)
      echo "self-heal" ;;
    hooks/py.sh)
      echo "py.sh" ;;
    hooks/hooks.json|.claude-plugin/*|agents/*|skills/*|commands/*|assets/templates/*)
      echo "consistency" ;;
    tests/suite.sh)
      echo "__all__" ;;
    *)
      echo "" ;;
  esac
}

if [ "$CHANGED_MODE" = 1 ]; then
  REPO_ROOT=$(cd "$HOOKS/.." && pwd)
  CHANGED=$(
    { git -C "$REPO_ROOT" diff --name-only HEAD 2>/dev/null
      git -C "$REPO_ROOT" ls-files --others --exclude-standard 2>/dev/null
    } | sort -u
  )
  if [ -z "$CHANGED" ]; then
    printf 'suite: --changed — nothing changed in the working tree\n'
    exit 0
  fi
  RUN_ALL=0
  UNMAPPED=""
  declare -A SEEN=()
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    m=$(map_changed_file "$f")
    if [ "$m" = "__all__" ]; then
      RUN_ALL=1
    elif [ -z "$m" ]; then
      UNMAPPED="$UNMAPPED $f"
    else
      IFS='|' read -ra parts <<< "$m"
      for p in "${parts[@]}"; do SEEN["$p"]=1; done
    fi
  done <<< "$CHANGED"

  if [ "$RUN_ALL" = 1 ]; then
    printf 'suite: --changed — tests/suite.sh itself changed, running everything\n'
    ONLY=()
  else
    ONLY=("${!SEEN[@]}")
    if [ -n "$UNMAPPED" ]; then
      printf 'suite: --changed — no section maps to:%s (nothing extra run for it)\n' "$UNMAPPED"
    fi
    if [ "${#ONLY[@]}" -eq 0 ]; then
      printf 'suite: --changed — nothing changed maps to a test section\n'
      exit 0
    fi
    printf 'suite: --changed selected: %s\n' "${ONLY[*]}"
  fi
fi

ok()   { N_OK=$((N_OK+1)); printf '  ok   %s\n' "$1"; }
bad()  { N_FAIL=$((N_FAIL+1)); printf '  FAIL %s\n' "$1"; [ -n "$2" ] && printf '       %s\n' "$2"; }
# A real skip: distinct from a pass, so a dev machine missing an optional tool
# (node, for the status-line block) reports honestly instead of incrementing
# N_OK for coverage that never ran.
skip() { N_SKIP=$((N_SKIP+1)); printf '  skip %s\n' "$1"; }

# json_file — build a tool_input payload with printf, escaping backslashes and
# double quotes so Windows paths survive the round trip into valid JSON.
json_file() {
  local f="$1"; f="${f//\\/\\\\}"; f="${f//\"/\\\"}"
  printf '{"tool_input":{"file_path":"%s"}}' "$f"
}

# json_ok <name> <script> — running <script> must print one JSON object whose
# hookSpecificOutput carries hookEventName SessionStart and a non-empty
# additionalContext. Takes the script rather than a pipe: `| json_ok` would run
# the counters in a subshell, losing both the tally and any failure.
#
# Assert the nested shape, never a bare top-level additionalContext. That is the
# SDK/Copilot shape, and Claude Code ignores it — valid JSON, exit 0, core never
# injected. An assertion written against the shape the script happens to emit
# rather than the one the harness consumes is how that shipped unnoticed.
json_ok() {
  local name="$1" out
  # </dev/null matters: session-start.py drains stdin, so without an EOF the
  # hook blocks forever instead of failing.
  out=$(bash "$2" 2>/dev/null </dev/null)
  printf '%s' "$out" | bash py.sh -c '
import json,sys
d=json.load(sys.stdin)
assert isinstance(d,dict), "not a JSON object"
assert "additionalContext" not in d, "bare top-level additionalContext; Claude Code ignores it"
h=d["hookSpecificOutput"]
assert h["hookEventName"]=="SessionStart", h
assert h["additionalContext"], "empty additionalContext"
' >/dev/null 2>&1 && ok "$name" || bad "$name" "not valid JSON with hookSpecificOutput.additionalContext"
}

section "session-start" && {
# Delivery only. Pinning phrases from core.md proves transmission, not good
# behaviour, and freezes today's wording so a reword breaks the suite instead of
# core.md's own review.
json_ok "emits valid JSON" session-start.sh
# Force the no-Python branch: a py.sh that always fails must still yield a core.
# Check mktemp before using $TMP — an empty TMP would make the redirect below
# write to /py.sh, outside the sandbox this test is supposed to stay in.
TMP=$(mktemp -d) || { bad "no-Python fallback" "mktemp -d failed"; TMP=; }
if [ -n "$TMP" ] && [ -d "$TMP" ]; then
  cp session-start.sh session-start.py core.md "$TMP/" 2>/dev/null
  printf '#!/bin/bash\nexit 1\n' > "$TMP/py.sh"
  json_ok "falls back to a core when Python is unavailable" "$TMP/session-start.sh"
  # And with neither Python nor jq, the last-resort branch must still emit a
  # core. Asserted with grep, not a JSON parser — on the machine this branch
  # exists for, there is no JSON parser to validate it with.
  out=$(PATH=/usr/bin:/bin bash -c 'jq() { return 127; }; export -f jq 2>/dev/null; exec bash '"$TMP"'/session-start.sh' 2>/dev/null </dev/null)
  case "$out" in
    *'"hookEventName":"SessionStart"'*'"additionalContext"'*Tier\ 1*) ok "reduced core when neither Python nor jq is present" ;;
    *) bad "reduced core when neither Python nor jq is present" "got: ${out:0:80}" ;;
  esac
  # The branch itself has no parser, but the machine running the suite does.
  printf '%s' "$out" | bash py.sh -c 'import json,sys; d=json.load(sys.stdin)["hookSpecificOutput"]; assert d["hookEventName"]=="SessionStart" and d["additionalContext"]' >/dev/null 2>&1 \
    && ok "the reduced core is valid hook JSON" || bad "the reduced core is valid hook JSON"
  rm -rf "$TMP"
fi

# Safety: seeding a repo's settings.local.json adds missing model keys and never
# touches a value the user set — even an empty one, which means "ask me".
SEED=$(mktemp -d) || SEED=
if [ -n "$SEED" ] && [ -d "$SEED" ]; then
  git -C "$SEED" init -q 2>/dev/null
  mkdir -p "$SEED/.claude"
  printf '{"env":{"CLAUDE_ADVISOR_MODEL":"","KEEP":"1"}}' > "$SEED/.claude/settings.local.json"
  OUT=$(cd "$SEED" && env -u CLAUDE_CODE_SUBAGENT_MODEL -u CLAUDE_ADVISOR_MODEL HOME="$SEED" \
        USERPROFILE="$SEED" CLAUDE_PROJECT_DIR="$SEED" bash "$HOOKS/py.sh" "$HOOKS/session-start.py" \
        </dev/null 2>/dev/null)
  GOT=$(bash py.sh -c "import json,sys; e=json.load(open(sys.argv[1],encoding='utf-8-sig'))['env']; print(e.get('CLAUDE_CODE_SUBAGENT_MODEL'), repr(e.get('CLAUDE_ADVISOR_MODEL')), e.get('KEEP'))" \
        "$SEED/.claude/settings.local.json" 2>/dev/null | tr -d '\r')
  case "$GOT|$OUT" in
    "sonnet '' 1|"*"Subagent model: sonnet, the plugin default"*"Dispatch every subagent with \`model: sonnet\`"*)
      ok "seeds missing model keys, keeps the user's, and passes the default's alias until loaded" ;;
    *) bad "seeds missing model keys, keeps the user's, and passes the default's alias until loaded" \
           "got: $GOT / ${OUT:0:80}" ;;
  esac
  # Contract: the Agent tool's `model` takes only aliases, so a full id set in env
  # reaches the worker by passing none, and pinned cards get the id's alias.
  sst() { (cd "$SEED" && HOME="$SEED" USERPROFILE="$SEED" CLAUDE_PROJECT_DIR="$SEED" \
          bash "$HOOKS/py.sh" "$HOOKS/session-start.py" </dev/null 2>/dev/null); }
  OUT=$(CLAUDE_CODE_SUBAGENT_MODEL=test-sonnet-id CLAUDE_ADVISOR_MODEL=test-fable-id sst)
  case "$OUT" in
    *"test-sonnet-id (CLAUDE_CODE_SUBAGENT_MODEL). Dispatch the worker"*"with no \`model\`"*"code-reviewer: \`model: sonnet\`"*"Consult with \`model: fable\`"*)
      ok "a full id in env: worker passes no model, pinned cards and the advisor get its alias" ;;
    *) bad "a full id in env: worker passes no model, pinned cards and the advisor get its alias" \
           "got: ${OUT:0:120}" ;;
  esac
  OUT=$(CLAUDE_CODE_SUBAGENT_MODEL= CLAUDE_ADVISOR_MODEL=test-custom-id sst)
  case "$OUT" in
    *"Subagent model: not set — ask the operator"*"Consult with the alias the operator picks — ask first"*) ok "an unset or alias-less model asks rather than inventing one" ;;
    *) bad "an unset or alias-less model asks rather than inventing one" "got: ${OUT:0:120}" ;;
  esac
  rm -rf "$SEED"
fi

}
section "py.sh" && {
# With PATH holding none of python3/python/py, py.sh must fail loudly and name
# what it tried — silence here would be indistinguishable from "ran fine, did
# nothing", the exact failure mode this resolver exists to avoid on Windows.
# Invoked by the running interpreter's own path ($BASH), not a bare `bash`: the
# assignment below replaces PATH for the search too.
WT3=$(mktemp -d)
case "$WT3" in
  ""|/) bad "py.sh with no interpreter on PATH fails loudly, naming what it tried" \
        "mktemp -d gave an unusable path" ;;
  *)
    BASHBIN="${BASH:-$(command -v bash)}"
    OUT=$(PATH="$WT3" "$BASHBIN" py.sh -c pass 2>&1)
    RC=$?
    case "$RC:$OUT" in
      0:*) bad "py.sh with no interpreter on PATH fails loudly, naming what it tried" \
              "expected a non-zero exit, got 0" ;;
      *:*python3*) ok "py.sh with no interpreter on PATH fails loudly, naming what it tried" ;;
      *) bad "py.sh with no interpreter on PATH fails loudly, naming what it tried" \
             "exit $RC, output: ${OUT:0:120}" ;;
    esac
    rm -rf "$WT3" ;;
esac

}
section "budget" && {
# Always exit 0 and print nothing unless it has something to
# say. TMPDIR is redirected into the fixture: the ratchet keeps state there, so
# without it the suite would read and write the developer's real marks.
BG=$(mktemp -d) || { bad "budget fixtures" "mktemp -d failed"; BG=; }
if [ -n "$BG" ] && [ -d "$BG" ]; then
  mkdir -p "$BG/state" "$BG/Docs/Plan/topic" "$BG/src"

  # One write, not N appends: 300 file opens costs more on Windows than every
  # hook call in this block put together. mkdir first — without it a nested
  # fixture path silently fails to be written and budget.sh exits 0 on a missing
  # file, which reads as "stayed quiet, correctly".
  mklines() {
    local n=$1 f=$2 line=${3:-x} s="" i=1
    mkdir -p "$(dirname "$f")" 2>/dev/null
    while [ "$i" -le "$n" ]; do s="${s}${line}
"; i=$((i+1)); done
    printf '%s' "$s" > "$f"
  }

  # bg <quiet|speaks> <name> <path>
  bg() {
    local mode="$1" name="$2" path="$3" out got
    out=$(printf '{"tool_input":{"file_path":"%s"}}' "$path" \
      | TMPDIR="$BG/state" bash "$HOOKS/budget.sh" 2>/dev/null)
    got=$?
    BG_OUT=$out
    if [ "$got" != 0 ]; then bad "$name" "exit $got — this hook must never block"
    elif [ "$mode" = quiet ] && [ -n "$out" ]; then bad "$name" "expected silence, got: ${out:0:90}"
    elif [ "$mode" = speaks ] && [ -z "$out" ]; then bad "$name" "expected a warning, got nothing"
    else ok "$name"; fi
  }

  IDX="$BG/Docs/Plan/topic/INDEX.md"
  PHASE="$BG/Docs/Plan/topic/phase-1-schema.md"

  mklines 500 "$BG/src/app.js"
  bg quiet "silent on a source file, whatever its length" "$BG/src/app.js"
  mklines 150 "$IDX"
  bg speaks "warns when an index crosses its budget" "$IDX"
  # Parsed, not pattern-matched: output that looks right and isn't valid JSON is
  # discarded silently.
  printf '%s' "$BG_OUT" | bash py.sh -c '
import json,sys
d=json.load(sys.stdin)["hookSpecificOutput"]
assert d["hookEventName"]=="PostToolUse", d
assert d["additionalContext"]
' >/dev/null 2>&1 && ok "emits hookSpecificOutput with hookEventName PostToolUse" \
    || bad "emits hookSpecificOutput with hookEventName PostToolUse" "got: ${BG_OUT:0:90}"

  # The ratchet, which is the whole design. Re-warning on every later edit —
  # including the ones that fix the file — is how this becomes something to
  # scroll past.
  bg quiet "does not re-warn when the file has not grown" "$IDX"
  mklines 200 "$IDX"; bg speaks "warns again when an edit makes the overage worse" "$IDX"

  # Budget is per file kind: the INDEX arm budgets 100 and warns, the phase arm
  # budgets 200 and stays silent at the same length.
  mklines 250 "$PHASE"; bg speaks "warns when a phase crosses its own budget" "$PHASE"
  # The handoff arm is the one budgeted in TOKENS, estimated at 4 chars each, and
  # the only budget the operator can move. The fat file below is ~7200, over the
  # 5000 default.
  HO="$BG/Docs/Handoff/2026-09-11/resident-core-prune.md"
  FAT=xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
  mklines 400 "$HO" "$FAT"
  bg speaks "warns when a handoff crosses its token budget" "$HO"
  # Raising it with the override must silence exactly that file.
  HO2="$BG/Docs/Handoff/2026-09-11/raised.md"
  mklines 400 "$HO2" "$FAT"
  OUT=$(printf '{"tool_input":{"file_path":"%s"}}' "$HO2"     | TMPDIR="$BG/state" CLAUDE_HANDOFF_DOC_TOKENS=20000 bash "$HOOKS/budget.sh" 2>/dev/null)
  [ -z "$OUT" ] && ok "CLAUDE_HANDOFF_DOC_TOKENS raises the handoff budget"     || bad "CLAUDE_HANDOFF_DOC_TOKENS raises the handoff budget" "expected silence, got: ${OUT:0:120}"

  # Safety: the mark path is predictable, so on a shared /tmp it can be planted
  # as a symlink and the write would truncate its target. The mark is created BY
  # the hook and never recomputed here — an assertion that reimplements the key
  # keeps passing after the key changes, which this repo has shipped before.
  RIT="$BG/Docs/Plan/sym/INDEX.md"
  VICTIM="$BG/victim.txt"
  printf 'must survive\n' > "$VICTIM"
  mklines 150 "$RIT"
  printf '{"tool_input":{"file_path":"%s"}}' "$RIT" \
    | TMPDIR="$BG/symstate" bash "$HOOKS/budget.sh" >/dev/null 2>&1
  MARKF=$(ls "$BG/symstate/my-claude-setup-budget"/* 2>/dev/null | head -1)
  if [ -n "$MARKF" ] && rm -f "$MARKF" && ln -s "$VICTIM" "$MARKF" 2>/dev/null; then
    mklines 250 "$RIT"
    printf '{"tool_input":{"file_path":"%s"}}' "$RIT" \
      | TMPDIR="$BG/symstate" bash "$HOOKS/budget.sh" >/dev/null 2>&1
    [ "$(cat "$VICTIM" 2>/dev/null)" = "must survive" ] \
      && ok "does not write through a symlink planted at its mark path" \
      || bad "does not write through a symlink planted at its mark path" "target was overwritten"
  else
    skip "planted-symlink case (symlinks unavailable to this user)"
  fi

  OUT=$(printf 'not json at all, but it does mention docs' \
    | TMPDIR="$BG/state" bash "$HOOKS/budget.sh" 2>/dev/null)
  if [ $? = 0 ] && [ -z "$OUT" ]; then
    ok "silent and exit 0 on an unparseable payload"
  else
    bad "silent and exit 0 on an unparseable payload" "got: ${OUT:0:90}"
  fi

  rm -rf "$BG"
fi

}
section "tier-2 reviewer notice" && {
bash py.sh -c '
import importlib.util, json, pathlib, tempfile
# Loaded by path, not by name: the filename is hyphenated, so it is not a legal
# module identifier and a plain import would fail.
_spec = importlib.util.spec_from_file_location("ss", "session-start.py")
s = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(s)
tmp = pathlib.Path(tempfile.mkdtemp())

# Enabled: say nothing. The resident ladder already orders a fresh
# feature-dev:code-reviewer by default, so a notice here was a resident
# instruction restated at resident cost, every session, forever.
cfg = tmp / "on.json"
cfg.write_text(json.dumps({"enabledPlugins": {"feature-dev@claude-plugins-official": True}}))
s.read_settings = lambda: json.loads(cfg.read_text())
assert s.reviewer_notice() == "", s.reviewer_notice()

# Absent: this is the branch that carries information nothing else has — the
# ladder names a rung with no agent behind it, and a review that silently did
# not happen is the failure the whole notice exists for.
s.read_settings = lambda: {}
out = s.reviewer_notice()
assert "unavailable" in out, out
assert "feature-dev:code-reviewer" in out, out

# Unreadable settings must not cost the session its core.
def boom(): raise OSError("nope")
s.read_settings = boom
assert s.reviewer_notice() == ""
' >/dev/null 2>&1 && ok "silent when Tier 2 is installed, flags it when absent, fails open" \
  || bad "silent when Tier 2 is installed, flags it when absent, fails open"

}
section "self-heal" && {
# Safety class: this code rewrites settings.json and deletes directories, so it
# keeps full coverage even under a suite this size. Driven against a FAKE home,
# never the real one — a suite that proves it works by doing it to the operator's
# machine is not a test, it is an incident. USERPROFILE and HOME are both set
# because Path.home() reads whichever the platform prefers, and selfheal resolves
# its paths at import time, so the environment has to be in place before the
# interpreter loads it — hence the subprocess.
bash py.sh -c "
import json, io, os, sys, tempfile, shutil
from pathlib import Path

home = Path(tempfile.mkdtemp())
os.environ['USERPROFILE'] = str(home); os.environ['HOME'] = str(home)
cache = home / '.claude/plugins/cache/my-claude-setup/my-claude-setup'
old, new = cache / '1.9.0', cache / '1.10.0'
for d in (old, new):
    (d / 'assets').mkdir(parents=True)
(new / 'assets/statusline-launcher.mjs').write_text('export default 1')
(new / 'CHANGELOG.md').write_text('## [1.10.0]\n### Added\n- **Shiny thing** - x\n## [1.9.0]\n### Added\n- **Old thing**\n')
(home / '.claude/plugins/installed_plugins.json').write_text(json.dumps(
    {'plugins': {'my-claude-setup@my-claude-setup': [
        {'installPath': str(new), 'version': '1.10.0'}]}}))
(home / '.claude/settings.json').write_text(json.dumps({
    'statusLine': {'type': 'command',
        'command': 'node \"/x/cache/my-claude-setup/my-claude-setup/1.0.0/assets/statusline.mjs\"'},
    'model': 'user-chose-this'}))
(home / '.claude/.my-claude-setup-version').write_text('1.9.0')

sys.path.insert(0, os.getcwd())
import selfheal
first = selfheal.heal()
cfg = json.load(io.open(home / '.claude/settings.json', encoding='utf-8-sig'))
cmd = cfg['statusLine']['command']
second = selfheal.heal()

ok = all([
    'statusline.mjs' in cmd,                  # repointed off the pinned path
    '1.0.0' not in cmd,
    (home / '.claude/statusline.mjs').is_file(),
    cfg.get('model') == 'user-chose-this',    # user's own keys untouched
    not old.exists() and new.exists(),        # pruned the superseded release only
    'setup.md' in first and 'Part 1' in first,# hands the rest to the session
    (home / '.claude/.my-claude-setup-last-update.md').is_file(),  # on disk, not only injected
    first.strip() and not second.strip(),     # says it once
    'Added: Shiny thing' in first and 'Old thing' not in first,  # what's new, this span only
])
shutil.rmtree(home, ignore_errors=True)
sys.exit(0 if ok else 1)
" >/dev/null 2>&1 \
  && ok "on a version change: reports what's new, repairs, prunes, says it once" \
  || bad "on a version change: reports what's new, repairs, prunes, says it once"

# The settings.json a user actually has may be malformed or BOM-prefixed, and a
# BOM makes a healthy config look absent. One fixture, three payloads: three
# near-identical copies of the block above cost 90 lines to vary one string.
bash py.sh -c "
import json, os, sys, tempfile, shutil
from pathlib import Path

def run(payload, bom=False):
    home = Path(tempfile.mkdtemp())
    os.environ['USERPROFILE'] = str(home); os.environ['HOME'] = str(home)
    cache = home / '.claude/plugins/cache/my-claude-setup/my-claude-setup'
    old, new = cache / '1.9.0', cache / '1.10.0'
    for d in (old, new):
        (d / 'assets').mkdir(parents=True)
    (new / 'assets/statusline-launcher.mjs').write_text('export default 1')
    (home / '.claude/plugins/installed_plugins.json').write_text(json.dumps(
        {'plugins': {'my-claude-setup@my-claude-setup': [
            {'installPath': str(new), 'version': '1.10.0'}]}}))
    raw = payload.encode('utf-8')
    (home / '.claude/settings.json').write_bytes((b'\xef\xbb\xbf' if bom else b'') + raw)
    (home / '.claude/.my-claude-setup-version').write_text('1.9.0')
    sys.path.insert(0, os.getcwd())
    for m in ('selfheal',):
        sys.modules.pop(m, None)
    import selfheal
    out = selfheal.heal()
    shutil.rmtree(home, ignore_errors=True)
    return out

valid = json.dumps({'model': 'user-chose-this'})
sys.exit(0 if all([
    \"didn't parse\" in run('{not valid json'),
    \"didn't parse\" not in run(valid),
    \"didn't parse\" not in run(valid, bom=True),
]) else 1)
" >/dev/null 2>&1 \
  && ok "notes a settings.json that didn't parse, and stays quiet for valid and BOM-prefixed ones" \
  || bad "notes a settings.json that didn't parse, and stays quiet for valid and BOM-prefixed ones"

}
section "consistency" && {
# What holds the plugin together across files. A release breaks here, silently,
# in ways no single hook's own section would catch.

# The core has to reach every kind of session start. A matcher that omits a
# source means Claude Code never invokes the hook for it, so a session resumed
# that way gets no rules at all — silently.
S=$(bash py.sh -c 'import json;print(json.load(open("hooks.json"))["hooks"]["SessionStart"][0]["matcher"])' 2>/dev/null)
MISSING=""
for want in startup resume clear compact; do
  case "$S" in *"$want"*) ;; *) MISSING="$MISSING $want" ;; esac
done
[ -z "$MISSING" ] && ok "SessionStart matcher covers every source the hook handles" \
  || bad "SessionStart matcher covers every source the hook handles" "missing:$MISSING (matcher: $S)"

# A matcher check certifies the event a hook is wired to and says nothing about
# whether the hook is still wired at all: point a command somewhere else, or
# delete it, and the matcher keeps it green while nothing runs. So assert the
# commands too, and that every registered command resolves to a file that
# exists — a path typo in hooks.json is silent at runtime.
bash py.sh -c '
import json,os,sys
doc=json.load(open("hooks.json"))
h=doc["hooks"]
want={("PostToolUse",0):"budget.sh",
      ("SessionStart",0):"session-start.sh"}
bad=[]
for (event,i),script in want.items():
    try: cmd=h[event][i]["hooks"][0]["command"]
    except Exception as e: bad.append("%s[%d] missing: %s"%(event,i,e)); continue
    # Equality, not containment: `budget.sh in "hooks/not-budget.sh"` is true, so
    # a substring test accepts a different script with a colliding name — and the
    # existence check below would accept it too.
    expect=chr(34)+"${CLAUDE_PLUGIN_ROOT}/hooks/"+script+chr(34)
    if cmd != expect: bad.append("%s[%d] runs %r, expected %r"%(event,i,cmd,expect))
for event,entries in h.items():
    for i,entry in enumerate(entries):
        for hk in entry.get("hooks",[]):
            cmd=hk.get("command","")
            if "${CLAUDE_PLUGIN_ROOT}" not in cmd:
                bad.append("%s[%d] is not plugin-root relative: %r"%(event,i,cmd)); continue
            rel=cmd.strip(chr(34)).split("${CLAUDE_PLUGIN_ROOT}/",1)[-1]
            if not os.path.exists(os.path.join("..",rel)):
                bad.append("%s[%d] points at a missing file: %s"%(event,i,rel))
sys.exit(0 if not bad else 1)
' >/dev/null 2>&1 && ok "every hooks.json command names the script it claims, and it exists" \
  || bad "every hooks.json command names the script it claims, and it exists"

# project-docs names the template header as the single source of truth for every
# line budget, and budget.sh necessarily holds a second copy — a hook cannot read
# a header at runtime. Two copies of a number drift, and the drift is invisible:
# the hook keeps warning, just at a threshold the documents no longer state.
bash py.sh -c '
import re,sys
# handoff.md is deliberately absent: it is the one arm budgeted in tokens
# rather than lines, and its own case below pins that contract.
pairs={"plan-index.md":"INDEX.md","plan-phase.md":"phase-","backlog.md":"Backlog.md","codemap.md":"CODEMAP.md"}
src=open("budget.sh",encoding="utf-8").read()
arms=dict(re.findall(r"^ +([^\n)]+)\)\n\s*BUDGET=(\d+)", src, re.M))
hook={}
for pat,n in arms.items():
    for alt in pat.split("|"):
        hook[alt.rstrip("*.md") if alt.startswith("phase-") else alt]=int(n)
bad=[]
for tpl,key in pairs.items():
    txt=open("../assets/templates/"+tpl,encoding="utf-8").read()
    m=re.search(r"\*\*Budget: (\d+) lines", txt)
    if not m: bad.append(tpl+" states no budget in its header"); continue
    if key not in hook: bad.append(tpl+" -> "+key+" is not budgeted by budget.sh"); continue
    if hook[key]!=int(m.group(1)):
        bad.append("%s says %s, budget.sh says %d" % (tpl,m.group(1),hook[key]))
sys.exit(0 if not bad else 1)
' >/dev/null 2>&1 && ok "every template budget matches the number budget.sh enforces" \
  || bad "every template budget matches the number budget.sh enforces"

# The handoff is budgeted in tokens, so it is pinned separately: the template
# header, the hook's default and the env var must all name the same number. A
# figure stated in two places drifts, and the drift is invisible — the hook goes
# on warning, just at a threshold the document no longer states.
bash py.sh -c '
import re,sys
tpl=open("../assets/templates/handoff.md",encoding="utf-8").read()
src=open("budget.sh",encoding="utf-8").read()
m=re.search(r"\*\*Budget: (\d+) tokens", tpl)
d=re.search(r"BUDGET=5000|\[ -z .\$BUDGET. \] && BUDGET=(\d+)", src)
bad=[]
if not m: bad.append("handoff.md states no token budget")
if not d: bad.append("budget.sh states no handoff default")
if m and d:
    hook=d.group(1) or d.group(0).split("=")[-1]
    if m.group(1)!=hook: bad.append("template %s vs hook %s"%(m.group(1),hook))
for f,t in (("handoff.md",tpl),("budget.sh",src)):
    if "CLAUDE_HANDOFF_DOC_TOKENS" not in t: bad.append(f+" does not name the override")
sys.exit(0 if not bad else 1)
' >/dev/null 2>&1 && ok "the handoff token budget agrees between template, hook and override" \
  || bad "the handoff token budget agrees between template, hook and override"

# The companion roster is stated in three places — setup.md installs it, core.md
# routes to it, README.md documents it — and each needs
# its own wording, so none can be generated from another. What can be enforced is
# that they name the same set. Set equality in every direction: an earlier
# version only checked that setup.md's entries appeared in core.md, which passes
# happily when a companion is DROPPED from setup.md — the exact drift it was
# added to catch. Only setup.md's **Companions** block counts.
bash py.sh -c '
import re,sys
def companions_setup(t):
    m=re.search(r"\*\*Companions\*\*.*?```bash\n(.*?)```", t, re.S)
    return set(re.findall(r"claude plugin install ([a-z0-9-]+)@", m.group(1))) if m else set()
def companions_core(t):
    for l in t.splitlines():
        if "Companion plugins" in l: return set(re.findall(r"([a-z0-9-]+) = ", l))
    return set()
src={
 "setup.md":     companions_setup(open("../commands/setup.md",encoding="utf-8").read()),
 "core.md":      companions_core(open("core.md",encoding="utf-8").read()),
 "README.md":    set(re.findall(r"^\| `([a-z0-9-]+)` \| \*\*", open("../README.md",encoding="utf-8").read(), re.M)),
}
if not all(src.values()): sys.exit(1)          # a parser that found nothing is a failure, not a pass
sys.exit(0 if len(set(map(frozenset, src.values())))==1 else 1)
' >/dev/null 2>&1 && ok "setup.md, core.md and README name the same companions" \
  || bad "setup.md, core.md and README name the same companions"

# Never `python3` directly — every entry point goes through py.sh, which probes
# candidates instead of trusting a name. py.sh itself is the one file allowed to
# name it; a comment explaining the rule, or prose in backticks, is not an
# invocation.
bash py.sh -c '
import glob,sys
files = (glob.glob("*.sh") + glob.glob("*.py")
         + glob.glob("../commands/*.md") + glob.glob("../skills/**/*.md", recursive=True))
bad=[]
for f in files:
    if f == "py.sh":
        continue
    try:
        text=open(f,encoding="utf-8").read()
    except Exception:
        continue
    for i,line in enumerate(text.splitlines(),1):
        if "python3" not in line:
            continue
        if line.strip().startswith("#"):
            continue
        if "`python3`" in line:
            continue
        bad.append("%s:%d: %s" % (f,i,line.strip()[:100]))
sys.exit(0 if not bad else 1)
' >/dev/null 2>&1 && ok "nothing outside py.sh invokes python3 directly" \
  || bad "nothing outside py.sh invokes python3 directly"

# The Agent tool has no effort parameter, so these definitions are the only place
# a subagent's effort is set. Losing `effort: high`, or giving the advisor write
# tools, is silent at runtime — and the routing is prose in core.md and
# agent-protocol, so a renamed agent leaves both naming a type that doesn't exist.
bash py.sh -c '
import re,sys
bad=[]
for name in ("worker","advisor"):
    txt=open("../agents/%s.md"%name,encoding="utf-8").read()
    fm=txt.split("---")[1] if txt.startswith("---") else ""
    if not re.search(r"^name: %s$"%name, fm, re.M): bad.append(name+": name")
    if not re.search(r"^effort: high$", fm, re.M): bad.append(name+": effort")
    for doc in ("core.md","../skills/agent-protocol/SKILL.md"):
        if "my-claude-setup:"+name not in open(doc,encoding="utf-8").read(): bad.append(doc+" misses "+name)
adv=open("../agents/advisor.md",encoding="utf-8").read().split("---")[1]
m=re.search(r"^disallowedTools: (.*)$", adv, re.M)
if not m or not {"Write","Edit","NotebookEdit"} <= {t.strip() for t in m.group(1).split(",")}: bad.append("advisor can write")
sys.exit(0 if not bad else 1)
' >/dev/null 2>&1 && ok "worker and advisor pin effort high, advisor is read-only, and the docs route to both" \
  || bad "worker and advisor pin effort high, advisor is read-only, and the docs route to both"

# The Docs rule is prose in several places and one line in .gitignore. Prose
# drifts; this is what notices. Anchored matters: a bare Docs/ also matches a
# nested packages/*/Docs/.
bash py.sh -c '
import sys
lines=[l.strip() for l in open("../.gitignore",encoding="utf-8").read().splitlines()]
sys.exit(0 if "/Docs/" in lines and "Docs/" not in lines else 1)
' >/dev/null 2>&1 && ok "this repo ignores Docs/ root-anchored, as the convention ships it" \
  || bad "this repo ignores Docs/ root-anchored, as the convention ships it"

}
section "status line" && {
# It sits on the render path of every session, so a throw here blanks the bar
# with nothing surfaced — which happened twice during development and was
# invisible until checked by hand. These assertions drive the real script and
# read what it produced; they never recompute its logic.
SL="../assets/statusline.mjs"
if command -v node >/dev/null 2>&1 && [ -f "$SL" ]; then
  # HOME is overridden for every call below so the sensor never writes into the
  # developer's real cache.
  SLHOME=$(mktemp -d) || { bad "status line fixtures" "mktemp -d failed"; SLHOME=; }
  sl() { printf '%s' "$1" | USERPROFILE="$SLHOME" HOME="$SLHOME" node "$SL" 2>/dev/null; }
  sl_exit() { printf '%s' "$1" | USERPROFILE="$SLHOME" HOME="$SLHOME" node "$SL" >/dev/null 2>&1; echo $?; }

  # Deliberately synthetic values. The script echoes whatever the payload names,
  # so a real model id would prove nothing a placeholder doesn't — and a fixture
  # carrying one reads as a claim about which models exist, then breaks or
  # quietly stops testing anything the next time naming changes.
  FULL='{"cwd":"'"$PWD"'","effort":{"level":"EFFORTVAL"},"model":{"id":"test-model","display_name":"TESTMODEL"},"context_window":{"total_input_tokens":250000,"total_output_tokens":12400,"context_window_size":1000000,"used_percentage":25,"current_usage":{"input_tokens":2,"cache_read_input_tokens":248000,"cache_creation_input_tokens":1998}},"cost":{"total_cost_usd":1.5,"total_duration_ms":600000,"total_lines_added":10,"total_lines_removed":2}}'

  [ "$(sl_exit 'not json')" = 0 ] && ok "exits 0 on non-JSON input" || bad "exits 0 on non-JSON input"

  OUT=$(sl "$FULL")
  case "$OUT" in
    *TESTMODEL*EFFORTVAL*) ok "passes model and effort through from the payload" ;;
    *) bad "passes model and effort through from the payload" "got: ${OUT:0:70}" ;;
  esac
  # A field the payload omitted must produce no widget at all, not a zero.
  case "$(sl '{"model":{"display_name":"TESTMODEL"}}')" in
    *Session*|*Context*|*"Cache Hit"*|*" out "*) bad "omits widgets whose payload fields are absent" ;;
    *) ok "omits widgets whose payload fields are absent" ;;
  esac

  [ -n "$SLHOME" ] && rm -rf "$SLHOME"
else
  skip "status line assertions skipped (no node on PATH)"
fi

}

printf '\n%s passed, %s failed, %s skipped\n' "$N_OK" "$N_FAIL" "$N_SKIP"
[ "$N_FAIL" = 0 ]
