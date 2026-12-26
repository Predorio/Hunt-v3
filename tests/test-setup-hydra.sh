#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd -P)"
SETUP="$ROOT/setup.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
pass=0
fail=0
ok() { echo "PASS: $1"; pass=$((pass + 1)); }
bad() { echo "FAIL: $1" >&2; fail=$((fail + 1)); }
extract() { awk -v start="$1" -v end="$2" '$0 == start { capture=1 } $0 == end { exit } capture { print }' "$SETUP" > "$3"; }

source "$ROOT/core/packages.sh"
for platform in debian kali fedora; do
  if [[ "${HUNT_PACKAGE_MAP[$platform|hydra]-}" == hydra && "${HUNT_CHECK_COMMAND[hydra]-}" == hydra ]]; then
    ok "$platform maps native Hydra package and command check"
  else
    bad "$platform Hydra package map missing or incorrect"
  fi
done
if [[ -z "${HUNT_PACKAGE_MAP[termux|hydra]-}" ]]; then
  ok "Termux has no native Hydra package mapping"
else
  bad "Termux unexpectedly maps a Hydra package"
fi
if [[ "${HUNT_CHECK_COMMAND[hydra-build-deps]-}" == hydra ]]; then
  ok "hydra-build-deps retains the existing hydra check-command"
else
  bad "hydra-build-deps check-command changed"
fi

extract 'log "Hydra"' 'log "John the Ripper (source build -- not packaged for Termux)"' "$TMP/hydra.sh"
if grep -Fqx '    pkg install -y zlib libcrypt libiconv || FAILED+=("hydra deps")' "$TMP/hydra.sh"; then
  ok "Termux Hydra dependency command remains unchanged"
else
  bad "Termux Hydra dependency command changed"
fi
if grep -Fqx '      ( cd "$HOME/thc-hydra" && ./configure --prefix="$PREFIX" && make -j2 && make install ) \' "$TMP/hydra.sh"; then
  ok "Termux Hydra configure command retains PREFIX"
else
  bad "Termux Hydra configure command changed"
fi

cat > "$TMP/run-hydra.sh" <<'RUN'
log() { :; }; warn() { :; }
checkout_tool() {
  printf '%s\n' "$*" >> "$CHECKOUT_CALLS"
  mkdir -p "$HOME/thc-hydra"
  cat > "$HOME/thc-hydra/configure" <<'CONFIG'
#!/usr/bin/env bash
printf 'configure %s\n' "$*" >> "$BUILD_CALLS"
CONFIG
  chmod +x "$HOME/thc-hydra/configure"
}
make() { printf 'make %s\n' "$*" >> "$BUILD_CALLS"; }
hunt_install_capability() {
  printf '%s\n' "$1" >> "$CAPABILITY_CALLS"
  case "$1" in
    hydra)
      if [[ "$PACKAGE_MODE" == success ]]; then
        mkdir -p "$BIN"
        printf '#!/bin/sh\nexit 0\n' > "$BIN/hydra"
        chmod +x "$BIN/hydra"
        return 0
      fi
      return 1
      ;;
    hydra-build-deps) return 0 ;;
  esac
  return 1
}
FAILED=()
source "$SECTION"
RUN

home="$TMP/debian-native"; mkdir -p "$home" "$TMP/native-bin"
: > "$TMP/native-capabilities"; : > "$TMP/native-checkout"; : > "$TMP/native-build"
HOME="$home" HUNT_PLATFORM=debian PREFIX="$TMP/prefix" SECTION="$TMP/hydra.sh" BIN="$TMP/native-bin" PATH="$TMP/native-bin:$PATH" PACKAGE_MODE=success CAPABILITY_CALLS="$TMP/native-capabilities" CHECKOUT_CALLS="$TMP/native-checkout" BUILD_CALLS="$TMP/native-build" /bin/bash "$TMP/run-hydra.sh"
if [[ "$(cat "$TMP/native-capabilities")" == hydra ]] && [[ ! -s "$TMP/native-checkout" ]] && [[ ! -s "$TMP/native-build" ]]; then
  ok "Debian native Hydra package success skips source build"
else
  bad "Debian native Hydra package success did not skip source build"
fi

home="$TMP/debian-source"; mkdir -p "$home"
: > "$TMP/source-capabilities"; : > "$TMP/source-checkout"; : > "$TMP/source-build"
HOME="$home" HUNT_PLATFORM=debian PREFIX="$TMP/prefix-must-not-be-used" SECTION="$TMP/hydra.sh" BIN="$TMP/unused-bin" PATH="$PATH" PACKAGE_MODE=fail CAPABILITY_CALLS="$TMP/source-capabilities" CHECKOUT_CALLS="$TMP/source-checkout" BUILD_CALLS="$TMP/source-build" /bin/bash "$TMP/run-hydra.sh"
expected_caps=$'hydra\nhydra-build-deps'
if [[ "$(cat "$TMP/source-capabilities")" == "$expected_caps" ]] && grep -q '^configure $' "$TMP/source-build" && ! grep -q -- '--prefix' "$TMP/source-build" && grep -q '^make -j2$' "$TMP/source-build" && grep -q '^make install$' "$TMP/source-build"; then
  ok "Debian Hydra fallback uses build-deps capability and plain configure"
else
  bad "Debian Hydra source fallback commands/capabilities incorrect"
fi

echo "Linux Hydra setup tests: $pass passed, $fail failed"
[[ "$fail" -eq 0 ]]
