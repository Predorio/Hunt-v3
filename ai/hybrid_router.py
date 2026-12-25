"""Operator-selected routing policy. Topic never blocks Cloud by itself."""
PREFERENCES = frozenset({"hybrid", "local", "cloud"})


class HybridRoutingError(ValueError):
    """Malformed or unsafe routing input."""


def classify_task(question):
    """Keep a stable task label for audit; do not classify topics for routing."""
    if not isinstance(question, str):
        raise HybridRoutingError("question must be text")
    return "general_question"


def decide_route(task, local_available, cloud_config=None, preference="hybrid", send_confirmed=False):
    """Choose only the operator's route; the existing Cloud SEND gate remains authoritative."""
    if not isinstance(task, str) or not task.strip():
        return _decision("blocked", "unknown", "question is not valid text")
    if not isinstance(local_available, bool):
        raise HybridRoutingError("local availability must be an explicit boolean")
    if not isinstance(preference, str) or preference not in PREFERENCES:
        raise HybridRoutingError("routing preference is invalid")
    if not isinstance(send_confirmed, bool):
        raise HybridRoutingError("SEND state must be an explicit boolean")

    if preference == "local":
        return (_decision("local", task, "operator selected Local AI") if local_available else
                _decision("blocked", task, "Local preference is enabled but no Local model is available"))
    if preference == "hybrid":
        return (_decision("local", task, "Hybrid uses the available Local provider") if local_available else
                _decision("blocked", task,
                          'Hybrid has no Local model. To choose Cloud explicitly, run "hunt-ai.sh routing-preference cloud"'))
    if (not isinstance(cloud_config, dict) or
            not isinstance(cloud_config.get("provider"), str) or
            not cloud_config["provider"].strip() or cloud_config["provider"] == "local" or
            not isinstance(cloud_config.get("model"), str) or not cloud_config["model"].strip()):
        return _decision("blocked", task, "Cloud provider or model is unavailable")
    if not send_confirmed:
        return _decision("cloud_pending_send", task,
                         "Cloud is selected; redaction preview and fresh SEND are required")
    return _decision("cloud", task, "operator selected Cloud and confirmed SEND")


def _decision(route, task, reason):
    return {"route": route, "task": task, "reason": reason, "provider_invoked": False,
            "evidence_loaded": False, "automatic_fallback": False,
            "requires_existing_cloud_gates": route in {"cloud", "cloud_pending_send"}}
