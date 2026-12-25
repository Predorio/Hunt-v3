"""Deterministic safety layer. The model never overrides anything here."""
import ipaddress
import os
import re
import signal
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(os.environ.get("HUNT_ROOT", Path(__file__).resolve().parent.parent)).resolve()
LABEL_RE = re.compile(r"^[A-Za-z0-9._-]+$")


def normalize_hostname(raw):
    if not isinstance(raw, str) or not raw:
        raise ValueError("empty hostname")
    host = raw.lower()
    if host.endswith("."):
        host = host[:-1]
    if not host or host.endswith("."):
        raise ValueError("invalid trailing dot")
    if ":" in host:
        raise ValueError("IPv6 literals are not supported by the current HUNT URL scope parser")
    try:
        return ipaddress.ip_address(host).compressed.lower()
    except ValueError:
        pass
    ascii_host = host.encode("idna").decode("ascii").lower()
    label_re = re.compile(r"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$")
    if len(ascii_host) > 253 or not all(label_re.fullmatch(part) for part in ascii_host.split(".")):
        raise ValueError("invalid DNS hostname")
    return ascii_host


def normalize_target_host(target):
    try:
        parsed = urlparse(target if "://" in target else "https://" + target)
        if parsed.scheme not in {"http", "https"} or not parsed.hostname or parsed.username or parsed.password:
            raise ValueError("invalid target")
        if parsed.path not in {"", "/"} or parsed.query or parsed.fragment or (parsed.port is not None and parsed.port != (443 if parsed.scheme == "https" else 80)):
            raise ValueError("target must be a hostname without path, query, fragment, or custom port")
        return normalize_hostname(parsed.hostname)
    except Exception as exc:
        raise SystemExit("Target must be a valid hostname or origin only, without credentials, paths, queries, fragments, or custom ports.") from exc


def terminal_safe(value):
    return re.sub(r"[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]", " ", str(value))[:1500]


def configured_stop_file():
    value = os.environ.get("HUNT_STOP_FILE")
    return Path(value).expanduser().resolve() if value else ROOT / "STOP"


def trusted_bash_path():
    """Find Bash only in trusted installation locations, never through PATH."""
    candidates = [
        Path("/usr/bin/bash"),
        Path("/bin/bash"),
        Path("/data/data/com.termux/files/usr/bin/bash"),
    ]

    seen = set()
    for candidate in candidates:
        try:
            resolved = candidate.resolve(strict=True)
            value = str(resolved)
            if value in seen:
                continue
            seen.add(value)
            if resolved.is_file() and os.access(resolved, os.X_OK):
                return value
        except OSError:
            continue

    raise SystemExit(
        "A trusted Bash executable could not be found. "
        "Refusing approved-module execution."
    )


def module_environment():
    """Pass only the runtime settings required by HUNT; drop shell/Python injection hooks."""
    allowed = {
        "PATH", "HOME", "PREFIX", "TERM", "LANG", "LANGUAGE", "LC_ALL", "TZ",
        "TMPDIR", "LD_LIBRARY_PATH", "ANDROID_DATA", "ANDROID_ROOT", "TERMUX_VERSION",
        "HUNT_STOP_FILE", "HUNT_SCOPE_FILE", "MAX_HTTP_RATE", "MAX_NUCLEI_RATE",
        "NUCLEI_TEMPLATES_DIR", "SSTIMAP_PATH", "XSSTRIKE_PATH", "HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY",
        "http_proxy", "https_proxy", "no_proxy", "SSL_CERT_FILE", "CURL_CA_BUNDLE",
        "REQUESTS_CA_BUNDLE",
    }
    return {key: value for key, value in os.environ.items() if key in allowed}


