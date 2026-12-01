#!/usr/bin/env bash
set -euo pipefail

# Bootstrap script for setting up dotfiles on a new machine.
#
# Can be run via: curl -fsSL https://raw.githubusercontent.com/USER/dots/main/scripts/setup.sh | bash
# Or after cloning: ./scripts/setup.sh
#
# Privilege policy: commands run directly as root; otherwise sudo is used, then
# doas. With neither (and not root) the script aborts with a clear message.
#
# Output policy: the terminal carries only ==> status lines; package-manager,
# installer and git output is captured in a per-run audit log
# (~/.local/state/dots/setup-<timestamp>.log). A quiet-wrapped step that
# succeeds echoes only the warning/error lines of its output; one that fails
# prints the tail of its output.
#
# Secrets: asked once at startup (or --decrypt=yes|no|ask, DOTS_DECRYPT) and
# decrypted as the very last step, so a long install never stalls on a
# passphrase prompt halfway through.
#
# Alpine bootstrap (busybox-only base image): this script needs bash, git and
# curl up front, so on a bare Alpine box run the two-step bootstrap:
#     apk add bash git curl
#     ./scripts/setup.sh        # or: wget -qO- <setup.sh url> | bash
#
# Blessed targets: macOS 14+ (Homebrew on Apple Silicon, MacPorts on Intel),
# Debian bookworm & trixie, Alpine 3.22+ (including the WSL2 flavours),
# FreeBSD best effort.

REPO_URL="${DOTS_REPO_URL:-https://github.com/tharant/dots.git}"
DOTS_DIR="${DOTS_DIR:-$HOME/.dots}"
FORCE="${FORCE:-false}"
DECRYPT="${DOTS_DECRYPT:-ask}"   # yes | no | ask (resolved to yes/no at startup)

PLATFORM=""
DISTRO=""
ENV=""            # environment layer: "wsl" (distro layers live in DISTRO)
PKG_MGR=""
SUDO=""
DISTRO_LIKE=""    # os-release ID_LIKE (space-separated parent distro IDs)
APT_UPDATED=""
PORT_SYNCED=""
PACMAN_SYNCED=""
ZYPPER_REFRESHED=""
MACPORTS_PREFIX="/opt/local"
SUCCESS_MSG="Dotfiles deployed."
AUDIT_LOG=""

usage() {
    cat <<EOF
Usage: $(basename "$0") [--restow|--adopt|--unstow|--force|--verify [--quiet]] [--decrypt=yes|no|ask]
  (no args)   Full bootstrap: install deps, clone, stow, then decrypt secrets
  --restow    Re-stow all packages (use after git pull)
  --adopt     Adopt existing files into the repo (a single stow --adopt run)
  --unstow    Remove all symlinks managed by stow
  --force     Full bootstrap; force re-decrypt and re-stow (skip freshness checks)
  --verify    Run verification checks on current deployment
              (--quiet: print only verify.sh's summary line)
  --decrypt=yes|no|ask
              Bootstrap only: decrypt secrets as the last step (yes), skip
              them (no), or ask once at startup (ask, the default; with no
              terminal to ask on, decrypt only if ~/.age/keys.txt exists).
              Bare --decrypt means yes. Env: DOTS_DECRYPT.

Via curl, pass options after "bash -s --":
  curl -fsSL <setup.sh url> | bash -s -- --decrypt=no

Privileges: run as root, or with sudo/doas available.

macOS: an installed Homebrew or MacPorts is used as-is (both installed:
Homebrew on Apple Silicon, MacPorts on Intel). With neither, Apple Silicon
gets Homebrew and Intel gets MacPorts (Homebrew no longer supports Intel).
Force the choice with DOTS_MACOS_PKG_MGR=brew|port.

Alpine note: on a bare Alpine system the script needs bash, git and curl first:
  apk add bash git curl
EOF
    exit 0
}

# --- Helpers ---

info()  { echo -e "\033[1;34m==>\033[0m $*"; }
warn()  { echo -e "\033[1;33m==> WARNING:\033[0m $*"; }
error() { echo -e "\033[1;31m==> ERROR:\033[0m $*"; exit 1; }

# Track failures for non-fatal errors
FAILURES=()

report_failures() {
    if [[ ${#FAILURES[@]} -gt 0 ]]; then
        warn "The following steps had issues:"
        for f in "${FAILURES[@]}"; do
            warn "  - $f"
        done
        warn "Details (package-manager and installer output): $AUDIT_LOG"
        return 1
    fi
}

finish() {
    if report_failures; then
        info "Done! $SUCCESS_MSG"
        info "Log out and back in (or source ~/.bashrc) for changes to take effect."
    else
        return 1
    fi
}

command_exists() { command -v "$1" &>/dev/null; }

download() {
    # download <url> <output-file> — curl first, busybox wget as fallback
    if command_exists curl; then
        curl -fsSL "$1" -o "$2"
    elif command_exists wget; then
        wget -qO "$2" "$1"
    else
        warn "Neither curl nor wget is available — cannot download $1"
        return 1
    fi
}

# --- Environment, privilege, tty ---

detect_platform() {
    case "$(uname -s)" in
        Darwin) echo "macos" ;;
        Linux)  echo "linux" ;;
        *BSD)   echo "bsd" ;;
        *)      error "Unsupported platform: $(uname -s)" ;;
    esac
}

detect_env() {
    PLATFORM="$(detect_platform)"
    info "Detected platform: $PLATFORM"

    # Package managers and admin tools live in the sbin dirs, which are not on
    # a non-root PATH everywhere: Alpine's /etc/profile adds them, but
    # sshd/su/cron environments (ssh host 'curl … | bash') get /usr/bin:/bin
    # only, where /sbin/apk is invisible. Add them for this run.
    if [[ "$PLATFORM" != "macos" ]]; then
        local d
        for d in /sbin /usr/sbin /usr/local/sbin; do
            case ":$PATH:" in
                *":$d:"*) ;;
                *) [[ -d "$d" ]] && PATH="$PATH:$d" ;;
            esac
        done
        export PATH
    fi

    # Distro (only meaningful on Linux). Read in a subshell so os-release's
    # NAME/VERSION/ID/... do not leak into this script's namespace.
    if [[ -r /etc/os-release ]]; then
        # shellcheck source=/dev/null
        DISTRO="$(. /etc/os-release && echo "${ID:-}")"
        # shellcheck source=/dev/null
        DISTRO_LIKE="$(. /etc/os-release && echo "${ID_LIKE:-}")"
    fi
    if [[ "$PLATFORM" == "linux" && -n "$DISTRO" ]]; then
        info "Detected distro: $DISTRO${DISTRO_LIKE:+ (like: $DISTRO_LIKE)}"
    fi

    # WSL: either the distro name env var is set or the kernel says Microsoft
    if [[ -n "${WSL_DISTRO_NAME:-}" ]] || grep -qi microsoft /proc/version 2>/dev/null; then
        ENV="wsl"
        info "Detected environment: WSL"
    fi

    # Informational only: OrbStack on macOS exposes a WSL-like layer
    case "$(uname -r)" in
        *orbstack*|*OrbStack*) info "Detected environment: OrbStack" ;;
    esac
}

detect_privilege() {
    if [[ $EUID -eq 0 ]]; then
        SUDO=""
        info "Running as root — no privilege escalation needed"
    elif command_exists sudo; then
        SUDO="sudo"
    elif command_exists doas; then
        SUDO="doas"
    else
        SUDO=""
        warn "Not root and neither sudo nor doas is installed — steps needing"
        warn "root will abort until you install one or run as root."
    fi
}

require_priv() {
    if [[ $EUID -ne 0 && -z "$SUDO" ]]; then
        error "Root privileges are required but neither sudo nor doas is available. Install one (apk/apt/dnf/pacman install sudo) or run as root."
    fi
}

run_priv() {
    # Same as "$SUDO $@" unless already root, where the prefix is empty
    if [[ $EUID -eq 0 ]]; then
        "$@"
    else
        "$SUDO" "$@"
    fi
}

init_audit_log() {
    # Per-run audit log under ~/.local/state/dots/: every quiet-wrapped
    # sub-step (package managers, installers, git) writes its output here so
    # the terminal carries only the ==> status lines. Kept across runs for
    # post-hoc inspection.
    local dir="$HOME/.local/state/dots"
    mkdir -p "$dir"
    AUDIT_LOG="$dir/setup-$(date +%Y%m%d%H%M%S).log"
    : > "$AUDIT_LOG"
    info "Audit log: $AUDIT_LOG"
}

