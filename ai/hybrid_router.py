"""Deterministic, fail-closed task routing policy for HUNT AI."""
import re

LOCAL_ONLY_TASKS = frozenset({"credential_analysis", "session_analysis", "raw_url_analysis",
                              "authenticated_evidence_review", "secret_exposure_review"})
LOCAL_PREFERRED_TASKS = frozenset({"recon_summary", "finding_triage", "report_drafting",
                                   "remediation_guidance"})
CLOUD_ELIGIBLE_TASKS = frozenset({"large_corpus_synthesis", "model_assisted_classification",
                                  "long_form_report_drafting"})
ALL_TASKS = LOCAL_ONLY_TASKS | LOCAL_PREFERRED_TASKS | CLOUD_ELIGIBLE_TASKS
PREFERENCES = frozenset({"hybrid", "local", "cloud"})


class HybridRoutingError(ValueError):
    """Malformed or unsafe routing input."""


def classify_task(question):
    """Classify locally; ambiguous and unknown requests are local-only."""
    if not isinstance(question, str):
        return "secret_exposure_review"
    value = question.casefold()
    local_rules = (
        (r"\b(password|credential|api[ _-]?key|secret|token|bearer|private key)\b", "credential_analysis"),
        (r"\b(session|cookie|login state|authentication state)\b", "session_analysis"),
        (r"\b(raw url|url parameter|query string|query parameter|endpoint url)\b", "raw_url_analysis"),
        (r"\b(auth|authenticated|authentication|logged.in|authorized account|login)\b", "authenticated_evidence_review"),
        (r"\b(secret exposure|sensitive data|data leak|leaked data|exposed key)\b", "secret_exposure_review"),
    )
    for pattern, task in local_rules:
        if re.search(pattern, value):
            return task
    cloud_rules = (
        (r"\b(large corpus synthesis|synthesize (the )?corpus|bulk corpus synthesis)\b", "large_corpus_synthesis"),
        (r"\b(model.assisted classification|classify (the )?large corpus|bulk classification)\b", "model_assisted_classification"),
        (r"\b(long[ -]form report drafting|draft a long[ -]form report)\b", "long_form_report_drafting"),
    )
    for pattern, task in cloud_rules:
        if re.search(pattern, value):
            return task
    local_preferred = (
        (r"\b(recon|reconnaissance|subdomain|fingerprint)\b", "recon_summary"),
        (r"\b(finding|findings|triage|vulnerability)\b", "finding_triage"),
        (r"\b(report|write.up|executive summary)\b", "report_drafting"),
        (r"\b(remediation|fix|mitigation|patch guidance)\b", "remediation_guidance"),
    )
    for pattern, task in local_preferred:
        if re.search(pattern, value):
            return task
    return "secret_exposure_review"


def decide_route(task, local_available, cloud_config=None, preference="hybrid", send_confirmed=False):
    """Return metadata only. Existing SEND/STOP/vault/budget gates remain authoritative."""
    if not isinstance(task, str) or task not in ALL_TASKS:
        return _decision("blocked", "unknown", "task is not classified by the routing policy")
    if not isinstance(local_available, bool):
        raise HybridRoutingError("local availability must be an explicit boolean")
    if not isinstance(preference, str) or preference not in PREFERENCES:
        raise HybridRoutingError("routing preference is invalid")
    if not isinstance(send_confirmed, bool):
        raise HybridRoutingError("SEND state must be an explicit boolean")
    if task in LOCAL_ONLY_TASKS:
        return (_decision("local", task, "task is restricted to on-device processing")
                if local_available else
                _decision("blocked", task, "local-only task cannot run without a local provider"))
    if preference == "local":
        return (_decision("local", task, "operator selected Local AI") if local_available else
                _decision("blocked", task, "operator selected Local AI but it is unavailable"))
    if preference == "hybrid" and local_available:
        return _decision("local", task, "Hybrid prefers the available local provider")
    if task not in CLOUD_ELIGIBLE_TASKS:
        return (_decision("local", task, "task is not eligible for cloud processing") if local_available else
                _decision("blocked", task, "task is not eligible for cloud processing"))
    if preference != "cloud":
        return _decision("blocked", task, "Hybrid never falls back to Cloud when Local is unavailable")
    if (not isinstance(cloud_config, dict) or not isinstance(cloud_config.get("provider"), str)
            or not cloud_config["provider"].strip() or cloud_config["provider"] == "local"
            or not isinstance(cloud_config.get("model"), str) or not cloud_config["model"].strip()):
        return _decision("blocked", task, "selected Cloud provider or model is unavailable")
    if not send_confirmed:
        return _decision("cloud_pending_send", task,
                         "Cloud is selected; the existing exact preview and SEND gate is still required")
    return _decision("cloud", task, "operator selected Cloud for an eligible task and confirmed SEND")


def _decision(route, task, reason):
    return {"route": route, "task": task, "reason": reason, "provider_invoked": False,
            "evidence_loaded": False, "automatic_fallback": False,
            "requires_existing_cloud_gates": route in {"cloud", "cloud_pending_send"}}
