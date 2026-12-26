#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd -P)"
source "$ROOT/core/platform.sh"
source "$ROOT/core/packages.sh"
pass=0; fail=0
eq() { if [[ "$1" == "$2" ]]; then echo "PASS: $3"; pass=$((pass+1)); else echo "FAIL: $3 expected=<$1> actual=<$2>" >&2; fail=$((fail+1)); fi; }
has() { [[ "$2" == *"$1"* ]] && { echo "PASS: $3"; pass=$((pass+1)); } || { echo "FAIL: $3 missing=<$1>" >&2; fail=$((fail+1)); }; }
hunt_command_exists() { return 1; }
CALL_FILE="$(mktemp)"; trap 'rm -f "$CALL_FILE"' EXIT
hunt_package_install() { local m="$1"; shift; printf '%s|%s\n' "$m" "$*" >> "$CALL_FILE"; }
HUNT_INSTALL_EXECUTE=1
check() {
  local platform="$1" cap="$2" manager="$3" pkgs="$4" out actual
  HUNT_PLATFORM="$platform"; : > "$CALL_FILE"
  out="$(hunt_install_capability "$cap")"; actual="$(cat "$CALL_FILE")"
  eq "$manager|$pkgs" "$actual" "$platform $cap mapping"
  has "Would run: $manager install -y $pkgs" "$out" "$platform dry-run display"
}
check termux git pkg git
check termux python pkg python
check termux dns-tools pkg dnsutils
check termux openssh-client pkg openssh
check kali git apt git
check kali python apt "python3 python3-pip python3-venv"
check kali dns-tools apt dnsutils
check debian git apt-get git
check debian python apt-get "python3 python3-pip python3-venv"
check debian dns-tools apt-get dnsutils
check fedora git dnf git
check fedora python dnf "python3 python3-pip"
check fedora dns-tools dnf bind-utils
check fedora age dnf age
check fedora openssh-client dnf openssh-clients
hunt_command_exists() { [[ "$1" == dig ]]; }
HUNT_PLATFORM=debian; : > "$CALL_FILE"; out="$(hunt_install_capability dns-tools)"
has "already installed, skipping" "$out" "installed command is skipped"
eq "" "$(cat "$CALL_FILE")" "skip does not call installer"
hunt_command_exists() { return 1; }
HUNT_PLATFORM=unknown
if out="$(hunt_install_capability git 2>&1)"; then echo "FAIL: unknown platform accepted" >&2; fail=$((fail+1)); else has "Refusing to install" "$out" "unknown platform refused"; fi
HUNT_PLATFORM=kali
if out="$(hunt_install_capability sslscan 2>&1)"; then echo "FAIL: unverified Kali mapping accepted" >&2; fail=$((fail+1)); else has "No verified package mapping" "$out" "unverified mapping refused"; fi
echo "Package map tests: $pass passed, $fail failed"
[[ "$fail" -eq 0 ]]