quiet() {
    # quiet <cmd...> — run a verbose sub-step with stdout/stderr captured in
    # the audit log (written live, so it can be tailed). Only this step's
    # slice of the log (from byte offset $start) is inspected afterwards: on
    # success its warning/error lines are echoed (step_warnings), on failure
    # its last 20 lines. The caller reports/records the failure (FAILURES or
    # error()) exactly as before. `|| rc=$?` (not a plain call followed by
    # rc=$?) both captures the real exit code and keeps errexit from firing
    # inside this function, whatever context the caller used.
    local rc=0 start
    start=$(( $(wc -c <"$AUDIT_LOG") + 1 ))
    "$@" >>"$AUDIT_LOG" 2>&1 || rc=$?
    if [[ $rc -ne 0 ]]; then
        warn "Step failed (exit $rc) — last 20 lines (full log: $AUDIT_LOG):"
        tail -c +"$start" "$AUDIT_LOG" | tail -20 >&2
    else
        tail -c +"$start" "$AUDIT_LOG" | step_warnings
    fi
    return $rc
}

step_warnings() {
    # Echo (deduplicated, at most 10) the lines of a successful step's output
    # that a package manager or installer flagged: apt's W:/E:, apk's
    # WARNING:/ERROR:, brew/port/dnf/pacman's Warning:/Error: (any case).
    # Anchored at line start, so compiler diagnostics (file.c:1: warning:)
    # and words inside ordinary progress lines do not match.
    local line
    tr -d '\r' |
        grep -iE '^[[:space:]]*(warning|error|w|e)[[:space:]]*:' |
        awk '!seen[$0]++' | head -10 |
        while IFS= read -r line; do
            echo -e "    \033[1;33m!\033[0m $line" >&2
        done || true   # grep finds nothing on a clean step: not an error (pipefail)
}

reattach_tty() {
    # `curl ... | bash` leaves stdin on the pipe; age's passphrase prompt (and
    # chsh) need a real TTY, so reattach to /dev/tty when stdin is not one.
    # Guard with a test open too: /dev/tty exists but opening it fails (ENXIO)
    # when there is no controlling terminal at all (CI, non-interactive jobs).
    if [[ ! -t 0 ]]; then
        if { : </dev/tty; } 2>/dev/null; then
            exec 0</dev/tty
        fi
    fi
}

# --- Package installation ---

distro_is() {
    # distro_is <id>... — true when ID or any ID_LIKE entry matches one of them
    local want id
    for want in "$@"; do
        for id in $DISTRO $DISTRO_LIKE; do
            [[ "$id" == "$want" ]] && return 0
        done
    done
    return 1
}

detect_pkg_mgr() {
    if [[ -n "$PKG_MGR" ]]; then
        return 0
    fi
    if [[ "$PLATFORM" == "macos" ]]; then
        macos_select_pkg_mgr
        return 0
    fi
    # The system package manager wins; Homebrew (Linuxbrew) is only a last
    # resort, so a Linux box with brew on PATH still gets apt/dnf/... for
    # the core set (matching the packages(1) shim's resolution order).
    local m
    for m in apt-get dnf zypper pacman apk pkg brew; do
        if command_exists "$m"; then
            PKG_MGR="$m"
            info "Detected package manager: $PKG_MGR"
            return 0
        fi
    done
    error "No supported package manager found (apt-get, dnf, zypper, pacman, apk, pkg, brew). Install dependencies manually."
}

pkg_install() {
    # pkg_install pkg... — install packages with the detected package manager
    if [[ $# -eq 0 ]]; then
        return 0
    fi
    detect_pkg_mgr

    # apt needs its lists refreshed once, before the first install
    if [[ "$PKG_MGR" == "apt-get" && "$APT_UPDATED" != "true" ]]; then
        info "Updating apt package lists..."
        quiet run_priv apt-get update
        APT_UPDATED=true
    fi

    # pacman: sync the databases once. A bare -Sy followed by -S is a
    # partial upgrade (unsupported on Arch), so do the full -Syu.
    if [[ "$PKG_MGR" == "pacman" && "$PACMAN_SYNCED" != "true" ]]; then
        info "Syncing pacman databases and upgrading (pacman -Syu)..."
        quiet run_priv pacman -Syu --noconfirm || warn "pacman -Syu failed — installing from the current databases"
        PACMAN_SYNCED=true
    fi

    # zypper: refresh repository metadata once
    if [[ "$PKG_MGR" == "zypper" && "$ZYPPER_REFRESHED" != "true" ]]; then
        info "Refreshing zypper repositories..."
        quiet run_priv zypper --non-interactive --gpg-auto-import-keys refresh || warn "zypper refresh failed — installing from cached metadata"
        ZYPPER_REFRESHED=true
    fi

    # MacPorts likewise syncs its ports tree once per run
    if [[ "$PKG_MGR" == "port" && "$PORT_SYNCED" != "true" ]]; then
        info "Syncing the MacPorts ports tree (port selfupdate)..."
        quiet run_priv port -N selfupdate || warn "port selfupdate failed — installing from the existing ports tree"
        PORT_SYNCED=true
    fi

    case "$PKG_MGR" in
        brew)    quiet brew install "$@" ;;                # brew must not run as root
        port)    quiet run_priv port -N install "$@" ;;    # port must run as root
        apt-get) quiet run_priv env DEBIAN_FRONTEND=noninteractive apt-get install -y "$@" ;;
        dnf)     quiet run_priv dnf install -y "$@" ;;
        zypper)  quiet run_priv zypper --non-interactive install --no-recommends "$@" ;;
        pacman)  quiet run_priv pacman -S --needed --noconfirm "$@" ;;
        apk)     quiet run_priv apk add "$@" ;;
        pkg)     quiet run_priv pkg install -y "$@" ;;
        *)       error "Unsupported package manager: $PKG_MGR" ;;
    esac
}

# Install a set of packages; on a batch failure retry one by one, so a single
# missing or renamed package does not take the whole set down with it.
pkg_install_set() {
    if pkg_install "$@"; then
        return 0
    fi
    warn "Batch install failed — retrying packages individually"
    local p
    for p in "$@"; do
        pkg_install "$p" || FAILURES+=("install: $p")
    done
    return 0
}

ensure_tool() {
    # ensure_tool <command> [package] — install a package only if its binary is missing
    local cmd="$1"
    local pkg="${2:-$1}"
    if command_exists "$cmd"; then
        info "$cmd already installed"
        return 0
    fi
    info "Installing $pkg..."
    pkg_install "$pkg"
}

# --- Static binary fallbacks ---

install_age_binary() {
    # Upstream static age release, for when no package is available
    local version="v1.3.1"
    local os="" arch="" url tmp

    case "$PLATFORM" in
        linux) os="linux" ;;
        macos) os="darwin" ;;
        bsd)   os="freebsd" ;;
        *)     warn "No prebuilt age release for platform '$PLATFORM'"; return 1 ;;
    esac
    case "$(uname -m)" in
        x86_64|amd64)        arch="amd64" ;;
        aarch64|arm64|armv8) arch="arm64" ;;
        *)                   warn "No prebuilt age release for architecture '$(uname -m)'"; return 1 ;;
    esac

    url="https://github.com/FiloSottile/age/releases/download/$version/age-$version-$os-$arch.tar.gz"
    info "Installing age from static release: $url"
    tmp="$(mktemp -d)"
    if ! download "$url" "$tmp/age.tar.gz"; then
        rm -rf "$tmp"
        return 1
    fi
    if ! tar -xzf "$tmp/age.tar.gz" -C "$tmp"; then
        warn "Could not extract the age release tarball"
        rm -rf "$tmp"
        return 1
    fi
    mkdir -p "$HOME/.local/bin"
    install -m 0755 "$tmp/age/age" "$HOME/.local/bin/age"
    install -m 0755 "$tmp/age/age-keygen" "$HOME/.local/bin/age-keygen"
    rm -rf "$tmp"
    case ":$PATH:" in
        *":$HOME/.local/bin:"*) ;;
        *) export PATH="$HOME/.local/bin:$PATH" ;;   # rest of this run; .bashrc adds it for shells
    esac
    info "Installed age to $HOME/.local/bin"
}

