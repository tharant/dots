# Global agent rules

Read and follow these canonical files before acting:

- ~/.agents/DEFAULT.md
- ~/.agents/security.md
- ~/.agents/runtimes.md
- ~/.agents/homelab.md
- ~/.agents/ids.md
- ~/.agents/persistence.md
- ~/.agents/git/DEFAULT.md

Also read every `*.md` under `~/.agents` before acting; new topics are added
there without editing this adapter.

Non-negotiable:

- No `sudo`, `doas`, `su`, or `pkexec` without Jacob's explicit, time-boxed
  grant. Passwordless sudo is not permission.
- Credentials pass through tools only; never read, copy, or persist a secret.
- Secrets `0600`, private directories `0700`, configs `0644`.
- Use direnv/sdkman/fnm/uv/rustup. Never `apt install` a language runtime.
- Read the target repo's `AGENTS.md`, `HISTORY.md`, and audit policy first.
  Read-only before write; never work on `main`.
- Never destroy or stop any guest, delete any Hetzner resource, or change
  `tank` without Jacob's explicit GO. Garion is never deletable.
