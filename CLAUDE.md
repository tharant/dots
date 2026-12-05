# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Purpose

Central dotfiles repository for bash across macOS, Debian flavors, Alpine, WSL2, and occasionally BSD (Fedora/EL/openSUSE/Arch are best effort: dnf, zypper, pacman; EL gets EPEL + CRB). Hosted publicly on GitHub. Contains both public configs and encrypted secrets (SSH private keys, tokens, etc.). All blessed targets should look and behave identically: platform deltas live in per-platform Stow packages, never in conditionals inside `common/`.

## Architecture

### Directory Layout

```
dots/
├── common/          # Shared configs across all platforms (GNU Stow packages)
│   ├── agents/      # ~/.agents: global agent rules (hard invariants, runtimes, security)
│   ├── bash/        # .bashrc (with .bashrc.platform.d hook), aliases, functions, ...
│   ├── bin/         # ~/bin shims: loadavg(1), tmux-copy(1), runtimes(1), dots(1),
│   │                #   packages(1), trash(1)
│   │                #   (portable, one file for all; documented in docs/)
│   ├── claude/      # ~/.claude/CLAUDE.md: imports the agent rules
│   ├── codex/       # ~/.codex/AGENTS.md: points at the agent rules
│   ├── direnv/      # .config/direnv (direnvrc use_* helpers, direnv.toml),
│   │                #   active ~/.envrc tree root + ~/.runtimesrc defaults
│   │                #   (LTS: python 3.12, node 24, java 25)
│   ├── git/         # .gitconfig, .gitignore_global
│   ├── nvim/        # .config/nvim/init.lua (clipboard-guarded)
│   ├── ssh/         # ssh config (portable; UseKeychain behind IgnoreUnknown)
│   ├── tmux/        # .tmux.conf (single, identical on every platform)
│   ├── tmux-powerline/ # .config/tmux-powerline/: config.sh + themes/dots.sh
│   │                #   (plugin cloned by setup.sh to ~/.config/tmux-powerline/
│   │                #   tmux-powerline at a pinned commit; theme follows ~/.vim/.theme)
│   ├── trueline/    # .local/trueline/ (patched trueline.sh + .trueline.conf)
│   └── vim/         # .vimrc, .vim/ (vim-plug; plug.vim vendored, coc on 'release' branch)
├── macos/           # macOS overrides → .bashrc.platform.d/macos.sh, .bash_profile
├── linux/           # Linux overrides  → .bashrc.platform.d/linux.sh, .bash_profile
├── alpine/          # Alpine overrides → .bashrc.platform.d/alpine.sh (new package)
├── wsl/             # WSL2 overrides   → .bashrc.platform.d/wsl.sh (new package)
├── bsd/             # BSD overrides    → .bashrc.platform.d/bsd.sh, .bash_profile
├── secrets/         # Encrypted files (dual artifacts *.age + *.phrase.age)
│   ├── recipients.txt  # age public key(s) for encryption (public, safe to commit)
│   ├── ssh/         # Encrypted SSH private keys
│   └── tokens/      # Encrypted API tokens, credentials
├── templates/       # use_template scaffolding trees + manifests + the ~/.packages
                     #   wishlist template (repo root,
│                    #   not stowed)
├── scripts/
│   ├── setup.sh     # Bootstrap (curl-able): pkg_install dispatcher, platform/distro/env
│   │                #   detection (macos/linux/bsd + alpine + wsl layers), stow, then
│   │                #   decrypt last (asked at startup; --decrypt=yes|no|ask)
│   │                #   (macOS: Homebrew on Apple Silicon, MacPorts on Intel —
│   │                #   Homebrew dropped Intel; DOTS_MACOS_PKG_MGR=brew|port overrides)
│   ├── verify.sh    # Symlink + permissions health check (stow-ignore aware)
│   ├── encrypt.sh   # Encrypt a file (age key + passphrase copies)
│   └── decrypt.sh   # Decrypt secrets (age key if present, else passphrase)
├── docs/            # Reference docs: per-script manpage mirrors (dots-*.md,
│   │                #   loadavg.md, tmux-copy.md), platform notes; roff
│   │                #   sources in docs/man/ + Makefile (just man-check /
│   │                #   man-install)
├── Justfile         # Task runner (just) for common operations
├── .editorconfig    # Editor formatting settings
└── .gitignore       # Blocks plaintext secret patterns (id_* etc.)
```

### Platform layer (bash)

`.bashrc` sources every file in `~/.bashrc.platform.d/` (2-line hook — the only sanctioned conditional in `common/` besides `command -v` guards for optional tools). Each platform package ships a `bash/.bashrc.platform.d/<name>.sh`:

