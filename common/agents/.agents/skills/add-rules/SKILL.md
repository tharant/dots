---
name: Add Rule Topic
description: Scaffold a new topic in the dots agents package and register its instruction glob in opencode.json
---

Create a new rule topic in the canonical dots package. `~/.agents` is a Stow
deployment; do not create an untracked directory there.

1. Pick a kebab-case topic name with the user (e.g. `python`, `terraform`, `review`).
2. Create or switch a feature branch in `~/development/personal/dots`.
3. Create `~/development/personal/dots/common/agents/.agents/<topic>/DEFAULT.md`:

   ```markdown
   # <Topic> Rules

   Conventions for <topic>. Keep one canonical file per sub-topic; this file is the entry point.

   ## <Section>

   - Rule.
   ```

4. Register it in `~/.config/opencode/opencode.json` by adding one line to the `instructions` array, keeping valid JSON:

   ```json
   "/home/jlambert/.agents/<topic>/*.md"
   ```

5. Validate: `python3 -m json.tool ~/.config/opencode/opencode.json`.
6. Restow the package so the new topic is linked into `~/.agents`:

   ```bash
   cd ~/development/personal/dots
   stow -d common -t "$HOME" --no-folding --restow agents
   ```

7. Update the `instructions` snippet in the Rule Sourcing section of `~/.agents/DEFAULT.md` to include the new line, so the docs stay truthful.
8. `git add` the new file and `git commit -v`. The Claude Code and Codex
   adapters read every `*.md` under `~/.agents`, so they need no per-topic edit.
9. Report what was created and which sessions will pick it up (next config load / new sessions).
