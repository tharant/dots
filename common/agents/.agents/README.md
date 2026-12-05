# Agent rules

Canonical source for `~/.agents`, stowed from
`dots/common/agents/.agents`.

`~/.agents` is a Stow-created directory; every leaf file is a symlink into
this package. Create and edit only here. A new file directly under `~/.agents`
is untracked and disappears on the next clean clone.

## Edit

1. Branch `dots` as `feat/<topic>`.
2. Edit the file in this directory.
3. Restow: `stow -d common -t "$HOME" --no-folding --restow agents`.
4. `git add` the file and commit with `git commit -v`.

Use the `add-rules` skill for a new topic; it writes here, restows, and
commits.

## Load

- **opencode (native):** the `instructions` globs in
  `~/.config/opencode/opencode.json` load `~/.agents/*.md` and
  `~/.agents/git/*.md` directly. Skills are auto-discovered from
  `~/.agents/skills/<id>/SKILL.md`; they are not instruction globs.
- **Claude Code:** `~/.claude/CLAUDE.md` imports these files and says to read
  every `*.md` under `~/.agents`.
- **Codex:** `~/.codex/AGENTS.md` points here, restates the invariants, and
  says to read every `*.md` under `~/.agents`.
- **Halo/pi:** point the harness at `~/.agents/DEFAULT.md` and the topic files.

## OpenCode permissions

The V2 permission array is versioned at
`dots/common/opencode/.config/opencode/permissions.json` and applied by
`scripts/apply-opencode-permissions.py`. The live
`~/.config/opencode/opencode.json` is not stowed; the script merges only the
`permissions` key and keeps a backup.

No secrets in this directory.
