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
log() { :; }

# Extract only the Python tools section; do not run any later setup section.
awk '/^log "Python tools"$/ { capture=1 } capture { print } /^log "gf patterns"$/ { exit }' "$SETUP" \
  | sed '$d' > "$TMP/python-tools.sh"
if [[ -s "$TMP/python-tools.sh" ]]; then
  ok "Python tools section found"
else
  bad "Python tools section found"
fi

# Termux must retain the exact established pip command.
if grep -Fqx '  pip install --no-input --break-system-packages arjun sqlmap hashid || FAILED+=("pip tools")' "$TMP/python-tools.sh"; then
  ok "Termux pip install command is byte-for-byte unchanged"
else
  bad "Termux pip install command changed"
fi

CALLS="$TMP/calls"
export CALLS
pip() {
  printf 'pip' >> "$CALLS"
  printf ' %s' "$@" >> "$CALLS"
  printf '\n' >> "$CALLS"
}
: > "$CALLS"
termux_home="$TMP/home-termux"
mkdir -p "$termux_home"
HOME="$termux_home" HUNT_PLATFORM=termux source "$TMP/python-tools.sh"
if [[ "$(cat "$CALLS")" == 'pip install --no-input --break-system-packages arjun sqlmap hashid' ]]; then
  ok "Termux invokes only the original pip command"
else
  bad "Termux pip invocation mismatch: $(cat "$CALLS")"
fi

# Linux test: stub python3 -m venv and install a fake venv pip executable.
linux_home="$TMP/home-debian"
project="$TMP/project"
mkdir -p "$linux_home" "$project"
: > "$linux_home/.bashrc"
ROOT="$project"
export ROOT
python3() {
  printf 'python3' >> "$CALLS"
  printf ' %s' "$@" >> "$CALLS"
  printf '\n' >> "$CALLS"
  [[ "$#" -eq 3 && "$1" == -m && "$2" == venv && "$3" == "$ROOT/private/pyenv" ]] || return 91
  mkdir -p "$ROOT/private/pyenv/bin"
  cat > "$ROOT/private/pyenv/bin/pip" <<'PIP'
#!/usr/bin/env bash
printf 'venv-pip' >> "$CALLS"
printf ' %s' "$@" >> "$CALLS"
printf '\n' >> "$CALLS"
PIP
  chmod +x "$ROOT/private/pyenv/bin/pip"
}
: > "$CALLS"
HOME="$linux_home" HUNT_PLATFORM=debian source "$TMP/python-tools.sh"
expected=$'python3 -m venv '"$project"$'/private/pyenv\nvenv-pip install --no-input arjun sqlmap hashid'
if [[ "$(cat "$CALLS")" == "$expected" ]]; then
  ok "Debian creates the project venv and installs with its pip"
else
  bad "Debian venv/pip calls mismatch: $(cat "$CALLS")"
fi
path_line="export PATH=\"\$PATH:$project/private/pyenv/bin\""
if grep -Fqx "$path_line" "$linux_home/.bashrc"; then
  ok "Debian appends the venv bin directory to temporary .bashrc"
else
  bad "Debian PATH line missing or incorrect"
fi

# Re-run with the existing venv: do not recreate it and do not duplicate PATH.
: > "$CALLS"
HOME="$linux_home" HUNT_PLATFORM=debian source "$TMP/python-tools.sh"
if [[ "$(cat "$CALLS")" == 'venv-pip install --no-input arjun sqlmap hashid' ]]; then
  ok "Debian reuses the existing venv without invoking system Python"
else
  bad "Debian rerun unexpectedly recreated venv or used another installer: $(cat "$CALLS")"
fi
if [[ "$(grep -Fc "$path_line" "$linux_home/.bashrc")" -eq 1 ]]; then
  ok "Debian PATH append remains idempotent"
else
  bad "Debian PATH line was duplicated"
fi

echo "Linux setup Python-tools tests: $pass passed, $fail failed"
[[ "$fail" -eq 0 ]]
