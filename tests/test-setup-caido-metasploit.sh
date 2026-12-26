#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
SETUP="$ROOT/setup.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
ok() { echo "PASS: $1"; pass=$((pass + 1)); }
bad() { echo "FAIL: $1" >&2; fail=$((fail + 1)); }
awk '
 /^log "Debian proot"$/ { print previous; capture=1 }
 capture && /^log "Caido and Metasploit"$/ { exit }
 capture { print }
 { previous=$0 }
' "$SETUP" | sed '$d' > "$TMP/proot.sh"
awk '
 /^log "Caido and Metasploit"$/ { capture=1 }
 capture && /^echo "Checking core dependencies..."$/ { exit }
 capture { print }
' "$SETUP" > "$TMP/linux.sh"

grep -Fqx 'if [ "$HUNT_PLATFORM" = termux ]; then' "$TMP/proot.sh" && ok "proot is Termux-guarded" || bad "proot guard missing"
grep -Fq 'if proot-distro login debian -- true 2>/dev/null; then' "$TMP/proot.sh" && ok "original proot availability command retained" || bad "proot availability command changed"
grep -Fq 'proot-distro install debian || FAILED+=("proot-distro install")' "$TMP/proot.sh" && ok "original proot install command retained" || bad "proot install command changed"
grep -Fq "proot-distro login debian -- bash -c '" "$TMP/proot.sh" && ok "original provisioning login command retained" || bad "provisioning login command changed"

cat > "$TMP/expected-proot.txt" <<'EXPECTED_PROOT'
log "Debian proot"
# Testing the actual condition (can we log in?) instead of grepping
# `proot-distro list` output -- that text format differs between the
# proot-distro version Termux's pkg ships and newer rewrites, so parsing
# it is fragile. Also avoids the harmless but noisy "container 'debian'
# already exists" error on reruns.
if proot-distro login debian -- true 2>/dev/null; then
  log "Debian proot already installed, skipping"
else
  proot-distro install debian || FAILED+=("proot-distro install")
fi

log "Provisioning Debian"
proot-distro login debian -- bash -c '
set -Eeuo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get upgrade -y
apt-get install -y ca-certificates curl wget git jq unzip nmap \
  python3 python3-pip python3-venv build-essential default-jre-headless \
  firefox-esr procps net-tools dnsutils gnupg
mkdir -p /opt/caido /root/hunt
DEBIAN_FAILED=0

# Caido CLI (arm64). Failures are reported to the outer setup summary.
RELEASE="$(curl -fsSL https://caido.download/releases/latest)" || {
  echo "Caido release metadata download failed."
  DEBIAN_FAILED=1
  RELEASE=""
}
if [ -n "$RELEASE" ]; then
  URL="$(printf "%s" "$RELEASE" | jq -r ".links[] | select(.kind==\"cli\" and .os==\"linux\" and .arch==\"aarch64\") | .link")"
  if [ -n "$URL" ] && [ "$URL" != "null" ] \
    && curl -fL "$URL" -o /tmp/caido.tar.gz \
    && tar -xzf /tmp/caido.tar.gz -C /opt/caido \
    && [ -f /opt/caido/caido-cli ]; then
    chmod +x /opt/caido/caido-cli
    ln -sf /opt/caido/caido-cli /usr/local/bin/caido-cli
    echo "--- Caido CLI binary check ---"
    file /opt/caido/caido-cli 2>&1 || echo "file(1) not available to check binary type"
    ls -la /opt/caido/
  else
    echo "Caido CLI download or extraction failed."
    DEBIAN_FAILED=1
  fi
fi

# Metasploit Framework -- official Rapid7 installer.
if command -v msfconsole >/dev/null 2>&1; then
  echo "metasploit already installed, skipping"
