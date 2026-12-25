#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
SETUP="$ROOT/setup.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0
ok() { echo "PASS: $1"; pass=$((pass + 1)); }
bad() { echo "FAIL: $1" >&2; fail=$((fail + 1)); }

# Extract only the Go environment block. Running it must not execute goi()
# calls or any installer below this section.
awk '/^log "Go env"$/ { capture=1 } capture { print } capture && /^goi\(\)/ { exit }' "$SETUP" \
  | sed '$d' > "$TMP/go-env.sh"
if [[ -s "$TMP/go-env.sh" ]]; then
  ok "Go env block found"
else
  bad "Go env block found"
fi

# The idempotency guard is part of the contract on every platform.
if grep -Fq "grep -q 'GOPATH' ~/.bashrc 2>/dev/null ||" "$TMP/go-env.sh"; then
  ok "existing GOPATH idempotency guard retained"
else
  bad "existing GOPATH idempotency guard retained"
fi

check_platform() {
  local platform="$1" expect_alias="$2" home_dir="$TMP/home-$1"
  mkdir -p "$home_dir"
  : > "$home_dir/.bashrc"
  HOME="$home_dir" HUNT_PLATFORM="$platform" bash "$TMP/go-env.sh" >/dev/null
  local rc="$home_dir/.bashrc"
  if grep -Fqx 'export GOPATH=$HOME/go' "$rc" &&
     grep -Fqx 'export PATH=$PATH:$GOPATH/bin' "$rc" &&
     grep -Fqx 'export PATH=$PATH:$HOME/john/run' "$rc"; then
    ok "$platform writes generic GOPATH and PATH exports"
  else
    bad "$platform missing one or more generic GOPATH/PATH exports"
  fi
  if [[ "$expect_alias" == yes ]] && grep -Fqx "alias deb='proot-distro login debian --shared-tmp'" "$rc"; then
    ok "$platform writes the proot-distro alias"
  elif [[ "$expect_alias" == no ]] && ! grep -Fq "alias deb='proot-distro login debian --shared-tmp'" "$rc"; then
    ok "$platform omits the proot-distro alias"
  else
    bad "$platform proot-distro alias presence mismatch"
  fi
  # A second run must not append duplicates because GOPATH is already present.
  local before after
  before="$(wc -l < "$rc")"
  HOME="$home_dir" HUNT_PLATFORM="$platform" bash "$TMP/go-env.sh" >/dev/null
  after="$(wc -l < "$rc")"
  if [[ "$before" == "$after" ]]; then
    ok "$platform Go env block remains idempotent"
  else
    bad "$platform Go env block appended duplicate lines"
  fi
}

check_platform termux yes
check_platform debian no

echo "Linux setup Go-env tests: $pass passed, $fail failed"
[[ "$fail" -eq 0 ]]
