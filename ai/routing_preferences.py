"""Secure, persistent operator preference for HUNT AI routing."""
import argparse, fcntl, json, os, stat, sys, tempfile
from pathlib import Path

PREFERENCES = frozenset({"hybrid", "local", "cloud"})
DEFAULT_PREFERENCE = "hybrid"


class RoutingPreferenceError(ValueError):
    """Unsafe or invalid routing preference state."""


def _require_safe_parent(parent):
    for item in (parent, *parent.parents):
        if item.is_symlink():
            raise RoutingPreferenceError("routing preference path must not contain symlinks")


def load_preference(path):
    path = Path(path)
    _require_safe_parent(path.parent)
    if path.is_symlink():
        raise RoutingPreferenceError("routing preference file must not be a symlink")
    if not path.exists():
        return DEFAULT_PREFERENCE
    try:
        if (not stat.S_ISDIR(path.parent.lstat().st_mode)
                or stat.S_IMODE(path.parent.stat().st_mode) != 0o700):
            raise RoutingPreferenceError("private AI directory permissions are unsafe")
        info = path.lstat()
        if not stat.S_ISREG(info.st_mode) or stat.S_IMODE(info.st_mode) != 0o600 or not 0 < info.st_size <= 1024:
            raise RoutingPreferenceError("routing preference file permissions or size are unsafe")
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, ValueError, TypeError) as exc:
        raise RoutingPreferenceError("routing preference file is unreadable or malformed") from exc
    if (not isinstance(value, dict) or set(value) != {"version", "preference"}
            or type(value.get("version")) is not int or value["version"] != 1
            or not isinstance(value.get("preference"), str) or value["preference"] not in PREFERENCES):
        raise RoutingPreferenceError("routing preference schema is invalid")
    return value["preference"]


def save_preference(path, preference):
    if not isinstance(preference, str) or preference not in PREFERENCES:
        raise RoutingPreferenceError("preference must be hybrid, local, or cloud")
    path = Path(path)
    _require_safe_parent(path.parent)
    if path.is_symlink():
        raise RoutingPreferenceError("routing preference file must not be a symlink")
    path.parent.mkdir(parents=True, exist_ok=True)
    os.chmod(path.parent, 0o700)
    if stat.S_IMODE(path.parent.stat().st_mode) != 0o700:
        raise RoutingPreferenceError("private AI directory permissions are unsafe")
    lock_fd = os.open(str(path.parent / "routing-preference.lock"),
                      os.O_CREAT | os.O_RDWR | getattr(os, "O_NOFOLLOW", 0), 0o600)
    try:
        if not stat.S_ISREG(os.fstat(lock_fd).st_mode):
            raise RoutingPreferenceError("routing preference lock is unsafe")
        os.fchmod(lock_fd, 0o600)
        fcntl.flock(lock_fd, fcntl.LOCK_EX)
        fd, temp_name = tempfile.mkstemp(prefix="routing-preference.", suffix=".tmp", dir=str(path.parent))
        try:
            os.fchmod(fd, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as stream:
                json.dump({"version": 1, "preference": preference}, stream,
                          sort_keys=True, separators=(",", ":"))
                stream.write("\n")
                stream.flush()
                os.fsync(stream.fileno())
            os.replace(temp_name, path)
            dir_fd = os.open(str(path.parent), os.O_RDONLY | getattr(os, "O_DIRECTORY", 0))
            try: os.fsync(dir_fd)
            finally: os.close(dir_fd)
        finally:
            if os.path.exists(temp_name): os.unlink(temp_name)
    except OSError as exc:
        raise RoutingPreferenceError("could not safely update routing preference") from exc
    finally:
        fcntl.flock(lock_fd, fcntl.LOCK_UN)
        os.close(lock_fd)
    return preference


def main(argv=None):
    parser = argparse.ArgumentParser(prog="hunt-ai.sh routing-preference")
    parser.add_argument("preference", choices=("show", "hybrid", "local", "cloud"))
    args = parser.parse_args(argv)
    root = Path(os.environ.get("HUNT_ROOT") or Path(__file__).resolve().parent.parent).resolve()
    path = root / "private" / "ai" / "routing-preference.json"
    try:
        if args.preference == "show":
            print("HUNT AI routing preference: " + load_preference(path).upper())
            return 0
        save_preference(path, args.preference)
        print("HUNT AI routing preference saved: " + args.preference.upper())
        if args.preference == "hybrid":
            print('Hybrid uses Local when available. Otherwise choose Cloud explicitly with "hunt-ai.sh routing-preference cloud". No fallback occurs.')
        elif args.preference == "local":
            print("All questions use only the configured Local provider. If unavailable, requests stop.")
        else:
            print("Any question may use Cloud after redaction and a fresh SEND confirmation.")
        return 0
    except (RoutingPreferenceError, OSError) as exc:
        print("Routing preference error: " + str(exc), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
