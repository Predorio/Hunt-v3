"""One OpenAI-compatible client for every provider."""
import getpass
import ipaddress
import json
import os
import re
import time
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import urlsplit

from policy import NoRedirect, configured_stop_file, ROOT
from persistent_budget import PersistentBudgetError, reserve_persistent_request
from provider_vault import ProviderVaultError, get_provider_credential, vault_status
from request_budget import RequestBudgetPolicy

PROVIDERS = json.loads((Path(__file__).parent / "providers.json").read_text(encoding="utf-8"))


class LLMError(Exception):
    pass


def cloud_monthly_limit(environ=None):
    """Read a strict 1..1000 monthly cloud request limit (default 100)."""
    values = os.environ if environ is None else environ
    raw = values.get("HUNT_CLOUD_MONTHLY_LIMIT", "100")
    if not isinstance(raw, str) or not re.fullmatch(r"[0-9]{1,4}", raw):
        raise LLMError("HUNT_CLOUD_MONTHLY_LIMIT must be an integer from 1 to 1000.")
    limit = int(raw)
    if not 1 <= limit <= 1000:
        raise LLMError("HUNT_CLOUD_MONTHLY_LIMIT must be an integer from 1 to 1000.")
    return limit


def reserve_cloud_budget(monthly_limit=None):
    """Reserve one cloud request in the durable UTC-month ledger."""
    private_ai = ROOT / "private" / "ai"
    for item in (private_ai, private_ai.parent):
        if item.is_symlink():
            raise LLMError("Cloud budget storage path is unsafe.")
    limit = cloud_monthly_limit() if monthly_limit is None else monthly_limit
    policy = RequestBudgetPolicy(
        max_requests=limit, max_output_tokens=1500, timeout_seconds=120,
        max_retries=0, max_estimated_cost=None,
    )
    try:
        private_ai.mkdir(parents=True, exist_ok=True, mode=0o700)
        os.chmod(private_ai, 0o700)
        return reserve_persistent_request(
            private_ai / "cloud-budget.sqlite3", "cloud-global",
            time.strftime("%Y-%m", time.gmtime()), policy,
            policy.max_output_tokens, estimated_cost=None,
        )
    except PersistentBudgetError as exc:
        if "quota exhausted" in str(exc):
            raise LLMError("Monthly cloud request limit reached (0 requests remaining).") from None
        raise LLMError("Cloud request budget blocked the request; the ledger may be unavailable or damaged.") from None
    except OSError:
        raise LLMError("Cloud request budget blocked the request; the ledger may be unavailable or damaged.") from None

def load_cloud_credential(provider_id, key_env, prompt_fn=None, environ=None):
    """Prefer the encrypted vault; fall back only when no vault is configured."""
    vault_path = ROOT / "private" / "ai" / "provider-vault.age"
    try:
        if vault_status(vault_path).get("configured") is True:
            return get_provider_credential(vault_path, provider_id)
    except ProviderVaultError:
        raise LLMError("Encrypted cloud credential vault could not be unlocked; no fallback was attempted.") from None

    values = os.environ if environ is None else environ
    key = values.get(key_env, "") if key_env else ""
    if isinstance(key, str) and key.strip():
        return key.strip()
    ask = prompt_fn or getpass.getpass
    try:
        key = ask("Cloud API key (input hidden): ")
    except (EOFError, KeyboardInterrupt):
        raise LLMError("Cloud credential prompt was cancelled; no request was sent.") from None
    if not isinstance(key, str) or not key.strip():
        raise LLMError("No cloud credential was supplied; no request was sent.")
    return key.strip()


def validate_local_url(url):
    """Accept only literal loopback IP URLs for the local provider."""
    try:
        parsed = urlsplit(url)
        address = ipaddress.ip_address(parsed.hostname or "")
        valid = (parsed.scheme in {"http", "https"} and address.is_loopback
                 and parsed.username is None and parsed.password is None
                 and not parsed.query and not parsed.fragment)
    except (ValueError, TypeError):
        valid = False
    if not valid:
        raise ValueError("The local provider URL must use a literal loopback IP address.")
    return url


def policy_stop_active():
    return configured_stop_file().exists()


def cloud_request_summary(payload):
    """Return a concise redacted summary; the exact serialized body remains available."""
    try:
        body = json.loads(payload)
    except (TypeError, ValueError):
        return "Request body could not be summarized safely."
    messages = body.get("messages", []) if isinstance(body, dict) else []
    messages = messages if isinstance(messages, list) else []
    rows = [f"Model: {body.get('model', '[unknown]')}",
            f"Messages: {len(messages)}",
            f"Tools: {len(body.get('tools', [])) if isinstance(body.get('tools', []), list) else 0}"]
    from findings import redact
    recent = messages[-5:]
    if len(messages) > len(recent):
        rows.append(f"... {len(messages) - len(recent)} earlier message(s) omitted")
    for item in recent:
        if not isinstance(item, dict):
            continue
        role = str(item.get("role", "message"))[:20]
        content = item.get("content")
        if isinstance(content, str) and content:
            rows.append(f"{role}: {redact(content, 110).replace(chr(10), ' ')}")
        elif item.get("tool_calls"):
            rows.append(f"{role}: {len(item['tool_calls'])} tool call(s)")
    return "\n".join(rows)


