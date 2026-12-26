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
warn() { :; }
FAILED=()

# Extract only the four requested sections; no later setup work is run.
awk '/^log "XSStrike / { capture=1 } capture { print } /^log "commix / { exit }' "$SETUP" | sed '$d' > "$TMP/xsstrike.sh"
awk '/^log "SSTImap / { capture=1 } capture { print } /^log "Fallback / { exit }' "$SETUP" | sed '$d' > "$TMP/sstimap.sh"
awk '/^log "wafw00f / { capture=1 } capture { print } /^log "Corsy / { exit }' "$SETUP" | sed '$d' > "$TMP/wafw00f.sh"
awk '/^log "Corsy / { capture=1 } capture { print } /^log "Wordlists"$/ { exit }' "$SETUP" | sed '$d' > "$TMP/corsy.sh"

for section in xsstrike sstimap wafw00f corsy; do
  if [[ -s "$TMP/$section.sh" ]]; then
    ok "$section section extracted"
  else
    bad "$section section extracted"
  fi
done

# Termux pip command lines must remain byte-for-byte identical.
grep -Fqx '    pip install --no-input --break-system-packages -r "$HOME/XSStrike/requirements.txt" \' "$TMP/xsstrike.sh" \
  && ok "XSStrike Termux pip command unchanged" || bad "XSStrike Termux pip command changed"
grep -Fqx '    pip install --no-input --break-system-packages -r "$HOME/SSTImap/requirements.txt" \' "$TMP/sstimap.sh" \
  && ok "SSTImap Termux pip command unchanged" || bad "SSTImap Termux pip command changed"
grep -Fqx '  pip install --no-input --break-system-packages wafw00f \' "$TMP/wafw00f.sh" \
  && ok "wafw00f Termux pip command unchanged" || bad "wafw00f Termux pip command changed"
grep -Fqx '  pip install --no-input --break-system-packages requests \' "$TMP/corsy.sh" \
  && ok "Corsy Termux pip command unchanged" || bad "Corsy Termux pip command changed"

CALLS="$TMP/calls"
export CALLS
pip() {
  printf 'termux-pip' >> "$CALLS"
  printf ' %s' "$@" >> "$CALLS"
  printf '\n' >> "$CALLS"
}
checkout_tool() {
  local label="$1" url="$2" dir="$3" entry="$4"
  mkdir -p "$dir"
  : > "$dir/$entry"
  case "$label" in
    XSStrike|SSTImap) : > "$dir/requirements.txt" ;;
  esac
}
command_log() {
  local expected="$1" label="$2"
  if [[ "$(cat "$CALLS")" == "$expected" ]]; then
    ok "$label"
  else
    bad "$label (got: $(cat "$CALLS"))"
  fi
}

# Runtime Termux checks: use the original system pip function, not the venv.
termux_home="$TMP/home-termux"
mkdir -p "$termux_home"
: > "$CALLS"
HOME="$termux_home" HUNT_PLATFORM=termux source "$TMP/xsstrike.sh"
command_log 'termux-pip install --no-input --break-system-packages -r '"$termux_home"'/XSStrike/requirements.txt' "XSStrike Termux runtime call unchanged"
: > "$CALLS"
HOME="$termux_home" HUNT_PLATFORM=termux source "$TMP/sstimap.sh"
command_log 'termux-pip install --no-input --break-system-packages -r '"$termux_home"'/SSTImap/requirements.txt' "SSTImap Termux runtime call unchanged"
: > "$CALLS"
old_path="$PATH"
PATH="$TMP/empty-path"
HOME="$termux_home" HUNT_PLATFORM=termux source "$TMP/wafw00f.sh"
PATH="$old_path"
command_log 'termux-pip install --no-input --break-system-packages wafw00f' "wafw00f Termux runtime call unchanged"
: > "$CALLS"
HOME="$termux_home" HUNT_PLATFORM=termux source "$TMP/corsy.sh"
command_log 'termux-pip install --no-input --break-system-packages requests' "Corsy Termux runtime call unchanged"

# Linux checks: a fake executable at the existing shared venv pip path
# records invocations; no real pip, network, or system Python is used.
linux_home="$TMP/home-debian"
project="$TMP/project"
PYENV_DIR="$project/private/pyenv"
PYENV_PIP="$PYENV_DIR/bin/pip"
mkdir -p "$linux_home" "$PYENV_DIR/bin"
: > "$linux_home/.bashrc"
cat > "$PYENV_PIP" <<'PIP'
#!/usr/bin/env bash
printf 'venv-pip' >> "$CALLS"
printf ' %s' "$@" >> "$CALLS"
printf '\n' >> "$CALLS"
PIP
chmod +x "$PYENV_PIP"

# Isolate the wafw00f Debian check from host-installed tools while keeping
# Bash discoverable for the fake pip executable's /usr/bin/env shebang.
mkdir -p "$TMP/isolated-path"
ln -s "$(command -v bash)" "$TMP/isolated-path/bash"

: > "$CALLS"
HOME="$linux_home" HUNT_PLATFORM=debian source "$TMP/xsstrike.sh"
command_log 'venv-pip install --no-input -r '"$linux_home"'/XSStrike/requirements.txt' "XSStrike Debian uses shared venv pip without break-system-packages"
: > "$CALLS"
HOME="$linux_home" HUNT_PLATFORM=debian source "$TMP/sstimap.sh"
command_log 'venv-pip install --no-input -r '"$linux_home"'/SSTImap/requirements.txt' "SSTImap Debian uses shared venv pip without break-system-packages"
: > "$CALLS"
old_path="$PATH"
PATH="$TMP/isolated-path"
HOME="$linux_home" HUNT_PLATFORM=debian source "$TMP/wafw00f.sh"
PATH="$old_path"
command_log 'venv-pip install --no-input wafw00f' "wafw00f Debian uses shared venv pip"
: > "$CALLS"
HOME="$linux_home" HUNT_PLATFORM=debian source "$TMP/corsy.sh"
command_log 'venv-pip install --no-input requests' "Corsy Debian uses shared venv pip"

echo "Linux setup pip-tools tests: $pass passed, $fail failed"
[[ "$fail" -eq 0 ]]
