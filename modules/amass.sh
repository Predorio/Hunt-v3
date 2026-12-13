#!/usr/bin/env bash
# modules/amass.sh — subdomain enumeration fallback. recon.sh's
# subfinder+assetfinder are fast but can come up thin on a domain with
# lots of unlisted subdomains; amass digs deeper (certificate transparency,
# more sources, optional active brute-forcing).
# Usage: bash modules/amass.sh <domain> [target-name]
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
HUNT_ROOT="$ROOT"
source "$ROOT/core/common.sh"
source "$ROOT/core/scope.sh"
source "$ROOT/core/safety.sh"
source "$ROOT/core/logging.sh"
source "$ROOT/core/runner.sh"

hunt_stop_check
hunt_require_cmd amass

DOM="${1:-}"; T="${2:-$DOM}"
[ -z "$DOM" ] && { echo "Usage: amass.sh <domain> [target-name]"; exit 1; }
hunt_validate_label "$T"
hunt_scope_require "$DOM"

RUN_ID="$(hunt_run_id)"
RUN_DIR="$(runner_run_dir "$T" "$RUN_ID")"
STAGE_DIR="$(runner_stage_dir "$RUN_DIR" amass)"
hunt_log_init "$STAGE_DIR/module.log"
runner_mark_start "$STAGE_DIR"

D="$ROOT/targets/$T/recon"
mkdir -p "$D"

read -r -p "Active mode (brute-force + resolution, sends real traffic)? Passive is default. (y/n): " ACTIVE
EXIT_CODE=0
if [ "$ACTIVE" = "y" ]; then
  hunt_active_gate "amass ACTIVE enumeration against $DOM" || { runner_mark_done "$STAGE_DIR" 1; exit 1; }
  amass enum -active -d "$DOM" -o "$STAGE_DIR/amass_subs.txt" || EXIT_CODE=$?
else
  hunt_info "Passive enumeration (certificate transparency, public sources)"
  amass enum -passive -d "$DOM" -o "$STAGE_DIR/amass_subs.txt" || EXIT_CODE=$?
fi

runner_mark_done "$STAGE_DIR" "$EXIT_CODE"
if [ -s "$STAGE_DIR/amass_subs.txt" ]; then
  # Feed straight into recon's subs.txt via anew, so a later recon.sh run
  # (or a manual httpx/dnsx pass) picks these up too -- same file recon
  # already produces and appends to.
  anew "$D/subs.txt" < "$STAGE_DIR/amass_subs.txt" >/dev/null 2>&1 || cat "$STAGE_DIR/amass_subs.txt" >> "$D/subs.txt"
  hunt_info "Found $(wc -l < "$STAGE_DIR/amass_subs.txt") subdomain(s). Merged into $D/subs.txt"
else
  hunt_warn "amass found nothing. If subfinder/assetfinder also came up empty, the domain may genuinely have few subdomains, or try active mode."
fi
exit "$EXIT_CODE"
