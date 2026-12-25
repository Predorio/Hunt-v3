#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT
CALL_LOG="$TMP/calls"
OUTPUT="$TMP/output"
export ROOT CALL_LOG

# Load only the HUNT AI menu functions. The command stub below ensures these
# tests never invoke the real credential manager or access real API keys.
awk '
  /^manage_ai_keys_menu\(\) \{$/ { capture = 1 }
  /^print_banner\(\) \{$/ { capture = 0 }
  capture { print }
' "$ROOT/hunt.sh" > "$TMP/menu-functions.sh"
# shellcheck disable=SC1091
source "$TMP/menu-functions.sh"

bash() {
  printf '%s\n' "$*" >> "$CALL_LOG"
  [[ "$*" != *" key status "* ]] || return 1
}

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

assert_calls() {
  local expected="$1" actual
  actual="$(cat "$CALL_LOG")"
  [ "$actual" = "$expected" ] || fail "expected calls [$expected], got [$actual]"
}

run_menu() {
  : > "$CALL_LOG"
  printf '%b' "$1" | ai_menu > "$OUTPUT"
}

# The printed menu exposes both newly supported settings paths.
run_menu '4\ngroq\nstatus\n'
grep -Fq '4) Manage API keys' "$OUTPUT" || fail "API key option missing from menu"
grep -Fq '5) Set routing preference' "$OUTPUT" || fail "routing option missing from menu"
assert_calls "$ROOT/ai/hunt-ai.sh key status groq"
grep -Fq 'API key operation did not complete successfully.' "$OUTPUT" || fail "unsaved-key status failure was not handled"

# All existing cloud-key actions are delegated to the existing CLI command.
run_menu '4\ngemini\nset\n'
assert_calls "$ROOT/ai/hunt-ai.sh key set gemini"

run_menu '4\nopenrouter\nremove\n'
assert_calls "$ROOT/ai/hunt-ai.sh key remove openrouter"

# Local inference has no API key and must not invoke the credential manager.
run_menu '4\nlocal\n'
[ ! -s "$CALL_LOG" ] || fail "local provider unexpectedly invoked API-key command"
grep -Fq 'Local provider does not require an API key.' "$OUTPUT" || fail "local-provider explanation missing"

# Routing option reads the current value, then delegates the selected value.
run_menu '5\ncloud\n'
expected="$(printf '%s\n%s' "$ROOT/ai/hunt-ai.sh routing-preference show" "$ROOT/ai/hunt-ai.sh routing-preference cloud")"
assert_calls "$expected"

# Blank routing input leaves the current preference unchanged.
run_menu '5\n\n'
assert_calls "$ROOT/ai/hunt-ai.sh routing-preference show"

echo "HUNT AI menu tests passed."
