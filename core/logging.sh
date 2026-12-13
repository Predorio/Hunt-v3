#!/usr/bin/env bash
# core/logging.sh — per-run logging with best-effort secret redaction.
# Logging must never be the thing that leaks a session token.

HUNT_LOG_FILE=""

# hunt_log_init <path-to-log-file>
# Creates the file (and parent dir) with restrictive permissions.
hunt_log_init() {
  HUNT_LOG_FILE="$1"
  mkdir -p "$(dirname -- "$HUNT_LOG_FILE")"
  : > "$HUNT_LOG_FILE"
  chmod 600 "$HUNT_LOG_FILE"
}

# hunt_redact <text>
# Masks common secret shapes (Cookie:/Authorization: header lines, and
# long opaque tokens) before anything is written to disk. This is a
# best-effort safety net, not a substitute for not logging secrets
# in the first place.
hunt_redact() {
  local text="$1"
  text="$(printf '%s' "$text" | sed -E 's/(Cookie:[[:space:]]*).*/\1[REDACTED]/I')"
  text="$(printf '%s' "$text" | sed -E 's/(Authorization:[[:space:]]*).*/\1[REDACTED]/I')"
  text="$(printf '%s' "$text" | sed -E 's/([A-Za-z0-9_-]{32,})/[REDACTED-TOKEN]/g')"
  printf '%s' "$text"
}

# hunt_log <message...>
# Writes a timestamped, redacted line to the current run log (if
# initialized) and echoes it to the terminal.
hunt_log() {
  local msg="$*"
  local redacted ts
  redacted="$(hunt_redact "$msg")"
  ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  if [ -n "$HUNT_LOG_FILE" ]; then
    printf '[%s] %s\n' "$ts" "$redacted" >> "$HUNT_LOG_FILE"
  fi
  printf '[%s] %s\n' "$ts" "$redacted"
}
