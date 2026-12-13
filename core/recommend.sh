#!/usr/bin/env bash
# core/recommend.sh — shared "the primary tool came up short" messaging.
# This NEVER silently chains into another active tool: the menu-is-a-
# convenience-only / every-module-repeats-its-own-checks rule applies
# here too. It either prints a suggestion, or asks before launching
# anything -- and whatever it launches still runs its own full
# scope/STOP/active-gate sequence, unaffected by whatever called it.

# hunt_recommend <reason> <label> <example-command>
# Just prints the suggestion -- use when there's nothing to directly
# launch (e.g. a tool this toolkit doesn't wrap, like masscan).
hunt_recommend() {
  local reason="$1" label="$2" example="$3"
  hunt_warn "$reason"
  echo "  Consider: $label"
  [ -n "$example" ] && echo "  Example:  $example"
}

# hunt_recommend_offer <reason> <label> -- <module-script> [args...]
# Same message, but offers to launch the suggested module right now.
hunt_recommend_offer() {
  local reason="$1" label="$2"; shift 2
  [ "${1:-}" = "--" ] && shift
  hunt_warn "$reason"
  echo "  Consider: $label"
  read -r -p "  Run it now? (y/n): " go
  if [ "$go" = "y" ]; then
    bash "$@"
  fi
}