else
  if curl -fsSL https://raw.githubusercontent.com/rapid7/metasploit-omnibus/master/config/templates/metasploit-framework-wrappers/msfupdate.erb -o /tmp/msfinstall \
    && chmod +x /tmp/msfinstall \
    && /tmp/msfinstall \
    && command -v msfconsole >/dev/null 2>&1; then
    echo "Metasploit installed successfully."
  else
    echo "Metasploit install failed or msfconsole is missing."
    DEBIAN_FAILED=1
  fi
fi

exit "$DEBIAN_FAILED"
' || FAILED+=("debian provisioning")
EXPECTED_PROOT
awk '/^log "Debian proot"$/ { capture=1 } capture { print } index($0, "FAILED+=(\"debian provisioning\")") { exit }' "$SETUP" > "$TMP/actual-proot.txt"
if cmp -s "$TMP/expected-proot.txt" "$TMP/actual-proot.txt"; then
  ok "Termux proot/provisioning block is byte-for-byte unchanged"
else
  bad "Termux proot/provisioning block changed"
fi

PROOT_CALLS="$TMP/proot-calls"; export PROOT_CALLS
proot-distro() { printf '%s\n' "$*" >> "$PROOT_CALLS"; [[ "$*" != "login debian -- true" ]]; }
log() { :; }; warn() { :; }; FAILED=()
HUNT_PLATFORM=debian; source "$TMP/proot.sh"
[[ ! -s "$PROOT_CALLS" ]] && ok "Linux host makes no proot-distro calls" || bad "Linux host called proot-distro"
: > "$PROOT_CALLS"; FAILED=(); HUNT_PLATFORM=termux; source "$TMP/proot.sh"
if grep -Fqx 'login debian -- true' "$PROOT_CALLS" && grep -Fqx 'install debian' "$PROOT_CALLS" && grep -Fq 'login debian -- bash -c' "$PROOT_CALLS"; then
 ok "Termux retains all original proot commands"
else bad "Termux proot command sequence changed"; fi

grep -Fq 'uname -m' "$TMP/linux.sh" && grep -Fq '.links[] | select(.kind=="cli" and .os=="linux" and .arch==$arch) | .link' "$TMP/linux.sh" && ok "Caido jq filter uses runtime architecture" || bad "Caido metadata filter missing"
! grep -Fq '/opt/caido' "$TMP/linux.sh" && ok "Linux Caido avoids /opt" || bad "Linux Caido references /opt"
grep -Fq 'CAIDO_HOME="$HOME/.local/caido"' "$TMP/linux.sh" && grep -Fq 'CAIDO_BIN="$HOME/.local/bin"' "$TMP/linux.sh" && ok "Caido paths are under ~/.local" || bad "Caido paths incorrect"
grep -Fq 'FAILED+=("Caido CLI")' "$TMP/linux.sh" && grep -Fq 'FAILED+=("Metasploit")' "$TMP/linux.sh" && ok "Separate Caido and Metasploit failure entries" || bad "Failure entries missing"
if grep -Eq '(^|[[:space:]])(apt-get|apt|dnf|pkg|proot-distro)[[:space:]]' "$TMP/linux.sh"; then
 bad "native Linux section invokes a package manager or proot"
else
 ok "native Linux section avoids package managers and proot"
fi

