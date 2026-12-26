#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
OUT="$(mktemp)"
trap 'rm -f "$OUT"' EXIT
printf '0\n' | bash "$ROOT/hunt.sh" >"$OUT" 2>&1
grep -q 'HUNT TOOLKIT V2' "$OUT"
! grep -q 'unbound variable' "$OUT"
echo "HUNT menu banner color-default tests passed"
