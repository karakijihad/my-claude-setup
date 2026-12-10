#!/bin/bash
# PostToolBatch. Never blocks: every path exits 0.
#
# The model cannot see its own token usage and no hook payload carries it.
# assets/statusline.mjs writes the session's fill to a state file on every render;
# this hook reads it and speaks in two stages: once as a heads-up near the handoff
# budget, then past the budget as a handoff directive, repeated per 5%-of-context
# crossing. Below the heads-up it says nothing.
#
# PostToolBatch, not PostToolUse: PostToolUse runs concurrently for a parallel
# batch and would race the ratchet file below. Rejections are ordered
# cheapest-first; see lib-parse.sh for the `read`/`${0%/*}` notes.

_HOOK_DIR="${0%/*}"; [ "$_HOOK_DIR" = "$0" ] && _HOOK_DIR="."
IFS= read -r -d '' INPUT

# --- 1. Subagent check --------------------------------------------------
# session_id and agent_id are top-level payload fields (parse_all only reads
# tool_input), so they need their own extraction. Newline-delimited: neither can
# hold a newline, and a literal NUL does not survive jq's argv.
_JQ_TOP='(.session_id // ""), (.agent_id // "")'
_PY_TOP="
import json,sys
try:
    obj=json.loads(sys.stdin.buffer.read().decode('utf-8','replace') or '{}')
    sid=obj.get('session_id','')
    aid=obj.get('agent_id','')
    vals=[sid if isinstance(sid,str) else '', aid if isinstance(aid,str) else '']
except Exception:
    vals=['','']
for v in vals:
    sys.stdout.write(v.replace(chr(10),' ').replace(chr(13),' ') + chr(10))
"

