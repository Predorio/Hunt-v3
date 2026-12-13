#!/usr/bin/env bash
# core/report.sh — evidence & reporting scaffold. Creates the structure;
# does NOT auto-mark anything "confirmed" -- a human reviews every finding.

# report_init <target_label> -- creates (idempotently) the report skeleton.
report_init() {
  local label="$1"
  hunt_validate_label "$label"
  local dir="$HUNT_ROOT/reports/$label"
  mkdir -p "$dir/screenshots"

  if [ ! -f "$dir/report.md" ]; then
    cat > "$dir/report.md" <<EOF
# Report — $label

Generated: $(date -u +%Y-%m-%dT%H:%M:%SZ) (UTC)

> Every finding below must be manually reviewed before it is reported.
> A scanner alert is not automatically a vulnerability.

## Scope

(paste the written scope you tested under)

## Summary

(fill in once testing is complete)

## Findings

See findings.csv for the structured list. Do not store passwords, raw
cookies, bearer tokens, private keys, or other secrets in this report or
in evidence/screenshots -- redact them before saving.
EOF
  fi

  if [ ! -f "$dir/findings.csv" ]; then
    cat > "$dir/findings.csv" <<'EOF'
finding_id,title,asset,severity,date_discovered_utc,affected_endpoint,evidence_ref,reproduction,impact,remediation,status
EOF
  fi

  if [ ! -f "$dir/evidence-index.csv" ]; then
    cat > "$dir/evidence-index.csv" <<'EOF'
evidence_ref,finding_id,file,tool,tool_version,command_category,run_id,exit_code,collected_at_utc,notes
EOF
  fi
  printf '%s' "$dir"
}

# report_add_finding <target_label> <finding_id> <title> <asset> <severity> <status>
# Appends a finding row with the fixed fields filled in and the free-text
# fields left for manual completion -- this never auto-marks a finding
# "confirmed".
report_add_finding() {
  local label="$1" fid="$2" title="$3" asset="$4" severity="$5" status="${6:-Open}"
  local dir
  dir="$(report_init "$label")"
  local now; now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  # Minimal CSV-escaping: wrap fields in quotes, double any embedded quotes.
  local esc_title esc_asset
  esc_title="$(printf '%s' "$title" | sed 's/"/""/g')"
  esc_asset="$(printf '%s' "$asset" | sed 's/"/""/g')"
  printf '%s,"%s","%s",%s,%s,,,,,,%s\n' "$fid" "$esc_title" "$esc_asset" "$severity" "$now" "$status" >> "$dir/findings.csv"
  hunt_log "finding recorded (needs manual review/completion): $fid ($label)"
}