- `macos/` → `macos.sh` (locale `en_US.UTF-8`, brew shellenv + MacPorts `/opt/local` PATH, ordered like setup.sh's pick, LSCOLORS, macOS-only functions)
- `linux/` → `linux.sh` (locale with C.UTF-8 fallback, dircolors)
- `alpine/` → `alpine.sh` (`C.UTF-8` — musl has no `en_US.UTF-8`; shipped for Alpine incl. WSL-Alpine)
- `wsl/` → `wsl.sh` (self-detects via `/proc/version`; trims `/mnt/[a-z]` PATH entries, absolute-path `clip.exe`)
- `bsd/` → `bsd.sh`

Layers stack: a WSL2-Alpine distro gets both `alpine.sh` and `wsl.sh` (setup.sh detects distro via `/etc/os-release`, WSL via `/proc/version`/`$WSL_DISTRO_NAME`, and stows `common` + `$PLATFORM` + `alpine` + `wsl` as applicable).

Platform files load in every interactive shell (login or not); `common/bash/.bash_profile` files are 5-line `source ~/.bashrc` shims. The trueline prompt is gated on bash ≥ 4.3 (macOS `/bin/bash` 3.2 gets a clean skip, not an error).

### Statusline: tmux-powerline

`.tmux.conf` loads the [tmux-powerline](https://github.com/erikw/tmux-powerline) plugin (no tpm): `setup.sh` clones it into `~/.config/tmux-powerline/tmux-powerline` at `TMUX_POWERLINE_PIN`, and `.tmux.conf`'s last line sources `main.tmux` behind an `if-shell` guard. The plugin's config + theme come from the `common/tmux-powerline` package (`~/.config/tmux-powerline/config.sh` + `themes/dots.sh`); the theme reads `~/.vim/.theme` so the status bar, vim statusline (airline) and bash prompt shift palette together (`default` when unset — vim xoria256, nvim tokyonight-storm, tmux tokyonight-storm palette — plus gruvbox and codedark). The old hand-rolled bar stays inline in `.tmux.conf` as a fallback for machines stowed without running setup.sh — the plugin overrides all of its options, so no conditionals are needed. `just restow` re-syncs the clone to the pin; bump `TMUX_POWERLINE_PIN` deliberately (see [docs/tmux-powerline.md](docs/tmux-powerline.md)).

### Deployment with GNU Stow

Each subdirectory inside `common/` and the platform dirs is a Stow package. Files are mirrored to `$HOME` via symlinks. For example, `common/bash/.bashrc` symlinks to `~/.bashrc`. The `--no-folding` flag is used to avoid replacing existing directories with symlinks (and is kept alongside `--delete` when unstowing). `setup.sh` stows `common/` + the platform dir + distro/env dirs (see platform layer above), sets `core.hooksPath .githooks` so the shellcheck pre-commit hook is actually installed, and pulls with `--autostash` when the working tree is dirty (e.g. after a prior `--adopt`).

### Secrets: Dual age Artifacts

Secrets are stored as **two age artifacts per secret**, each encrypting the same plaintext:

- `X.age` — encrypted to the recipients in `secrets/recipients.txt`
- `X.phrase.age` — encrypted with a passphrase

**Why two files:** the age file format supports combining recipient stanzas with a passphrase stanza, but no CLI (age or rage) can produce such a file — `age -p -R` is rejected. Dual artifacts replicate the "either unlocks it" property with plain age:

- **Established machine:** age identity at `~/.age/keys.txt` — no prompts needed
- **Fresh machine (no keys):** passphrase prompt — enables `curl | bash` bootstrap

The decrypt script (`scripts/decrypt.sh`) tries the age identity first and falls back to the passphrase copy. Legacy single-artifact secrets (passphrase-only `X.age`) still decrypt. Target locations are mapped by subdirectory: `secrets/ssh/*` → `~/.ssh/`, `secrets/tokens/*` → `~/.config/tokens/`.

### New Machine Bootstrap

```bash
curl -fsSL https://raw.githubusercontent.com/tharant/dots/main/scripts/setup.sh | bash
```

This asks once whether to decrypt secrets (`| bash -s -- --decrypt=yes|no` skips the question), installs age + GNU Stow, clones the repo to `~/.dots`, stows all configs, then decrypts last (passphrase prompt unless `~/.age/keys.txt` exists). Package-manager output goes to `~/.local/state/dots/setup-*.log`; only its warning/error lines reach the terminal. Platform is auto-detected via `uname -s`.

## Commands

A `Justfile` provides the primary interface. Run `just` to see all recipes.

```bash
# Core operations
just setup                    # Full bootstrap (install deps, clone, stow, decrypt last)
just restow                   # Re-stow all packages (after git pull)
just adopt                    # Adopt existing files into repo, then stow
just unstow                   # Remove all managed symlinks
just verify                   # Run verification checks
just encrypt <file>           # Encrypt a file (age key + passphrase copies)
just decrypt                  # Decrypt all secrets
just man-check                # mandoc -T lint the docs/man pages
just man-install / man-uninstall  # Manage manpage symlinks in ~/.local/share/man
just runtimes <cmd>            # Pass a subcommand to the runtimes CLI (uv/fnm/sdkman)
just packages <cmd>            # Pass a subcommand to the packages CLI (~/.packages wishlist)
just dots <cmd>                 # Pass a subcommand to the dots CLI (also usable as ~/bin/dots);
                                #   dots packages <cmd> reaches the wishlist CLI in the same
                                #   checkout (status/install/update/refresh/add)

# The dots CLI (~/bin/dots, docs/dots.md) delegates every op above 1:1 to
# scripts/*.sh and adds: dots sync (pull --ff-only → restow → verify) and
# dots commit. dots commit surveys the tree, builds an interactive plan
# (encrypt new plaintext secrets via encrypt.sh --no-commit, adopt strays,
# stage), hard-gates the staged index against unencrypted secrets (age magic
# + .phrase.age twin under secrets/, no secret-named basenames anywhere),
# shows the staged diff, and commits with a generated editable message. It
# NEVER pushes.

# Dev
just lint                     # Shellcheck all scripts and bash dotfiles
just add-package <plat> <name>  # Scaffold a new stow package

# Info
just status                   # Quick symlink health check
just list-packages            # List stow packages by platform
just diff-secrets             # Compare encrypted vs decrypted timestamps
```

### Script documentation contract

Every script this repo ships must be fully documented, in two formats kept in
agreement with the code:

- **Roff manpage** at `docs/man/<name>.1` (man(7) macros, `mandoc -T lint`
  clean; pipeline scripts use the `dots-` prefix, bin shims use their command
  name).
- **Markdown mirror** at `docs/<name>.md` — same sections as the manpage
  (Name, Synopsis, Description, Options/Environment, Exit status, Files)
  plus **Intended usage** (where the script fits in the workflow, when to
  reach for it) and **Examples**; cross-links to related pages with working
  relative paths.

When you add or change a script: update code, comment, manpage, and markdown
in the same change; every documented flag, env var, exit path, file path and
message must match the implementation; run `just man-check` (mandoc lint
over all pages) and fix any doc drift. The [README](README.md)
Documentation table must list every page/script pair. Currently documented:
`dots-setup`, `dots-encrypt`, `dots-decrypt`, `dots-verify`, `loadavg`,
`tmux-copy`, `trash`, `runtimes`, `packages`, `dots` (the direnv feature guide,
`docs/direnv-runtimes.md`, accompanies `runtimes`). Config files sourced by
third-party programs (e.g.
`common/tmux-powerline/.config/tmux-powerline/{config.sh,themes/dots.sh}`)
are configuration, not scripts — no manpage pair; they're covered by the
[tmux-powerline reference](docs/tmux-powerline.md).

Scripts can also be called directly:

```bash
./scripts/setup.sh                              # Full bootstrap (or curl it)
./scripts/setup.sh --restow                     # Re-stow all packages (after git pull)
./scripts/setup.sh --adopt                      # Adopt existing files into repo, then stow
./scripts/setup.sh --unstow                     # Remove all managed symlinks
./scripts/encrypt.sh <plaintext> <output.age>   # Encrypt a file (writes X.age + X.phrase.age)
./scripts/decrypt.sh                            # Decrypt all secrets
```

## Critical Rules

- **Never commit unencrypted secrets.** `.gitignore` blocks the `id_*` key family (except `*.pub`) and common patterns, but always verify with `git status` before committing.
- **The age private key (`keys.txt`) must never be in this repo.** `secrets/recipients.txt` is public keys only — safe to commit.
- **File permissions:** SSH keys `chmod 600`, `.ssh/` dir `chmod 700`, decrypted tokens `chmod 600`. `decrypt.sh` enforces this (with `umask 077` from the start) for every target directory.
- **Platform-specific configs go in platform dirs**, not as conditionals in common configs. Keep `common/` portable across macOS, Linux, and BSD. Sanctioned exceptions: the `~/.bashrc.platform.d` source hook in `.bashrc`, the bash ≥4.3 guard before trueline, `command -v` guards for tools that are genuinely optional per platform, and capability-degradation guards in the portable `common/bin` shims (e.g. `uname`/musl detection in `runtimes` to refuse or degrade on platforms without a backend).
- **Stow package layout must mirror `$HOME`.** E.g., to deploy `~/.bashrc`, the file goes at `common/bash/.bashrc`.
- **Bootstrap scripts must run under bash 3.2** (fresh-macOS `curl | bash` resolves `/bin/bash` 3.2): no `declare -A`, no `mapfile`, no `${var,,}` in `scripts/`, `.githooks/`, or the shims. Interactive configs require bash ≥ 4.3, which setup.sh installs.
- **Run `shellcheck` before committing any bash files.** A pre-commit hook (`.githooks/pre-commit`) enforces this automatically (setup.sh installs the hook path). Fix all errors and warnings; SC1090/SC1091 (non-constant source) are globally excluded. If a warning seems like a false positive, ask the user before suppressing it with a directive.
