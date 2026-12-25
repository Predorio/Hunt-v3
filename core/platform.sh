#!/usr/bin/env bash
# Shared HUNT platform detection. This file performs no package operations.
hunt_detect_platform() {
  HUNT_PLATFORM=unknown

  # Termux is identified by its explicit environment marker or canonical
  # package prefix. A generic/non-Termux PREFIX is not sufficient.
  if [[ ${TERMUX_VERSION+x} == x ]] || [[ "${PREFIX:-}" == "/data/data/com.termux/files/usr" ]]; then
    HUNT_PLATFORM=termux
    return 0
  fi

  local os_release="${HUNT_OS_RELEASE_FILE:-/etc/os-release}"
  local os_id=""
  if [[ -r "$os_release" ]]; then
    os_id="$(awk -F= '$1 == "ID" { gsub(/"/, "", $2); print $2; exit }' "$os_release")"
  fi

  # Kali must be checked explicitly before Debian; ID_LIKE is deliberately
  # not used to guess the platform.
  case "$os_id" in
    kali) HUNT_PLATFORM=kali ;;
    debian) HUNT_PLATFORM=debian ;;
    fedora) HUNT_PLATFORM=fedora ;;
    *) HUNT_PLATFORM=unknown ;;
  esac
}
