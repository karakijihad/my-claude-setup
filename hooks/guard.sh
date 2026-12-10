#!/bin/bash
# PreToolUse (Bash|Edit|Write|NotebookEdit|PowerShell — keep hooks.json's matcher in sync).
# Exit 2 = block.
#
# Dispatches on which payload field is present, so an Edit never pays for the Bash
# checks. Covers the operations git-protocol says to confirm before running.
# Matches are bash's own [[ =~ ]], not `echo | grep`: spawn count is the cost.
#
# ERE, not PCRE: bash has no \s and no \b, so those are [[:space:]] and an
# explicit ([[:space:]]|$). Patterns live in single-quoted variables and are
# matched unquoted — quoting the right-hand side of =~ makes bash match it as a
# literal string, which would silently disable every check in this file.

# `read`/`${0%/*}`, not `$(cat)`/`$(dirname)`: see lib-parse.sh.
IFS= read -r -d '' INPUT
_HOOK_DIR="${0%/*}"; [ "$_HOOK_DIR" = "$0" ] && _HOOK_DIR="."
. "$_HOOK_DIR/lib-parse.sh"

parse_all

if [ -n "$CMD" ]; then
  # --- Bash ---------------------------------------------------------------
  # `\b` has no ERE equivalent, and `-f([[:space:]]|$)` is the wrong substitution:
  # it stops matching when the flag is followed by `;` or `&&`, silently allowing a
  # chained force-push. [^a-zA-Z0-9_] is what `\b` after a word char means.
  RE_WORD_END='([^a-zA-Z0-9_]|$)'
  # `--force` gets the same boundary. `--force-with-lease` is blocked deliberately:
  # the lease protects collaborators but still rewrites published history, which is
  # what a human is asked to confirm. Pinned by a test; do not "fix" it back.
  #
  # RE_Q: optional quote in front of an rm target. A double-quoted assignment
  # because the single-quoted RE_DESTRUCTIVE cannot hold a literal quote char.
  RE_Q="[\"']?"
  # rm flags are matched fused (-rf, -fr) and split across two words (-r -f,
  # --recursive --force), each order its own alternative. git clean tolerates up
  # to two unrelated leading flags before the one carrying `f`.
  RE_DESTRUCTIVE='rm[[:space:]]+-[a-z]*r[a-z]*f[a-z]*[[:space:]]+'"$RE_Q"'(/|~|\*|\$HOME)|rm[[:space:]]+-[a-z]*f[a-z]*r[a-z]*[[:space:]]+'"$RE_Q"'(/|~|\*|\$HOME)|rm[[:space:]]+-[a-z]*r[a-z]*[[:space:]]+-[a-z]*f[a-z]*[[:space:]]+'"$RE_Q"'(/|~|\*|\$HOME)|rm[[:space:]]+-[a-z]*f[a-z]*[[:space:]]+-[a-z]*r[a-z]*[[:space:]]+'"$RE_Q"'(/|~|\*|\$HOME)|rm[[:space:]]+--recursive[[:space:]]+--force[[:space:]]+'"$RE_Q"'(/|~|\*|\$HOME)|rm[[:space:]]+--force[[:space:]]+--recursive[[:space:]]+'"$RE_Q"'(/|~|\*|\$HOME)|DROP[[:space:]]+(TABLE|DATABASE)|TRUNCATE[[:space:]]+TABLE|push[[:space:]]+--force'"$RE_WORD_END"'|push[[:space:]]+-f'"$RE_WORD_END"'|git[[:space:]]+reset[[:space:]]+--hard|git[[:space:]]+clean[[:space:]]+(-[a-z]*[[:space:]]+){0,2}-[a-z]*f|git[[:space:]]+checkout[[:space:]]+--[[:space:]]'

  # PowerShell's rm -rf. Remove-Item takes -Recurse and -Force as separate,
  # independently-ordered named switches with abbreviations (down to -r and -fo),
  # so the rm patterns above cannot be reused. Checked as ANDed regexes rather than
  # one alternation, which would need every ordering enumerated.
  RE_PS_RECURSE='-r(e(c(u(r(s(e)?)?)?)?)?)?([^a-zA-Z]|$)'
  RE_PS_FORCE='-fo(r(c(e)?)?)?([^a-zA-Z]|$)'
  # Bounded by whitespace/start/end so `*.log` and `C:\Users\me` do not read as the
  # bare wildcard or drive root; a dangerous target must stand alone. A quote
  # around it is the same target, so it is allowed on either side.
  RE_PS_TARGET='(^|[[:space:]])["'"'"']?([A-Za-z]:[\\/]|/|~|\$HOME|\$env:USERPROFILE|\*)[\\/]?\*?["'"'"']?([[:space:]]|$)'

  # The cmdlet by any of its built-in aliases: `rm -Recurse -Force C:\` is the
  # same call, and matching only the full name let it through.
  RE_PS_CMD='(^|[^A-Za-z-])(Remove-Item|ri|rm|rmdir|rd|del|erase)([[:space:]]|$)'

  shopt -s nocasematch
  if [[ $CMD =~ $RE_DESTRUCTIVE ]] || { [[ $CMD =~ $RE_PS_CMD ]] && [[ $CMD =~ $RE_PS_RECURSE ]] && [[ $CMD =~ $RE_PS_FORCE ]] && [[ $CMD =~ $RE_PS_TARGET ]]; }; then
    shopt -u nocasematch
    echo "BLOCKED: Destructive command. Review and run manually if intended." >&2
    exit 2
  fi
  shopt -u nocasematch

  # Case-sensitive, unlike the block above: `git branch -D` force-deletes an
  # unmerged branch, `git branch -d` refuses to. Folding case caught the safe
  # one too, so tidying up after a merge tripped the guard.
  RE_BRANCH_FORCE_DELETE='git[[:space:]]+branch[[:space:]]+(-[a-zA-Z]*D|--delete[[:space:]]+--force|--force[[:space:]]+--delete)'
  if [[ $CMD =~ $RE_BRANCH_FORCE_DELETE ]]; then
    echo "BLOCKED: Force-deletes an unmerged branch. Use -d, or run manually if intended." >&2
    exit 2
  fi

  # Supply chain. A remote script piped straight into a shell runs code nobody
  # read, from a URL that can serve something different the second time.
  # A staged secret is the one security rule worth enforcing rather than stating.
  RE_PIPE_TO_SHELL='(curl|wget)[^|]*\|[[:space:]]*(sudo[[:space:]]+)?(ba|z|k)?sh'
  shopt -s nocasematch
  if [[ $CMD =~ $RE_PIPE_TO_SHELL ]]; then
    shopt -u nocasematch
    echo "BLOCKED: Pipes a remote script into a shell. Download it, read it, then run it." >&2
    exit 2
  fi
  shopt -u nocasematch

  # Both of these defeat a control that exists on purpose. -f stages a file
  # .gitignore was excluding, which is the usual way a .env reaches a remote;
  # --no-verify skips the git hooks that would have caught it on the way out.
  RE_ADD_FORCE='git[[:space:]]+add[[:space:]]+(-[a-zA-Z]*f|--force)'
  if [[ $CMD =~ $RE_ADD_FORCE ]]; then
    echo "BLOCKED: 'git add -f' stages a file .gitignore excluded. Check what it is first." >&2
    exit 2
  fi

  # Same between-words tolerance as RE_IS_COMMIT below: `git -c foo=bar commit
  # --no-verify` has a global option between `git` and `commit`. `-c
  # commit.gpgsign=false` and `-c core.hooksPath=...` are their own alternatives
  # because they can only appear ahead of `commit`.
  RE_COMMIT_SKIPS_HOOKS='git[[:space:]]+([^|;&[:space:]]+[[:space:]]+)*commit[^|;&]*([[:space:]]-n([[:space:]]|$)|--no-verify|--no-gpg-sign)|git[[:space:]]+[^|;&]*-c["'"'"']?[[:space:]]+["'"'"']?commit\.gpgsign=false[^|;&]*commit|git[[:space:]]+[^|;&]*-c["'"'"']?[[:space:]]+["'"'"']?core\.hooksPath=[^|;&]*commit'
  # The quotes above: git strips shell quotes before it reads `-c`, so
  # `-c "commit.gpgsign=false"` is the same override and must block the same.
  if [[ $CMD =~ $RE_COMMIT_SKIPS_HOOKS ]]; then
    echo "BLOCKED: Commit skips git's own hooks. Fix what the hook objects to instead." >&2
    exit 2
  fi

  # Secret scan: commits only, over the staged diff, not the command text. The
  # greps stay (a commit is rare and already pays for `git diff`). Any
  # non-separator word may sit between git and commit — `-c key=value` carries
  # `.` and `=`, and a narrower class skipped the scan.
  RE_IS_COMMIT='(^|&&|;)[[:space:]]*git[[:space:]]+([^|;&[:space:]]+[[:space:]]+)*commit'
  [[ $CMD =~ $RE_IS_COMMIT ]] || exit 0

  ADDED=$(git diff --cached --no-color 2>/dev/null | grep -E "^\+" | grep -v '^+++')
  [ -z "$ADDED" ] && exit 0

  if echo "$ADDED" | grep -qiE "(api[_-]?key|secret|token|passw(or)?d|private[_-]?key|client[_-]?secret)[\"']?\s*[:=]\s*[\"'][A-Za-z0-9_/+=.\-]{12,}[\"']"; then
    echo "BLOCKED: Value-shaped secret in staged diff. Move it to .env, then commit." >&2
    exit 2
  fi

  if echo "$ADDED" | grep -qE "AKIA[0-9A-Z]{16}|-----BEGIN (RSA |EC |OPENSSH |PGP )?PRIVATE KEY-----|ghp_[A-Za-z0-9]{36}|sk-[A-Za-z0-9]{20,}"; then
    echo "BLOCKED: Credential material in staged diff (AWS key / private key / access token)." >&2
    exit 2
  fi

  exit 0
