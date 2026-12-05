# Homelab quick reference

The authoritative runbook is the private `tharant/homelab` repo
(`AGENTS.md`, `HISTORY.md`, `inventory/`). Read it before changing any lab
host. This file deliberately contains no host addresses, guest IDs, or
credential paths.

- Build farm: `bin/builder` and the planned `bin/buildenv` live in the private
  homelab repo.
- Runtimes: the host defaults are in `runtimes.md`; do not install a second
  runtime.
- Monitoring: the design is in the private homelab repo; the
  `monitoring-onboard` skill is planned.
- Read-only root SSH for a survey is sanctioned by the private runbook; a
  write or destructive command over SSH needs Jacob's explicit grant.