install_direnv() {
    # Upstream static direnv release, for when no package is available.
    # Unlike age this is a hard requirement — the direnv stow package is
    # useless without its hook binary — so post_install_checks aborts the
    # run when neither a package nor this fallback produces a binary.
    local version="v2.37.1"
    local os="" arch="" url tmp

    case "$PLATFORM" in
        linux) os="linux" ;;
        macos) os="darwin" ;;
        bsd)   os="freebsd" ;;
        *)     warn "No prebuilt direnv release for platform '$PLATFORM'"; return 1 ;;
    esac
    case "$(uname -m)" in
        x86_64|amd64)        arch="amd64" ;;
        aarch64|arm64|armv8) arch="arm64" ;;
        *)                   warn "No prebuilt direnv release for architecture '$(uname -m)'"; return 1 ;;
    esac

    # The release asset is a single binary, not a tarball
    url="https://github.com/direnv/direnv/releases/download/$version/direnv.$os-$arch"
    info "Installing direnv from static release: $url"
    tmp="$(mktemp -d)"
    if ! download "$url" "$tmp/direnv"; then
        rm -rf "$tmp"
        return 1
    fi
    mkdir -p "$HOME/.local/bin"
    install -m 0755 "$tmp/direnv" "$HOME/.local/bin/direnv"
    rm -rf "$tmp"
    case ":$PATH:" in
        *":$HOME/.local/bin:"*) ;;
        *) export PATH="$HOME/.local/bin:$PATH" ;;   # rest of this run; .bashrc adds it for shells
    esac
    info "Installed direnv to $HOME/.local/bin"
}

install_just_binary() {
    # just is not packaged for Debian bookworm — use the upstream musl binary
    local version="1.58.0"
    local arch="" target url tmp

    case "$(uname -m)" in
        x86_64)  arch="x86_64" ;;
        aarch64) arch="aarch64" ;;
        *)       warn "No prebuilt just release for architecture '$(uname -m)'"; return 1 ;;
    esac
    target="${arch}-unknown-linux-musl"
    url="https://github.com/casey/just/releases/download/$version/just-$version-$target.tar.gz"

    info "Installing just from static release: $url"
    tmp="$(mktemp -d)"
    if ! download "$url" "$tmp/just.tar.gz"; then
        rm -rf "$tmp"
        return 1
    fi
    if ! tar -xzf "$tmp/just.tar.gz" -C "$tmp"; then
        warn "Could not extract the just release tarball"
        rm -rf "$tmp"
        return 1
    fi
    run_priv install -m 0755 "$tmp/just" /usr/local/bin/just
    rm -rf "$tmp"
    info "Installed just to /usr/local/bin"
}

install_shellcheck_binary() {
    # ShellCheck is not packaged everywhere (openSUSE Leap 16) — use the
    # upstream static binary (the .tar.gz asset: no xz dependency)
    local version="v0.11.0"
    local arch="" url tmp

    case "$(uname -m)" in
        x86_64)        arch="x86_64" ;;
        aarch64|arm64) arch="aarch64" ;;
        *)             warn "No prebuilt shellcheck release for architecture '$(uname -m)'"; return 1 ;;
    esac
    url="https://github.com/koalaman/shellcheck/releases/download/$version/shellcheck-$version.linux.$arch.tar.gz"

    info "Installing shellcheck from static release: $url"
    tmp="$(mktemp -d)"
    if ! download "$url" "$tmp/shellcheck.tar.gz"; then
        rm -rf "$tmp"
        return 1
    fi
    if ! tar -xzf "$tmp/shellcheck.tar.gz" -C "$tmp"; then
        warn "Could not extract the shellcheck release tarball"
        rm -rf "$tmp"
        return 1
    fi
    run_priv install -m 0755 "$tmp/shellcheck-$version/shellcheck" /usr/local/bin/shellcheck
    rm -rf "$tmp"
    info "Installed shellcheck to /usr/local/bin"
}

prune_resolved_failures() {
    # Drop "install: <tool>" entries for tools that are on PATH by now: a
    # package that failed its individual retry but was then covered by a
    # static fallback (just/direnv on EL, shellcheck on Leap) is not a
    # failure, and must not flip the exit status. Bash 3.2: rebuild the array.
    local kept=() f tool
    [[ ${#FAILURES[@]} -eq 0 ]] && return 0
    for f in "${FAILURES[@]}"; do
        case "$f" in
            "install: "*)
                tool="${f#install: }"
                if [[ "$tool" != *" "* ]] && command_exists "$tool"; then
                    continue
                fi
                ;;
        esac
        kept+=("$f")
    done
    FAILURES=()
    [[ ${#kept[@]} -eq 0 ]] || FAILURES=("${kept[@]}")
}

install_node_tarball() {
    # Node.js 22 from the official dist tarball (bookworm tops out at Node 18)
    local version="v22.23.2"
    local arch="" tarball url tmp

    case "$(uname -m)" in
        x86_64)        arch="x64" ;;
        aarch64|arm64) arch="arm64" ;;
        *)             warn "No Node.js tarball for architecture '$(uname -m)'"; return 1 ;;
    esac
    tarball="node-$version-linux-$arch.tar.xz"
    url="https://nodejs.org/dist/$version/$tarball"

    info "Installing Node.js $version from the official tarball: $url"
    tmp="$(mktemp -d)"
    if ! download "$url" "$tmp/$tarball"; then
        rm -rf "$tmp"
        return 1
    fi
    # tar -C fails into a nonexistent directory — create it first (pristine
    # Debian machines have no /usr/local/lib/nodejs)
    if ! run_priv mkdir -p /usr/local/lib/nodejs; then
        warn "Could not create /usr/local/lib/nodejs"
        rm -rf "$tmp"
        return 1
    fi
    if ! run_priv tar -xJf "$tmp/$tarball" -C /usr/local/lib/nodejs; then
        warn "Could not extract the Node.js tarball"
        rm -rf "$tmp"
        return 1
    fi
    rm -rf "$tmp"
    local b
    for b in node npm npx; do
        run_priv ln -sfn "/usr/local/lib/nodejs/node-$version-linux-$arch/bin/$b" "/usr/local/bin/$b"
    done
    info "Installed Node.js to /usr/local/lib/nodejs (symlinks in /usr/local/bin)"
}

# --- Per-platform core installs ---

# macOS package managers: Homebrew (Apple Silicon) and MacPorts (Intel).
# Homebrew dropped Intel (x86_64) macOS support, so a pristine Intel Mac is
# bootstrapped with MacPorts and a pristine Apple Silicon Mac with Homebrew.
# An already-installed manager always wins over a fresh install; with both
# present the architecture's native choice wins. DOTS_MACOS_PKG_MGR=brew|port
# forces the choice (installing Homebrew on Intel is still refused).

macos_is_apple_silicon() {
    # Hardware check, not uname -m: a Rosetta-translated shell reports x86_64
    [[ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" == "1" ]]
}

macos_path_add() {
    # macos_path_add <dir> — prepend <dir> to PATH for the rest of this run
    case ":$PATH:" in
        *":$1:"*) ;;
        *) export PATH="$1:$PATH" ;;
    esac
}

macos_brew_bin() {
    # Path of an installed brew (PATH first, then the two standard prefixes)
    local b
    if b="$(command -v brew 2>/dev/null)"; then
        echo "$b"
        return 0
    fi
    for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
        if [[ -x "$b" ]]; then
            echo "$b"
            return 0
        fi
    done
    return 1
}

macos_port_bin() {
    # Path of an installed MacPorts port(1)
    local p
    if p="$(command -v port 2>/dev/null)"; then
        echo "$p"
        return 0
    fi
    if [[ -x "$MACPORTS_PREFIX/bin/port" ]]; then
        echo "$MACPORTS_PREFIX/bin/port"
        return 0
    fi
    return 1
}

macos_select_pkg_mgr() {
    # Sets PKG_MGR to brew or port, bootstrapping the manager when needed
    local want="${DOTS_MACOS_PKG_MGR:-}" have_brew=false have_port=false
    macos_brew_bin >/dev/null && have_brew=true
    macos_port_bin >/dev/null && have_port=true

    case "$want" in
        ""|brew|port) ;;
        *) error "DOTS_MACOS_PKG_MGR must be 'brew' or 'port' (got: $want)" ;;
    esac

    if [[ -z "$want" ]]; then
        if [[ "$have_brew" == "true" && "$have_port" == "true" ]]; then
            if macos_is_apple_silicon; then want="brew"; else want="port"; fi
            info "Both Homebrew and MacPorts are installed — using $want (set DOTS_MACOS_PKG_MGR to override)"
        elif [[ "$have_brew" == "true" ]]; then
            want="brew"
            if ! macos_is_apple_silicon; then
                warn "Homebrew no longer supports Intel Macs — this install keeps working"
                warn "for now, but consider MacPorts (https://www.macports.org)."
            fi
        elif [[ "$have_port" == "true" ]]; then
            want="port"
        elif macos_is_apple_silicon; then
            want="brew"
        else
            want="port"
        fi
    fi

    if [[ "$want" == "brew" && "$have_brew" != "true" ]] && ! macos_is_apple_silicon; then
        error "Homebrew no longer supports Intel Macs — refusing to install it. Unset DOTS_MACOS_PKG_MGR to bootstrap MacPorts instead."
    fi

    PKG_MGR="$want"
    case "$PKG_MGR" in
        brew)
            # Privacy: keep Homebrew from calling home, both for the bootstrap
            # run itself and for every install it performs. The same exports
            # live in the macos platform layer for interactive shells.
            export HOMEBREW_NO_ANALYTICS=1
            export HOMEBREW_NO_ENV_HINTS=1
            install_homebrew
            ;;
        port)
            install_macports
            ;;
    esac
    info "Detected package manager: $PKG_MGR"
}