def run_with_stop(command, env):
    """Run a fixed HUNT wrapper in its own process group and enforce STOP."""
    if not command or not os.path.isabs(command[0]):
        raise SystemExit(
            "Refusing to launch a command without an absolute executable path."
        )

    stop_path = configured_stop_file()
    if stop_path.exists():
        raise SystemExit(f"HUNT STOP switch is active ({stop_path}). Refusing to start.")

    try:
        tty_fd = sys.stdin.fileno()
        has_tty = os.isatty(tty_fd)
    except (AttributeError, OSError, ValueError):
        tty_fd, has_tty = None, False
    parent_pgrp = os.getpgrp()
    pid = os.fork()
    if pid == 0:
        try:
            os.setpgid(0, 0)
            os.chdir(ROOT)
            os.execve(command[0], command, env)
        except BaseException as exc:
            try:
                os.write(2, ("HUNT AI could not start approved module: " + str(exc) + "\n").encode())
            finally:
                os._exit(127)

    foreground_transferred = False
    try:
        try:
            os.setpgid(pid, pid)
        except OSError:
            pass
        if has_tty:
            try:
                os.tcsetpgrp(tty_fd, pid)
                foreground_transferred = True
            except OSError as exc:
                try:
                    waited, status = os.waitpid(pid, os.WNOHANG)
                except ChildProcessError:
                    waited = 0
                    status = 0
                if waited == pid:
                    if os.WIFEXITED(status):
                        return os.WEXITSTATUS(status)
                    if os.WIFSIGNALED(status):
                        return 128 + os.WTERMSIG(status)
                try:
                    os.killpg(pid, signal.SIGINT)
                    os.killpg(pid, signal.SIGCONT)
                except ProcessLookupError:
                    pass
                try:
                    os.waitpid(pid, 0)
                except ChildProcessError:
                    pass
                raise SystemExit("Could not safely foreground the approved module for interactive confirmations.") from exc
            try:
                os.killpg(pid, signal.SIGCONT)
            except ProcessLookupError:
                pass

        def wait_child(timeout=None):
            deadline = None if timeout is None else time.monotonic() + timeout
            while True:
                try:
                    waited, status = os.waitpid(pid, os.WNOHANG)
                except InterruptedError:
                    continue
                if waited == pid:
                    return status
                if deadline is not None and time.monotonic() >= deadline:
                    return None
                time.sleep(0.1)

        def status_code(status):
            if os.WIFEXITED(status):
                return os.WEXITSTATUS(status)
            if os.WIFSIGNALED(status):
                return 128 + os.WTERMSIG(status)
            return 1

        def interrupt_group():
            try:
                os.killpg(pid, signal.SIGINT)
            except ProcessLookupError:
                pass
            status = wait_child(5)
            if status is None:
                try:
                    os.killpg(pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
                status = wait_child(2)
            if status is None:
                try:
                    os.killpg(pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                status = wait_child()
            return status_code(status)

        while True:
            try:
                waited, status = os.waitpid(pid, os.WNOHANG)
            except InterruptedError:
                continue
            if waited == pid:
                return status_code(status)
            if stop_path.exists():
                code = interrupt_group()
                return code if code else 130
            time.sleep(0.2)
    except KeyboardInterrupt:
        # Ctrl+C must not leave a child scanner running after the controller
        # returns to the shell. Escalate just like the STOP-file path.
        try:
            os.killpg(pid, signal.SIGINT)
            os.killpg(pid, signal.SIGCONT)
        except ProcessLookupError:
            pass

        def wait_after_interrupt(timeout):
            deadline = time.monotonic() + timeout
            while True:
                try:
                    waited, status = os.waitpid(pid, os.WNOHANG)
                except InterruptedError:
                    continue
                except ChildProcessError:
                    return True
                if waited == pid:
                    return True
                if time.monotonic() >= deadline:
                    return False
                time.sleep(0.1)

        if not wait_after_interrupt(5):
            try:
                os.killpg(pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            if not wait_after_interrupt(2):
                try:
                    os.killpg(pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                while True:
                    try:
                        os.waitpid(pid, 0)
                        break
                    except InterruptedError:
                        continue
                    except ChildProcessError:
                        break
        raise
    finally:
        if foreground_transferred:
            old_handler = signal.signal(signal.SIGTTOU, signal.SIG_IGN)
            try:
                os.tcsetpgrp(tty_fd, parent_pgrp)
            except OSError:
                pass
            finally:
                signal.signal(signal.SIGTTOU, old_handler)


def filter_target_urls(source_file, approved_host, require_https=False):
    from urllib.parse import urlsplit, urlunsplit
    selected = []
    seen = set()
    if (source_file.is_symlink() or source_file.parent.is_symlink()
            or source_file.parent.parent.is_symlink() or source_file.parent.parent.parent.is_symlink()
            or not source_file.is_file() or source_file.stat().st_size > 5 * 1024 * 1024):
        raise SystemExit("Candidate URL file is unsafe or exceeds the 5 MiB limit.")
    with source_file.open("r", encoding="utf-8", errors="replace") as stream:
        for raw in stream:
            value = raw.strip()
            if not value or value.startswith("#") or len(value) > 8192 or re.search(r"[\x00-\x20\x7f]", value):
                continue
            if len(selected) >= 5000:
                raise SystemExit("Candidate URL list exceeds the 5,000 URL analysis limit.")
            try:
                parsed = urlsplit(value)
                if parsed.scheme not in ({"https"} if require_https else {"http", "https"}) or not parsed.hostname:
                    continue
                if parsed.username is not None or parsed.password is not None:
                    continue
                if parsed.hostname.endswith(".") or normalize_hostname(parsed.hostname) != approved_host:
                    continue
                port = parsed.port
                if port is not None and port != (443 if parsed.scheme == "https" else 80):
                    continue
                normalized = urlunsplit(parsed)
                if normalized not in seen:
                    seen.add(normalized)
                    selected.append(normalized)
            except (ValueError, UnicodeError):
                continue
    return selected


def validate_label(label):
    if not isinstance(label, str) or not LABEL_RE.fullmatch(label) or label in {".", ".."} or ".." in label:
        raise SystemExit("Invalid target label.")


def scope_check(host):
    scope_file = Path(os.environ.get("HUNT_SCOPE_FILE", str(ROOT / "config" / "scope.txt")))
    if not scope_file.is_file() or scope_file.is_symlink():
        raise SystemExit("Scope allowlist is missing or unsafe; refusing to continue.")
    allowed = False
    for raw in scope_file.read_text(encoding="utf-8", errors="replace").splitlines():
        pattern = raw.split("#", 1)[0].strip().lower()
        if not pattern:
            continue
        try:
            if pattern.startswith("*."):
                base = normalize_hostname(pattern[2:])
                if host != base and host.endswith("." + base):
                    allowed = True
                    break
            else:
                exact = normalize_hostname(pattern)
                if host == exact:
                    allowed = True
                    break
        except (UnicodeError, ValueError):
            continue
    if not allowed:
        raise SystemExit(f"Target host is not in the local scope allowlist: {host}")


def session_exists(label, host):
    data_file = ROOT / "private" / "sessions" / "data" / (label + ".age")
    meta_file = ROOT / "private" / "sessions" / "metadata" / (label + ".meta")
    if data_file.is_symlink() or meta_file.is_symlink() or not data_file.is_file() or not meta_file.is_file():
        return False
    try:
        if meta_file.stat().st_size > 4096 or data_file.stat().st_size <= 0 or data_file.stat().st_size > 10 * 1024 * 1024:
            return False
        metadata = {}
        for line in meta_file.read_text(encoding="utf-8").splitlines():
            key, sep, value = line.partition("=")
            if sep:
                metadata[key] = value
        return (metadata.get("label") == label and metadata.get("host") == host
                and metadata.get("payload_version") == "1")
    except OSError:
        return False


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise urllib.error.HTTPError(req.full_url, code, "Provider redirects are disabled", headers, fp)
