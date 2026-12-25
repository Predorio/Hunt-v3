#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0
check_platform() {
  local expected="$1" description="$2"
  if [ "$HUNT_PLATFORM" = "$expected" ]; then
    echo "PASS: $description"
    pass=$((pass + 1))
  else
    echo "FAIL: $description (expected $expected, got $HUNT_PLATFORM)" >&2
    fail=$((fail + 1))
  fi
}

cat > "$TMP/kali" <<'OS'
ID=kali
ID_LIKE=debian
PRETTY_NAME="Kali GNU/Linux"
OS
cat > "$TMP/debian" <<'OS'
ID=debian
PRETTY_NAME="Debian GNU/Linux"
OS
cat > "$TMP/fedora" <<'OS'
ID=fedora
PRETTY_NAME="Fedora Linux"
OS
cat > "$TMP/unknown" <<'OS'
ID=ubuntu
ID_LIKE=debian
PRETTY_NAME="Ubuntu"
OS

source "$ROOT/core/platform.sh"

unset TERMUX_VERSION
export PREFIX="/data/data/com.termux/files/usr"
export HUNT_OS_RELEASE_FILE="$TMP/unknown"
hunt_detect_platform
check_platform termux "Termux is detected from the canonical PREFIX"

export TERMUX_VERSION="0.118"
unset PREFIX
hunt_detect_platform
check_platform termux "TERMUX_VERSION takes precedence over os-release"

unset TERMUX_VERSION PREFIX
export HUNT_OS_RELEASE_FILE="$TMP/kali"
hunt_detect_platform
check_platform kali "Kali is detected explicitly despite ID_LIKE=debian"

export HUNT_OS_RELEASE_FILE="$TMP/debian"
hunt_detect_platform
check_platform debian "Debian is detected from ID=debian"

export HUNT_OS_RELEASE_FILE="$TMP/fedora"
hunt_detect_platform
check_platform fedora "Fedora is detected from ID=fedora"

export HUNT_OS_RELEASE_FILE="$TMP/unknown"
hunt_detect_platform
check_platform unknown "Unsupported ID remains unknown despite ID_LIKE=debian"

# Verify setup rejects an unknown host before workspace creation or package
# operations. The fixture is injected only for this isolated test process.
OUTPUT="$(
  env -u TERMUX_VERSION -u PREFIX HUNT_OS_RELEASE_FILE="$TMP/unknown" \
    bash "$ROOT/setup.sh" 2>&1
)"
if printf '%s\n' "$OUTPUT" | grep -q "ID='ubuntu'.*Supported platforms" \
  && ! printf '%s\n' "$OUTPUT" | grep -q "Updating Termux"; then
  echo "PASS: setup reports an unknown platform and exits before setup work"
  pass=$((pass + 1))
else
  echo "FAIL: setup did not reject the unknown platform early" >&2
  printf '%s\n' "$OUTPUT" >&2
  fail=$((fail + 1))
fi

echo
echo "platform-detect: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
