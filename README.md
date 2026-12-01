# vps-ops

Host runbook, bootstrap and backup for one OpenBot server.

- [`runbook.md`](runbook.md) is the single source of truth for the layout: three tiers
  (`/opt` vendor, `/var/lib/openbot` service state, `/srv/dev` assets), ownership,
  toolchain pins, and the checks that prove each one.
- [`bootstrap.sh`](bootstrap.sh) rebuilds the tree and the toolchain on a fresh host.
- [`backup/backup-state.sh`](backup/backup-state.sh) archives the local Cloudflare state
  and this repo daily, and reports whether the state holds data or only scaffolding.
- Roles and handoff are canonical on the PC in docs/ops/openbot-roles-and-handoff.md; this repo holds the host runbook, bootstrap, and backup. The VPS holds deployed prompts only.

No secrets belong here. Keys live in the OpenBot vault and in `/srv/dev/secrets`.
