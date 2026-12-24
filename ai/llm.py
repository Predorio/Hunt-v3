"""One OpenAI-compatible client for every provider."""
import ipaddress
import json
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import urlsplit

from policy import NoRedirect, configured_stop_file

PROVIDERS = json.loads((Path(__file__).parent / "providers.json").read_text(encoding="utf-8"))


class LLMError(Exception):
    pass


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
    def __init__(self, name, model, key, consent=None):
        base_url = PROVIDERS[name]["base_url"]
        self.is_local = name == "local"
        if self.is_local:
            validate_local_url(base_url)
        self.url = base_url + "/chat/completions"
        self.model, self.key, self.requests = model, key, 0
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
        headers = {"Content-Type": "application/json", "User-Agent": "hunt-ai"}
        if self.key:
            headers["Authorization"] = "Bearer " + self.key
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
