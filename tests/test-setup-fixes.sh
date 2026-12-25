#!/usr/bin/env bash
# Offline regression tests for Termux WhatWeb shebang rewriting and the
# nuclei empty-category severity fallback.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
HUNT_ROOT="$ROOT"
pass=0; fail=0
check() { if [ "$1" -eq 0 ]; then echo "PASS: $2"; pass=$((pass+1)); else echo "FAIL: $2"; fail=$((fail+1)); fi; }
TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

# Extract only the pure helper from setup.sh; do not source the installer.
HELPER="$(awk '/^rewrite_ruby_shebang\(\) \{/{copy=1} copy{print} copy && /^\}$/{exit}' "$ROOT/setup.sh")"
eval "$HELPER"
mkdir -p "$TMP/home"
printf '#!/usr/bin/env ruby\nputs "fake whatweb"\n' > "$TMP/home/whatweb"
printf '#!/bin/sh\nexit 0\n' > "$TMP/fake-ruby"
chmod +x "$TMP/fake-ruby"
rewrite_ruby_shebang "$TMP/home/whatweb" "$TMP/fake-ruby"
check $([ "$(head -n1 "$TMP/home/whatweb")" = "#!$TMP/fake-ruby" ] && echo 0 || echo 1) "WhatWeb shebang is rewritten to the actual Ruby binary path"
check $(grep -Fqx 'puts "fake whatweb"' "$TMP/home/whatweb" && echo 0 || echo 1) "WhatWeb script body is preserved"
check $([ -x "$TMP/home/whatweb" ] && echo 0 || echo 1) "rewritten WhatWeb entry point remains executable"

# A fake nuclei fails only when a picked -t category is supplied, emitting
# the exact fatal message; the severity-based retry then succeeds.
mkdir -p "$TMP/bin" "$TMP/templates/cloud"
cat > "$TMP/bin/nuclei" <<'NUCLEI'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKE_NUCLEI_ARGS"
case " $* " in
  *" -t "*) echo '[FTL] Could not run nuclei: no templates provided for scan' >&2; exit 1 ;;
  *" -severity "*) echo '[nuclei] severity fallback succeeded'; exit 0 ;;
  *) exit 2 ;;
esac
NUCLEI
chmod +x "$TMP/bin/nuclei"
export FAKE_NUCLEI_ARGS="$TMP/nuclei-args"
: > "$FAKE_NUCLEI_ARGS"
source "$ROOT/core/common.sh"
source "$ROOT/core/nuclei_picker.sh"
OUTPUT="$(PATH="$TMP/bin:$PATH" nuclei_run_with_empty_category_fallback medium "$TMP/live.txt" 15 -t "$TMP/templates/cloud" 2>&1)"
check $([ "$?" -eq 0 ] && echo 0 || echo 1) "empty selected category triggers a successful severity fallback"
check $(printf '%s\n' "$OUTPUT" | grep -Fq "Nuclei category 'cloud' has no runnable templates" && echo 0 || echo 1) "fallback warning names the empty category"
check $(grep -Fq -- '-t ' "$FAKE_NUCLEI_ARGS" && grep -Fq -- '-severity medium' "$FAKE_NUCLEI_ARGS" && echo 0 || echo 1) "fake nuclei sees the picked-template attempt and the default severity retry"

echo
echo "setup-fixes: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
