#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
HUNT_ROOT="$ROOT"
source "$ROOT/core/common.sh"
source "$ROOT/core/logging.sh"
source "$ROOT/core/runner.sh"

pass=0; fail=0
check() { if [ "$1" -eq 0 ]; then echo "PASS: $2"; pass=$((pass+1)); else echo "FAIL: $2"; fail=$((fail+1)); fi; }

LABEL="runner-test-$$"
RUN_DIR="$(runner_run_dir "$LABEL")"
hunt_log_init "$RUN_DIR/run.log"

# A run directory must be unique per invocation.
RUN_DIR2="$(runner_run_dir "$LABEL")"
check $([ "$RUN_DIR" != "$RUN_DIR2" ] && echo 0 || echo 1) "each run gets its own directory"

# --- successful stage ---
STAGE_OK="$(runner_stage_dir "$RUN_DIR" recon)"
runner_exec "$STAGE_OK" "fake recon" -- true
check $(runner_stage_succeeded "$RUN_DIR" recon && echo 0 || echo 1) "a stage that exits 0 is recorded SUCCESS"

# --- failing stage ---
STAGE_FAIL="$(runner_stage_dir "$RUN_DIR" scan)"
runner_exec "$STAGE_FAIL" "fake scan" -- false || true
check $(runner_stage_succeeded "$RUN_DIR" scan && echo 1 || echo 0) "a stage that exits non-zero is NOT recorded SUCCESS"

# --- dependent stage must refuse to build on the failed stage ---
if (runner_require_stage "$RUN_DIR" scan) 2>/dev/null; then
  check 1 "a dependent stage refuses to proceed on a failed prerequisite"
else
  check 0 "a dependent stage refuses to proceed on a failed prerequisite"
fi

# --- dependent stage proceeds on a genuinely successful prerequisite ---
if (runner_require_stage "$RUN_DIR" recon) 2>/dev/null; then
  check 0 "a dependent stage proceeds on a successful prerequisite"
else
  check 1 "a dependent stage proceeds on a successful prerequisite"
fi

# --- a stage that was never run is treated as not succeeded, not skipped silently ---
if (runner_require_stage "$RUN_DIR" never_ran) 2>/dev/null; then
  check 1 "a stage that never ran is never treated as succeeded"
else
  check 0 "a stage that never ran is never treated as succeeded"
fi

rm -rf "$HUNT_ROOT/runs/$LABEL"

echo
echo "runner tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
