#!/usr/bin/env bash
# HUNT AI entry point. The agent never passes shell text from
# the model; it dispatches only fixed, allowlisted HUNT module commands.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
export HUNT_ROOT="$ROOT"
source "$ROOT/core/common.sh"
source "$ROOT/core/scope.sh"
source "$ROOT/core/safety.sh"

hunt_stop_check
hunt_require_cmd python3
if [[ "${1:-}" == "routing-preference" ]]; then
  shift
  exec python3 "$ROOT/ai/routing_preferences.py" "$@"
fi
if [[ "${1:-}" == "key" ]]; then
  shift
  exec python3 "$ROOT/ai/provider_keys.py" "$@"
fi
exec python3 "$ROOT/ai/agent.py" "$@"