install_homebrew() {
    # A pristine Apple Silicon Mac has no supported package manager, so
    # bootstrap Homebrew itself via the official installer. The installer
    # must run as the user (it invokes sudo itself for the prefix directory);
    # NONINTERACTIVE=1 skips the "press RETURN" pause so curl | bash works.
    local brew_bin
    if brew_bin="$(macos_brew_bin)"; then
        # Installed but maybe not on PATH yet (fresh curl | bash shell)
        macos_path_add "$(dirname "$brew_bin")"
        return 0
    fi
    if [[ $EUID -eq 0 ]]; then
        error "Homebrew cannot be installed as root. Log in as an admin user and re-run."
    fi
    info "Homebrew not found — installing (official installer, non-interactive)..."
    if ! quiet env NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL \
        https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"; then
        error "Homebrew installation failed — install it from https://brew.sh and re-run."
    fi
    # Put brew on PATH for the rest of this run; the shellenv itself lands in
    # the shell via the macos platform layer on the next login.
    macos_path_add /opt/homebrew/bin
    if ! command_exists brew; then
        error "Homebrew installed but brew is still not on PATH (/opt/homebrew/bin)."
    fi
    info "Homebrew installed at $(command -v brew)"
}

macos_ensure_clt() {
    # MacPorts needs the Xcode Command Line Tools (compilers, SDK). Install
    # them headless via softwareupdate (the trick the Homebrew installer
    # uses); fall back to the GUI prompt and stop when that is not possible.
    if xcode-select -p >/dev/null 2>&1; then
        return 0
    fi
    info "Xcode Command Line Tools not found — installing via softwareupdate..."
    local marker="/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress" label
    touch "$marker"
    label="$(softwareupdate -l 2>/dev/null |
        sed -n 's/^[[:space:]]*\* Label: \(Command Line Tools.*\)$/\1/p' |
        sort -V | tail -1 || true)"
    if [[ -n "$label" ]]; then
        quiet run_priv softwareupdate -i "$label" || true
    fi
    rm -f "$marker"
    if ! xcode-select -p >/dev/null 2>&1; then
        xcode-select --install >/dev/null 2>&1 || true
        error "Xcode Command Line Tools are required for MacPorts. Finish the installer dialog, then re-run."
    fi
}

install_macports() {
    # A pristine Intel Mac gets MacPorts: the latest release's signed .pkg
    # for this macOS major version, from the macports-base GitHub releases.
    local port_bin major tmp url signer
    if port_bin="$(macos_port_bin)"; then
        macos_path_add "$MACPORTS_PREFIX/sbin"
        macos_path_add "$(dirname "$port_bin")"
        return 0
    fi
    macos_ensure_clt

    major="$(sw_vers -productVersion | cut -d. -f1)"
    info "MacPorts not found — installing the latest release for macOS $major..."
    tmp="$(mktemp -d)"
    if ! download https://api.github.com/repos/macports/macports-base/releases/latest "$tmp/release.json"; then
        rm -rf "$tmp"
        error "Could not query the MacPorts releases — install it from https://www.macports.org/install.php and re-run."
    fi
    # Asset names look like MacPorts-2.12.7-15-Sequoia.pkg (".pkg.asc" excluded)
    url="$(grep -oE '"browser_download_url": *"[^"]*/MacPorts-[0-9.]+-'"$major"'-[A-Za-z]+\.pkg"' "$tmp/release.json" |
        head -1 | sed -E 's/.*"(https[^"]*)"$/\1/' || true)"
    if [[ -z "$url" ]]; then
        rm -rf "$tmp"
        error "No MacPorts installer for macOS $major in the latest release — install it from https://www.macports.org/install.php and re-run."
    fi
    info "Downloading $(basename "$url")..."
    if ! download "$url" "$tmp/MacPorts.pkg"; then
        rm -rf "$tmp"
        error "MacPorts download failed ($url)."
    fi
    # Refuse anything not signed with an Apple-issued Developer ID certificate
    if ! pkgutil --check-signature "$tmp/MacPorts.pkg" >"$tmp/signature" 2>&1 ||
       ! grep -q 'signed by a developer certificate issued by Apple' "$tmp/signature"; then
        cat "$tmp/signature" >>"$AUDIT_LOG"
        rm -rf "$tmp"
        error "The MacPorts installer failed its signature check — not installing it."
    fi
    signer="$(grep -m1 -oE 'Developer ID Installer: [^(]*' "$tmp/signature" || true)"
    info "Installer signature OK${signer:+ ($signer)}"
    if ! quiet run_priv installer -pkg "$tmp/MacPorts.pkg" -target /; then
        rm -rf "$tmp"
        error "MacPorts installation failed — install it from https://www.macports.org/install.php and re-run."
    fi
    rm -rf "$tmp"
    # PATH for the rest of this run; interactive shells get it from the
    # macos platform layer.
    macos_path_add "$MACPORTS_PREFIX/sbin"
    macos_path_add "$MACPORTS_PREFIX/bin"
    if ! command_exists port; then
        error "MacPorts installed but port is still not on PATH ($MACPORTS_PREFIX/bin)."
    fi
    info "MacPorts installed at $(command -v port)"
}

macos_default_shell() {
    # Hand the login shell over to the package manager's bash; idempotent and non-fatal
    local brew_bin bash_path
    case "$PKG_MGR" in
        port)
            bash_path="$MACPORTS_PREFIX/bin/bash"
            ;;
        *)
            if brew_bin="$(macos_brew_bin)"; then
                bash_path="$(dirname "$brew_bin")/bash"    # /opt/homebrew/bin/brew -> /opt/homebrew/bin/bash
            else
                bash_path="/opt/homebrew/bin/bash"
            fi
            ;;
    esac
    if [[ ! -x "$bash_path" ]]; then
        warn "$PKG_MGR bash not found at $bash_path — keeping the current login shell"
        return 0
    fi

    if ! grep -qxF "$bash_path" /etc/shells 2>/dev/null; then
        info "Adding $bash_path to /etc/shells"
        echo "$bash_path" | run_priv tee -a /etc/shells >/dev/null \
            || { warn "Could not write $bash_path to /etc/shells"; FAILURES+=("macos: /etc/shells"); }
    fi

    if [[ "${SHELL:-}" == "$bash_path" ]]; then
        info "Default login shell is already $bash_path"
    else
        info "Setting default login shell to $bash_path (may prompt for your password)"
        if ! chsh -s "$bash_path"; then
            warn "Could not change the default shell — run manually: chsh -s $bash_path"
            FAILURES+=("macos: chsh")
        fi
    fi
}

alpine_prepare() {
    # age, stow, just, shellcheck and direnv all live in the community repository
    if [[ ! -f /etc/apk/repositories ]]; then
        warn "/etc/apk/repositories not found — cannot check for the community repo"
        FAILURES+=("alpine: repositories file missing")
        return 0
    fi
    if ! grep -qE '^[^#].*/community' /etc/apk/repositories; then
        local main_line
        main_line="$(grep -m1 -E '^[^#].*/main' /etc/apk/repositories || true)"
        if [[ -z "$main_line" ]]; then
            warn "Could not determine the Alpine mirror from /etc/apk/repositories"
            warn "Add the matching community repository manually, then re-run."
            FAILURES+=("alpine: community repository")
            return 0
        fi
        warn "Alpine 'community' repository is not enabled — appending it"
        echo "${main_line%/main}/community" | run_priv tee -a /etc/apk/repositories >/dev/null
    fi
    info "Refreshing apk indexes..."
    quiet run_priv apk update || warn "apk update failed — installing from the cached indexes"
}