CALLS="$TMP/calls"; WARNINGS="$TMP/warnings"; export CALLS WARNINGS
uname() { printf '%s\n' "$TEST_ARCH"; }
jq() { printf 'jq arch=%s filter=%s\n' "$4" "$5" >> "$CALLS"; echo 'https://downloads.example.test/caido-cli.tar.gz'; }
curl() {
 local output="" prev=""
 for arg in "$@"; do [[ "$prev" == "-o" ]] && output="$arg"; prev="$arg"; done
 if [[ "$*" == *"caido.download/releases/latest"* ]]; then
  echo '{"links":[{"kind":"cli","os":"linux","arch":"aarch64","link":"https://example.test/arm.tgz"},{"kind":"cli","os":"linux","arch":"x86_64","link":"https://example.test/x64.tgz"}]}'
 elif [[ "$*" == *"caido-cli.tar.gz"* ]]; then : > "$output"
 elif [[ "$*" == *"msfupdate.erb"* ]]; then
  cat > "$output" <<'MSF'
#!/usr/bin/env bash
: > "$MSF_MARKER"
printf '#!/usr/bin/env bash\nexit 0\n' > "$MSF_TEST_BIN/msfconsole"
chmod +x "$MSF_TEST_BIN/msfconsole"
MSF
 else return 1; fi
}
tar() { printf 'tar %s\n' "$*" >> "$CALLS"; mkdir -p "$CAIDO_HOME"; : > "$CAIDO_HOME/caido-cli"; }
warn() { printf '%s\n' "$*" >> "$WARNINGS"; }

run_case() {
 local arch="$1" label="$2" home="$TMP/home-$2" tmpdir="$TMP/tmp-$2" bindir="$TMP/bin-$2"
 mkdir -p "$home" "$tmpdir" "$bindir"; printf 'export PATH="$PATH:%s"\n' "$home/.local/bin" > "$home/.bashrc"; : > "$CALLS"; : > "$WARNINGS"
 export TEST_ARCH="$arch" HOME="$home" TMPDIR="$tmpdir" MSF_TEST_BIN="$bindir"
 export MSF_MARKER="$TMP/msf-$label"
 PATH="$bindir:/usr/bin:/bin" HUNT_PLATFORM=debian source "$TMP/linux.sh"
 case "$arch" in
  aarch64|arm64) grep -Fq 'jq arch=aarch64 ' "$CALLS" && ok "$label selects aarch64 metadata" || bad "$label architecture filter wrong" ;;
  x86_64|amd64) grep -Fq 'jq arch=x86_64 ' "$CALLS" && ok "$label selects x86_64 metadata" || bad "$label architecture filter wrong" ;;
  *) ! grep -q '^jq ' "$CALLS" && grep -Fq 'skipping Caido' "$WARNINGS" && ok "$label warns and skips unsupported Caido architecture" || bad "$label did not skip unsupported architecture"
     ! declare -p FAILED | grep -q 'Caido CLI' && ok "$label does not mark unsupported architecture as install failure" || bad "$label marked unsupported architecture failed" ;;
 esac
 if [[ "$arch" == aarch64 || "$arch" == arm64 || "$arch" == x86_64 || "$arch" == amd64 ]]; then
  [[ -x "$home/.local/caido/caido-cli" && -L "$home/.local/bin/caido-cli" ]] && ok "$label installs under ~/.local" || bad "$label Caido install path wrong"
  grep -Fqx "export PATH=\"\$PATH:$home/.local/bin\"" "$home/.bashrc" && ok "$label appends ~/.local/bin to PATH" || bad "$label PATH entry missing"
  local before after
  before="$(grep -Fc "$home/.local/bin" "$home/.bashrc")"
  PATH="$bindir:$PATH" HUNT_PLATFORM=debian source "$TMP/linux.sh"
  after="$(grep -Fc "$home/.local/bin" "$home/.bashrc")"
  [[ "$before" == "$after" && "$after" == 1 ]] && ok "$label PATH append is idempotent" || bad "$label PATH append duplicated"
 else
  [[ ! -e "$home/.local/caido/caido-cli" ]] && ok "$label creates no Caido files" || bad "$label created unsupported Caido files"
 fi
 [[ -f "$MSF_MARKER" ]] && ok "$label runs Rapid7 installer directly and verifies msfconsole" || bad "$label Metasploit installer did not run"
}
FAILED=(); run_case aarch64 aarch64
FAILED=(); run_case x86_64 x86_64
FAILED=(); run_case riscv64 unknown
echo "Linux Caido/Metasploit tests: $pass passed, $fail failed"
[[ "$fail" -eq 0 ]]
