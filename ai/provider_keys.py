#!/usr/bin/env python3
"""Safe command-line management for the encrypted provider credential vault."""
import argparse
import getpass
import sys

from policy import ROOT
from llm import PROVIDERS
from provider_vault import (
    ProviderVaultError,
    remove_provider_credential,
    set_provider_credential,
    vault_status,
    verify_vault_unlock,
)

VAULT_PATH = ROOT / "private" / "ai" / "provider-vault.age"


def _provider(value):
    if value not in PROVIDERS or value == "local":
        raise ProviderVaultError("select a configured cloud provider")
    return value


def main(argv=None):
    parser = argparse.ArgumentParser(prog="hunt-ai.sh key")
    commands = parser.add_subparsers(dest="action", required=True)
    for action in ("set", "remove", "status"):
        command = commands.add_parser(action)
        command.add_argument("provider")
    args = parser.parse_args(argv)
    try:
        provider = _provider(args.provider)
        if args.action == "set":
            secret = getpass.getpass(f"{provider} API key (hidden input): ")
            set_provider_credential(VAULT_PATH, provider, secret)
            print(f"Encrypted credential saved for {provider}.")
            return 0
        if args.action == "remove":
            remove_provider_credential(VAULT_PATH, provider)
            print(f"Encrypted credential removed for {provider}.")
            return 0

        state = vault_status(VAULT_PATH)
        if not state.get("configured"):
            print(f"No encrypted provider vault is configured; {provider} has no saved key.")
            return 1
        provider_ids = verify_vault_unlock(VAULT_PATH)
        if provider in provider_ids:
            print(f"Encrypted credential is configured for {provider} (vault relocked).")
            return 0
        print(f"No encrypted credential is stored for {provider}.")
        return 1
    except (ProviderVaultError, OSError, EOFError, KeyboardInterrupt) as exc:
        detail = str(exc) if isinstance(exc, ProviderVaultError) else "input or storage unavailable"
        print("Provider credential operation failed: " + detail, file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
