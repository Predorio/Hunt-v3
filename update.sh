#!/usr/bin/env bash
# update.sh — one-pass maintenance across every way a tool in this toolkit
# might have been installed: pkg/apt, your original ~/update.sh, Go
# binaries, nuclei templates, git-cloned repos (XSStrike, sqlmap, etc.),
# and the wpscan gem. Each section is independent and soft-fails -- one
# tool being missing or erroring doesn't stop the rest from running.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
HUNT_ROOT="$ROOT"
source "$ROOT/core/common.sh"
source "$ROOT/core/logging.sh"
source "$ROOT/core/platform.sh"
hunt_detect_platform

FAILED=()

run_section() {
  local name="$1"; shift
  hunt_info "== $name =="
  if "$@" 2>&1 | tee -a "$HUNT_LOG_FILE"; then
    hunt_log "$name: done"
  else
    hunt_warn "$name: reported a problem -- see above"
    FAILED+=("$name")
  fi
}

# Run Linux package managers with privilege only when needed. Termux
# never enters this helper and does not require or provide sudo.
hunt_update_privileged() {
  if (( EUID == 0 )); then
    "$@"
  else
    sudo "$@"
  fi
}

# --- 1. Base system (platform-specific package manager) ---
section_system() {
  case "${HUNT_PLATFORM:-unknown}" in
    termux)
      pkg update -y && pkg upgrade -y
      ;;
    debian)
      hunt_update_privileged apt-get update -y &&
        hunt_update_privileged apt-get upgrade -y
      ;;
    kali)
      hunt_update_privileged apt update -y &&
        hunt_update_privileged apt upgrade -y
      ;;
    fedora)
      hunt_update_privileged dnf upgrade --refresh -y
      ;;
    *)
      hunt_warn "Unsupported platform (${HUNT_PLATFORM:-unknown}); skipping base system upgrade."
      return 0
      ;;
  esac
}

# --- 2. Your original maintenance script, if you still keep one ---
section_original() {
  local original="${HUNT_ORIGINAL_UPDATE:-$HOME/update.sh}"
  if [ -f "$original" ]; then
    bash "$original"
  else
    echo "No original update script at $original (set HUNT_ORIGINAL_UPDATE if it's elsewhere) -- skipping."
  fi
}

# --- 3. Go-installed recon tools (subfinder, httpx, nuclei, katana, etc.) ---
section_go_tools() {
  if ! command -v go >/dev/null 2>&1; then
    echo "go not found -- skipping Go-tool reinstalls."
    return 0
  fi
  local tools=(
    "github.com/projectdiscovery/subfinder/v2/cmd/subfinder"
    "github.com/projectdiscovery/httpx/cmd/httpx"
    "github.com/projectdiscovery/nuclei/v3/cmd/nuclei"
    "github.com/projectdiscovery/katana/cmd/katana"
    "github.com/projectdiscovery/dnsx/cmd/dnsx"
    "github.com/tomnomnom/assetfinder"
    "github.com/lc/gau/v2/cmd/gau"
    "github.com/tomnomnom/gf"
    "github.com/tomnomnom/anew"
  )
  local ok=0 fail=0
  for t in "${tools[@]}"; do
    echo "go install -v $t@latest"
    if go install -v "${t}@latest" 2>&1; then
      ok=$((ok+1))
    else
      fail=$((fail+1))
      echo "  (failed -- you may not have this one installed; safe to ignore if so)"
    fi
  done
  echo "Go tools: $ok updated, $fail skipped/failed"
}

# --- 4. Nuclei templates (separate from the nuclei binary, goes stale fast) ---
section_nuclei_templates() {
  if command -v nuclei >/dev/null 2>&1; then
    nuclei -update-templates
  else
    echo "nuclei not found -- skipping template update."
  fi
}

# --- 5. git-cloned tools, from config/update-targets.txt ---
section_git_repos() {
  local list="$ROOT/config/update-targets.txt"
  if [ ! -f "$list" ]; then
    echo "No $list -- nothing to do."
    return 0
  fi
  local line dir
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%%#*}"
    line="$(printf '%s' "$line" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
    [ -z "$line" ] && continue
    dir="${line/#\~/$HOME}"
    if [ ! -d "$dir/.git" ]; then
      echo "Skipping $dir (not a git repo or doesn't exist)"
      continue
    fi
    echo "-- $dir --"
    (cd "$dir" && git pull) || { echo "  git pull failed in $dir"; continue; }
    if [ -f "$dir/requirements.txt" ] && command -v pip >/dev/null 2>&1; then
      pip install -r "$dir/requirements.txt" --upgrade --break-system-packages \
        || echo "  pip upgrade failed in $dir"
    fi
  done < "$list"
}

# --- 6. Ruby gem tools (wpscan) ---
section_gems() {
  if command -v gem >/dev/null 2>&1; then
    if gem list -i wpscan >/dev/null 2>&1; then
      gem update wpscan
    else
      echo "wpscan gem not installed -- skipping."
    fi
  else
    echo "gem not found -- skipping."
  fi
}


