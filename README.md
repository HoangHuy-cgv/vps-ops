# vps-ops

Host runbook, bootstrap and backup for one OpenBot server.

- [`runbook.md`](runbook.md) is the single source of truth for the layout: three tiers
  (`/opt` vendor, `/var/lib/openbot` service state, `/srv/dev` assets), ownership,
  toolchain pins, and the checks that prove each one.
- [`bootstrap.sh`](bootstrap.sh) rebuilds the tree and the toolchain on a fresh host.
- [`backup/backup-state.sh`](backup/backup-state.sh) archives the local Cloudflare state
  and this repo daily, and reports whether the state holds data or only scaffolding.
- This repo holds the host runbook, bootstrap, and backup. Deployed agent prompts live in OpenBot on the VPS.

No secrets belong here. Keys live in the OpenBot vault and in `/srv/dev/secrets`.
