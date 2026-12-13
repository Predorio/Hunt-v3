#!/usr/bin/env bash
# hunt.sh — V2 entry point. This menu is a convenience only: every module
# repeats its own safety checks (scope, STOP, label validation) when
# invoked directly, so nothing here is load-bearing for authorization.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
HUNT_ROOT="$ROOT"
source "$ROOT/core/common.sh"
source "$ROOT/core/scope.sh"
source "$ROOT/core/safety.sh"
source "$ROOT/core/logging.sh"
source "$ROOT/core/runner.sh"
source "$ROOT/core/report.sh"

tmux_for() {
  # Target-specific tmux session names -- the original toolkit's hunt.sh
  # used the single fixed name "hunt" for every target, which meant two
  # target workspaces could collide. V2 always scopes it to the label.
  local label="$1"
  hunt_validate_label "$label"
  printf 'hunt-%s' "$label"
}

workspace_menu() {
  read -r -p "Target label: " T
  hunt_validate_label "$T" || { echo "Invalid label."; return; }
  mkdir -p "$ROOT/targets/$T"
  local sess; sess="$(tmux_for "$T")"
  if command -v tmux >/dev/null 2>&1; then
    if tmux has-session -t "$sess" 2>/dev/null; then
      hunt_info "Attaching to existing session '$sess'"
      tmux attach -t "$sess"
    else
      hunt_info "Starting new tmux session '$sess' for target '$T'"
      tmux new-session -s "$sess" -c "$ROOT/targets/$T"
    fi
  else
    hunt_warn "tmux not found -- just cd into: $ROOT/targets/$T"
  fi
}

session_menu() {
  echo "1) set  2) list  3) show  4) get  5) delete"
  read -r -p "Choice: " c
  case "$c" in
    1) read -r -p "Label: " l; bash "$ROOT/core/session.sh" set "$l" ;;
    2) bash "$ROOT/core/session.sh" list ;;
    3) read -r -p "Label: " l; bash "$ROOT/core/session.sh" show "$l" ;;
    4) read -r -p "Label: " l; bash "$ROOT/core/session.sh" get "$l" ;;
    5) read -r -p "Label: " l; bash "$ROOT/core/session.sh" delete "$l" ;;
    *) echo "Invalid choice." ;;
  esac
}

recon_menu() {
  read -r -p "Domain: " dom
  read -r -p "Target label [${dom:-}]: " t
  read -r -p "Use saved auth session? (y/n): " a
  if [ "$a" = "y" ]; then
    bash "$ROOT/modules/recon.sh" "$dom" "${t:-$dom}" --auth
  else
    bash "$ROOT/modules/recon.sh" "$dom" "${t:-$dom}"
  fi
}

scan_menu() {
  read -r -p "Target label: " t
  read -r -p "Use saved auth session? (y/n): " a
  if [ "$a" = "y" ]; then
    bash "$ROOT/modules/scan.sh" "$t" --auth
  else
    bash "$ROOT/modules/scan.sh" "$t"
  fi
}

xsstrike_menu() {
  read -r -p "Target label: " t
  read -r -p "URL file [default: targets/<label>/recon/gf_xss.txt]: " uf
  read -r -p "Enable XSStrike's own crawler too? (y/n): " c
  if [ "$c" = "y" ]; then
    bash "$ROOT/modules/xsstrike.sh" "$t" "$uf" --crawl
  else
    bash "$ROOT/modules/xsstrike.sh" "$t" "$uf"
  fi
}

wpscan_menu() {
  read -r -p "Target URL (e.g. https://example.com): " u
  read -r -p "Target label [auto from host]: " t
  read -r -p "Use saved auth session? (y/n): " a
  if [ "$a" = "y" ]; then
    bash "$ROOT/modules/wpscan.sh" "$u" "$t" --auth
  else
    bash "$ROOT/modules/wpscan.sh" "$u" "$t"
  fi
}

amass_menu() {
  read -r -p "Domain: " dom
  read -r -p "Target label [${dom:-}]: " t
  bash "$ROOT/modules/amass.sh" "$dom" "${t:-$dom}"
}

naabu_menu() {
  read -r -p "Target label: " t
  bash "$ROOT/modules/naabu.sh" "$t"
}

fingerprint_menu() {
  read -r -p "Target label: " t
  read -r -p "Single URL (blank = use recon's live.txt): " u
  bash "$ROOT/modules/fingerprint.sh" "$t" "$u"
}

tls_menu() {
  read -r -p "Host[:port]: " h
  read -r -p "Target label [$h]: " t
  bash "$ROOT/modules/tls.sh" "$h" "${t:-$h}"
}

dalfox_menu() {
  read -r -p "Target label: " t
  read -r -p "URL file [default: targets/<label>/recon/gf_xss.txt]: " uf
  read -r -p "Use saved auth session? (y/n): " a
  if [ "$a" = "y" ]; then
    bash "$ROOT/modules/dalfox.sh" "$t" "$uf" --auth
  else
    bash "$ROOT/modules/dalfox.sh" "$t" "$uf"
  fi
}

