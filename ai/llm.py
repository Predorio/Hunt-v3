"""One OpenAI-compatible client for every provider."""
import json
import urllib.error
import urllib.request
from pathlib import Path

from policy import NoRedirect

PROVIDERS = json.loads((Path(__file__).parent / "providers.json").read_text(encoding="utf-8"))


class LLMError(Exception):
    pass


class LLM:
    def __init__(self, name, model, key):
        self.url = PROVIDERS[name]["base_url"] + "/chat/completions"
        self.model, self.key, self.requests = model, key, 0

    def chat(self, messages, tools):
        body = {"model": self.model, "messages": messages, "temperature": 0.2, "max_tokens": 1500}
        if tools:
            body["tools"] = tools
        headers = {"Content-Type": "application/json", "User-Agent": "hunt-ai"}
        if self.key:
            headers["Authorization"] = "Bearer " + self.key
        request = urllib.request.Request(self.url, json.dumps(body).encode(), headers)
        self.requests += 1
        try:
            with urllib.request.build_opener(NoRedirect()).open(request, timeout=120) as response:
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