el_prepare() {
    # RHEL family (Rocky, Alma, CentOS Stream, RHEL): age, stow, shellcheck
    # and friends are not in the base repos but in EPEL, whose packages lean
    # on CRB (PowerTools on EL8). Enable both; non-fatal — whatever is still
    # missing afterwards is retried individually / covered by the static
    # fallbacks (just, age, direnv) in post_install_checks.
    local major
    # shellcheck source=/dev/null
    major="$(. /etc/os-release && echo "${VERSION_ID%%.*}")"
    if rpm -q epel-release >/dev/null 2>&1; then
        info "EPEL already enabled"
    else
        info "Enabling EPEL (age, stow, shellcheck, ... are not in the EL base repos)..."
        # Rocky/Alma/CentOS carry epel-release in extras; RHEL proper does not
        if ! quiet run_priv dnf install -y epel-release &&
           ! quiet run_priv dnf install -y \
               "https://dl.fedoraproject.org/pub/epel/epel-release-latest-${major}.noarch.rpm"; then
            warn "Could not enable EPEL — age, stow, shellcheck, just and direnv will likely fail"
            FAILURES+=("el: EPEL")
            return 0
        fi
    fi
    if command_exists crb && quiet run_priv crb enable; then
        info "CRB repository enabled"
    elif [[ "$DISTRO" == "rhel" ]] && command_exists subscription-manager &&
         quiet run_priv subscription-manager repos --enable "codeready-builder-for-rhel-${major}-$(uname -m)-rpms"; then
        info "CodeReady Builder repository enabled"
    elif quiet run_priv dnf config-manager --set-enabled crb ||
         quiet run_priv dnf config-manager --set-enabled powertools; then
        info "CRB repository enabled"
    else
        warn "Could not enable CRB/PowerTools — some EPEL packages may not install"
    fi
}

apt_candidate_version() {
    # The version apt would install, or empty when the package is unavailable
    apt-cache policy "$1" 2>/dev/null | awk '/Candidate:/ {print $2; exit}'
}

install_debian_extra() {
    # Debian extras: Node.js 22, just (bookworm only has neither), UTF-8 locale
    local ver major

    ver="$(apt_candidate_version nodejs)"
    major="${ver#v}"
    major="${major%%.*}"
    case "$major" in
        ''|*[!0-9]*) major="" ;;
    esac
    if [[ -n "$major" && "$major" -ge 22 ]]; then
        info "apt has Node.js $ver — installing nodejs/npm from apt"
        pkg_install_set nodejs npm
    else
        info "apt Node.js is ${ver:-<none>}, need >= 22 — using the official Node.js tarball"
        install_node_tarball || FAILURES+=("install: nodejs tarball")
    fi

    if command_exists just; then
        info "just already installed"
    elif [[ -n "$(apt_candidate_version just)" ]]; then
        if ! pkg_install just; then
            warn "apt install failed for just — falling back to the upstream binary"
            install_just_binary || FAILURES+=("install: just (static binary)")
        fi
    else
        install_just_binary || FAILURES+=("install: just (static binary)")
    fi

    install_utf8_locale
}

install_utf8_locale() {
    # Enable en_US.UTF-8 non-interactively right after installing locales.
    # locale-gen lives in /usr/sbin, which is not always on PATH (OrbStack
    # syncs the Mac's PATH into its machines; non-login shells) — so resolve
    # it by absolute path as a fallback before declaring it missing.
    local locale_gen
    locale_gen="$(command -v locale-gen || true)"
    if [[ -z "$locale_gen" && -x /usr/sbin/locale-gen ]]; then
        locale_gen=/usr/sbin/locale-gen
    fi
    if [[ -z "$locale_gen" ]]; then
        warn "locale-gen not available — skipping en_US.UTF-8 generation"
        FAILURES+=("locales: locale-gen missing")
        return 0
    fi
    if locale -a 2>/dev/null | grep -qi '^en_US.utf8$'; then
        info "Locale en_US.UTF-8 is already generated"
        return 0
    fi
    info "Enabling the en_US.UTF-8 locale..."
    if ! [[ -f /etc/locale.gen ]]; then
        warn "/etc/locale.gen not found — skipping en_US.UTF-8 generation"
        FAILURES+=("locales: /etc/locale.gen missing")
        return 0
    fi
    if grep -qi '^en_US.UTF-8 UTF-8' /etc/locale.gen; then
        info "en_US.UTF-8 already enabled in /etc/locale.gen"
    elif grep -qi '^# *en_US.UTF-8 UTF-8' /etc/locale.gen; then
        run_priv sed -i 's/^#[[:space:]]*en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
    else
        echo 'en_US.UTF-8 UTF-8' | run_priv tee -a /etc/locale.gen >/dev/null
    fi
    quiet run_priv "$locale_gen" || {
        warn "locale-gen failed — set LANG manually if the shell looks broken"
        FAILURES+=("locales: en_US.UTF-8")
    }
}

# --- Runtime managers (best-effort) ---

install_uv() {
    # uv (python backend for the `runtimes` shim) via the official installer.
    # UV_NO_MODIFY_PATH=1 is mandatory: without it the installer appends PATH
    # lines to the shell RCs, which on a deployed machine are stowed symlinks
    # into this repo (dirty-tree hazard).
    if command_exists uv; then
        info "uv already installed"
        return 0
    fi
    local tmp
    tmp="$(mktemp -d)"
    if ! download "https://astral.sh/uv/install.sh" "$tmp/uv-install.sh"; then
        warn "Could not download the uv installer"
        rm -rf "$tmp"
        return 1
    fi
    info "Installing uv (official installer)..."
    if ! quiet env UV_NO_MODIFY_PATH=1 sh "$tmp/uv-install.sh"; then
        warn "The uv installer failed"
        rm -rf "$tmp"
        return 1
    fi
    rm -rf "$tmp"
    if [[ ! -x "$HOME/.local/bin/uv" ]]; then
        warn "The uv installer finished but $HOME/.local/bin/uv is missing"
        return 1
    fi
    info "Installed uv to $HOME/.local/bin"
}

install_fnm() {
    # fnm (node backend for the `runtimes` shim) from the upstream release
    # zips. fnm-macos.zip is a universal (x86_64 + aarch64) binary;
    # fnm-linux.zip (x86_64) and fnm-arm64.zip (aarch64) are static musl
    # binaries, so they run on Alpine and glibc alike.
    if command_exists fnm; then
        info "fnm already installed"
        return 0
    fi
    local version="v1.39.0"
    local asset="" url tmp

    case "$PLATFORM" in
        macos) asset="fnm-macos.zip" ;;
        linux)
            case "$(uname -m)" in
                x86_64|amd64)        asset="fnm-linux.zip" ;;
                aarch64|arm64|armv8) asset="fnm-arm64.zip" ;;
                *)                   warn "No fnm release for architecture '$(uname -m)'"; return 1 ;;
            esac
            ;;
        *)     warn "No fnm release for platform '$PLATFORM'"; return 1 ;;
    esac

    # The releases are zips; pull unzip on demand (Alpine ships it as a
    # busybox applet, macOS as part of the base system)
    if ! command_exists unzip; then
        pkg_install unzip || { warn "unzip is needed to extract the fnm release"; return 1; }
    fi

    url="https://github.com/Schniz/fnm/releases/download/$version/$asset"
    info "Installing fnm from release: $url"
    tmp="$(mktemp -d)"
    if ! download "$url" "$tmp/$asset"; then
        rm -rf "$tmp"
        return 1
    fi
    if ! quiet unzip -o "$tmp/$asset" -d "$tmp"; then
        warn "Could not extract the fnm release"
        rm -rf "$tmp"
        return 1
    fi
    mkdir -p "$HOME/.local/bin"
    install -m 0755 "$tmp/fnm" "$HOME/.local/bin/fnm"
    rm -rf "$tmp"
    case ":$PATH:" in
        *":$HOME/.local/bin:"*) ;;
        *) export PATH="$HOME/.local/bin:$PATH" ;;   # rest of this run; .bashrc adds it for shells
    esac
    info "Installed fnm to $HOME/.local/bin"
}

