#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
HUNT_ROOT="$ROOT"
source "$ROOT/core/common.sh"
source "$ROOT/core/logging.sh"
source "$ROOT/core/report.sh"

pass=0; fail=0
check() { if [ "$1" -eq 0 ]; then echo "PASS: $2"; pass=$((pass+1)); else echo "FAIL: $2"; fail=$((fail+1)); fi; }

LABEL="report-test-$$"
DIR="$(report_init "$LABEL")"

check $([ -f "$DIR/report.md" ] && [ -f "$DIR/findings.csv" ] && [ -f "$DIR/evidence-index.csv" ] && [ -d "$DIR/screenshots" ] && echo 0 || echo 1) "report_init creates report.md, findings.csv, evidence-index.csv, screenshots/"

report_add_finding "$LABEL" "HUNT-001" "Missing access-control check" "app.example.com" "Medium" "Open"
check $(grep -q '^HUNT-001,' "$DIR/findings.csv" && echo 0 || echo 1) "report_add_finding appends a row"
check $(grep -q 'Open$' "$DIR/findings.csv" && echo 0 || echo 1) "finding status defaults as given (Open), not auto-confirmed"

# idempotency: calling init again must not wipe existing content
report_init "$LABEL" >/dev/null
check $(grep -q '^HUNT-001,' "$DIR/findings.csv" && echo 0 || echo 1) "re-running report_init does not wipe existing findings"

rm -rf "$HUNT_ROOT/reports/$LABEL"

echo
echo "report tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
