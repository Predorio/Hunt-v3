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
out="$(HUNT_PLATFORM=debian section_caido_metasploit 2>&1)"
if [[ "$out" != *"Unsupported platform"* ]] &&
   grep -Fq 'curl -fsSL https://caido.download/releases/latest' "$CALLS" &&
   grep -Fq 'apt-get update -y' "$CALLS" &&
   grep -Fq 'apt-get install --only-upgrade -y metasploit-framework' "$CALLS" &&
   [[ -x "$HOME/.local/caido/caido-cli" && -L "$HOME/.local/bin/caido-cli" ]]; then
  ok "HUNT_PLATFORM=debian enters native branch and updates both installed tools"
else
  bad "Debian platform did not resolve to native branch or expected commands"
  printf '%s\n' "$out"
fi
rm -f "$BIN/caido-cli" "$BIN/msfconsole"; : > "$CALLS"
out="$(HUNT_PLATFORM=debian section_caido_metasploit 2>&1)"
if [[ "$out" == *"Caido CLI not installed -- skipping."* &&
      "$out" == *"Metasploit not installed -- skipping."* &&
      "$out" != *"unbound variable"* ]]; then
  ok "native Debian cleanly skips both absent tools without nounset failure"
else
  bad "native Debian absent-tool path failed"
  printf '%s\n' "$out"
fi
mkdir -p "$TMP/no-proot-bin"
PATH="$TMP/no-proot-bin:/usr/bin:/bin"
export PATH
out="$(HUNT_PLATFORM=termux section_caido_metasploit 2>&1)"
if [[ "$out" == *"proot-distro not found -- skipping Caido/Metasploit proot updates."* &&
      "$out" != *"Unsupported platform"* ]]; then
  ok "HUNT_PLATFORM=termux selects Termux path and skips when proot-distro is absent"
else
  bad "Termux no-proot path was not selected"
  printf '%s\n' "$out"
fi
echo "Caido/Metasploit update tests: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
