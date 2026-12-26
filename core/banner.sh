#!/usr/bin/env bash
# core/banner.sh — original HUNT V2 terminal wordmark.
# Sourced by hunt.sh; does not alter menu navigation or execution behavior.

hunt_print_banner() {
  local magenta='' cyan='' yellow='' dim='' bold='' reset=''

  # Keep captured output, dumb terminals, and NO_COLOR environments clean.
  if [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-}" != dumb ]]; then
    magenta=$'\033[35m'
    cyan=$'\033[36m'
    yellow=$'\033[33m'
    dim=$'\033[2;37m'
    bold=$'\033[1m'
    reset=$'\033[0m'
  fi

  printf '%s%s' "$magenta" "$bold"
  cat <<'LOGO'
  _   _ _   _ _   _ _____
 | | | | | | | \ | |_   _|
 | |_| | | | |  \| | | |
 |  _  | |_| | |\  | | |
 |_| |_|\___/|_| \_| |_|
LOGO
  printf '%s' "$reset"
  printf '                 %s%sHUNT TOOLKIT V2%s\n' "$cyan" "$bold" "$reset"
  printf '       %sAuthorized security testing | Termux + Debian + Kali + Fedora%s\n' "$dim" "$reset"
  printf '   %s+--------------------------------------------------------------------------+%s\n' "$dim" "$reset"
  printf '   %s| %sOPTIONAL DEBIAN TOOLS%s                                                    |%s\n' "$dim" "$yellow" "$dim" "$reset"
  printf '   %s| Run on Linux host or inside Termux Debian environment.                  |%s\n' "$dim" "$reset"
  if [[ ${TERMUX_VERSION+x} == x ]] || [[ "${PREFIX:-}" == "/data/data/com.termux/files/usr" ]]; then
    printf '   %s| Enter Debian: %sdeb%s                                                        |%s\n' "$dim" "$cyan" "$dim" "$reset"
  fi
  printf '   %s| Launch Caido: %scaido-cli%s  |  Metasploit: %smsfconsole%s                  |%s\n' "$dim" "$cyan" "$dim" "$cyan" "$dim" "$reset"
  printf '   %s+--------------------------------------------------------------------------+%s\n' "$dim" "$reset"
  printf '   by Idorenyin Bassey -- github.com/idorenyinbassey/Hunt-v2\n'
}