sdkman_auto_answer() {
    # `sdk install` prompts y/n unless sdkman_auto_answer=true; the installer
    # writes 'false', so flip the key in place (append only when missing)
    local config="$HOME/.sdkman/etc/config"
    if [[ ! -f "$config" ]]; then
        warn "sdkman config not found at $config"
        return 1
    fi
    if grep -q '^sdkman_auto_answer=' "$config"; then
        # sed -i differs between GNU and BSD — rewrite via a temp file
        sed 's/^sdkman_auto_answer=.*/sdkman_auto_answer=true/' "$config" > "$config.tmp" \
            && mv "$config.tmp" "$config"
    else
        echo 'sdkman_auto_answer=true' >> "$config"
    fi
    info "sdkman_auto_answer=true set in $config"
}

install_sdkman() {
    # sdkman (java backend for the `runtimes` shim) via the official
    # installer, on the install_homebrew precedent: best-effort, never fatal.
    #
    # The installer appends its init snippet to ~/.bashrc, ~/.bash_profile or
    # ~/.zshrc (and creates them when absent). On a deployed machine those
    # are stowed symlinks into this repo — the append dirties the working
    # tree — and on a fresh one the created files would collide with stow.
    # So each file is snapshotted before the install and restored right
    # after; our .bashrc already ships the identical snippet, so the strip
    # changes nothing functionally.
    if [[ -x "$HOME/.sdkman/bin/sdkman-init.sh" ]]; then
        info "sdkman already installed"
        sdkman_auto_answer || return 1
        return 0
    fi

    # The installer needs zip/unzip alongside curl and tar; Debian's minimal
    # install ships neither
    if ! command_exists zip || ! command_exists unzip; then
        pkg_install zip unzip || { warn "zip/unzip could not be installed"; return 1; }
    fi

    local tmp
    tmp="$(mktemp -d)"

    # Snapshot the shell RCs the installer may touch
    local rc
    for rc in bashrc bash_profile zshrc; do
        if [[ -f "$HOME/.$rc" ]]; then
            cp "$HOME/.$rc" "$tmp/$rc"
        else
            touch "$tmp/$rc.missing"
        fi
    done

    local installed=true
    if ! download "https://get.sdkman.io" "$tmp/sdkman-install.sh"; then
        warn "Could not download the sdkman installer"
        installed=false
    elif ! quiet bash "$tmp/sdkman-install.sh"; then
        warn "The sdkman installer failed"
        installed=false
    fi

    # Strip the appended snippets (or remove files the installer created)
    for rc in bashrc bash_profile zshrc; do
        if [[ -f "$tmp/$rc.missing" ]]; then
            rm -f "$HOME/.$rc"
        elif [[ -f "$tmp/$rc" ]]; then
            cat "$tmp/$rc" > "$HOME/.$rc"
        fi
    done
    rm -rf "$tmp"

    if [[ "$installed" != "true" ]]; then
        return 1
    fi
    sdkman_auto_answer || return 1
    info "Installed sdkman to $HOME/.sdkman"
}

install_runtimes() {
    # Backends behind the `runtimes` shim. direnv (the hard requirement) is
    # already handled by the package lists plus post_install_checks; these
    # three are best-effort and must never abort the run. BSD is
    # dotfiles-only: runtime auto-install is unsupported there.
    if [[ "$PLATFORM" == "bsd" ]]; then
        info "BSD: skipping uv, fnm, sdkman (runtime auto-install unsupported)"
        return 0
    fi
    install_uv || FAILURES+=("install: uv")
    install_fnm || FAILURES+=("install: fnm")
    install_sdkman || FAILURES+=("install: sdkman")
}

post_install_checks() {
    # Never fail silently: verify the tools the rest of the run depends on
    local tool
    # just is not packaged everywhere (Debian bookworm, EL9/EPEL): fall back
    # to the upstream static musl binary on any Linux
    if [[ "$PLATFORM" == "linux" ]] && ! command_exists just; then
        install_just_binary || FAILURES+=("install: just (static binary)")
    fi
    # Likewise shellcheck (not packaged on openSUSE Leap 16)
    if [[ "$PLATFORM" == "linux" ]] && ! command_exists shellcheck; then
        install_shellcheck_binary || FAILURES+=("install: shellcheck (static binary)")
    fi
    for tool in git curl just tmux shellcheck jq; do
        if ! command_exists "$tool"; then
            warn "Expected tool '$tool' is still missing after install"
            FAILURES+=("missing: $tool")
        fi
    done
    if ! command_exists stow; then
        error "GNU Stow is required to deploy the dotfiles but could not be installed."
    fi
    if ! command_exists age; then
        install_age_binary || FAILURES+=("install: age (static binary fallback)")
    fi
    # direnv is a hard requirement — the direnv stow package is useless
    # without its hook binary — so unlike age there is no FAILURES entry:
    # the run aborts if neither a package nor the static fallback worked.
    if ! command_exists direnv; then
        install_direnv || error "direnv is required for the direnv integration but could not be installed."
    fi
    prune_resolved_failures
}

install_tmux_mem_cpu_load() {
    # Memory/CPU/load bar binary for the tmux-powerline segment. Packaged for
    # Homebrew, MacPorts and FreeBSD but not for Debian or Alpine, so Linux
    # distros build it from the pinned upstream release. Non-fatal: the
    # segment silently drops out of the bar when the binary is missing
    # (upstream probes it before running); the rest of the bar is unaffected.
    if command_exists tmux-mem-cpu-load; then
        info "tmux-mem-cpu-load already installed"
        return 0
    fi

    local version="v3.8.3" tmp

    if [[ "$PKG_MGR" == "brew" || "$PKG_MGR" == "port" || "$PKG_MGR" == "pkg" ]]; then
        # Homebrew, MacPorts and FreeBSD pkg all package it. Kept out of the core batch
        # so this function is the single documented seam for the binary.
        pkg_install tmux-mem-cpu-load || FAILURES+=("install: tmux-mem-cpu-load")
        return 0
    fi

    if [[ "$PLATFORM" != "linux" ]]; then
        warn "$PLATFORM: no tmux-mem-cpu-load package for $PKG_MGR — the tmux"
        warn "mem/cpu segment is skipped (the rest of the bar is unaffected)"
        FAILURES+=("install: tmux-mem-cpu-load")
        return 0
    fi

    # Neither Debian nor Alpine packages it: build from the pinned release.
    # The C++ toolchain is spelled per package manager, so only the native
    # meta-package is requested (asking apk for build-essential used to fail
    # and leave a spurious FAILURES entry before the build-base retry).
    local toolchain=()
    case "$PKG_MGR" in
        apt-get) toolchain=(build-essential cmake) ;;
        apk)     toolchain=(build-base cmake) ;;
        dnf|zypper) toolchain=(gcc-c++ make cmake) ;;
        pacman)  toolchain=(base-devel cmake) ;;
        *)
            warn "No known C++ toolchain package for $PKG_MGR — the tmux mem/cpu segment is skipped"
            FAILURES+=("install: tmux-mem-cpu-load (toolchain)")
            return 0
            ;;
    esac

    info "Building tmux-mem-cpu-load $version from source (not packaged for $PKG_MGR)..."
    if ! pkg_install "${toolchain[@]}"; then
        warn "Cannot build tmux-mem-cpu-load without a C++ toolchain and cmake (${toolchain[*]})"
        FAILURES+=("install: tmux-mem-cpu-load (toolchain)")
        return 0
    fi
    tmp="$(mktemp -d)"
    if ! download "https://github.com/thewtex/tmux-mem-cpu-load/archive/refs/tags/${version}.tar.gz" "$tmp/src.tar.gz"; then
        rm -rf "$tmp"
        FAILURES+=("install: tmux-mem-cpu-load (download)")
        return 0
    fi
    # The tag tarball unpacks to tmux-mem-cpu-load-<version-without-v>.
    if ! tar -xzf "$tmp/src.tar.gz" -C "$tmp"; then
        warn "Could not extract the tmux-mem-cpu-load source tarball"
        rm -rf "$tmp"
        FAILURES+=("install: tmux-mem-cpu-load (extract)")
        return 0
    fi
    if (cd "$tmp/tmux-mem-cpu-load-${version#v}" &&
            quiet cmake . -DCMAKE_BUILD_TYPE=Release &&
            quiet make -C .); then
        run_priv install -m 0755 "$tmp/tmux-mem-cpu-load-${version#v}/tmux-mem-cpu-load" /usr/local/bin/tmux-mem-cpu-load
        rm -rf "$tmp"
        info "Installed tmux-mem-cpu-load to /usr/local/bin"
    else
        warn "tmux-mem-cpu-load build failed — the tmux mem/cpu segment is skipped"
        rm -rf "$tmp"
        FAILURES+=("install: tmux-mem-cpu-load (build)")
    fi
}

