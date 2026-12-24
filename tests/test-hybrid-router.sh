#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
python3 - "$ROOT" <<'PY'
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(sys.argv[1]) / "ai"))
from hybrid_router import CLOUD_ELIGIBLE_TASKS, LOCAL_ONLY_TASKS, classify_task, decide_route, HybridRoutingError
cloud = {"provider": "groq", "model": "test-model"}
for task in LOCAL_ONLY_TASKS:
    for pref in ("local", "cloud", "hybrid"):
        assert decide_route(task, True, cloud, pref, True)["route"] == "local"
    assert decide_route(task, False, cloud, "cloud", True)["route"] == "blocked"
for phrase in ("password review", "inspect session cookie", "raw URL parameter",
               "authenticated evidence review", "secret exposure review", "what is this?"):
    assert classify_task(phrase) in LOCAL_ONLY_TASKS, phrase
for task in CLOUD_ELIGIBLE_TASKS:
    assert decide_route(task, True, cloud, "hybrid")["route"] == "local"
    assert decide_route(task, False, cloud, "hybrid")["route"] == "blocked"
    assert decide_route(task, False, cloud, "cloud")["route"] == "cloud_pending_send"
    assert decide_route(task, False, cloud, "cloud", True)["route"] == "cloud"
assert classify_task("large corpus synthesis") == "large_corpus_synthesis"
assert classify_task("model-assisted classification") == "model_assisted_classification"
assert classify_task("long-form report drafting") == "long_form_report_drafting"
assert decide_route("future_task", True, cloud, "cloud", True)["route"] == "blocked"
assert decide_route("large_corpus_synthesis", False, None, "cloud")["route"] == "blocked"
assert decide_route("large_corpus_synthesis", False, {"provider":"local","model":"m"}, "cloud")["route"] == "blocked"
assert decide_route("recon_summary", False, cloud, "cloud")["route"] == "blocked"
assert decide_route("recon_summary", True, cloud, "cloud")["route"] == "local"
for args in (("large_corpus_synthesis", "yes", cloud, "cloud", True),
             ("large_corpus_synthesis", False, cloud, "bad", True),
             ("large_corpus_synthesis", False, cloud, "cloud", "SEND")):
    try: decide_route(*args)
    except HybridRoutingError: pass
    else: raise AssertionError("invalid routing input was accepted")
print("HUNT AI Local/Cloud/Hybrid routing tests passed")
PY
