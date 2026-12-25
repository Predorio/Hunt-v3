#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
FAKEBIN="$(mktemp -d)"
SCOPE="$(mktemp)"
LABEL="amass-hosts-$$"
OUT="$(mktemp)"
cleanup() {
  rm -rf "$FAKEBIN" "$ROOT/targets/$LABEL" "$ROOT/runs/$LABEL"
  rm -f "$SCOPE" "$OUT"
}
trap cleanup EXIT
printf 'example.test\n*.example.test\n' > "$SCOPE"
cat > "$FAKEBIN/amass" <<'EOF'
#!/usr/bin/env bash
out=""
while [ "$#" -gt 0 ]; do
  [ "$1" = "-o" ] && out="$2"
  shift
done
cat > "$out" <<'DATA'
api.example.test (FQDN) --> 192.0.2.10 (IPAddress)
www.example.test (FQDN) --> mail.example.test (FQDN)
plain.example.test
outside.invalid (FQDN) --> 198.51.100.2 (IPAddress)
DATA
EOF
cat > "$FAKEBIN/anew" <<'EOF'
#!/usr/bin/env bash
file="$1"; touch "$file"
while IFS= read -r line; do
  grep -qxF "$line" "$file" 2>/dev/null || printf '%s\n' "$line" >> "$file"
done
EOF
chmod +x "$FAKEBIN"/*
printf 'n\n' | HUNT_SCOPE_FILE="$SCOPE" PATH="$FAKEBIN:$PATH" bash "$ROOT/modules/amass.sh" example.test "$LABEL" >"$OUT" 2>&1
SUBS="$ROOT/targets/$LABEL/recon/subs.txt"
[ -s "$SUBS" ]
grep -qx 'api.example.test' "$SUBS"
grep -qx 'www.example.test' "$SUBS"
grep -qx 'mail.example.test' "$SUBS"
grep -qx 'plain.example.test' "$SUBS"
! grep -Eq '(-->|IPAddress|outside\.invalid|example\.test \(FQDN\))' "$SUBS"
echo "Amass hostname-only merge tests passed"
