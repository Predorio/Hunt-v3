#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
HUNT_ROOT="$ROOT"
source "$ROOT/core/common.sh"

pass=0; fail=0
check_rejected() {
  local label="$1"
  if (hunt_validate_label "$label") 2>/dev/null; then
    echo "FAIL: '$label' should have been rejected"; fail=$((fail+1))
  else
    echo "PASS: '$label' rejected"; pass=$((pass+1))
  fi
}
check_accepted() {
  local label="$1"
  if (hunt_validate_label "$label") 2>/dev/null; then
    echo "PASS: '$label' accepted"; pass=$((pass+1))
  else
    echo "FAIL: '$label' should have been accepted"; fail=$((fail+1))
  fi
}

check_rejected "../outside"
check_rejected "../../etc"
check_rejected "/var/tmp"
check_rejected ".."
check_rejected "."
check_rejected ""
check_rejected "foo/bar"
check_rejected "foo\\bar"
check_accepted "client-a"
check_accepted "app.example.com"
check_accepted "target_1-test"

echo
echo "label tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
