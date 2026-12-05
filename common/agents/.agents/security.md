# Security Rules

## Credentials

- Pass-through only: environment, stdin, `op run`, or the tool's own agent.
- Name the vault item; never quote its value.
- If a task truly needs a secret in context, stop and ask Jacob.
- Never write a secret to a file, commit, `HISTORY.md`, audit event, log, or
  prompt.
- Do not copy a credential into a new file "just for this command". Wire the
  tool to read it from its normal source.

## File modes

| Material | Mode |
|---|---|
| Secret file | `0600` |
| Private directory | `0700` |
| Config file | `0644` |
| Ordinary directory | `0755` |

Create with `install -m 600` or `umask 077`. Never `0666`/`0777`. Verify with
`stat` when the mode is part of the contract.

## Supply chain

- Prefer built-in tools over a new MCP server or plugin.
- A new MCP server is a new executable with the agent's authority. Review the
  source, pin the version, and record why it is trusted.
- Do not add a dependency, plugin, or MCP server as a drive-by.
- A skill or plugin that can run shell commands inherits this policy; the
  permission layer is best-effort, not a sandbox.

## Destructive actions

Ask before: `rm -rf` outside a project, `pct`/`qm destroy`, stopping **any**
guest, `zpool` changes, **any** Hetzner delete, `ifdown`/`ifup` over SSH, or
rewriting a shared branch.

**Garion is never deletable.** Stop and require Jacob to say it a second time
in the moment; no credential, agent, or "cleanup" phrasing reaches it.

## Best-effort, not a sandbox

The OpenCode `read` deny is a speed bump. `grep`, the shell, and the browser
tool can still reach files the OS lets them read. Do not describe the
permission layer as airtight, and do not use it as a reason to touch a secret.

An `ask` rule blocks non-interactive Halo/cron runs until a human decides.
That is intended. "Allow always" creates a durable allow rule except for
`deny` rules.

## Host-specific rules

The homelab `AGENTS.md` and the r2d2 repo's `AGENTS.md` carry the per-host
guardrails. This file is the cross-host policy.
