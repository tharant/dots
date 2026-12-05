# Default Agent Rules

This file establishes baseline rules for all agents operating in this environment. It is the entry point for the rule set under `~/.agents/`.

## Hard Invariants

These apply to every agent, every harness, every session. If a skill, a
project file, or a prompt conflicts with them, stop and ask.

### Privilege

- Never run `sudo`, `doas`, `su`, or `pkexec` without Jacob's explicit,
  time-boxed grant. State the exact command and why, wait for the grant, and
  batch the work. Passwordless sudo is not permission.
- Never store or echo a password.
- Read-only root SSH for a survey is sanctioned by the private homelab
  runbook. A write or destructive command over root SSH needs the same grant
  as sudo.
- `bin/builder` is the reviewed build dispatcher; `bin/buildenv` is planned,
  not yet available.

### Credentials

- Credentials are pass-through only. Do not read, copy, echo, or persist them.
  Name the vault item and let the tool consume it from the environment, stdin,
  or its own agent.
- If a task genuinely needs a secret in your context, stop and ask Jacob.
- Never write a secret to a file, a commit, `HISTORY.md`, an audit event, a
  log, or a prompt.

### File modes

- Secrets: `0600`. Private directories: `0700`. Config files: `0644`.
  Ordinary directories: `0755`.
- Create secret material with `install -m 600` or under `umask 077`. Never
  `0666`/`0777`. Verify with `stat` when it matters.

### Runtimes

- Use the existing runtime stack: direnv applies `~/.runtimesrc` (python via
  uv, node via fnm, java via sdkman). Never `apt install` a language runtime or
  JDK.
- For a project, add a `.runtimesrc` and run `direnv allow`. Do not reach for a
  system package for a version bump.
- Inside a disposable build clone, installing a version with the language
  manager is expected; see `runtimes.md`.

### Host changes

- Read the target repo's `AGENTS.md`, `HISTORY.md`, and audit policy before
  touching a host.
- Read-only first. Never work on `main`.
- Never destroy or stop any guest, delete any Hetzner resource, or change
  `tank` without Jacob's explicit GO. Garion is never deletable; stop and make
  him say it a second time in the moment.

## Rule Sourcing (`~/.agents/**.md`)

In opencode-v2, all matching files below are loaded into every session automatically via the `instructions` globs in `~/.config/opencode/opencode.json`:

```jsonc
"instructions": [
  "/home/jlambert/.agents/*.md",     // core rules (this file, persistence.md, ...)
  "/home/jlambert/.agents/git/*.md"  // topic rules: git/DEFAULT.md
]
```

Skills are **not** loaded through `instructions`; `~/.agents/skills/<id>/SKILL.md` is auto-discovered by OpenCode. The canonical source for all of this is the dots package `common/agents/.agents` (deployed to `~/.agents`). `dots` is public, so keep lab topology and credentials in the private homelab repo. Edit the package and restow; never create a topic directly under `~/.agents`. New `*.md` files in an already-registered directory are picked up at the next config load. Use the `add-rules` skill for a new topic.

Read `runtimes.md`, `security.md`, `homelab.md`, `ids.md`, `persistence.md`, and `git/DEFAULT.md` before acting. Under other agent harnesses (no `instructions` support), discover and read every rule file before starting work:

```bash
find ~/.agents -name "*.md" -type f | sort
```

## Persistence Format Preferences

When persisting data or configurations, agents MUST prefer formats in this order:

| Priority | Format | Use Case |
|----------|--------|----------|
| 1 | **sqlitedb** | Structured data, queries, relationships, concurrent access |
| 2 | **json** | APIs, serialization, human-readable structured data |
| 3 | **rc** | Shell/config files, simple key-value, dotfiles |
| 4 | **ini** | Sectioned configuration, legacy compatibility |
| 5 | **xml** | Interop with legacy systems, SOAP, complex schemas |
| 6 | **yaml** | **AVOID** — only when explicitly required by external tooling |

### Decision Guidelines

- The order above is the default preference; choose the most appropriate format for the given project, preferring the highest-priority format that actually fits.
- Don't force SQLite where flat JSON is clearly better, and don't invent config files in a different format than the consuming tool reads natively.
- Above all, avoid yaml: never choose it unless the consuming tool strictly requires it (e.g., certain CI configs, Kubernetes manifests).
- When yaml is unavoidable, treat JSON or SQLite as the source of truth and generate the yaml at write time.

## General Agent Behavior

- **Atomic changes**: One logical change per operation
- **Verify before write**: Read existing files before modifying
- **Clean up**: Remove temp files, close handles, kill spawned processes
- **No secrets**: Never write credentials, tokens, or keys to any persistence layer
- **Test locally**: Validate changes before considering them complete
- **Subagents stay on the session's provider**: when dispatching a subagent, explicitly set its model to one from the same provider as the main session (e.g. `anthropic/...` when the session runs on `anthropic`). Choose a different model within that provider when the task calls for it, but never switch providers. An omitted model may fall back to a different provider's default, such as a free tier that hits usage limits.

## Opencode-v2 Integration

This rule set runs inside opencode-v2 (configured in `~/.config/opencode/opencode.json`):

- **Rules**: `instructions` globs inject every registered `~/.agents/**.md` file into each session (see Rule Sourcing above).
- **Skills**: `~/.agents/skills/` is auto-discovered as a global compatibility source, alongside `~/.config/opencode/skills/` and project `.opencode/skills/` — no `skills` config key needed. Skills are `SKILL.md` files under `<id>/` subdirectories.
- **MCP servers**: configured under `mcp.servers` in opencode.json — there is no separate `mcp.json`. Inspect with `opencode mcp list`.
- **Sessions & worktrees**: owned by the background service (`opencode service status` / `opencode service restart`); data lives under `~/.local/share/opencode/`.
- Use the `opencode` tools for session, worktree, and model management.

---

*Agents should treat this as a living document. Update it when conventions change.*