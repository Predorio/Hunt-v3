"""One OpenAI-compatible client for every provider."""
import getpass
import ipaddress
import json
import os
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


CLOUD_BUDGET_POLICY = RequestBudgetPolicy(
    max_requests=10, max_output_tokens=1500, timeout_seconds=120,
    max_retries=0, max_estimated_cost=None,
)


def reserve_cloud_budget():
    """Reserve one cloud request in the durable UTC-month ledger."""
    private_ai = ROOT / "private" / "ai"
    for item in (private_ai, private_ai.parent):
        if item.is_symlink():
            raise LLMError("Cloud budget storage path is unsafe.")
    try:
        private_ai.mkdir(parents=True, exist_ok=True, mode=0o700)
        os.chmod(private_ai, 0o700)
        reserve_persistent_request(
            private_ai / "cloud-budget.sqlite3", "cloud-global",
            time.strftime("%Y-%m", time.gmtime()), CLOUD_BUDGET_POLICY,
            CLOUD_BUDGET_POLICY.max_output_tokens, estimated_cost=None,
        )
    except (OSError, PersistentBudgetError):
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


def confirm_cloud_send(payload):
    print("\n--- EXACT CLOUD REQUEST BODY ---")
    print(payload)
    print("--- END CLOUD REQUEST BODY ---")
    print("The API key, if configured, is sent separately in the Authorization header.")
    return input("Type SEND to transmit this request: ").strip()


class LLM:
    def __init__(self, name, model, key, consent=None, credential_loader=None, budget_reserver=None):
        base_url = PROVIDERS[name]["base_url"]
        self.is_local = name == "local"
        if self.is_local:
            validate_local_url(base_url)
        self.url = base_url + "/chat/completions"
        self.model, self.key, self.requests = model, key, 0
        self.credential_loader = credential_loader
        self.budget_reserver = budget_reserver or reserve_cloud_budget
        self.consent = consent or confirm_cloud_send

    def chat(self, messages, tools):
        body = {"model": self.model, "messages": messages, "temperature": 0.2, "max_tokens": 1500}
        if tools:
            body["tools"] = tools
        # Serialize once: this exact string is both displayed for cloud consent
        # and encoded into the request body. A refusal makes no network request.
        payload = json.dumps(body, separators=(",", ":"), ensure_ascii=True)
        if not self.is_local and self.consent(payload) != "SEND":
            raise LLMError("Cloud transfer declined; no request was made.")
        if policy_stop_active():
            raise LLMError("STOP switch is active; no request was made.")

        # Cloud reservations happen only after SEND and the STOP check.
        # Local inference never reads a key or touches the cloud ledger.
        key = ""
        if not self.is_local:
            try:
                self.budget_reserver()
            except LLMError:
                raise
            except Exception:
                raise LLMError("Cloud request budget blocked the request; refusing to send.") from None
            try:
                key = self.credential_loader() if self.credential_loader else self.key
            except LLMError:
                raise
            except Exception:
                raise LLMError("Cloud credential unavailable; no provider fallback was attempted.") from None

        headers = {"Content-Type": "application/json", "User-Agent": "hunt-ai"}
        if not self.is_local and key:
            headers["Authorization"] = "Bearer " + key
        request = urllib.request.Request(self.url, payload.encode("utf-8"), headers)
        self.requests += 1
        try:
            handlers = [urllib.request.ProxyHandler({})] if self.is_local else []
            with urllib.request.build_opener(*handlers, NoRedirect()).open(request, timeout=120) as response:
                data = json.loads(response.read(1024 * 1024))
            message = data["choices"][0]["message"]
            if not isinstance(message, dict):
                raise ValueError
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
