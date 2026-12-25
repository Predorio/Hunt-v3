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
extract() { awk -v start="$1" -v end="$2" '$0 == start { capture=1 } $0 == end { exit } capture { print }' "$SETUP" > "$3"; }

extract 'log "Updating Termux"' 'log "Base packages"' "$TMP/update.sh"
cat > "$TMP/expected-update.txt" <<'EXPECTED'
    pkg update -y || { warn "Termux package index update failed."; FAILED+=("pkg update"); }
    pkg upgrade -y -o Dpkg::Options::="--force-confnew" || { warn "Termux package upgrade failed."; FAILED+=("pkg upgrade"); }
EXPECTED
sed -n '/^    pkg update -y /,/^    pkg upgrade -y /p' "$TMP/update.sh" > "$TMP/actual-update.txt"
if cmp -s "$TMP/expected-update.txt" "$TMP/actual-update.txt"; then ok "Termux update commands and failure entries are unchanged"; else bad "Termux update command regression"; fi
record() { printf '%s\n' "$*" >> "$CALLS"; }
pkg() { record "pkg $*"; }; apt-get() { record "apt-get $*"; }; apt() { record "apt $*"; }; dnf() { record "dnf $*"; }; sudo() { record "sudo $*"; }
log() { :; }; warn() { printf '%s\n' "$*" >> "$WARNINGS"; }
CALLS="$TMP/update-calls"; WARNINGS="$TMP/update-warnings"
for platform in termux debian kali fedora; do
  : > "$CALLS"; : > "$WARNINGS"; HUNT_PLATFORM="$platform"; source "$TMP/update.sh"
  case "$platform" in
    termux) expected=$'pkg update -y\npkg upgrade -y -o Dpkg::Options::=--force-confnew' ;;
    debian) if (( EUID == 0 )); then expected=$'apt-get update -y\napt-get upgrade -y'; else expected=$'sudo apt-get update -y\nsudo apt-get upgrade -y'; fi ;;
    kali) if (( EUID == 0 )); then expected=$'apt update -y\napt upgrade -y'; else expected=$'sudo apt update -y\nsudo apt upgrade -y'; fi ;;
    fedora) if (( EUID == 0 )); then expected='dnf upgrade --refresh -y'; else expected='sudo dnf upgrade --refresh -y'; fi ;;
  esac
  actual="$(cat "$CALLS")"
  if [[ "$actual" == "$expected" ]]; then ok "$platform chooses the correct update command"; else bad "$platform update command mismatch: $actual"; fi
done
HUNT_PLATFORM=unknown; : > "$CALLS"; source "$TMP/update.sh"
if [[ ! -s "$CALLS" ]] && grep -q 'Unsupported platform (unknown)' "$WARNINGS"; then ok "unknown platform warns and skips"; else bad "unknown platform did not skip"; fi

extract 'log "whatweb (modules/fingerprint.sh)"' 'log "nikto (modules/fingerprint.sh)"' "$TMP/whatweb.sh"
mkdir -p "$TMP/bin"
for utility in mkdir chmod grep cat rm; do ln -s "$(command -v "$utility")" "$TMP/bin/$utility"; done
cat > "$TMP/run-whatweb.sh" <<'RUN'
log() { :; }; warn() { :; }
checkout_tool() { mkdir -p "$HOME/WhatWeb"; printf '#!/usr/bin/env ruby\nputs "whatweb"\n' > "$HOME/WhatWeb/whatweb"; }
rewrite_ruby_shebang() { printf '%s\n' "$1" >> "$REWRITES"; printf '#!/tmp/termux-ruby\n' > "$1"; }
FAILED=()
source "$SECTION"
RUN
for platform in termux debian; do
  home="$TMP/whatweb-$platform"; mkdir -p "$home"; : > "$home/.bashrc"
  REWRITES="$TMP/rewrites-$platform"; : > "$REWRITES"
  HOME="$home" HUNT_PLATFORM="$platform" PREFIX="$TMP/prefix-$platform" REWRITES="$REWRITES" SECTION="$TMP/whatweb.sh" PATH="$TMP/bin" /bin/bash "$TMP/run-whatweb.sh"
  first="$(sed -n '1p' "$home/WhatWeb/whatweb")"
  if [[ "$platform" == termux ]]; then
    if [[ "$first" == '#!/tmp/termux-ruby' ]] && [[ -s "$REWRITES" ]]; then ok "Termux WhatWeb performs the Ruby rewrite"; else bad "Termux WhatWeb rewrite missing"; fi
  else
    if [[ "$first" == '#!/usr/bin/env ruby' ]] && [[ ! -s "$REWRITES" ]]; then ok "Debian preserves WhatWeb upstream shebang"; else bad "Debian rewrote WhatWeb shebang"; fi
  fi
  if grep -Fq 'WhatWeb' "$home/.bashrc"; then ok "$platform retains the WhatWeb PATH append"; else bad "$platform WhatWeb PATH append missing"; fi
