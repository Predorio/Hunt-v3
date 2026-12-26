#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
OUT="$(mktemp)"
trap 'rm -f "$OUT"' EXIT

printf '0\n' | env TERM=dumb NO_COLOR=1 bash "$ROOT/hunt.sh" >"$OUT" 2>&1
grep -q 'HUNT V2' "$OUT"
grep -q 'EXPLORE.*ASSESS.*UNDERSTAND.*SECURE' "$OUT"
grep -q 'OPTIONAL DEBIAN TOOLS' "$OUT"
grep -q 'Authorized security testing' "$OUT"
! grep -q $'\033' "$OUT"
! grep -q 'unbound variable' "$OUT"

echo "HUNT terminal eye banner fallback tests passed"