def confirm_cloud_send(payload, input_fn=None, output_fn=None):
    input_fn = input if input_fn is None else input_fn
    output_fn = print if output_fn is None else output_fn
    output_fn("\n--- CLOUD REQUEST SUMMARY (REDACTED) ---")
    output_fn(cloud_request_summary(payload))
    output_fn("--- END SUMMARY ---")
    output_fn("The API key, if configured, is sent separately in the Authorization header.")
    choice = input_fn("Type SEND to transmit, or v to view the exact full body: ").strip()
    if choice.casefold() == "v":
        output_fn("\n--- EXACT CLOUD REQUEST BODY ---")
        output_fn(payload)
        output_fn("--- END CLOUD REQUEST BODY ---")
        choice = input_fn("Type SEND to transmit this exact request: ").strip()
    return choice


class LLM:
    def __init__(self, name, model, key, consent=None, credential_loader=None, budget_reserver=None):
        base_url = PROVIDERS[name]["base_url"]
        self.name = name
        self.is_local = name == "local"
        if self.is_local:
            validate_local_url(base_url)
        self.url = base_url + "/chat/completions"
        self.model, self.requests = model, 0
        self.monthly_limit = cloud_monthly_limit() if not self.is_local else None
        # Unlock once at session creation, before SEND or quota reservation.
        # The key remains only in this in-memory client for this session.
        try:
            self.key = (credential_loader() if credential_loader else key) if not self.is_local else ""
        except LLMError:
            raise
        except Exception:
            raise LLMError("Cloud credential unavailable; no provider fallback was attempted.") from None
        self.budget_reserver = budget_reserver or (lambda: reserve_cloud_budget(self.monthly_limit))
        self.requests_remaining = None
        self.consent = consent or confirm_cloud_send

    def chat(self, messages, tools):
        body = {"model": self.model, "messages": messages, "temperature": 0.2, "max_tokens": 1500}
        if tools:
            body["tools"] = tools
        # Serialize once: this exact string is both displayed for cloud consent
        # and encoded into the request body. A refusal makes no network request.
        payload = json.dumps(body, separators=(",", ":"), ensure_ascii=True)
        print(f"Selected provider for this request: {self.name} ({self.model}).")
        if not self.is_local and self.consent(payload) != "SEND":
            raise LLMError("Cloud transfer declined; no request was made.")
        if policy_stop_active():
            raise LLMError("STOP switch is active; no request was made.")

        # Cloud reservations happen only after SEND and the STOP check.
        # Local inference never reads a key or touches the cloud ledger.
        key = ""
        if not self.is_local:
            try:
                reservation = self.budget_reserver()
                if isinstance(reservation, dict):
                    self.requests_remaining = reservation.get("requests_remaining")
            except LLMError as exc:
                if "0 requests remaining" in str(exc):
                    self.requests_remaining = 0
                raise
            except Exception:
                raise LLMError("Cloud request budget blocked the request; refusing to send.") from None
            key = self.key

        headers = {"Content-Type": "application/json", "User-Agent": "hunt-ai"}
        if not self.is_local and key:
            headers["Authorization"] = "Bearer " + key
        request = urllib.request.Request(self.url, payload.encode("utf-8"), headers)
        self.requests += 1
        try:
            handlers = [urllib.request.ProxyHandler({})] if self.is_local else []
            with urllib.request.build_opener(*handlers, NoRedirect()).open(request, timeout=120) as response:
                data = json.loads(response.read(1024 * 1024))
            choice = data["choices"][0]
            message = choice["message"]
            if not isinstance(message, dict):
                raise ValueError
            message = dict(message)
            message["_hunt_truncated"] = str(choice.get("finish_reason", "")).lower() in {
                "length", "max_tokens", "token_limit"
            }
            return message
        except urllib.error.HTTPError as exc:
            hints = {401: "check your API key", 429: "quota or rate limit reached; wait, or check your console",
                     404: "check the model name", 413: "request too large for this plan"}
            raise LLMError(f"Provider returned {exc.code}: {hints.get(exc.code, 'request failed')}") from None
        except (OSError, ValueError, KeyError, IndexError, TypeError):
            raise LLMError("No usable response from the provider.") from None
        finally:
            request.headers.clear()
            request.unredirected_hdrs.clear()
            request.data = None
            headers.clear()
            key = ""
