#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "\${BASH_SOURCE[0]}")/.." && pwd -P)"
source "$ROOT/update.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0 FAIL=0
ok(){ echo "PASS: $1"; PASS=$((PASS+1)); }
bad(){ echo "FAIL: $1" >&2; FAIL=$((FAIL+1)); }
CALLS="$TMP/calls"; export CALLS
BIN="$TMP/bin"; mkdir -p "$BIN"

cat > "$BIN/caido-cli" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
cat > "$BIN/msfconsole" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
cat > "$BIN/curl" <<'STUB'
#!/usr/bin/env bash
echo "curl $*" >> "$CALLS"
out=""; prev=""
for arg in "$@"; do [[ "$prev" == "-o" ]] && out="$arg"; prev="$arg"; done
if [[ "$*" == *"caido.download/releases/latest"* ]]; then
  echo '{"links":[{"kind":"cli","os":"linux","arch":"x86_64","link":"https://example.test/caido.tgz"}]}'
elif [[ -n "$out" ]]; then : > "$out"
fi
STUB
cat > "$BIN/jq" <<'STUB'
#!/usr/bin/env bash
echo "jq $*" >> "$CALLS"
echo "https://example.test/caido.tgz"
STUB
cat > "$BIN/tar" <<'STUB'
#!/usr/bin/env bash
echo "tar $*" >> "$CALLS"
dest=""; prev=""
for arg in "$@"; do [[ "$prev" == "-C" ]] && dest="$arg"; prev="$arg"; done
mkdir -p "$dest"; : > "$dest/caido-cli"
STUB
cat > "$BIN/apt-get" <<'STUB'
#!/usr/bin/env bash
echo "apt-get $*" >> "$CALLS"
STUB
cat > "$BIN/sudo" <<'STUB'
#!/usr/bin/env bash
echo "sudo $*" >> "$CALLS"
"$@"
STUB
chmod +x "$BIN"/*
HOME="$TMP/home" TMPDIR="$TMP" PATH="$BIN:/usr/bin:/bin"
export HOME TMPDIR PATH
mkdir -p "$HOME"; : > "$HOME/.bashrc"; : > "$CALLS"
HUNT_PLATFORM=debian section_caido_metasploit
grep -Fq 'curl -fsSL https://caido.download/releases/latest' "$CALLS" &&
grep -Fq 'jq ' "$CALLS" && grep -Fq 'tar -xzf' "$CALLS" &&
grep -Fq 'apt-get update -y' "$CALLS" &&
grep -Fq 'apt-get install --only-upgrade -y metasploit-framework' "$CALLS" &&
[[ -x "$HOME/.local/caido/caido-cli" && -L "$HOME/.local/bin/caido-cli" ]] &&
ok "Debian refreshes installed Caido and package-updates installed Metasploit" ||
bad "Debian update commands or Caido paths were incorrect"

rm -f "$BIN/caido-cli" "$BIN/msfconsole"; : > "$CALLS"
HUNT_PLATFORM=debian section_caido_metasploit
[[ ! -s "$CALLS" ]] && ok "native Linux skips both absent tools without commands" ||
bad "native Linux invoked update commands for absent tools"

mkdir -p "$TMP/proot-bin"
cat > "$TMP/proot-bin/proot-distro" <<'STUB'
#!/usr/bin/env bash
echo "proot-distro $*" >> "$CALLS"
if [[ "$*" == *" -- true" ]]; then exit 0; fi
script="\${!#}"
bash -c "$script"
STUB
cat > "$TMP/proot-bin/msfconsole" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
cat > "$TMP/proot-bin/apt-get" <<'STUB'
#!/usr/bin/env bash
echo "proot apt-get $*" >> "$CALLS"
STUB
cat > "$TMP/proot-bin/curl" <<'STUB'
#!/usr/bin/env bash
echo "proot curl $*" >> "$CALLS"
if [[ "$*" == *"caido.download/releases/latest"* ]]; then
 echo '{"links":[{"kind":"cli","os":"linux","arch":"aarch64","link":"https://example.test/arm.tgz"}]}'
else
 out=""; prev=""
 for arg in "$@"; do [[ "$prev" == "-o" ]] && out="$arg"; prev="$arg"; done
 [[ -z "$out" ]] || : > "$out"
fi
STUB
cat > "$TMP/proot-bin/jq" <<'STUB'
#!/usr/bin/env bash
echo "proot jq $*" >> "$CALLS"
echo "https://example.test/arm.tgz"
STUB
cat > "$TMP/proot-bin/tar" <<'STUB'
#!/usr/bin/env bash
echo "proot tar $*" >> "$CALLS"
STUB
chmod +x "$TMP/proot-bin"/*
: > "$CALLS"
PATH="$TMP/proot-bin:/usr/bin:/bin" HUNT_PLATFORM=termux section_caido_metasploit
grep -Fq 'proot-distro login debian -- true' "$CALLS" &&
grep -Fq 'proot-distro login debian -- bash -c' "$CALLS" &&
grep -Fq 'proot apt-get update -y' "$CALLS" &&
grep -Fq 'proot apt-get install --only-upgrade -y metasploit-framework' "$CALLS" &&
ok "Termux enters Debian proot, refreshes Caido and apt-upgrades Metasploit" ||
bad "Termux did not call the expected proot update commands"

echo "Caido/Metasploit update tests: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
