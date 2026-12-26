#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
OUT="$(mktemp)"
trap 'rm -f "$OUT"' EXIT

# Exercise the banner component directly so menu colours cannot contaminate
# this fallback test. Redirected output must remain plain text.
env TERM=dumb NO_COLOR=1 bash -u -c '
  source "$1"
  hunt_print_banner
' _ "$ROOT/core/banner.sh" >"$OUT" 2>&1

grep -q 'HUNT TOOLKIT V2' "$OUT"
grep -q 'OPTIONAL DEBIAN TOOLS' "$OUT"
grep -q 'Authorized security testing' "$OUT"
grep -q 'Termux + Debian + Kali + Fedora' "$OUT"
grep -q '_   _ _   _ _   _ _____' "$OUT"

# The fallback is deliberately ASCII-only for legacy consoles and log readers.
if LC_ALL=C grep -q '[^ -~]' "$OUT"; then
  echo "FAIL: banner emitted non-ASCII bytes in fallback mode" >&2
  exit 1
fi

if grep -q $'\033' "$OUT"; then
  echo "FAIL: banner emitted ANSI escape codes in fallback mode" >&2
  exit 1
fi

if grep -q 'unbound variable' "$OUT"; then
  echo "FAIL: banner triggered an unbound-variable error" >&2
  exit 1
fi

echo "HUNT terminal wordmark fallback tests passed"