# --- 7. Caido CLI and Metasploit (native Linux or Termux Debian proot) ---
section_caido_metasploit() {
  local platform="${HUNT_PLATFORM:-unknown}"

  if [[ "$platform" == termux ]]; then
    if ! command -v proot-distro >/dev/null 2>&1; then
      echo "proot-distro not found -- skipping Caido/Metasploit proot updates."
      return 0
    fi
    if ! proot-distro login debian -- true 2>/dev/null; then
      echo "Debian proot is not installed -- skipping Caido/Metasploit updates."
      return 0
    fi

    local proot_update_script
    proot_update_script="$(cat <<'PROOT_UPDATE'
set -Eeuo pipefail
export DEBIAN_FRONTEND=noninteractive
CAIDO_FAILED=0
MSF_FAILED=0

if command -v caido-cli >/dev/null 2>&1; then
  CAIDO_HOME="/opt/caido"
  CAIDO_ARCHIVE="/tmp/caido.tar.gz"
  RELEASE="$(curl -fsSL https://caido.download/releases/latest)" || RELEASE=""
  if [ -n "$RELEASE" ]; then
    URL="$(printf "%s" "$RELEASE" | jq -r '.links[] | select(.kind=="cli" and .os=="linux" and .arch=="aarch64") | .link')" || URL=""
    if [ -n "$URL" ] && [ "$URL" != "null" ] \
      && mkdir -p "$CAIDO_HOME" \
      && curl -fL "$URL" -o "$CAIDO_ARCHIVE" \
      && tar -xzf "$CAIDO_ARCHIVE" -C "$CAIDO_HOME" \
      && [ -f "$CAIDO_HOME/caido-cli" ] \
      && chmod +x "$CAIDO_HOME/caido-cli" \
      && ln -sf "$CAIDO_HOME/caido-cli" /usr/local/bin/caido-cli; then
      echo "Caido CLI updated under $CAIDO_HOME."
    else
      echo "Caido CLI update failed." >&2
      CAIDO_FAILED=1
    fi
  else
    echo "Caido release metadata is empty or unavailable." >&2
    CAIDO_FAILED=1
  fi
else
  echo "Caido CLI not installed in Debian proot -- skipping."
fi

if command -v msfconsole >/dev/null 2>&1; then
  if ! apt-get update -y || ! apt-get install --only-upgrade -y metasploit-framework; then
    MSF_FAILED=1
  fi
else
  echo "Metasploit not installed in Debian proot -- skipping."
fi
if (( CAIDO_FAILED || MSF_FAILED )); then exit 1; fi
PROOT_UPDATE
)"
    proot-distro login debian -- bash -c "$proot_update_script"
    return
  fi

  case "$platform" in
    debian|kali|fedora) ;;
    *)
      echo "Unsupported platform ($platform) -- skipping Caido/Metasploit updates."
      return 0
      ;;
  esac

  local update_failed=0
  if command -v caido-cli >/dev/null 2>&1; then
    local caido_arch="" host_arch caido_home caido_bin caido_archive release url
    host_arch="$(uname -m)"
    case "$host_arch" in
      aarch64|arm64) caido_arch="aarch64" ;;
      x86_64|amd64) caido_arch="x86_64" ;;
      *) echo "Caido CLI is not available for host architecture $host_arch; skipping Caido." ;;
    esac

    if [ -n "$caido_arch" ]; then
      caido_home="$HOME/.local/caido"
      caido_bin="$HOME/.local/bin"
      caido_archive="\${TMPDIR:-/tmp}/caido-cli.tar.gz"
      release="$(curl -fsSL https://caido.download/releases/latest)" || release=""
      if [ -n "$release" ]; then
        url="$(printf "%s" "$release" | jq -r --arg arch "$caido_arch" '.links[] | select(.kind=="cli" and .os=="linux" and .arch==$arch) | .link')" || url=""
        if [ -n "$url" ] && [ "$url" != "null" ] \
          && mkdir -p "$caido_home" "$caido_bin" \
          && curl -fL "$url" -o "$caido_archive" \
          && tar -xzf "$caido_archive" -C "$caido_home" \
          && [ -f "$caido_home/caido-cli" ] \
          && chmod +x "$caido_home/caido-cli" \
          && ln -sf "$caido_home/caido-cli" "$caido_bin/caido-cli"; then
          grep -Fq "$caido_bin" "$HOME/.bashrc" 2>/dev/null \
            || printf 'export PATH="$PATH:%s"\n' "$caido_bin" >> "$HOME/.bashrc"
          export PATH="$PATH:$caido_bin"
          echo "Caido CLI updated under $caido_home."
        else
          echo "Caido CLI download, extraction, or update failed." >&2
          update_failed=1
        fi
      else
        echo "Caido release metadata is empty or unavailable." >&2
        update_failed=1
      fi
    fi
  else
    echo "Caido CLI not installed -- skipping."
  fi

  if command -v msfconsole >/dev/null 2>&1; then
    case "$platform" in
      debian)
        hunt_update_privileged apt-get update -y &&
          hunt_update_privileged apt-get install --only-upgrade -y metasploit-framework || update_failed=1
        ;;
      kali)
        hunt_update_privileged apt update -y &&
          hunt_update_privileged apt install --only-upgrade -y metasploit-framework || update_failed=1
        ;;
      fedora)
        hunt_update_privileged dnf upgrade --refresh -y metasploit-framework || update_failed=1
        ;;
    esac
  else
    echo "Metasploit not installed -- skipping."
  fi
  return "$update_failed"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  hunt_log_init "$ROOT/logs/update-$(date -u +%Y%m%dT%H%M%SZ).log"
  hunt_info "Detected platform: $HUNT_PLATFORM"
  run_section "Base system (platform package manager)" section_system
  run_section "Original update.sh"          section_original
  run_section "Go-installed recon tools"    section_go_tools
  run_section "Nuclei templates"            section_nuclei_templates
  run_section "Git-cloned tools (config/update-targets.txt)" section_git_repos
  run_section "Ruby gems (wpscan)"          section_gems
  run_section "Caido and Metasploit"         section_caido_metasploit

  echo
  if [ "${#FAILED[@]}" -eq 0 ]; then
    hunt_info "All sections completed without reported errors."
  else
    hunt_warn "Sections that reported a problem: ${FAILED[*]} -- see $HUNT_LOG_FILE"
  fi
  echo "Add more git-cloned tools to update next time: $ROOT/config/update-targets.txt"
fi
