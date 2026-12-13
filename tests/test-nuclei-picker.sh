#!/usr/bin/env bash
# tests/test-nuclei-picker.sh — core/nuclei_picker.sh
#
# fzf is a real interactive program, so these tests put a fake fzf on PATH
# that behaves like fzf would for a given operator action (a selection,
# ESC, no match) and check that nuclei_template_picker reacts correctly --
# including the "operator did nothing unusual" paths that must fall back
# to the caller's default severity filter instead of crashing it.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
HUNT_ROOT="$ROOT"
source "$ROOT/core/common.sh"
source "$ROOT/core/nuclei_picker.sh"

pass=0; fail=0
check() { if [ "$1" -eq 0 ]; then echo "PASS: $2"; pass=$((pass+1)); else echo "FAIL: $2"; fail=$((fail+1)); fi; }

FAKE_TEMPLATES="$(mktemp -d)"
FAKE_BIN="$(mktemp -d)"
cleanup() { rm -rf "$FAKE_TEMPLATES" "$FAKE_BIN"; }
trap cleanup EXIT

mkdir -p "$FAKE_TEMPLATES"/{cves,exposures,misconfiguration,default-logins,workflows,profiles,code,headless}
export NUCLEI_TEMPLATES_DIR="$FAKE_TEMPLATES"

# nuclei_template_picker checks [ -t 0 ] itself; under a test harness stdin
# usually isn't a tty, so fake that check the same way the function reads
# it -- by overriding `[` is not practical, so instead we test the function
# body's logic directly via a thin wrapper that skips the tty gate. This
# mirrors how test-session.sh carves out the one piece that needs a real
# controlling terminal rather than skipping the whole suite.
#
# Calls the SAME _nuclei_picker_categories() the real function uses, rather
# than its own copy of the listing logic -- a second copy here is exactly
# how the workflows/profiles/code/headless exclusion first went untested
# despite being fixed in the real function.
nuclei_template_picker_notty_test() {
  if ! command -v fzf >/dev/null 2>&1; then return 1; fi
  local templates_dir="${NUCLEI_TEMPLATES_DIR:-$HOME/nuclei-templates}"
  [ -d "$templates_dir" ] || return 1
  local entries=()
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    entries+=("$line")
  done < <(_nuclei_picker_categories "$templates_dir")
  [ "${#entries[@]}" -eq 0 ] && return 1
  local choice=""
  if ! choice="$(printf '%s\n' "${entries[@]}" | fzf --multi)"; then return 1; fi
  [ -z "$choice" ] && return 1
  NUCLEI_TEMPLATE_ARGS=()
  local line
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    NUCLEI_TEMPLATE_ARGS+=(-t "$templates_dir/$line")
  done <<< "$choice"
  [ "${#NUCLEI_TEMPLATE_ARGS[@]}" -eq 0 ] && return 1
  return 0
}

# --- fake fzf: operator multi-selects two categories ---
cat > "$FAKE_BIN/fzf" <<'EOF'
#!/usr/bin/env bash
printf 'exposures\nmisconfiguration\n'
EOF
chmod +x "$FAKE_BIN/fzf"
export PATH="$FAKE_BIN:$PATH"

NUCLEI_TEMPLATE_ARGS=()
nuclei_template_picker_notty_test
RC=$?
check $([ "$RC" -eq 0 ] && echo 0 || echo 1) "picker succeeds when fzf returns a selection"
check $([ "${#NUCLEI_TEMPLATE_ARGS[@]}" -eq 4 ] && echo 0 || echo 1) "two selected categories produce four array elements (-t path -t path)"
check $([ "${NUCLEI_TEMPLATE_ARGS[0]}" = "-t" ] && [ "${NUCLEI_TEMPLATE_ARGS[1]}" = "$FAKE_TEMPLATES/exposures" ] && echo 0 || echo 1) "first -t arg points at the right template directory"
check $([ "${NUCLEI_TEMPLATE_ARGS[2]}" = "-t" ] && [ "${NUCLEI_TEMPLATE_ARGS[3]}" = "$FAKE_TEMPLATES/misconfiguration" ] && echo 0 || echo 1) "second -t arg points at the right template directory"