done

extract 'log "nikto (modules/fingerprint.sh)"' 'log "testssl.sh (modules/tls.sh -- preferred over sslscan when present)"' "$TMP/nikto.sh"
cat > "$TMP/expected-termux-wrapper.txt" <<'EXPECTED'
#!/data/data/com.termux/files/usr/bin/bash
exec perl "$HOME/nikto/program/nikto.pl" "$@"
EXPECTED
sed -n '/^#!/data\/data\/com.termux\/files\/usr\/bin\/bash$/,/^NIKTOWRAP$/p' "$TMP/nikto.sh" | sed '$d' > "$TMP/actual-termux-wrapper.txt"
if cmp -s "$TMP/expected-termux-wrapper.txt" "$TMP/actual-termux-wrapper.txt"; then ok "Termux Nikto wrapper contents are unchanged"; else bad "Termux Nikto wrapper changed"; fi
cat > "$TMP/run-nikto.sh" <<'RUN'
log() { :; }; warn() { :; }
checkout_tool() { : > "$CHECKOUT_MARKER"; mkdir -p "$HOME/nikto/program"; printf '#!/usr/bin/env perl\nprint "nikto";\n' > "$HOME/nikto/program/nikto.pl"; }
FAILED=()
source "$SECTION"
RUN
for platform in termux debian; do
  home="$TMP/nikto-$platform"; prefix="$TMP/prefix-$platform"; mkdir -p "$home" "$prefix/bin"; : > "$home/.bashrc"
  CHECKOUT_MARKER="$TMP/checkout-$platform" HOME="$home" HUNT_PLATFORM="$platform" PREFIX="$prefix" SECTION="$TMP/nikto.sh" PATH="$TMP/bin" /bin/bash "$TMP/run-nikto.sh"
  if [[ "$platform" == termux ]]; then wrapper="$prefix/bin/nikto"; shebang='#!/data/data/com.termux/files/usr/bin/bash'; else wrapper="$home/.local/bin/nikto"; shebang='#!/usr/bin/env bash'; fi
  if [[ -f "$wrapper" ]] && [[ "$(sed -n '1p' "$wrapper")" == "$shebang" ]]; then ok "$platform Nikto wrapper location and shebang"; else bad "$platform Nikto wrapper location/shebang wrong"; fi
  if [[ "$platform" == debian ]]; then
    if grep -Fqx "export PATH=\"\$PATH:$home/.local/bin\"" "$home/.bashrc"; then ok "Debian adds ~/.local/bin to PATH"; else bad "Debian Nikto PATH line missing"; fi
    before="$(wc -l < "$home/.bashrc")"
    CHECKOUT_MARKER="$TMP/checkout-debian-rerun" HOME="$home" HUNT_PLATFORM=debian PREFIX="$prefix" SECTION="$TMP/nikto.sh" PATH="$TMP/bin:$home/.local/bin" /bin/bash "$TMP/run-nikto.sh"
    after="$(wc -l < "$home/.bashrc")"
    if [[ "$before" == "$after" ]]; then ok "Debian Nikto PATH append is idempotent"; else bad "Debian Nikto PATH line duplicated"; fi
  fi
done

# A Linux package already on PATH should satisfy the command check.
mkdir -p "$TMP/system-bin" "$TMP/nikto-system"
printf '#!/bin/sh\\nexit 0\\n' > "$TMP/system-bin/nikto"
chmod +x "$TMP/system-bin/nikto"
CHECKOUT_MARKER="$TMP/checkout-system"
HOME="$TMP/nikto-system" HUNT_PLATFORM=debian PREFIX="$TMP/prefix-system" SECTION="$TMP/nikto.sh" PATH="$TMP/system-bin:$TMP/bin" /bin/bash "$TMP/run-nikto.sh"
if [[ ! -e "$CHECKOUT_MARKER" ]] && [[ ! -e "$TMP/nikto-system/.local/bin/nikto" ]]; then ok "Linux packaged Nikto is reused without a source checkout"; else bad "Linux packaged Nikto was shadowed by a source wrapper"; fi

echo "Linux setup small-fixes tests: $pass passed, $fail failed" $pass passed, $fail failed"
echo "Linux setup small-fixes tests: $pass passed, $fail failed"
