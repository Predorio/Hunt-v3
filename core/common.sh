#!/usr/bin/env bash
# core/common.sh — shared helpers sourced by every other V2 file.
# Never executed directly.

# Resolve ROOT once, from whoever sourced this file first, unless already set.
if [ -z "${HUNT_ROOT:-}" ]; then
  HUNT_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
fi
export HUNT_ROOT

hunt_info()  { printf '\n\033[1;32m[+] %s\033[0m\n' "$*"; }
hunt_warn()  { printf '\n\033[1;33m[!] %s\033[0m\n' "$*" >&2; }
hunt_err()   { printf '\n\033[1;31m[x] %s\033[0m\n' "$*" >&2; }
hunt_fatal() { hunt_err "$*"; exit 1; }

# hunt_require_cmd <cmd> [cmd2 ...]
# Fails loudly if any required command is missing, instead of letting a
# module half-run and produce misleading partial output.
hunt_require_cmd() {
  local missing=()
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || missing+=("$c")
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    hunt_fatal "Missing required command(s): ${missing[*]}"
  fi
}

# hunt_require_nonempty_file <path>
hunt_require_nonempty_file() {
  local f="$1"
  [ -f "$f" ] || hunt_fatal "Required file not found: $f"
  [ -s "$f" ] || hunt_fatal "Required file is empty: $f"
}

# hunt_validate_label <label>
# A target label becomes a directory name under targets/ and runs/, so it
# must never be a path, never contain path traversal, and never be a
# hidden/absolute path. This is the gate the guide's Test D exercises.
hunt_validate_label() {
  local label="$1"
  if [ -z "$label" ]; then
    hunt_fatal "Target label must not be empty"
  fi
  if [[ "$label" == /* ]]; then
    hunt_fatal "Target label must not be an absolute path: $label"
  fi
  if [[ "$label" == *..* ]] || [[ "$label" == */* ]] || [[ "$label" == *"\\"* ]]; then
    hunt_fatal "Target label must not contain path separators or '..': $label"
  fi
  if ! [[ "$label" =~ ^[A-Za-z0-9._-]+$ ]]; then
    hunt_fatal "Target label may only contain letters, digits, '.', '_', '-': $label"
  fi
  if [ "$label" = "." ] || [ "$label" = ".." ]; then
    hunt_fatal "Target label must not be '.' or '..'"
  fi
}

# hunt_target_dir <label>  -- prints the validated, absolute target path.
hunt_target_dir() {
  local label="$1"
  hunt_validate_label "$label"
  printf '%s/targets/%s' "$HUNT_ROOT" "$label"
}

# hunt_run_id -- a sortable, collision-resistant run identifier.
# Timestamp + PID + a few random hex chars: two calls in the same second
# from the same process (e.g. back-to-back test runs) must not collide.
hunt_run_id() {
  printf '%s-%s-%s' "$(date -u +%Y%m%dT%H%M%SZ)" "$$" "$(od -An -N2 -tx1 /dev/urandom | tr -d ' \n')"
}

# hunt_confirm <prompt>
# Requires the literal word YES (not y/n) before any destructive or active
# operation. Centralized here so every module asks the same way.
hunt_confirm() {
  local prompt="$1"
  local reply
  read -r -p "$prompt (type YES to continue): " reply
  [ "$reply" = "YES" ]
}