install_core() {
    detect_pkg_mgr

    case "$PLATFORM" in
        macos)
            # detect_pkg_mgr already picked (and if needed bootstrapped)
            # Homebrew or MacPorts — see macos_select_pkg_mgr. Package names
            # are identical on both.
            if [[ "$PKG_MGR" == "port" ]]; then
                info "Installing core packages via MacPorts..."
            else
                info "Installing core packages via Homebrew..."
            fi
            pkg_install_set bash age stow just tmux shellcheck git coreutils \
                direnv jq bc
            macos_default_shell
            ;;
        linux)
            if distro_is alpine; then
                alpine_prepare
                info "Installing core packages via apk..."
                local alpine_pkgs=(bash coreutils findutils util-linux git age stow just tmux
                    shellcheck direnv shadow bash-completion ncurses-terminfo curl \
                    ca-certificates jq bc vim build-base multitail htop httpie)
                # Keep doas-only systems doas-only
                if ! command_exists sudo && ! command_exists doas; then
                    alpine_pkgs+=(sudo)
                fi
                pkg_install_set "${alpine_pkgs[@]}"
            elif [[ "$PKG_MGR" == "apt-get" ]]; then
                info "Installing core packages via apt..."
                pkg_install_set git age stow tmux shellcheck bash coreutils less \
                    locales ca-certificates curl wl-clipboard xz-utils direnv jq bc
                install_debian_extra
            else
                # dnf (Fedora, EL), zypper (openSUSE/SLES), pacman (Arch)
                if [[ "$PKG_MGR" == "dnf" ]] && distro_is rhel centos; then
                    el_prepare
                fi
                info "Installing core packages via $PKG_MGR..."
                # tar/gzip: minimal EL and openSUSE images ship without them,
                # and the uv installer plus the static just/age fallbacks need both
                pkg_install_set git age stow just tmux shellcheck bash coreutils direnv curl \
                    ca-certificates jq bc tar gzip
            fi
            ;;
        bsd)
            info "Installing core packages via pkg..."
            # FreeBSD packages ShellCheck as hs-ShellCheck (Haskell port);
            # bc ships in the base system, not as a package
            pkg_install_set git age stow just tmux hs-ShellCheck bash coreutils direnv curl \
                ca_root_nss jq
            ;;
    esac

    install_tmux_mem_cpu_load
    post_install_checks
    install_runtimes
}

preflight_checks() {
    info "Checking preflight requirements..."
    if ! command_exists git; then
        info "Installing git..."
        pkg_install git || FAILURES+=("install: git")
    fi
    if ! command_exists curl; then
        if distro_is alpine && command_exists wget; then
            info "curl is missing — downloads will fall back to busybox wget"
        else
            warn "curl is missing — release-tarball fallbacks need it"
            FAILURES+=("preflight: curl missing")
        fi
    fi
    if distro_is alpine && [[ -z "${BASH_VERSION:-}" ]]; then
        error "Alpine: this script must run under bash (apk add bash git curl, then re-run)"
    fi
}

# --- Clone or update repo ---

require_repo() {
    if [[ ! -d "$DOTS_DIR/.git" ]]; then
        error "Repo is not cloned at $DOTS_DIR — run '$(basename "$0")' with no arguments first."
    fi
}

setup_repo() {
    if [[ -d "$DOTS_DIR/.git" ]]; then
        info "Repo exists at $DOTS_DIR, pulling latest..."
        if [[ -n "$(git -C "$DOTS_DIR" status --porcelain)" ]]; then
            warn "Repo has local changes — pulling with --autostash"
            quiet git -C "$DOTS_DIR" pull --ff-only --autostash || {
                warn "Pull failed — keeping the current checkout"
                FAILURES+=("git pull")
            }
        else
            quiet git -C "$DOTS_DIR" pull --ff-only || {
                warn "Pull failed — keeping the current checkout"
                FAILURES+=("git pull")
            }
        fi
    else
        info "Cloning dotfiles repo..."
        quiet git clone "$REPO_URL" "$DOTS_DIR"
    fi
    # Make sure the repo's hook directory stays active (shellcheck gate)
    git -C "$DOTS_DIR" config core.hooksPath .githooks
}

# --- Clone the tmux-powerline statusline ---

TMUX_POWERLINE_REPO_URL="https://github.com/erikw/tmux-powerline.git"
# Pinned upstream commit (main HEAD when this was integrated). Bump
# deliberately: a new pin changes the segment/theme files under
# ~/.config/tmux-powerline/tmux-powerline (run `just restow` to apply).
TMUX_POWERLINE_PIN="6cfa41c7696f0d530450d509b1e07ce3d778bd4b"

install_tmux_powerline() {
    # Clone/refresh erikw/tmux-powerline at the pinned commit into
    # ${XDG_CONFIG_HOME:-$HOME/.config}/tmux-powerline/tmux-powerline — the
    # user-config dir stowed by the common/tmux-powerline package sits beside
    # it. Non-fatal on failure: .tmux.conf falls back to its inline status bar.
    local dir
    dir="${XDG_CONFIG_HOME:-$HOME/.config}/tmux-powerline/tmux-powerline"

    if [[ -d "$dir/.git" ]]; then
        info "tmux-powerline present — resetting to pinned commit ${TMUX_POWERLINE_PIN:0:8}..."
        if (cd "$dir" &&
                # lowSpeed* bounds the offline case portably (no timeout(1) on macOS/Alpine)
                git -c http.lowSpeedLimit=1 -c http.lowSpeedTime=15 fetch --quiet origin &&
                git checkout --quiet --detach "$TMUX_POWERLINE_PIN" &&
                git reset --hard --quiet "$TMUX_POWERLINE_PIN"); then
            info "tmux-powerline at pinned commit"
        else
            warn "Could not update tmux-powerline (offline?) — keeping the current checkout"
            FAILURES+=("tmux-powerline: update")
        fi
        return 0
    fi

    if [[ -d "$dir" ]]; then
        warn "$dir exists but is not a git clone — not touching it"
        FAILURES+=("tmux-powerline: unexpected directory")
        return 0
    fi

    info "Cloning tmux-powerline..."
    # Full clone (not shallow) so future pin bumps can still resolve the SHA.
    if ! git clone --quiet "$TMUX_POWERLINE_REPO_URL" "$dir"; then
        warn "Could not clone tmux-powerline (offline?) — the tmux status bar"
        warn "falls back to the plain statusline in .tmux.conf"
        FAILURES+=("tmux-powerline: clone")
        return 0
    fi
    if ! (cd "$dir" && git checkout --quiet --detach "$TMUX_POWERLINE_PIN"); then
        warn "Pinned commit $TMUX_POWERLINE_PIN not found — the clone stays on main"
        FAILURES+=("tmux-powerline: pin")
    fi
}

# --- Package wishlist ---

seed_packages() {
    # Seed ~/.packages (the packages shim's wishlist) from the repo template
    # on a machine that has none: fresh installs start from the minimal
    # baseline recorded in templates/packages/.packages. The user owns the
    # file from then on — never overwritten, not on re-runs either (`packages
    # init` does the same thing by hand). Non-fatal on failure.
    local tmpl="$DOTS_DIR/templates/packages/.packages"
    if [[ -e "$HOME/.packages" ]]; then
        info "$HOME/.packages already present — leaving it untouched"
        return 0
    fi
    if [[ ! -f "$tmpl" ]]; then
        warn "wishlist template missing at $tmpl — ~/.packages will not be seeded"
        FAILURES+=("packages: template missing")
        return 0
    fi
    if cp "$tmpl" "$HOME/.packages"; then
        info "Seeded ~/.packages (the packages wishlist)"
        info "Grow it with: echo <name> >> ~/.packages && packages update"
    else
        warn "Could not seed ~/.packages"
        FAILURES+=("packages: seed")
    fi
}

# --- Decrypt secrets ---

