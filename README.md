# vps-ops

Host runbook, bootstrap and backup for one OpenBot server.

- [`runbook.md`](runbook.md) is the single source of truth for the layout: three tiers
  (`/opt` vendor, `/var/lib/openbot` service state, `/srv/dev` assets), ownership,
  toolchain pins, and the checks that prove each one.
- [`bootstrap.sh`](bootstrap.sh) rebuilds the tree and the toolchain on a fresh host.
- [`backup/backup-state.sh`](backup/backup-state.sh) archives the local Cloudflare state
  and this repo daily, and reports whether the state holds data or only scaffolding.
- [`reference/`](reference/) holds the setup notes: the Lauren Tan mindset applied to OpenBot, and the three-bot roster.

No secrets belong here. Keys live in the OpenBot vault and in `/srv/dev/secrets`.
