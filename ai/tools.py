"""Fixed tool registry. The model picks a name; it never supplies arguments."""
import os
import tempfile
import time

import policy
from policy import ROOT

# name: (tier, argument style, description)
MODULES = {
    "fingerprint": ("discovery", "label_url", "identify the technology stack"),
    "wafw00f": ("discovery", "url_label", "detect a web application firewall"),
    "tls": ("discovery", "host_label", "check TLS configuration"),
    "corsy": ("discovery", "label_live", "check CORS configuration"),
    "naabu": ("discovery", "label", "port scan the workspace's in-scope hosts"),
    "amass": ("discovery", "host_label", "enumerate subdomains"),
    "recon": ("active", "host_label", "full recon, including optional nuclei scanning"),
    "scan": ("active", "label", "nmap, ffuf and arjun on the workspace's in-scope hosts"),
    "wpscan": ("active", "url_label", "WordPress scan"),
    "xsstrike": ("active", "urls_gf_xss", "XSS testing of candidate URLs"),
    "dalfox": ("active", "urls_gf_xss", "XSS testing of candidate URLs"),
    "sstimap": ("active", "urls_urls", "template injection testing"),
}
# sqlmap, commix, brute and crack are deliberately absent: run them by hand.


class Runner:
    def __init__(self, label, host, budget=3, ask=input):
        self.label, self.host, self.budget, self.ask = label, host, budget, ask

    def run(self, name):
        if name not in MODULES:
            return "Refused: that tool is not available to the agent."
        tier, style, purpose = MODULES[name]
        if policy.configured_stop_file().exists():
            return "Refused: the STOP switch is active."
        try:
            policy.scope_check(self.host)
        except SystemExit as exc:
            return f"Refused: {exc}"

        os.makedirs(ROOT / "private" / "ai", mode=0o700, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=ROOT / "private" / "ai") as tmp:
            url, args, count = f"https://{self.host}", [], None
            if style == "label_url":
                args = [self.label, url]
            elif style == "url_label":
                args = [url, self.label]
            elif style == "host_label":
                args = [self.host, self.label]
            elif style == "label":
                args = [self.label]
            else:
                source = {"label_live": "live.txt", "urls_gf_xss": "gf_xss.txt", "urls_urls": "urls.txt"}[style]
                path = ROOT / "targets" / self.label / "recon" / source
                if not path.is_file():
                    return f"Cannot run: {source} is missing. Recon is needed first."
                urls = policy.filter_target_urls(path, self.host)
                if not urls:
                    return f"Cannot run: no URLs in {source} match {self.host}."
                filtered = os.path.join(tmp, "urls.txt")
                with open(filtered, "w", encoding="utf-8") as stream:
                    stream.write("\n".join(urls) + "\n")
                args, count = [self.label, filtered], len(urls)

            if tier == "discovery" and self.budget > 0:
                self.budget -= 1
                print(f"\n> Running {name} on {self.host} ({self.budget} automatic runs left)")
            else:
                rate = os.environ.get("MAX_HTTP_RATE", "module default")
                print(f"\nApproval needed: {name} ({tier}) - {purpose}")
                print(f"Target: {self.host} | workspace: {self.label} | URLs: {count or 'set by module'} | rate: {rate}")
                if self.ask("Type APPROVE to run: ").strip() != "APPROVE":
                    return "The operator declined. Do not request this tool again unless asked."

            command = [policy.trusted_bash_path(), str(ROOT / "modules" / f"{name}.sh"), *args]
            env = {**policy.module_environment(), "HUNT_ROOT": str(ROOT),
                   "HUNT_STOP_FILE": str(policy.configured_stop_file())}
            started = time.time()
            code = policy.run_with_stop(command, env)
            return f"{name} exited with status {code} after {int(time.time() - started)}s."