resolve_decrypt() {
    # Settle DECRYPT to yes/no once, at startup, so the long install that
    # follows never waits on a question. ask: prompt on the terminal (stdin
    # is already reattached to /dev/tty by reattach_tty); with no terminal,
    # decrypt only when the age identity is present (no passphrase needed).
    case "$DECRYPT" in
        yes|no) ;;
        ask)
            if [[ -t 0 ]]; then
                local ans=""
                read -r -p "$(echo -e "\033[1;34m==>\033[0m") Decrypt secrets (SSH keys, tokens) at the end of setup? [Y/n] " ans || ans=""
                case "$ans" in
                    [Nn]*) DECRYPT=no ;;
                    *)     DECRYPT=yes ;;
                esac
            elif [[ -f "$HOME/.age/keys.txt" ]]; then
                DECRYPT=yes
            else
                DECRYPT=no
                info "No terminal to ask on and no ~/.age/keys.txt — secrets will not be decrypted"
            fi
            ;;
    esac
    if [[ "$DECRYPT" == "yes" ]]; then
        info "Secrets will be decrypted as the last step"
    else
        info "Skipping secrets (decrypt later: $DOTS_DIR/scripts/decrypt.sh, or just decrypt)"
    fi
}

decrypt_secrets() {
    # Last step of a bootstrap. Non-fatal: everything else is already in
    # place, so a wrong passphrase only leaves the secrets for a re-run.
    [[ "$DECRYPT" == "yes" ]] || return 0
    info "Decrypting secrets..."
    if ! FORCE="$FORCE" "$DOTS_DIR/scripts/decrypt.sh"; then
        warn "Decryption failed — re-run: $DOTS_DIR/scripts/decrypt.sh"
        FAILURES+=("decrypt: secrets")
    fi
}

# --- Stow dotfiles ---

STOW_BACKUP_DIR=""

backup_stow_conflicts() {
    # backup_stow_conflicts <pkg_dir> — before stowing, move any plain regular
    # file sitting at one of the package's target paths into
    # ~/.dots-backup-<timestamp>/, so a fresh distro's /etc/skel defaults
    # (Debian's ~/.bashrc, ~/.bash_logout, ...) do not abort the whole package.
    # Symlinks and directories are left alone: those are conflicts stow is
    # right to refuse. Nothing is deleted — the backup can be restored by hand.
    local pkg_dir="$1"
    local rel rel_dir target

    while IFS= read -r -d '' rel; do
        rel="${rel#./}"
        target="$HOME/$rel"
        if [[ -f "$target" && ! -L "$target" ]]; then
            if [[ -z "$STOW_BACKUP_DIR" ]]; then
                STOW_BACKUP_DIR="$HOME/.dots-backup-$(date +%Y%m%d%H%M%S)"
            fi
            rel_dir="${rel%/*}"
            [[ "$rel_dir" == "$rel" ]] && rel_dir="."
            mkdir -p "$STOW_BACKUP_DIR/$rel_dir"
            mv "$target" "$STOW_BACKUP_DIR/$rel"
            info "  Moved pre-existing ~/$rel -> ~${STOW_BACKUP_DIR#"$HOME"}/$rel"
        fi
    done < <(cd "$pkg_dir" && find . -mindepth 1 \( -type f -o -type d \) -print0)
}

stow_one_dir() {
    local base_dir="$1"
    local label="$2"
    local action_msg="$3"
    local found=0
    local pkg pkg_name

    for pkg in "$base_dir"/*/; do
        [[ -d "$pkg" ]] || continue
        if [[ $found -eq 0 ]]; then
            found=1
            info "$action_msg $label configs..."
        fi
        pkg_name="$(basename "$pkg")"
        info "  $action_msg $pkg_name"
        if [[ "$STOW_BACKUP" == "true" ]]; then
            backup_stow_conflicts "$pkg"
        fi
        if ! stow -d "$base_dir" -t "$HOME" --no-folding "${STOW_FLAGS[@]}" "$pkg_name"; then
            warn "Failed to stow $pkg_name — continuing with remaining packages"
            FAILURES+=("stow: $pkg_name")
        fi
    done
}

stow_packages() {
    STOW_FLAGS=("--no-folding")
    STOW_BACKUP="true"
    local action_msg="Stowing"

    case "${1:-}" in
        --restow) STOW_FLAGS+=("--restow"); action_msg="Re-stowing" ;;
        --adopt)  STOW_FLAGS+=("--adopt");  action_msg="Adopting + stowing"; STOW_BACKUP="false" ;;
        --unstow) STOW_FLAGS=("--no-folding" "--delete"); action_msg="Unstowing"; STOW_BACKUP="false" ;;
    esac

    stow_one_dir "$DOTS_DIR/common" "common" "$action_msg"
    stow_one_dir "$DOTS_DIR/$PLATFORM" "$PLATFORM" "$action_msg"
    # Environment/distro layers on top of the platform packages
    if distro_is alpine; then
        stow_one_dir "$DOTS_DIR/alpine" "alpine" "$action_msg"
    fi
    if [[ "$ENV" == "wsl" ]]; then
        stow_one_dir "$DOTS_DIR/wsl" "wsl" "$action_msg"
    fi
    if [[ -n "$STOW_BACKUP_DIR" ]]; then
        info "Pre-existing files were backed up to $STOW_BACKUP_DIR"
    fi
}

# --- Verify ---

run_verify() {
    # run_verify [--quiet] — arguments go to verify.sh unchanged
    if [[ ! -f "$DOTS_DIR/scripts/verify.sh" ]]; then
        error "verify.sh not found at $DOTS_DIR/scripts/verify.sh — re-clone the repo."
    fi
    if [[ ! -x "$DOTS_DIR/scripts/verify.sh" ]]; then
        warn "verify.sh is not executable — running it with bash"
        bash "$DOTS_DIR/scripts/verify.sh" "$@"
        return
    fi
    "$DOTS_DIR/scripts/verify.sh" "$@"
}

# --- Main ---

main() {
    # Inline handler, not a function: shellcheck cannot see a trap-only
    # function being called once main ends in exit (SC2317)
    trap 'error "Step failed with exit code $?. Run with --help for options."' ERR

    # One mode (the first argument used to be the only one) plus options,
    # in any order
    local mode="" arg verify_quiet=""
    for arg in "$@"; do
        case "$arg" in
            --decrypt)   DECRYPT=yes ;;
            --quiet)     verify_quiet="--quiet" ;;   # verify.sh's own flag
            --decrypt=*) DECRYPT="${arg#--decrypt=}" ;;
            -h|--help|--verify|--unstow|--restow|--adopt|--force)
                if [[ -n "$mode" && "$mode" != "$arg" ]]; then
                    error "Options $mode and $arg cannot be combined (see --help)"
                fi
                mode="$arg"
                ;;
            *) error "Unknown option: $arg (see --help)" ;;
        esac
    done
    case "$mode" in -h|--help) usage ;; esac
    if [[ -n "$verify_quiet" && "$mode" != "--verify" ]]; then
        error "--quiet only applies to --verify (see --help)"
    fi
    case "$DECRYPT" in
        yes|no|ask) ;;
        *) error "--decrypt / DOTS_DECRYPT must be yes, no or ask (got '$DECRYPT')" ;;
    esac

    detect_env
    reattach_tty
    detect_privilege
    init_audit_log

    case "$mode" in
        --verify)
            require_repo
            run_verify $verify_quiet
            exit
            ;;
        --unstow)
            require_repo
            ensure_tool stow || error "GNU Stow is required to unstow but could not be installed."
            stow_packages --unstow
            SUCCESS_MSG="All symlinks removed."
            ;;
        --restow|--adopt)
            require_repo
            ensure_tool stow || error "GNU Stow is required but could not be installed."
            install_tmux_powerline
            stow_packages "$mode"
            ;;
        --force|"")
            [[ "$mode" == "--force" ]] && FORCE=true
            resolve_decrypt
            require_priv
            install_core
            preflight_checks
            setup_repo
            install_tmux_powerline
            stow_packages
            seed_packages
            decrypt_secrets
            ;;
    esac

    # exit, not return: under `curl ... | bash` bash reads this script from
    # stdin, which reattach_tty pointed at the terminal, so returning to the
    # top level would make bash wait for its next line on the keyboard — the
    # run sat there after its last message until Ctrl-C.
    # finish already listed the failures; || keeps the ERR trap from adding
    # a generic "Step failed" line after them
    finish || exit 1
    exit 0
}

main "$@"
