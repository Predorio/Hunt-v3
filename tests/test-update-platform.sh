#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
source "$ROOT/update.sh"

pass=0
fail=0
CALLS="$(mktemp)"
trap 'rm -f "$CALLS"' EXIT

record() { printf '%s\n' "$*" >> "$CALLS"; }
pkg() { record "pkg $*"; }
apt-get() { record "apt-get $*"; }
apt() { record "apt $*"; }
dnf() { record "dnf $*"; }
sudo() { record "sudo $*"; }
check() {
  local platform="$1" expected="$2" output actual
  HUNT_PLATFORM="$platform"
  : > "$CALLS"
  output="$(section_system 2>&1)"
  actual="$(cat "$CALLS")"
  if [[ "$actual" == "$expected" ]]; then
    echo "PASS: $platform selects expected system update command"
    pass=$((pass + 1))
  else
    echo "FAIL: $platform expected=<$expected> actual=<$actual>" >&2
    fail=$((fail + 1))
  fi
}
if (( EUID == 0 )); then
  check termux $'pkg update -y\npkg upgrade -y'
  check debian $'apt-get update -y\napt-get upgrade -y'
  check kali $'apt update -y\napt upgrade -y'
  check fedora $'dnf upgrade --refresh -y'
else
  check termux $'pkg update -y\npkg upgrade -y'
  check debian $'sudo apt-get update -y\nsudo apt-get upgrade -y'
  check kali $'sudo apt update -y\nsudo apt upgrade -y'
  check fedora $'sudo dnf upgrade --refresh -y'
fi
HUNT_PLATFORM=unknown
: > "$CALLS"
output="$(section_system 2>&1)"
if [[ ! -s "$CALLS" ]] && [[ "$output" == *"Unsupported platform (unknown)"* ]]; then
  echo "PASS: unknown platform warns and skips without a package-manager call"
  pass=$((pass + 1))
else
  echo "FAIL: unknown platform did not skip cleanly" >&2
  fail=$((fail + 1))
fi

echo "Update platform tests: $pass passed, $fail failed"
[[ "$fail" -eq 0 ]]
