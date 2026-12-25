# HUNT V2 Linux support plan

**Scope:** planning only. This inventories the current main branch and proposes a shared setup path for Termux, Debian, Kali Linux, and Fedora. It does not authorize or include installer changes.

## 1. Current platform-specific inventory

The inventory covers setup.sh, hunt.sh, every core/*.sh, and every modules/*.sh present on main.

| File / area | Current Termux or Android assumption | Debian / Fedora equivalent or proposed handling |
|---|---|---|
| setup.sh interpreter | Shebang is the absolute Termux Bash path /data/data/com.termux/files/usr/bin/bash; it will not launch on a normal Linux host. | Use /usr/bin/env bash on all three platforms and require Bash before proceeding. |
| setup.sh wake lock | Calls termux-wake-lock and termux-wake-unlock (unlock is in an EXIT trap) to keep an Android device awake during long installs. | No direct Debian/Fedora equivalent is needed. Call only when the command exists; otherwise skip cleanly. |
| setup.sh package manager | Uses pkg update, pkg upgrade, and pkg install. The main package set includes Git, curl/wget, Go, Python, Node, Rust, Clang/build tools, tmux, Neovim, Nmap, jq, OpenSSH, Termux API, proot-distro, archive/network utilities, Android tools, Perl, age, fzf, Ruby, and sslscan. Hydra build dependencies are installed separately. | Debian: apt-get update/install. Fedora: dnf (dnf install; metadata refresh via dnf makecache or install's normal refresh). Use distro-specific package-name maps, not a literal shared package list. See section 2. |
| setup.sh Go environment | Appends GOPATH/PATH and a Debian-proot alias to ~/.bashrc; assumes Bash startup-file conventions and adds a proot-only alias on every platform. | GOPATH/PATH are portable. Configure the selected shell startup file only when appropriate, avoid duplicate entries, and create the deb alias only on Termux. Debian/Fedora can use the native shell directly. |
| setup.sh Python installs | Uses pip install --break-system-packages for Python tools and requirements files. This is a Termux workaround for PEP 668, not a suitable cross-distro default. | Use an isolated HUNT-managed virtual environment (or pipx for standalone CLI applications) on Debian and Fedora. Do not disable distro Python package protections. |
| setup.sh Hydra build | Installs zlib, libcrypt, and libiconv using pkg, then configures with --prefix="$PREFIX". $PREFIX is Termux's writable package prefix. | Debian: use a native system prefix (normally /usr/local for a source install) and development packages such as zlib1g-dev plus the available libcrypt development package. Fedora: zlib-devel and libxcrypt-devel; glibc supplies iconv. Never reference $PREFIX outside Termux. Prefer distro packages if available and verify build dependencies. |
| setup.sh hashcat comment | Says hashcat is skipped on Android without root/OpenCL and directs users to Debian proot. | Reassess by host capability, not OS name. Native Debian/Fedora can use supported CPU/GPU backends; report unsupported hardware/backend clearly. |
| setup.sh WhatWeb/Nikto/testssl PATH | Persists cloned tool directories by editing ~/.bashrc. Nikto wrapper is written to $PREFIX/bin/nikto and has a hard-coded Termux Bash shebang. | Use a platform-neutral user bin directory such as ~/.local/bin or a HUNT-managed tools directory added to PATH. Generate a portable /usr/bin/env bash wrapper; do not write into $PREFIX on Linux. |
| setup.sh Debian proot section | Installs/logs into Debian using proot-distro, then runs apt provisioning including Caido CLI and Metasploit. This is a Termux container workflow, not host setup. | On native Debian, provision the host and do not install another Debian container. On Fedora, do not run apt commands; Caido/Metasploit need a separate distro-neutral or Fedora-specific design. |
| update.sh (maintenance path) | Existing updater handles `pkg` and `apt` system upgrades but does not update Fedora packages. | Add platform detection shared with setup: Termux `pkg`, Debian/Kali `apt`, Fedora `dnf`; clearly distinguish system package updates from HUNT-managed tool updates. |
| setup.sh final diagnostics | Suggests pkg install, instructs source ~/.bashrc, and prints the deb alias and proot-specific instructions. | Print recovery commands using the selected package manager; describe shell startup changes only if made. Show proot/alias guidance only on Termux. |
| hunt.sh banner | Describes HUNT as “Termux + Debian proot”, labels external tools as Debian, and tells the operator to enter Debian with deb. The menu/runtime itself does not invoke Termux APIs or use Termux paths. | Make the banner platform-neutral. Show proot/deb guidance only on Termux; on Debian/Fedora say tools run on the host. |
| core/nuclei_picker.sh | Missing-fzf warning tells the user to run pkg install fzf. The picker itself uses portable Bash and standard utilities. | Keep picker behavior; make the hint platform-aware or generic. Debian package: fzf. Fedora package: fzf. |
| modules/recon.sh | Calls termux-wake-lock and termux-wake-unlock around recon execution. | Conditional no-op when commands are absent. No Linux daemon/service is required. |

### Files checked with no direct Termux-only code found

- Entry point: hunt.sh, apart from the banner described above.
- Core: core/common.sh, core/logging.sh, core/nuclei_picker.sh, core/recommend.sh, core/report.sh, core/runner.sh, core/safety.sh, core/scope.sh, and core/session.sh. The nuclei picker has the package-manager hint noted above; the others use ordinary Bash/Python/filesystem utilities.
- Modules: modules/amass.sh, modules/auth.sh, modules/brute.sh, modules/commix.sh, modules/corsy.sh, modules/crack.sh, modules/curl-tools.sh, modules/dalfox.sh, modules/fingerprint.sh, modules/naabu.sh, modules/recon.sh, modules/scan.sh, modules/sqlmap.sh, modules/sstimap.sh, modules/tls.sh, modules/wafw00f.sh, modules/wpscan.sh, and modules/xsstrike.sh. Recon has the wake-lock calls listed above. Remaining modules invoke standard CLI tools, Bash, Perl, Ruby, or Python and use workspace/$HOME paths rather than Termux-specific filesystem paths.

This inventories explicit platform coupling, not proof that every external scanner is validated on both distributions. Tool availability, upstream support, architecture, and optional runtime dependencies still need compatibility checks.

## 2. Package-name mapping

These are proposed host package equivalents for the current base/development dependencies. Availability can vary by supported release and enabled repositories. The installer should check availability and report optional omissions rather than abort an entire transaction.

| Capability / current Termux package | Debian (apt) | Fedora (dnf) | Notes |
|---|---|---|---|
| Git, curl, wget | git curl wget | git curl wget | Common baseline. |
| Go | golang-go | golang | Go-installed tools retain the existing go install method. |
| Python | python3 python3-pip python3-venv | python3 python3-pip | Use a venv for pip-installed tools on both. |
| Node.js | nodejs npm | nodejs npm | Add npm only where required. |
| Rust / Cargo | rustc cargo | rust cargo | Termux currently uses rust. |
| C/C++ build chain | build-essential clang make | gcc gcc-c++ clang make | For source builds and native Python dependencies. |
| Autotools / linker helpers | autoconf automake libtool pkg-config | autoconf automake libtool pkgconf-pkg-config | Fedora pkg-config provider is commonly pkgconf-pkg-config. |
| tmux, Neovim | tmux neovim | tmux neovim | Same names. |
| Nmap, jq | nmap jq | nmap jq | Same names. |
| OpenSSH | openssh-client (openssh-server only if wanted) | openssh-clients (openssh-server only if wanted) | Do not install/enable an SSH server without need. |
| DNS tools | dnsutils | bind-utils | Provides dig/nslookup. |
| Whois | whois | whois | Verify availability for target Fedora release. |
| OpenSSL CLI / development | openssl libssl-dev | openssl openssl-devel | CLI and headers are separate concerns. |
| FFI/XML/XSLT development | libffi-dev libxml2-dev libxslt1-dev | libffi-devel libxml2-devel libxslt-devel | Native dependencies. |
| Network utilities | net-tools | net-tools | Optional legacy utilities. |
| Perl | perl | perl | Nikto uses Perl. |
| age | age | age | Confirm availability in configured Fedora repositories. |
| fzf | fzf | fzf | Optional nuclei picker. |
| Ruby / WhatWeb | ruby | ruby | WhatWeb also needs Ruby gems/runtime dependencies. |
| sslscan | sslscan | sslscan | Optional TLS fallback; verify repository availability. |
| Hydra build libraries | zlib1g-dev plus available libcrypt headers; glibc supplies iconv | zlib-devel libxcrypt-devel; glibc supplies iconv | No separate standard libiconv package should be assumed. |
| Java runtime | default-jre-headless | java-latest-openjdk-headless (or supported release's OpenJDK headless package) | Optional, only for tools that require Java. |
| Firefox | firefox-esr where available, otherwise firefox | firefox | Optional browser dependency; package availability varies. |
| Process utilities | procps | procps-ng | Common process inspection commands. |
| Certificates / archives | ca-certificates unzip zip | ca-certificates unzip zip | Add tar where not already present. |
| Android platform tools | android-tools-adb (package name may vary) | android-tools | Optional only; not a core HUNT dependency. |
| Termux API / proot-distro | No equivalent package | No equivalent package | Android/Termux-specific; skip on native Linux. |
| libssh development headers (Hydra SSH module) | libssh (Termux package) | libssh-dev | libssh-devel | Include this dependency when building Hydra, or explicitly report that SSH protocol support is omitted. Verify package availability in the selected repositories. |

Additional HUNT tools are not all distro packages. Go-based scanners (subfinder, httpx, dnsx, katana, nuclei, ffuf, gau, waybackurls, assetfinder, anew, gf, unfurl, dalfox, naabu, amass) can retain the existing Go installation method if upstreams support the host architecture. Python tools (Arjun, sqlmap, hashid, XSStrike, SSTImap, wafw00f, Corsy dependencies) should use an isolated venv or pipx. Commix, WhatWeb, Nikto, and testssl.sh are cloned upstream tools; their runtime dependencies and launchers need distro-neutral paths. WPScan is a Ruby gem and needs a supported Ruby/gem installation strategy. Hydra and John source builds need per-distro development dependency checks. Hashcat should be optional and capability-detected, not categorically disabled on Linux.

### Kali Linux package considerations

Kali is a first-class supported platform, not merely an accidental Debian derivative. Detect it explicitly from `/etc/os-release` (normally `ID=kali`, with `ID_LIKE=debian`) before generic Debian matching, and set `HUNT_PLATFORM=kali`. Use `apt` for package operations, but keep a Kali-specific package map/override layer because Kali editions and metapackages may already provide tools such as nmap, hydra, sqlmap, nikto, amass, and john. Do not assume any particular tool is installed just because the host is Kali; detect it at runtime.

Kali's repositories may carry different versions or package names from plain Debian. In particular, availability of packages such as `sslscan` and `testssl.sh` can differ. During implementation, verify every package name and repository availability against each supported release and enabled repository; do not infer Kali availability from Debian mappings or vice versa.

## 3. Proposed OS detection and shared setup structure

1. Start with a portable Bash shebang, then read /etc/os-release when present.
2. Detect Termux first using TERMUX_VERSION and/or the canonical Termux prefix (for example, $PREFIX under /data/data/com.termux/files/usr). Do not treat the mere presence of $PREFIX as proof unless it matches the Termux environment.
3. For native Linux, detect `ID=kali` explicitly first (even though `ID_LIKE=debian`), then `ID=debian`, then `ID=fedora`. Reject unsupported distributions with a clear message before changing the system.
4. Set one platform variable such as HUNT_PLATFORM=termux|kali|debian|fedora and one package-manager abstraction. Keep workspace setup, tool checkout functions, Go tool list, and common configuration shared. Put only package names and platform-specific operations in small per-platform maps/functions.
5. Before attempting to install any tool or dependency on every platform, check availability with `command -v` (or an appropriate equivalent for non-command packages). If already present, print a consistent message such as `<tool> already installed, skipping`. This is a universal idempotency rule, not a Kali-only optimization; retain/standardize checks that already exist in the current script. For packages that provide several commands, check the actual executable(s) required by HUNT.
6. Group dependencies by purpose (base runtime, build dependencies, optional tools, browser/Java) and install them through one helper. This avoids three copies of setup and lets optional packages fail independently.
7. Keep checkout_tool and Go installation shared. Put Python tools in a dedicated venv on Debian/Fedora; activate it for installation and arrange its executable path without changing system Python.
8. Move PATH setup to a consistent user-local bin/tools directory and document shell integration. Avoid assuming every user runs Bash interactively or that ~/.bashrc is always sourced. Only create Termux's deb alias and proot shell setup on Termux.
9. Print diagnostics and manual recovery commands using the selected package manager. Detect optional tools with command -v and show which optional capabilities were skipped.

## 4. Termux-only features and clean skip behavior

- **proot-distro:** Termux's Android-side manager for user-space Linux distributions. It is not the native Debian/Fedora installation mechanism and has no direct equivalent needed here. Keep Debian-proot provisioning only when HUNT_PLATFORM=termux. On native Debian, run directly on the host; on Fedora, do not invoke apt-get or the Debian proot block.
- **termux-api, termux-wake-lock, termux-wake-unlock:** Android integration commands with no direct Linux counterpart required by HUNT. Make calls optional and skip them when absent. Do not install or emulate them on Debian/Fedora.
- **$PREFIX:** Termux package prefix. Replace shared-code use with a portable user-local tools/bin path or a platform-specific variable set only for Termux.
- **android-tools:** Android device debugging tools, not required for remote web reconnaissance. Treat as optional and install only when explicitly requested or on Termux if retained.
- **Android GPU/root assumptions:** Revisit hashcat comments and capability decisions against actual Linux hardware and available OpenCL/CUDA backends. Do not carry Android-specific limitations into Debian/Fedora defaults.

## 5. Suggested implementation sequence (after review)

1. Make setup entry and platform detection portable; add tests using mocked os-release/environment detection, including Kali precedence over `ID_LIKE=debian`.
2. Add package maps and a single package-install helper; verify Kali package names/repositories separately from Debian, and test command selection without invoking real package managers. Apply the command-exists-before-install rule consistently to all platforms and tool sources.
3. Isolate Python dependencies and make user-local tool paths portable.
4. Gate Termux API/proot behavior and clean up platform-specific banner/help text.
5. Extend update.sh to use the same platform detection and package-manager abstraction, including dnf for Fedora.
6. Add Debian, Kali, and Fedora CI jobs or disposable VM/container smoke tests. Verify core HUNT tests separately from optional scanner installation; unit-test jobs should not require the full scanner toolchain.

**Out of scope for this planning PR:** changes to setup.sh, hunt.sh, core/*.sh, modules/*.sh, runtime behavior, package installation, or scanner execution.