# --- fake fzf: operator presses ESC (fzf exits 130, no stdout) ---
cat > "$FAKE_BIN/fzf" <<'EOF'
#!/usr/bin/env bash
exit 130
EOF
chmod +x "$FAKE_BIN/fzf"
NUCLEI_TEMPLATE_ARGS=()
set +e
nuclei_template_picker_notty_test
RC=$?
set -e
check $([ "$RC" -ne 0 ] && echo 0 || echo 1) "ESC in fzf returns non-zero instead of crashing the caller's 'set -e' script"
check $([ "${#NUCLEI_TEMPLATE_ARGS[@]}" -eq 0 ] && echo 0 || echo 1) "ESC leaves NUCLEI_TEMPLATE_ARGS empty so the caller's severity fallback fires"

# --- fake fzf: operator's filter matched nothing (fzf exits 1, no stdout) ---
cat > "$FAKE_BIN/fzf" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$FAKE_BIN/fzf"
NUCLEI_TEMPLATE_ARGS=()
set +e
nuclei_template_picker_notty_test
RC=$?
set -e
check $([ "$RC" -ne 0 ] && echo 0 || echo 1) "no-match in fzf returns non-zero instead of crashing"

# --- missing templates dir must fail cleanly, not crash ---
OLD_DIR="$NUCLEI_TEMPLATES_DIR"
export NUCLEI_TEMPLATES_DIR="/nonexistent/path/$$"
NUCLEI_TEMPLATE_ARGS=()
set +e
nuclei_template_picker_notty_test
RC=$?
set -e
check $([ "$RC" -ne 0 ] && echo 0 || echo 1) "missing templates dir returns non-zero instead of crashing"
export NUCLEI_TEMPLATES_DIR="$OLD_DIR"

# --- real function: no fzf on PATH at all ---
EMPTY_BIN="$(mktemp -d)"
trap 'cleanup; rm -rf "$EMPTY_BIN"' EXIT
OLD_PATH="$PATH"
export PATH="$EMPTY_BIN:/usr/bin:/bin"
NUCLEI_TEMPLATE_ARGS=()
set +e
nuclei_template_picker
RC=$?
set -e
check $([ "$RC" -ne 0 ] && echo 0 || echo 1) "real picker returns non-zero when fzf isn't installed at all"
export PATH="$OLD_PATH"

# --- excluded categories must never reach the candidate list at all ---
# This is the actual regression test: workflows/profiles/code/headless
# each break a plain -t scan (see the comment in core/nuclei_picker.sh),
# confirmed by a real operator hitting "[FTL] ... no templates provided
# for scan" after selecting "workflows". They must never be offered.
CATEGORIES_OUTPUT="$(_nuclei_picker_categories "$FAKE_TEMPLATES")"
ALL_EXCLUDED_ABSENT=0
for bad in workflows profiles code headless; do
  if printf '%s\n' "$CATEGORIES_OUTPUT" | grep -qxF "$bad"; then
    ALL_EXCLUDED_ABSENT=1
  fi
done
check $ALL_EXCLUDED_ABSENT "workflows/profiles/code/headless are never offered as pickable categories"
check $([ "$(printf '%s\n' "$CATEGORIES_OUTPUT" | grep -c .)" -eq 4 ] && echo 0 || echo 1) "the four safe fake categories (cves/exposures/misconfiguration/default-logins) all still appear"

echo
echo "SKIPPED (needs a real controlling terminal, same caveat as test-session.sh):"
echo "  - the [ -t 0 ] interactive-terminal gate in the real nuclei_template_picker"
echo "  - confirm by hand once: run recon.sh at a real terminal with fzf installed"
echo "    and a populated \$NUCLEI_TEMPLATES_DIR, and check the picker actually"
echo "    appears before the nuclei step."
echo
echo "nuclei-picker: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
