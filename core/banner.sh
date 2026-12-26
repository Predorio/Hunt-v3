#!/usr/bin/env bash
# core/banner.sh — compact, portable HUNT V2 terminal identity.
# Sourced by hunt.sh; does not alter menu navigation or execution behavior.

hunt_print_banner() {
  local cyan='' blue='' orange='' silver='' dim='' reset='' bold=''

  # Keep captured output, dumb terminals, and NO_COLOR environments clean.
  if [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-}" != dumb ]]; then
    cyan=$'\033[38;5;51m'
    blue=$'\033[38;5;39m'
    orange=$'\033[38;5;208m'
    silver=$'\033[38;5;255m'
    dim=$'\033[2;37m'
    bold=$'\033[1m'
    reset=$'\033[0m'
  fi

  printf '%s' "$orange"
  cat <<'EYE'
       .----.       .----------------.
    .-'      '-.   /  .------------.  \
   /   .----.   \ <  /   .------.   \  >
  |   /      \   | | |   (  o  )   | |
  |   \      /   | <  \   '------'   /  >
   \   '----'   /   \  '------------'  /
    '-.______.-'     '----------------'
       \  |  /          \  |  /
        \_|_/            \_|_/
EYE
  printf '%s' "$reset"
  printf '       %s%sHUNT%s %sV2%s\n' "$silver" "$bold" "$reset" "$blue" "$bold"
  local tagline_sep=' | '
  if [[ -n "$reset" ]]; then
    tagline_sep=' • '
  fi
  printf '       %sEXPLORE%sASSESS%sUNDERSTAND%sSECURE%s\\n' "$dim" "$tagline_sep" "$tagline_sep" "$tagline_sep" "$reset"
  printf '       %s%sAuthorized security testing | Termux + Debian + Kali + Fedora%s\n' "$cyan" "$reset"
  printf '       %s+--------------------------------------------------------------------------+%s\n' "$dim" "$reset"
  printf '       %s| %sOPTIONAL DEBIAN TOOLS%s                                                    |%s\n' "$dim" "$orange" "$dim" "$reset"
  printf '       %s| Run on Linux host or inside Termux Debian environment.                  |%s\n' "$dim" "$reset"
  if [[ ${TERMUX_VERSION+x} == x ]] || [[ "${PREFIX:-}" == "/data/data/com.termux/files/usr" ]]; then
    printf '       %s| Enter Debian: %sdeb%s                                                        |%s\n' "$dim" "$cyan" "$dim" "$reset"
  fi
  printf '       %s| Launch Caido: %scaido-cli%s  |  Metasploit: %smsfconsole%s                  |%s\n' "$dim" "$cyan" "$dim" "$cyan" "$dim" "$reset"
  printf '       %s+--------------------------------------------------------------------------+%s\n' "$dim" "$reset"
  printf '       by Idorenyin Bassey -- github.com/idorenyinbassey/Hunt-v2\n'
}