fi

# --- Edit / Write / NotebookEdit ------------------------------------------
[ -z "$FILE" ] && FILE="$NBPATH"

if [ -z "$FILE" ]; then
  # A non-empty payload with none of command/file_path/notebook_path means the
  # parser failed. Still exit 0, but say so: a silent skip is a guard that has
  # stopped guarding unnoticed.
  [ -n "$INPUT" ] && echo "my-claude-setup: guard.sh could not parse the hook payload; checks were SKIPPED. Install jq or a working Python 3." >&2
  exit 0
fi

# Normalise separators first: a Windows payload is backslash-delimited and GNU
# basename would return the whole path, so .env would be waved through. A POSIX
# filename containing a backslash is misread, which errs toward blocking.
FILE_N=${FILE//\\//}
# Strip a trailing separator so `${x##*/}` matches basename: "" matches nothing,
# the unsafe direction for a guard.
FILE_N=${FILE_N%/}

# Case-insensitive: Windows treats .ENV and /.GIT/ as their lowercase spellings.
# Turned off before every exit in this region, so an option never outlives the
# check that needs it.
shopt -s nocasematch
case "${FILE_N##*/}" in
  # An example env file is meant to be committed; the real one never is.
  .env.example|.env.sample|.env.template) shopt -u nocasematch; exit 0 ;;
  .env|.env.*|package-lock.json|yarn.lock|pnpm-lock.yaml)
    shopt -u nocasematch
    echo "BLOCKED: Protected file. Edit manually if intended: $FILE" >&2
    exit 2 ;;
esac

case "$FILE_N" in
  */.git/*)
    shopt -u nocasematch
    echo "BLOCKED: Refusing to edit inside .git/: $FILE" >&2
    exit 2 ;;
esac
shopt -u nocasematch

exit 0