# Cheapest first: bash reads the flat fields itself with no process, since most
# batches end in a silent exit and an interpreter spawn would be wasted. A regex
# alone takes the first match in the raw payload, and a PostToolBatch payload
# carries the whole tool_calls array, where a tool's own structured input may hold
# a `session_id` or `agent_id` key (that silently disabled the hook, and made the
# main session look like a subagent). So the COUNT decides: exactly one
# "session_id" key and zero "agent_id" keys means the regex cannot have matched
# anything else; anything else is ambiguous and goes to the interpreter.
_KS='"session_id"'; _KA='"agent_id"'
_T=${INPUT//"$_KS"/}; N_SID=$(( (${#INPUT} - ${#_T}) / ${#_KS} ))
_T=${INPUT//"$_KA"/}; N_AID=$(( (${#INPUT} - ${#_T}) / ${#_KA} ))

SESSION_ID=""; AGENT_ID=""
if [ "$N_SID" = 1 ] && [ "$N_AID" = 0 ]; then
  [[ $INPUT =~ \"session_id\"[[:space:]]*:[[:space:]]*\"([^\"]*)\" ]] && SESSION_ID="${BASH_REMATCH[1]}"
else
  # `tr -d '\r'`: a native Windows jq.exe/python.exe writes "\r\n", and an empty
  # field would read back as a lone "\r" and misread as a present agent_id.
  { IFS= read -r SESSION_ID; IFS= read -r AGENT_ID; } \
    < <(printf '%s' "$INPUT" | jq -r "$_JQ_TOP" 2>/dev/null | tr -d '\r')
  if [ -z "$SESSION_ID$AGENT_ID" ]; then
    SESSION_ID=""; AGENT_ID=""
    { IFS= read -r SESSION_ID; IFS= read -r AGENT_ID; } \
      < <(printf '%s' "$INPUT" | bash "$_HOOK_DIR/py.sh" -c "$_PY_TOP" 2>/dev/null | tr -d '\r')
  fi
fi

# A subagent's own fill is not the main session's: silent.
[ -n "$AGENT_ID" ] && exit 0

# --- 2. Locate and validate the state file ------------------------------
[ -z "$SESSION_ID" ] && exit 0

# session_id becomes a filename: reduce it to a safe charset (as budget.sh does).
SAFE_ID=${SESSION_ID//[^A-Za-z0-9._-]/_}
[ -z "$SAFE_ID" ] && exit 0

CACHE_REL=".claude/cache/my-claude-setup"

# USERPROFILE first, then HOME — the sensor's precedence, because both must name
# the same file. The sensor is node under the harness (USERPROFILE set, HOME often
# not); this is bash (HOME always set). A pinned HOME or redirected profile
# separates them, and a reader that guessed the other root would look where the
# writer never wrote, silently.
STATE_FILE=""
for _root in "${USERPROFILE:-}" "${HOME:-}"; do
  [ -z "$_root" ] && continue
  case "$_root" in
    *\*) _root=$(cygpath -u "$_root" 2>/dev/null) || continue ;;
  esac
  [ -z "$_root" ] && continue
  if [ -f "$_root/$CACHE_REL/$SAFE_ID.json" ]; then
    CACHE_DIR="$_root/$CACHE_REL"
    STATE_FILE="$CACHE_DIR/$SAFE_ID.json"
    break
  fi
done
[ -z "$STATE_FILE" ] && exit 0

# The state file is written by statusline.mjs with a fixed shape:
#   {"session_id":"...","used":N,"size":N,"pct":N}
# so a regex per key is enough. A torn write, foreign file or non-numeric value
# fails to match, leaves the variable empty, and falls out quietly below.
BODY=""
IFS= read -r -d '' BODY < "$STATE_FILE" 2>/dev/null
ST_SID=""; USED=""; SIZE=""; PCT=""
[[ $BODY =~ \"session_id\"[[:space:]]*:[[:space:]]*\"([^\"]*)\" ]] && ST_SID="${BASH_REMATCH[1]}"
[[ $BODY =~ \"used\"[[:space:]]*:[[:space:]]*([0-9]+)[[:space:]]*[,}] ]] && USED="${BASH_REMATCH[1]}"
[[ $BODY =~ \"size\"[[:space:]]*:[[:space:]]*([0-9]+)[[:space:]]*[,}] ]] && SIZE="${BASH_REMATCH[1]}"
[[ $BODY =~ \"pct\"[[:space:]]*:[[:space:]]*([0-9]+)[[:space:]]*[,}] ]] && PCT="${BASH_REMATCH[1]}"

# A state file left over from another session (its session_id disagreeing with the
# payload's) or malformed: quiet.
[ -z "$ST_SID" ] && exit 0
[ "$ST_SID" != "$SESSION_ID" ] && exit 0
case "$USED" in ''|*[!0-9]*) exit 0 ;; esac
case "$SIZE" in ''|*[!0-9]*) exit 0 ;; esac
case "$PCT"  in ''|*[!0-9]*) exit 0 ;; esac
[ "$SIZE" -le 0 ] && exit 0

# --- 3. Budget in tokens -------------------------------------------------
# All knobs optional and validated alike; a malformed one falls back to its
# default rather than erroring, since a hook that refuses to run over a bad config
# value stops reporting the one number the session cannot otherwise see.
#   CLAUDE_HANDOFF_BUDGET    absolute tokens; wins over the percentage
#   CLAUDE_HANDOFF_PCT       percent of the reported window (default 50)
#   CLAUDE_HANDOFF_SOFT_PCT  percent of the window for the heads-up
PCT_LIMIT=""
case "${CLAUDE_HANDOFF_PCT:-}" in
  ''|*[!0-9]*) ;;
  0) ;;
  *) [ "$CLAUDE_HANDOFF_PCT" -le 100 ] && PCT_LIMIT="$CLAUDE_HANDOFF_PCT" ;;
esac
[ -z "$PCT_LIMIT" ] && PCT_LIMIT=50

BUDGET=""
case "${CLAUDE_HANDOFF_BUDGET:-}" in
  ''|*[!0-9]*) ;;
  0) ;;
  *) BUDGET="$CLAUDE_HANDOFF_BUDGET" ;;
esac
[ -z "$BUDGET" ] && BUDGET=$((SIZE * PCT_LIMIT / 100))

# Heads-up threshold. Unset, malformed, or at or past the budget (a heads-up after
# the directive is no heads-up) it falls back to 80% of the budget.
SOFT=""
case "${CLAUDE_HANDOFF_SOFT_PCT:-}" in
  ''|*[!0-9]*) ;;
  0) ;;
  *) [ "$CLAUDE_HANDOFF_SOFT_PCT" -le 100 ] && SOFT=$((SIZE * CLAUDE_HANDOFF_SOFT_PCT / 100)) ;;