wafw00f_menu() {
  read -r -p "URL: " u
  read -r -p "Target label [auto]: " t
  bash "$ROOT/modules/wafw00f.sh" "$u" "$t"
}

corsy_menu() {
  read -r -p "Target label: " t
  read -r -p "URL file [default: targets/<label>/recon/live.txt]: " uf
  bash "$ROOT/modules/corsy.sh" "$t" "$uf"
}

commix_menu() {
  read -r -p "Target label: " t
  read -r -p "URL file [default: targets/<label>/recon/gf_rce.txt]: " uf
  read -r -p "Use saved auth session? (y/n): " a
  if [ "$a" = "y" ]; then
    bash "$ROOT/modules/commix.sh" "$t" "$uf" --auth
  else
    bash "$ROOT/modules/commix.sh" "$t" "$uf"
  fi
}

curl_menu() {
  read -r -p "Target label: " t
  read -r -p "Use saved auth session? (y/n): " a
  if [ "$a" = "y" ]; then
    bash "$ROOT/modules/curl-tools.sh" "$t" --auth
  else
    bash "$ROOT/modules/curl-tools.sh" "$t"
  fi
}

sqlmap_menu() {
  read -r -p "Target label: " t
  read -r -p "URL file [default: targets/<label>/recon/gf_sqli.txt]: " uf
  read -r -p "Use saved auth session? (y/n): " a
  if [ "$a" = "y" ]; then
    bash "$ROOT/modules/sqlmap.sh" "$t" "$uf" --auth
  else
    bash "$ROOT/modules/sqlmap.sh" "$t" "$uf"
  fi
}

crack_menu() {
  read -r -p "Path to hash file: " hf
  read -r -p "Target label [offline]: " t
  bash "$ROOT/modules/crack.sh" "$hf" "${t:-offline}"
}

# Deliberately NOT wired into the interactive menu below (the build guide's
# own menu sketch omits it too): brute-force is disabled by default and
# rarely in scope, so it should only ever be reached by typing out the full
# command, not by casually arrowing through a numbered list.
brute_menu() {
  read -r -p "Host: " h
  read -r -p "Login path: " p
  read -r -p "Target label [$h]: " t
  bash "$ROOT/modules/brute.sh" "$h" "$p" "${t:-$h}"
}

evidence_menu() {
  read -r -p "Target label: " t
  dir="$(report_init "$t")"
  echo "Report scaffold ready at: $dir"
  echo "  report.md, findings.csv, evidence-index.csv, screenshots/"
}

history_menu() {
  read -r -p "Target label (blank = all): " t
  if [ -n "$t" ]; then
    find "$ROOT/runs/$t" -maxdepth 1 -mindepth 1 2>/dev/null | sort
  else
    find "$ROOT/runs" -maxdepth 2 -mindepth 2 2>/dev/null | sort
  fi
}

stop_menu() {
  if [ -f "$ROOT/STOP" ]; then
    read -r -p "STOP is currently ACTIVE. Remove it and resume? (y/n): " a
    [ "$a" = "y" ] && rm -f "$ROOT/STOP" && echo "Resumed." || echo "Still stopped."
  else
    touch "$ROOT/STOP"
    echo "EMERGENCY HALT engaged. Every module will refuse to run or continue until this is removed."
    echo "Remove with: rm $ROOT/STOP  (or choose this menu option again)"
  fi
}

while true; do
  echo
  echo "HUNT TOOLKIT V2"
  echo "--------------------------------"
  if [ -f "$ROOT/STOP" ]; then echo "  *** STOP SWITCH IS ACTIVE ***"; fi
  cat <<'MENU'
1. Target workspace
2. Session manager
3. Reconnaissance
4. Authorized scanning
5. SQL injection testing
6. Offline hash analysis
7. Evidence and reports
8. View run history
9. STOP / emergency halt
10. XSS testing (XSStrike)
11. WordPress scanning (WPScan)
12. Ad-hoc HTTP requests (curl)
--- fallbacks / gap-fill tools ---
13. Subdomain enum fallback (amass)
14. Port-scan fallback (naabu)
15. Deeper fingerprinting (whatweb/nikto)
16. TLS/SSL check (testssl.sh/sslscan)
17. XSS second opinion (dalfox)
18. WAF fingerprinting (wafw00f)
19. CORS misconfig check (Corsy)
20. Command injection testing (commix)
0. Exit
MENU
  read -r -p "> " choice
  case "$choice" in
    1) workspace_menu ;;
    2) session_menu ;;
    3) recon_menu ;;
    4) scan_menu ;;
    5) sqlmap_menu ;;
    6) crack_menu ;;
    7) evidence_menu ;;
    8) history_menu ;;
    9) stop_menu ;;
    10) xsstrike_menu ;;
    11) wpscan_menu ;;
    12) curl_menu ;;
    13) amass_menu ;;
    14) naabu_menu ;;
    15) fingerprint_menu ;;
    16) tls_menu ;;
    17) dalfox_menu ;;
    18) wafw00f_menu ;;
    19) corsy_menu ;;
    20) commix_menu ;;
    0) exit 0 ;;
    *) echo "Invalid choice." ;;
  esac
done
