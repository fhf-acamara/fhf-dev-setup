#!/usr/bin/env bash
# Runs one manifest check and prints one line:   <id>  OK|FAIL  <last line of output>
#
#   SETUP_ACTIVATE='<activation chain>' check.sh <id> '<command>' [timeout-seconds]
#
# - Runs <command> in bash, from the current folder (the repo root).
# - Applies SETUP_ACTIVATE first (e.g. nvm use 20), so the repo's runtime is active.
# - stdin is closed, so a command that prompts fails instead of hanging.
# - Stops after the timeout (default 30s).
# Exit code = the command's exit code (97 = activation failed, 142 = timed out).

id="$1"
cmd="$2"
timeout="${3:-30}"
activate="${SETUP_ACTIVATE:-true}"

# git prompts on /dev/tty (not stdin) for credentials when a repo is not accessible:
# make it fail at once instead, so "no access" reads as FAIL, not as a timeout.
export GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never

# perl's alarm gives a timeout without GNU coreutils (macOS has no `timeout`).
out=$(SETUP_ACTIVATE="$activate" perl -e 'alarm shift; exec @ARGV' "$timeout" \
      bash -c 'eval "$SETUP_ACTIVATE" >/dev/null 2>&1 || { echo "runtime activation failed"; exit 97; }; '"$cmd" \
      </dev/null 2>&1)
rc=$?

if   [ $rc -eq 0 ];   then status=OK
elif [ $rc -eq 142 ]; then status=FAIL; out="timed out after ${timeout}s"
else                       status=FAIL
fi

last_line=$(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -1 | cut -c1-140)
printf '%-18s %-4s %s\n' "$id" "$status" "$last_line"
exit $rc
