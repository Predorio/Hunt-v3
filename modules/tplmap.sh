#!/usr/bin/env bash
# modules/tplmap.sh — Server-Side Template Injection (SSTI) detection, via
# tplmap (https://github.com/epinna/tplmap). A different vulnerability
# class from sqlmap (SQLi) and commix (OS command injection) -- SSTI lets
# an attacker inject into the template engine itself (Jinja2, Mako, etc.),
# and several engines let that escalate straight to remote code execution.
#
# This script does NOT vendor or reimplement tplmap -- it expects you to
# have it already (git clone https://github.com/epinna/tplmap && pip
# install -r requirements.txt), and just locates + invokes it, same as
# xsstrike.sh / commix.sh do for their own external tools.
#
# No gf pattern set in this toolkit tags SSTI-specific URLs (recon.sh's
# gf categories are idor/lfi/rce/redirect/sqli/ssrf/xss, not ssti), so
# this defaults to recon's full crawled urls.txt rather than a
# nonexistent gf_ssti.txt. Pass a narrower file yourself if you've
# already identified likely template-driven parameters by hand.
#
# Detection only by default (tplmap's plain `-u` mode). Its `--os-shell`/
# `--os-cmd` exploitation flags are NOT wired in here -- those drop you
# into an interactive shell on the target, which doesn't fit this
# toolkit's non-interactive per-URL loop, and is a deliberate escalation
# step, not something to fire automatically on every URL in a batch. Run
# tplmap directly yourself for that, against a single confirmed URL.
#
# Usage: bash modules/tplmap.sh <target-name> [url-file] [--auth]
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
HUNT_ROOT="$ROOT"
source "$ROOT/core/common.sh"
source "$ROOT/core/scope.sh"
source "$ROOT/core/safety.sh"
source "$ROOT/core/logging.sh"
source "$ROOT/core/runner.sh"
source "$ROOT/core/recommend.sh"
[ -f "$ROOT/config/settings.conf" ] && source "$ROOT/config/settings.conf"

hunt_stop_check

# --- locate tplmap (never bundled; you supply it) ---
TPLMAP_PATH="${TPLMAP_PATH:-}"
if [ -z "$TPLMAP_PATH" ]; then
  for cand in "$HOME/tplmap/tplmap.py" "$HOME/tools/tplmap/tplmap.py" "$ROOT/third_party/tplmap/tplmap.py"; do
    [ -f "$cand" ] && TPLMAP_PATH="$cand" && break
  done
fi
[ -z "$TPLMAP_PATH" ] && hunt_fatal "tplmap not found. Clone it yourself (git clone https://github.com/epinna/tplmap) and either place it at \$HOME/tplmap/tplmap.py or set: export TPLMAP_PATH=/path/to/tplmap.py"
hunt_require_cmd python3

ARGS=(); AUTHFLAG=0
for a in "$@"; do
  if [ "$a" = "--auth" ]; then AUTHFLAG=1; else ARGS+=("$a"); fi
done
T="${ARGS[0]:-}"
[ -z "$T" ] && { echo "Usage: tplmap.sh <target-name> [url-file] [--auth]"; exit 1; }
hunt_validate_label "$T"

D="$ROOT/targets/$T"
URLFILE="${ARGS[1]:-$D/recon/urls.txt}"
[ ! -f "$URLFILE" ] && hunt_fatal "URL file not found: $URLFILE (run modules/recon.sh first, or pass a file)"
COUNT=$(wc -l < "$URLFILE")
[ "$COUNT" -eq 0 ] && hunt_fatal "$URLFILE is empty -- nothing to test."

# Independent, per-URL scope re-check -- same fail-closed pattern as
# every other active module. Does not trust that recon.sh already
# checked these.
BAD_HOSTS=()
while IFS= read -r URL; do
  [ -z "$URL" ] && continue
  H="${URL#http://}"; H="${H#https://}"; H="${H%%/*}"; H="${H%%:*}"
  hunt_scope_check "$H" >/dev/null 2>&1 || BAD_HOSTS+=("$H")
done < "$URLFILE"
if [ "${#BAD_HOSTS[@]}" -gt 0 ]; then
  hunt_fatal "Refusing to run: $URLFILE contains host(s) not in scope: ${BAD_HOSTS[*]}"
fi

AUTHOPT=()
if [ "$AUTHFLAG" = "1" ]; then
  if bash "$ROOT/core/session.sh" show "$T" >/dev/null 2>&1; then
    COOKIE_LINE="$(bash "$ROOT/core/session.sh" get "$T")" || hunt_fatal "Failed to decrypt session for '$T'"
    AUTHOPT=(--cookie "${COOKIE_LINE#Cookie: }")
    unset COOKIE_LINE
  else
    hunt_warn "--auth given but no stored session for '$T'. Run: bash modules/auth.sh $T login"
  fi
fi

RUN_ID="$(hunt_run_id)"
RUN_DIR="$(runner_run_dir "$T" "$RUN_ID")"
STAGE_DIR="$(runner_stage_dir "$RUN_DIR" tplmap)"
hunt_log_init "$STAGE_DIR/module.log"
runner_mark_start "$STAGE_DIR"
OUT="$STAGE_DIR/output"
mkdir -p "$OUT"

echo "=============================================="
echo " Target:    $T"
echo " URL file:  $URLFILE ($COUNT URLs, all re-verified against scope allowlist)"
echo " tplmap:    $TPLMAP_PATH"
echo " Output:    $OUT"
echo "=============================================="
echo "tplmap actively sends template-injection payloads. A confirmed hit on"
echo "several engines (Jinja2, Mako, Python/Ruby eval contexts) means remote"
echo "code execution on the target, not just a detection -- treat it like"
echo "commix's severity, not like a plain reflected-parameter finding."
hunt_active_gate "tplmap against $COUNT URL(s) in $T" || exit 1

EXIT_CODE=0
n=0
while IFS= read -r URL; do
  n=$((n+1))
  hunt_stop_check
  echo "---- [$n/$COUNT] $URL ----" | tee -a "$OUT/run_log.txt"
  python3 "$TPLMAP_PATH" -u "$URL" "${AUTHOPT[@]}" \
    >> "$OUT/run_log.txt" 2>&1 || EXIT_CODE=$?
done < "$URLFILE"

runner_mark_done "$STAGE_DIR" "$EXIT_CODE"
hunt_info "Done. Review $OUT/run_log.txt."
echo "A confirmed injection point here still needs manual review before"
echo "deciding whether to go further (tplmap --os-shell against that one"
echo "specific URL, run by hand -- not something this wrapper automates)."

exit "$EXIT_CODE"
