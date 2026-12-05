# Agent Git & PR Rules

These rules apply to every change you make in this repo. When a rule conflicts with a direct instruction from me, ask instead of guessing.

## Branching

- Never commit directly to `main`. Start every task on a feature branch off the latest `main`.
- Branch names: `feat/<short-name>`, `fix/<short-name>`, `chore/<short-name>`, `wip/<short-name>`.
- For exploratory or in-progress work, branch off the feature branch (`wip/...`) and merge back when it's solid. This keeps the feature branch clean.
- Delete branches after they're merged.

## Commits

- Make atomic commits: one logical change per commit.
- Every commit must build and pass tests, so `git bisect` stays useful.
- Keep formatting and refactors in separate commits from behavior changes. A reviewer should never have to hunt for the real change inside a reformat.
- Commit message format:
  ```
  <type>: <short summary, imperative, under 72 chars>

  <why this change was needed, and anything non-obvious about how>
  ```
  Types: `feat`, `fix`, `refactor`, `test`, `docs`, `chore`.
- Always finalize with `git commit -v`; read the full diff before the commit
  exists. No blind commits and no `-q`.
- Before committing, run the test suite, linter, and type checker. If a check
  cannot run, say why in the commit or PR.
- Scan the staged diff for secrets, `.env` files, credentials, debug prints,
  and commented-out code.

## Pushing

- Push all feature-branch commits; don't leave work only on the local machine.
- Never force-push `main` or any branch someone else is using.
- On your own feature branches, use `--force-with-lease` only, never `--force`.
- Don't rewrite history that has already been reviewed.

## Safety

- Never use `--no-verify` or otherwise skip hooks. If a hook fails, fix the cause.
- Don't change CI config, lockfiles, dependency versions, or tooling config unless that's the task.
- Don't add new dependencies without explaining why in the PR.
- Ask before anything destructive or hard to undo (deleting branches that aren't yours, dropping data, mass file moves).

## Scope

- Stay within the task. No drive-by refactors or unrequested "improvements".
- If you notice something unrelated that should be fixed, note it in the PR description or ask; don't fold it in.
- If the change grows well beyond what was planned, stop and check in before continuing.

## Before opening a PR

- Run the test suite, linter, and type checker. Report what you ran in the PR.
- Add or update tests for any behavior change.
- Update docs, README, or changelog if behavior or usage changed.
- Read through the full diff yourself as if you were the reviewer.

## Pull requests

- Never merge your own PR. Open or update it under the machine user when that
  is configured; otherwise hand Jacob the compare URL.

- Keep PRs reviewable by a human: aim for under ~400 changed lines of logic. Large static data (templates, locales, fixtures, generated files) is the exception; keep it in its own PR or clearly separated commits.
- Open as a draft while CI is running or work is incomplete. Mark ready only when CI is green.
- Write PR descriptions like a teammate would:
  - What changed and why, in plain language
  - How it was tested
  - Anything you're unsure about or want me to look at closely
  - No filler, no "I have successfully implemented…", no emoji headers, no restating the diff line by line

## Stacked PRs

- Break completed features into a stack of small PRs that each make sense on their own, ordered so each builds on the one before.
- Each PR targets the branch below it; the bottom PR targets `main`.
- In every PR description, list the full stack with links and mark the merge order.
- When a lower PR changes, rebase the PRs above it and push with `--force-with-lease`.
- Merge strategy: merge commits (no squash, no rebase merge). Every commit you push lands on `main` as-is, so before marking a PR ready, tidy the branch with an interactive rebase: fold fixups into the commits they fix, and make sure each commit builds and passes tests on its own. Once a PR is in review, don't rewrite its history; fix review feedback with new commits.

