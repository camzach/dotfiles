#!/usr/bin/env bash
# ci-retry.sh - watch a GitHub Actions run and re-run its failed jobs on a schedule.
#
# Waits for the run to finish. If it failed, it checks the failed-job logs for
# "own" failures (a regex you supply). If any match, it stops without retrying.
# Otherwise it sleeps, re-runs the failed jobs, and repeats up to --max times.
#
# Exit codes:
#   0 run is green
#   2 a failure matched --own (probably your code); not retried
#   3 retries exhausted, run still failing
#   4 superseded: the branch head moved (new push) or the run was cancelled
#   5 usage or setup error
#   6 gave up waiting for a run to finish

set -u

RUN_ID=""
REPO=""
INTERVAL=14400   # seconds to sleep before each re-run
MAX=5            # maximum number of re-runs
OWN=""           # extended regex; a match in failed logs means "not a flake, stop"
LOG=""
POLL=60          # seconds between status polls while a run is in progress
MAX_WAIT=10800   # give up waiting for one attempt after this many seconds
NOTIFY=1

usage() {
  cat <<EOF
Usage: ci-retry.sh --run <run-id> [options]

  --run ID         workflow run id (required; get it from the PR checks URL)
  --repo O/R       repository (default: current directory's repo)
  --interval SECS  sleep before each re-run (default $INTERVAL = 4h; 0 = immediately)
  --max N          maximum re-runs (default $MAX)
  --own REGEX      stop, don't retry, if failed logs match this regex
                   e.g. 'tests/pages/tests/tests\.spec\.ts|lint|tsc'
  --log FILE       log file (default: \$TMPDIR/ci-retry-<run-id>.log)
  --no-notify      don't send a macOS notification on exit
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --run) RUN_ID="$2"; shift 2 ;;
    --repo) REPO="$2"; shift 2 ;;
    --interval) INTERVAL="$2"; shift 2 ;;
    --max) MAX="$2"; shift 2 ;;
    --own) OWN="$2"; shift 2 ;;
    --log) LOG="$2"; shift 2 ;;
    --no-notify) NOTIFY=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 5 ;;
  esac
done

[ -n "$RUN_ID" ] || { usage >&2; exit 5; }
command -v gh >/dev/null || { echo "gh CLI not found" >&2; exit 5; }

if [ -z "$REPO" ]; then
  REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null) \
    || { echo "could not detect repo; pass --repo" >&2; exit 5; }
fi
[ -n "$LOG" ] || LOG="${TMPDIR:-/tmp}/ci-retry-$RUN_ID.log"

log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG"; }

finish() {
  local code="$1" msg="$2"
  log "EXIT $code: $msg"
  if [ "$NOTIFY" = 1 ] && command -v osascript >/dev/null; then
    osascript -e "display notification \"${msg//\"/\'}\" with title \"ci-retry $RUN_ID\"" >/dev/null 2>&1
  fi
  exit "$code"
}

# Run gh, retrying transient failures (502s, network blips). Prints stdout only
# on success, so callers never mistake an error message for a result.
gh_retry() {
  local i out
  for i in 1 2 3 4 5; do
    if out=$(gh "$@" 2>/dev/null); then
      printf '%s' "$out"
      return 0
    fi
    sleep $((i * 15))
  done
  return 1
}

run_json() {
  gh_retry run view "$RUN_ID" --repo "$REPO" --json status,conclusion,headSha,headBranch,attempt
}

field() {
  # field <json> <name>; uses python3 for portability (always on macOS dev boxes)
  printf '%s' "$1" | python3 -c "import sys,json; print(json.load(sys.stdin).get('$2') or '')"
}

branch_head() {
  # current head sha of the run's branch, or empty if unknown
  gh_retry api "repos/$REPO/commits/$1" --jq .sha
}

# Block until the run is completed. Echoes the final run JSON.
wait_complete() {
  local waited=0 json status
  while [ "$waited" -lt "$MAX_WAIT" ]; do
    if json=$(run_json); then
      status=$(field "$json" status)
      if [ "$status" = "completed" ]; then
        printf '%s' "$json"
        return 0
      fi
    else
      log "status unavailable (GitHub error); will keep waiting"
    fi
    sleep "$POLL"
    waited=$((waited + POLL))
  done
  return 1
}

INIT=$(run_json) || finish 5 "cannot read run $RUN_ID in $REPO"
SHA=$(field "$INIT" headSha)
BRANCH=$(field "$INIT" headBranch)
log "start: repo=$REPO run=$RUN_ID branch=$BRANCH sha=${SHA:0:10} interval=${INTERVAL}s max=$MAX own='${OWN}'"

attempt=0
while :; do
  json=$(wait_complete) || finish 6 "timed out waiting for the run to finish"
  conclusion=$(field "$json" conclusion)
  log "attempt $attempt finished: conclusion=$conclusion"

  case "$conclusion" in
    success) finish 0 "run is green after $attempt re-run(s)" ;;
    cancelled) finish 4 "run was cancelled" ;;
  esac

  failed_jobs=$(gh_retry run view "$RUN_ID" --repo "$REPO" --json jobs \
    --jq '[.jobs[]|select(.conclusion=="failure")|.name]|join(", ")') \
    || failed_jobs="(unknown; GitHub error)"
  log "failed jobs: $failed_jobs"

  if [ -n "$OWN" ]; then
    failed_logs=$(gh_retry run view "$RUN_ID" --repo "$REPO" --log-failed) || failed_logs=""
    hits=$(printf '%s\n' "$failed_logs" | grep -E "$OWN" | head -5)
    if [ -n "$hits" ]; then
      log "failure matches --own, not retrying. First matches:"
      printf '%s\n' "$hits" | cut -c1-300 >> "$LOG"
      finish 2 "failure matches --own pattern; check $LOG"
    fi
  fi

  [ "$attempt" -lt "$MAX" ] || finish 3 "still failing after $MAX re-run(s): $failed_jobs"

  log "sleeping ${INTERVAL}s before re-run $((attempt + 1))"
  sleep "$INTERVAL"

  # Did someone push in the meantime? Then this run is stale.
  head_now=$(branch_head "$BRANCH") || head_now=""
  if [ -n "$head_now" ] && [ "$head_now" != "$SHA" ]; then
    finish 4 "branch $BRANCH moved to ${head_now:0:10}; this run is stale"
  fi

  # The run may have been re-run by hand while we slept; don't stack another one.
  json=$(run_json) || json=""
  if [ -n "$json" ] && [ "$(field "$json" status)" != "completed" ]; then
    log "run is already in progress (re-run elsewhere); waiting for it"
    attempt=$((attempt + 1))
    continue
  fi

  prev_gh_attempt=$(field "${json:-$INIT}" attempt)
  if gh_retry run rerun "$RUN_ID" --failed --repo "$REPO" >/dev/null; then
    attempt=$((attempt + 1))
    log "re-run $attempt triggered"
    # GitHub can keep reporting the old completed state for a bit. Wait until
    # the run's attempt counter moves so we don't read the stale result.
    for _ in $(seq 1 20); do
      sleep 15
      cur=$(run_json) && [ "$(field "$cur" attempt)" != "$prev_gh_attempt" ] && break
    done
  else
    finish 5 "gh run rerun failed (GitHub error or run too old to re-run)"
  fi
done
