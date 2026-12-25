#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd -P)"
SETUP="$ROOT/setup.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0
ok() { echo "PASS: $1"; pass=$((pass + 1)); }
bad() { echo "FAIL: $1" >&2; fail=$((fail + 1)); }

# Extract only the Base packages function; executing it cannot run setup's
# later installers or touch the host package manager.
awk '/^install_base_packages\(\) \{$/ { capture=1 } capture { print } capture && /^}$/ { exit }' "$SETUP" > "$TMP/base-function.sh"
if [[ ! -s "$TMP/base-function.sh" ]]; then
  bad "Base packages function found"
else
  ok "Base packages function found"
fi

# The Termux command must remain byte-for-byte identical to the established
# package list and invocation, including its line continuations.
sed -n '/^pkg install -y git curl wget golang python nodejs rust clang make \\$/,/^  || FAILED+=("base packages")$/p' "$TMP/base-function.sh" > "$TMP/actual-termux.txt"
cat > "$TMP/expected-termux.txt" <<'EXPECTED'
pkg install -y git curl wget golang python nodejs rust clang make \
  tmux neovim nmap jq openssh termux-api proot-distro unzip zip \
  dnsutils whois openssl-tool libffi libxml2 libxslt which net-tools \
  android-tools autoconf automake libtool pkg-config libssh perl \
  age fzf ruby sslscan \
  || FAILED+=("base packages")
EXPECTED
if cmp -s "$TMP/expected-termux.txt" "$TMP/actual-termux.txt"; then
  ok "Termux pkg install command is byte-for-byte unchanged"
else
  bad "Termux pkg install command changed"
  diff -u "$TMP/expected-termux.txt" "$TMP/actual-termux.txt" || true
fi

source "$ROOT/core/platform.sh"
source "$ROOT/core/packages.sh"
# Replace the installer with a recorder: this test must never invoke pkg,
# apt, apt-get, or dnf.
hunt_install_capability() { printf '%s\n' "$1" >> "$CALLS"; }
CALLS="$TMP/calls"
EXPECTED_CAPS='git curl wget go python nodejs rust build-tools tmux neovim nmap jq openssh-client dns-tools whois openssl ffi-xml-dev net-tools android-tools autotools perl age fzf ruby sslscan certs-archives'
for platform in debian kali fedora; do
  : > "$CALLS"
  HUNT_PLATFORM="$platform"
  FAILED=()
  # shellcheck disable=SC1090
  source "$TMP/base-function.sh"
  install_base_packages
  actual="$(tr '\n' ' ' < "$CALLS" | sed 's/ *$//')"
  if [[ "$actual" == "$EXPECTED_CAPS" ]]; then
    ok "$platform invokes the exact Linux base capability list in order"
  else
    bad "$platform capability list mismatch: $actual"
  fi
  if [[ "${#FAILED[@]}" -eq 0 ]]; then
    ok "$platform dry-run capability dispatch records no failures"
  else
    bad "$platform unexpectedly records failures: ${FAILED[*]}"
  fi
done

echo "Linux setup base-package tests: $pass passed, $fail failed"
[[ "$fail" -eq 0 ]]