esac
{ [ -z "$SOFT" ] || [ "$SOFT" -ge "$BUDGET" ]; } && SOFT=$((BUDGET * 80 / 100))

# Below the heads-up: silent, and nothing written.
[ "$USED" -lt "$SOFT" ] && exit 0

# --- 4. Ratchet ------------------------------------------------------------
# One integer in the band file. Level 0 is the heads-up, which fires once; past the
# budget the level is 1 plus the 5%-of-context bucket, so the directive repeats as
# the bucket advances. A level only ever rises.
if [ "$USED" -ge "$BUDGET" ]; then LEVEL=$((1 + PCT / 5)); else LEVEL=0; fi
BAND_FILE="$CACHE_DIR/$SAFE_ID.band"

# Trust the cache dir or don't use it: a predictable path on a shared location
# could be a pre-planted symlink (same reasoning as budget.sh's STATE_OK).
mkdir -p "$CACHE_DIR" 2>/dev/null
CACHE_OK=1
{ [ -d "$CACHE_DIR" ] && [ ! -L "$CACHE_DIR" ] && [ -O "$CACHE_DIR" ]; } || CACHE_OK=0

LAST=-1
if [ "$CACHE_OK" = 1 ] && [ -f "$BAND_FILE" ] && [ ! -L "$BAND_FILE" ]; then
  read -r LAST < "$BAND_FILE" 2>/dev/null
  case "$LAST" in ''|*[!0-9]*) LAST=-1 ;; esac
fi

[ "$LEVEL" -le "$LAST" ] && exit 0

if [ "$CACHE_OK" = 1 ]; then
  [ -L "$BAND_FILE" ] && rm -f -- "$BAND_FILE" 2>/dev/null
  printf '%s' "$LEVEL" > "$BAND_FILE" 2>/dev/null
fi

# --- 5. Format and emit ---------------------------------------------------
# awk for the rounding: bash has no floating point, and another interpreter spawn
# through py.sh for three divisions would cost more.
read -r KU KB SM KS < <(awk -v u="$USED" -v b="$BUDGET" -v s="$SIZE" \
  'BEGIN { printf "%d %d %.1f %d\n", (u/1000)+0.5, (b/1000)+0.5, s/1000000, (s/1000)+0.5 }' | tr -d '\r')

# "0.2M" reads worse than "200k": tenths of an M only once there is a whole M.
if [ "$SIZE" -ge 1000000 ]; then WIN="${SM}M"; else WIN="${KS}k"; fi

if [ "$USED" -ge "$BUDGET" ]; then
  MSG="[context] ${KU}k/${WIN} (${PCT}%) — past the ${KB}k handoff budget. Write the handoff per my-claude-setup:project-docs now, and in your next reply give the operator its path and tell them to start a fresh session; you cannot start one yourself. If this budget is wrong, set CLAUDE_HANDOFF_PCT (a percentage) or CLAUDE_HANDOFF_BUDGET (absolute tokens)."
else
  MSG="[context] ${KU}k/${WIN} (${PCT}%) — nearing the ${KB}k handoff budget. Keep working; note what a handoff would need to carry."
fi

# hookSpecificOutput WITH hookEventName — a bare additionalContext is the SDK shape
# and Claude Code discards it silently. MSG is digits and fixed literals only, so
# nothing needs JSON escaping.
printf '{"hookSpecificOutput":{"hookEventName":"PostToolBatch","additionalContext":"%s"}}\n' "$MSG"

exit 0
