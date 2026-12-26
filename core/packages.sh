#!/usr/bin/env bash
# Shared package maps. Source core/platform.sh before using this helper.
declare -Ag HUNT_PACKAGE_MAP=() HUNT_CHECK_COMMAND=()
_hunt_add_package() { HUNT_PACKAGE_MAP["$1|$2"]="$3"; HUNT_CHECK_COMMAND["$2"]="$4"; }
# capability: Termux | Debian/Kali apt | Fedora dnf | command check
while IFS='|' read -r cap t d f check; do
  [[ -n "$cap" ]] || continue
  [[ -n "$t" ]] && _hunt_add_package termux "$cap" "$t" "$check"
  [[ -n "$d" ]] && _hunt_add_package debian "$cap" "$d" "$check"
  [[ -n "$f" ]] && _hunt_add_package fedora "$cap" "$f" "$check"
done <<'HUNT_PACKAGE_ROWS'
git|git|git|git|git
curl|curl|curl|curl|curl
wget|wget|wget|wget|wget
go|golang|golang-go|golang|go
python|python|python3 python3-pip python3-venv|python3 python3-pip|python3
nodejs|nodejs|nodejs npm|nodejs npm|node
rust|rust|rustc cargo|rust cargo|rustc
build-tools|clang make|build-essential clang make|gcc gcc-c++ clang make|make
autotools|autoconf automake libtool pkg-config|autoconf automake libtool pkg-config|autoconf automake libtool pkgconf-pkg-config|autoreconf
tmux|tmux|tmux|tmux|tmux
neovim|neovim|neovim|neovim|nvim
nmap|nmap|nmap|nmap|nmap
jq|jq|jq|jq|jq
openssh-client|openssh|openssh-client|openssh-clients|ssh
dns-tools|dnsutils|dnsutils|bind-utils|dig
whois|whois|whois|whois|whois
openssl|openssl-tool|openssl libssl-dev|openssl openssl-devel|openssl
ffi-xml-dev|libffi libxml2 libxslt|libffi-dev libxml2-dev libxslt1-dev|libffi-devel libxml2-devel libxslt-devel|xml2-config
net-tools|net-tools|net-tools|net-tools|ifconfig
perl|perl|perl|perl|perl
age|age|age||age
fzf|fzf|fzf|fzf|fzf
ruby|ruby|ruby|ruby|ruby
sslscan|sslscan|sslscan||sslscan
hydra|hydra|hydra|hydra|hydra
hydra-build-deps|zlib libcrypt libiconv|zlib1g-dev|zlib-devel libxcrypt-devel|hydra
java|||java-latest-openjdk-headless|java
firefox||firefox-esr|firefox|firefox
procps|procps|procps|procps-ng|ps
certs-archives|ca-certificates unzip zip|ca-certificates unzip zip|ca-certificates unzip zip|unzip
android-tools|android-tools|android-tools-adb|android-tools|adb
HUNT_PACKAGE_ROWS

# Kali has an explicit apt map. Only package names listed as common/stable
# here are enabled; plan-flagged release-sensitive packages stay absent.
while IFS='|' read -r cap pkg check; do
  [[ -n "$cap" ]] && _hunt_add_package kali "$cap" "$pkg" "$check"
done <<'HUNT_KALI_ROWS'
git|git|git
curl|curl|curl
wget|wget|wget
go|golang-go|go
python|python3 python3-pip python3-venv|python3
nodejs|nodejs npm|node
rust|rustc cargo|rustc
build-tools|build-essential clang make|make
autotools|autoconf automake libtool pkg-config|autoreconf
tmux|tmux|tmux
neovim|neovim|nvim
nmap|nmap|nmap
jq|jq|jq
openssh-client|openssh-client|ssh
dns-tools|dnsutils|dig
whois|whois|whois
openssl|openssl libssl-dev|openssl
ffi-xml-dev|libffi-dev libxml2-dev libxslt1-dev|xml2-config
net-tools|net-tools|ifconfig
perl|perl|perl
age|age|age
fzf|fzf|fzf
ruby|ruby|ruby
hydra|hydra|hydra
hydra-build-deps|zlib1g-dev|hydra
java|default-jre-headless|java
procps|procps|ps
certs-archives|ca-certificates unzip zip|unzip
HUNT_KALI_ROWS

hunt_command_exists() { command -v "$1" >/dev/null 2>&1; }
hunt_package_install() {
  local manager="$1"; shift
  case "$manager" in
    pkg) pkg install -y "$@" ;;
    apt-get) apt-get install -y "$@" ;;
    apt) apt install -y "$@" ;;
    dnf) dnf install -y "$@" ;;
    *) printf 'Unsupported package manager: %s\n' "$manager" >&2; return 1 ;;
  esac
}
hunt_install_capability() {
  local capability="${1:-}" platform="${HUNT_PLATFORM:-unknown}"
  local manager="" list="" check="" key=""
  local -a packages=()
  [[ -n "$capability" ]] || { printf 'Capability name is required.\n' >&2; return 1; }
  case "$platform" in
    termux) manager=pkg ;;
    debian) manager=apt-get ;;
    kali) manager=apt ;;
    fedora) manager=dnf ;;
    *) printf 'Refusing to install %s: unsupported platform (%s).\n' "$capability" "$platform" >&2; return 1 ;;
  esac
  check="${HUNT_CHECK_COMMAND[$capability]-}"
  if [[ -n "$check" ]] && hunt_command_exists "$check"; then
    printf '%s already installed, skipping\n' "$capability"; return 0
  fi
  key="$platform|$capability"
  list="${HUNT_PACKAGE_MAP[$key]-}"
  [[ -n "$list" ]] || { printf 'No verified package mapping for capability %s on %s; skipping.\n' "$capability" "$platform" >&2; return 1; }
  read -r -a packages <<< "$list"
  printf 'Platform: %s\nPackage manager: %s\nPackage name(s): %s\n' "$platform" "$manager" "$list"
  printf 'Would run: %s install -y %s\n' "$manager" "$list"
  if [[ "${HUNT_INSTALL_EXECUTE:-0}" != 1 ]]; then
    printf 'Dry run only; set HUNT_INSTALL_EXECUTE=1 to enable installation.\n'; return 0
  fi
  hunt_package_install "$manager" "${packages[@]}"
}
