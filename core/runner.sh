#!/usr/bin/env bash
# core/runner.sh — automation reliability layer. Guarantees:
#   * every execution gets its own run directory (no silent overwrite of
#     an older run's output)
#   * a stage's success/failure is recorded, not inferred from whether a
#     file happens to exist
#   * a dependent stage refuses to start on top of a stage that did not
#     record SUCCESS

# runner_run_dir <target_label> [run_id]
# Prints the run directory path, creating it if needed.
runner_run_dir() {
  local label="$1" run_id="${2:-}"
  hunt_validate_label "$label"
  [ -n "$run_id" ] || run_id="$(hunt_run_id)"
  local dir="$HUNT_ROOT/runs/$label/$run_id"
  mkdir -p "$dir"
  printf '%s' "$dir"
}

# runner_stage_dir <run_dir> <stage_name> -- creates and prints the path.
runner_stage_dir() {
  local run_dir="$1" stage="$2"
  local dir="$run_dir/$stage"
  mkdir -p "$dir"
  printf '%s' "$dir"
}

# runner_mark_start <stage_dir>
runner_mark_start() {
  local stage_dir="$1"
  date -u +%Y-%m-%dT%H:%M:%SZ > "$stage_dir/.started"
  rm -f "$stage_dir/.status"
}

# runner_mark_done <stage_dir> <exit_code>
runner_mark_done() {
  local stage_dir="$1" code="$2"
  date -u +%Y-%m-%dT%H:%M:%SZ > "$stage_dir/.finished"
  if [ "$code" -eq 0 ]; then
    echo "SUCCESS" > "$stage_dir/.status"
  else
    echo "FAILED (exit $code)" > "$stage_dir/.status"
  fi
}

# runner_stage_succeeded <run_dir> <stage_name>
# Used by a dependent stage to refuse to consume a prior stage's output
# unless that stage is actually recorded as having completed cleanly.
runner_stage_succeeded() {
  local run_dir="$1" stage="$2"
  local status_file="$run_dir/$stage/.status"
  [ -f "$status_file" ] || return 1
  grep -q '^SUCCESS$' "$status_file"
}

# runner_require_stage <run_dir> <stage_name>  -- fatal version of the above.
runner_require_stage() {
  local run_dir="$1" stage="$2"
  runner_stage_succeeded "$run_dir" "$stage" \
    || hunt_fatal "Refusing to continue: stage '$stage' in $run_dir did not complete successfully (or was never run). Not reusing stale or partial output."
}

# runner_exec <stage_dir> <description> -- <command...>
# Runs a command, capturing start/finish timestamps and exit code into
# the stage directory, and logging to the stage's own log file. Does
# NOT swallow the exit code -- callers should check $? / use set -e.
runner_exec() {
  local stage_dir="$1" description="$2"; shift 2
  [ "$1" = "--" ] && shift
  runner_mark_start "$stage_dir"
  hunt_log "START  $description"
  local log="$stage_dir/stage.log"
  local code=0
  "$@" >>"$log" 2>&1 || code=$?
  runner_mark_done "$stage_dir" "$code"
  if [ "$code" -eq 0 ]; then
    hunt_log "DONE   $description (exit 0)"
  else
    hunt_log "FAILED $description (exit $code) -- see $log"
  fi
  return "$code"
}
