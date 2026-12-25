#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
python3 - "$ROOT" <<'PY'
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(sys.argv[1]) / "ai"))
from hybrid_router import classify_task, decide_route, HybridRoutingError
cloud = {"provider": "groq", "model": "test-model"}
for question in ("what is bug bounty", "which finding should I check first?",
                 "run nmap scan on scope", "password=secret", "review session cookie",
                 "authenticated evidence", "raw URL parameter"):
    assert classify_task(question) == "general_question"
    assert decide_route("general_question", False, cloud, "cloud")["route"] == "cloud_pending_send"
    assert decide_route("general_question", True, cloud, "cloud")["route"] == "cloud_pending_send"
    assert decide_route("general_question", True, cloud, "local")["route"] == "local"
    assert decide_route("general_question", False, cloud, "local")["route"] == "blocked"
    assert decide_route("general_question", True, cloud, "hybrid")["route"] == "local"
    blocked = decide_route("general_question", False, cloud, "hybrid")
    assert blocked["route"] == "blocked"
    assert 'hunt-ai.sh routing-preference cloud' in blocked["reason"]
assert decide_route("general_question", False, cloud, "cloud", True)["route"] == "cloud"
for config in (None, {"provider":"local","model":"m"}, {"provider":"groq","model":""}):
    assert decide_route("general_question", False, config, "cloud")["route"] == "blocked"
for args in (("general_question", "yes", cloud, "cloud", True),
             ("general_question", False, cloud, "bad", True),
             ("general_question", False, cloud, "cloud", "SEND")):
    try: decide_route(*args)
    except HybridRoutingError: pass
    else: raise AssertionError("invalid routing input was accepted")
print("HUNT AI operator-selected Local/Cloud/Hybrid routing tests passed")
PY
