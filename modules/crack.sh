#!/usr/bin/env bash
# modules/crack.sh — V2 wrapper around offline hash cracking (John/Hashcat).
# No network traffic to any target, so no scope check applies here --
# scope is about what you're allowed to send requests to, and this module
# never sends one. STOP is still checked for consistency with every other
# module's standardized startup sequence.
# Usage: bash modules/crack.sh <hashfile> [target-name]
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
HUNT_ROOT="$ROOT"
source "$ROOT/core/common.sh"
source "$ROOT/core/safety.sh"
source "$ROOT/core/logging.sh"
source "$ROOT/core/runner.sh"

hunt_stop_check

HASHFILE="${1:-}"; T="${2:-offline}"
if [ -z "$HASHFILE" ] || [ ! -f "$HASHFILE" ]; then
  echo "Usage: crack.sh <path-to-hashfile> [target-name]"; exit 1
fi
hunt_validate_label "$T"
hunt_require_nonempty_file "$HASHFILE"

RUN_ID="$(hunt_run_id)"
RUN_DIR="$(runner_run_dir "$T" "$RUN_ID")"
STAGE_DIR="$(runner_stage_dir "$RUN_DIR" crack)"
hunt_log_init "$STAGE_DIR/module.log"
runner_mark_start "$STAGE_DIR"
WORDLIST_DEFAULT="$HOME/wordlists/SecLists/Passwords/Leaked-Databases/rockyou.txt"

echo "=============================================="
echo " Hash file:   $HASHFILE"
echo " Lines:       $(wc -l < "$HASHFILE")"
echo "=============================================="
echo "Confirm this hash file came from an authorized source"
echo "(a client-provided dump/export, not data obtained via unauthorized access)."
hunt_confirm "Confirm the above" || { echo "Aborted."; runner_mark_done "$STAGE_DIR" 1; exit 1; }

echo "Tool: [1] John the Ripper  [2] Hashcat"
read -r -p "Choice: " TOOL

EXIT_CODE=0
if [ "$TOOL" = "1" ]; then
  hunt_require_cmd john
  read -r -p "Wordlist [default: rockyou]: " WL
  WL="${WL:-$WORDLIST_DEFAULT}"
  [ ! -f "$WL" ] && { echo "Wordlist not found: $WL"; runner_mark_done "$STAGE_DIR" 1; exit 1; }

  POTFILE="$STAGE_DIR/john.pot"
  hunt_info "Running John (wordlist mode)"
  john --wordlist="$WL" --pot="$POTFILE" "$HASHFILE" || EXIT_CODE=$?
  hunt_info "Cracked so far:"
  john --show --pot="$POTFILE" "$HASHFILE" | tee "$STAGE_DIR/john_cracked.txt"

elif [ "$TOOL" = "2" ]; then
  hunt_require_cmd hashcat
  echo "Common hash modes: 0=MD5  100=SHA1  1400=SHA256  1800=sha512crypt  3200=bcrypt"
  read -r -p "Hashcat mode (-m): " MODE
  read -r -p "Wordlist [default: rockyou]: " WL
  WL="${WL:-$WORDLIST_DEFAULT}"
  [ ! -f "$WL" ] && { echo "Wordlist not found: $WL"; runner_mark_done "$STAGE_DIR" 1; exit 1; }

  OUT="$STAGE_DIR/hashcat_out.txt"
  hunt_info "Running Hashcat (CPU mode, dictionary attack)"
  hashcat -m "$MODE" -a 0 "$HASHFILE" "$WL" -o "$OUT" --force || EXIT_CODE=$?
  hunt_info "Done. Cracked hashes (if any): $OUT"
  hashcat -m "$MODE" "$HASHFILE" --show 2>/dev/null

else
  echo "Invalid choice."
  EXIT_CODE=1
fi

runner_mark_done "$STAGE_DIR" "$EXIT_CODE"
hunt_info "Reminder: report cracked credentials responsibly, rotate/invalidate test accounts after, never reuse found passwords."
exit "$EXIT_CODE"
