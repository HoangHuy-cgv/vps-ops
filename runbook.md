# Host runbook ? VPS-Cloud

One file owns how this host is laid out. If a path here disagrees with another
document, this file wins; fix the other document.

## Host

| Fact | Value |
| --- | --- |
| Provider / size | Lightsail, 2 vCPU, 7.6 GiB RAM, 154 GB disk |
| OS | Ubuntu 24.04.5 LTS, kernel 7.0.0-aws |
| Address | this host, reached as `ssh vps` (user `ubuntu`, key `~/.ssh/vps_lightsail.pem`) |
| SSH | key-only, `PermitRootLogin no`, fail2ban, unattended-upgrades |
| Role | OpenBot is the primary agent; the repo is one project it builds with Huy |

## Three tiers

| Tier | Path | Owner | Disposable |
| --- | --- | --- | --- |
| Vendor software | `/opt/OpenBot` | root | yes, reinstall |
| Service state | `/var/lib/openbot` (home), `/srv/openbot-hosted` | openbot | yes, after vault export |
| Assets | `/srv/dev` | group `dev` | no |

The agent's home is cache, not storage. Nothing authoritative lives under
`/var/lib/openbot`.

## Tree

```
/opt/OpenBot/                        app + hosted launcher          root:root 755
/var/lib/openbot/                    db, vault, provider-runtimes   openbot:openbot 700
/srv/dev/                            root:dev 2775 setgid
  projects/baobivanphat-v3/          canonical checkout             ubuntu:dev 2770
  worktrees/baobivanphat-v3/<slug>/  one worktree per task          ubuntu:dev 2775
  artifacts/<date>-<slug>/           evidence that outlives a task  ubuntu:dev 2775
  ops/                               this runbook, bootstrap, units ubuntu:dev 2775
  cache/pnpm-store, ms-playwright    reinstall survives             ubuntu:dev / root:dev
  backups/<UTC stamp>/               daily state + ops bundle       ubuntu:dev 700
  backups/<UTC stamp>/               OpenBot data (root backup)     root:root  700
  secrets/                           age-encrypted vault export     root:root 2700
```

`dev` = `ubuntu` + `openbot`. Setgid dirs and `umask 002` keep new files in `dev`.

## Where work goes

- Code: `/srv/dev/projects/baobivanphat-v3` stays clean on `main`.
- A task: `git worktree add /srv/dev/worktrees/baobivanphat-v3/<slug> origin/main`, then
  work and commit there. Never commit on the main checkout.
- Evidence: `/srv/dev/artifacts/<date>-<slug>/`, never inside the repo.
- Nothing new goes in `~/OpenBot/Shared`; it is agent state and dies on reinstall.
- A new job goes into a new thread of the agent that owns it. Never continue an existing
  thread with a different job: one thread carries one task, so its history, approvals and
  evidence stay readable and a stale instruction cannot leak into unrelated work.
  (Owner rule, 2026-12-02.)

## Toolchain

- Node 26.13.1, same major as CI (`actions/setup-node` node-version 26).
- pnpm is pinned by the repo's `packageManager` through corepack (`pnpm 12.16.1`).
  Check with `pnpm -v` inside the repo; never install a global pnpm.
- Shared store: `/srv/dev/cache/pnpm-store` (`pnpm store path` confirms).
- Playwright browsers: `/srv/dev/cache/ms-playwright`, exported by `/etc/profile.d/dev-env.sh`.
- 2 vCPU: one build or e2e run at a time. Vitest `maxWorkers=2`, Playwright 1?2 workers.

## Engines

OpenBot provisions provider runtimes under `~/.config/OpenBot/provider-runtimes/`,
one version per provider, and that copy is the only one. There is no fallback tree:
a copy at a second path is how two different builds end up in one diagnosis. When a
download fails, retry it in the app or install that CLI for the `openbot` user.

## Fresh install checklist

1. Install OpenBot, then `usermod -aG dev openbot` and `bash /srv/dev/ops/bootstrap.sh`.
2. Register `/srv/dev/projects` as a library folder in OpenBot, so the app never
   needs the checkout inside its home.
3. Import the vault from `/srv/dev/secrets` before routines run.
4. Confirm `systemctl is-active openbot`, `openbot status`, and one routine firing.

## Secrets

Vault lives in the app state and dies with a reinstall. Keep an age-encrypted copy
in `/srv/dev/secrets` and off-host. Secrets never enter the repo, a worktree, an
`AGENTS.md`, or chat.

All five agents share uid `openbot`, so a 0600 file in `/var/lib/openbot` is readable by every
agent. Only the edge credentials are kept outside that reach: the R2 key in
`/root/.config/rclone/rclone.conf`. The GitHub token stays in `~/.config/gh/hosts.yml` and every
agent can read it. Per-agent secret separation is not something OpenBot supports: everything runs
as UID 1000, and the documented split is a second container, which cannot share `/srv/dev`
(docs/docker.md, "Put agents that must not share keys in different containers").

## Backup

`backup-state.timer` runs `ops/backup/backup-state.sh` once a day as user
`ubuntu`. It archives `.cloudflare/state`, bundles the ops git history, writes
SHA256SUMS, keeps 7 days, and copies off-host only when `BACKUP_RCLONE_REMOTE`
names an rclone remote. Stamps are 0700 `ubuntu:dev` (`umask 077`). It cannot read `/var/lib/openbot` (0700
`openbot:openbot`), so OpenBot app data is not covered by it.

`ops/backup/backup-openbot.sh` covers the OpenBot app data and runs as **root** from
`openbot-backup.timer` (`User=root`, daily 09:45 UTC). Root is required: all five agents run as
uid `openbot`, so a 0600 file in that home is not a boundary, and the R2 credentials must not be
readable by an agent. The unit runs `/usr/local/sbin/openbot-backup` (root:root 0755), installed
from the repo copy with
`sudo install -o root -g root -m 0755 /srv/dev/ops/backup/backup-openbot.sh /usr/local/sbin/openbot-backup`.
That gate is required because `/srv/dev/ops/backup` is group-writable by `dev` and every agent is
in `dev`: a root unit must never execute a file that an agent can replace. It snapshots `/var/lib/openbot/.config/OpenBot/openbot.db`
with the python3 sqlite3 backup API (WAL-safe, never a raw `cp`), tars
`.cloudflare/state` separately (validated: must contain the D1 metadata object,
same check as `backup-state.sh`), then packs the DB snapshot +
`openbot-vault-v1.json` + `OpenBot/Agents` + `OpenBot/Shared` into
`/srv/dev/backups/<UTC stamp>/openbot-data.tgz` with SHA256SUMS over both tars.
Stamp dirs and files are owner-only (700/600 `root:root`) because the vault secret is inside;
restore and drill therefore run as root, not as `openbot`.
Retention: 7 days, own stamps only (`find -user 0`). It uses the root-owned rclone at
`/usr/local/bin/rclone` (1.76.0),
never the distro 1.60.1-DEV: the old build gets R2 `501 NotImplemented` on the
S3 upload path (6/6 probe uploads failed, 0/6 with stable; old objects sometimes
land despite the error, so retries masked it). Copy runs with `--retries 5
--low-level-retries 10`, followed by `rclone check` (must report 0 differences).
First verified run: 2026-12-02 (`20261202T054549Z`, 28M, `integrity_check` ok,
110 tables, `projection_agents` = 5 rows, Agents = 8.6M/5 dirs = live count,
Shared = 3.3M, vault parses as JSON). Drill evidence:
`/srv/dev/artifacts/backup-restore-drill/`. Root-run proof: `20261202T061519Z`, restored by
root in `restore-drill-root.txt` (`integrity_check` ok, 110 tables, 5 agents).

Restore: `tar -xzf /srv/dev/backups/<stamp>/openbot-data.tgz -C /tmp/restore`,
then `PRAGMA integrity_check` on the extracted `openbot.db` must return `ok`
before copying anything back. Restore as root (stamps are 0700 `root:root`); never merge a live
`openbot.db-wal` over a snapshot.

Off-host: `backup-openbot.sh` copies each stamp to the private R2 bucket
`baobivanphat-backups/openbot/<stamp>/` through the rclone remote `r2`
(config at `/root/.config/rclone/rclone.conf`, 0600 `root:root`, S3 keys scoped to that bucket;
the openbot copy was removed on 2026-12-02). It keeps 7 days there too (`rclone delete --min-age 7d`).
The log stays in each stamp and the run goes to the journal. The schedule is
`openbot-backup.timer` (`OnCalendar=*-*-* 09:45:00 UTC`, `Persistent=true`); the crontab entry of
user `openbot` was removed on 2026-12-02.

`backup-state.sh` still copies off-host only when `BACKUP_RCLONE_REMOTE` is set;
that service runs as `ubuntu`, which has no rclone remote.

The script prints the D1 payload size every run. On 2026-11-29 it was 45 KB, which
means the local state holds scaffolding, not imported data: nothing valuable to
protect yet, and the ops bundle is the real reason to run it until data arrives.
Production data is protected by Cloudflare (D1 Time Travel and exports), not by this.

| What | Where |
| --- | --- |
| Repo | GitHub `HoangHuy-cgv/baobivanphat-v3`; `main` pushed, worktrees ephemeral |
| `.cloudflare/state` (gitignored miniflare state) | `/srv/dev/backups/<UTC stamp>/`, daily 02:30 UTC, 7 kept; off-host when `BACKUP_RCLONE_REMOTE` is set |
| OpenBot app data (`openbot.db` snapshot, vault, Agents, Shared, plus separate `cloudflare-state.tgz` with D1 metadata) | `/srv/dev/backups/<UTC stamp>/`, via `backup-openbot.sh` as **root** (`openbot-backup.timer`, 09:45 UTC), 7 kept locally and in R2 `baobivanphat-backups/openbot/` (root-owned rclone `/usr/local/bin/rclone`, `rclone check` 0 diffs), stamps 0700 `root:root` |
| Vault | age-encrypted, off-host |
| Ops (this dir) | GitHub `HoangHuy-cgv/vps-ops` (public, sanitized: no host address, no account email) |

`d1-backup.timer` was removed on 2026-11-29: it pointed at a script that no longer
existed. Replace it with a timer that exports `.cloudflare/state`; do not re-add a
timer without checking `systemctl --user list-timers`.

## Routine

- `pnpm store prune` monthly; `pnpm store path` must stay on `/srv/dev/cache`.
- `journalctl --disk-usage` under 500M (`SystemMaxUse=500M`).
- `df -h /` above 20% free; `free -m` shows build headroom.
- `openbot-dev-sweep.timer` runs hourly: no vite or workerd older than 15 minutes
  without a parent. A kill there means a turn ended without stopping its server.
- `memory.peak` under 90% of `MemoryMax`, `memory.swap.current` near zero. Reset the
  peak after a known-good day: `echo 0 > /sys/fs/cgroup/system.slice/openbot.service/memory.peak`.
- `docker` is intentionally absent.

## Verify

```bash
ls -ld /srv/dev /srv/dev/projects /srv/dev/secrets
getent group dev
sudo -u openbot git -C /srv/dev/projects/baobivanphat-v3 status -sb
sudo -u ubuntu bash -lc 'cd /srv/dev/projects/baobivanphat-v3 && pnpm -v && pnpm store path'
stat -c '%A %U:%G %n' /srv/dev/worktrees/baobivanphat-v3
systemctl show openbot -p MemoryHigh -p MemoryMax -p MemorySwapMax -p CPUQuota -p TasksMax -p UMask
systemctl list-timers openbot-dev-sweep.timer --no-pager
echo "$PLAYWRIGHT_BROWSERS_PATH"
systemctl is-active openbot 2>/dev/null || echo "openbot not installed"
```

## Current install (updated 2026-12-01)

| Item | Value |
| --- | --- |
| OpenBot | 0.81.3, self-hosted (`/opt/OpenBot/hosted/mode` = `self`) |
| Account | the owner's OpenBot account |
| Server name | `VPS-Cloud`, online |
| Units | `openbot.service` + `openbot-update*.timer/path` + `openbot-dev-sweep.timer` |
| GitHub | agent runs `gh` as `HoangHuy-cgv`; token copied to `~/.config/gh/hosts.yml` (0600) plus the credential helper, so `git push` from the agent works |
| Managed runtimes | `opencode` 2.4.3 and `bun` 1.4.5 under `~/.config/OpenBot/provider-runtimes` |

`/opt/engines` was deleted on 2026-11-29; runtimes now live under
`~/.config/OpenBot/provider-runtimes`. Pi and Gemini are downloaded from the app
when they are first connected.

Limits live in `/etc/systemd/system/openbot.service.d/50-host-limits.conf`, not in
the unit: `openbot-update.service` rewrites the unit from the release and a drop-in
survives that. The old `MemoryMax=90%` cap put this 2 vCPU box at the 8-turn tier; the drop-in
below replaced it with 5 GB and 2 turns. The old cap was reached once, on 2026-11-30,
by four leaked dev servers rather than by turns. See Limits and concurrency below.

Steps that only the app can do: add `/srv/dev/projects` as a library folder,
connect the OpenCode provider, and import the vault.

## Division of labour

| Layer | Where | What it owns |
| --- | --- | --- |
| Brain | this VPS | agent turns, edits, `pnpm check`, evidence, routines |
| CI | GitHub Actions | `pnpm check`, the browser suite, the gate before merge |
| CD | Cloudflare | deploy on merge |

The VPS has 2 vCPU. A full browser suite on it costs minutes of both cores and blocks every other turn,
and it proves nothing that CI does not prove better. Agents run `pnpm check` once on the final diff; CI runs the browser suite and the
gate. Use the local browser suite only for one affected spec to reproduce a CI
failure that needs a running app.

## Limits and concurrency

The unit file is vendor-owned, so host limits go in a drop-in:

| Setting | Value | Why |
| --- | --- | --- |
| `MemoryHigh` | `4G` | reclaim starts 1.8 GiB above the measured 2.2 GiB peak |
| `MemoryMax` | `5G` | hard wall, leaves 2.6 GiB of 7.6 GiB for page cache and sshd |
| `MemorySwapMax` | unset | vendor guard: use all swap, pick the OOM victim by `oom_score_adj` |
| `CPUQuota` | `150%` | 2 vCPU minus half a core for sshd, journald and the kernel |
| `TasksMax` | `4096` | the unit default is the kernel pid ceiling, not a budget |
| `UMask` | `0027` | openbot writes 0600 by default and the dev group must still read |

Measured 2026-11-30 over 677 samples: the app peaks at 2.2 GiB RSS with two active
turns and 41% of the host CPU. Two turns run in parallel because a turn waits on the
model; a build does not. Two builds at once saturate both cores and stall the main
loop (10.7 s measured), so a heavy command takes a lock:

    flock /run/lock/dev-build.lock pnpm check

Server settings > Agents > Threads at the same time is pinned to 2, not Automatic.
The app derives the automatic value from cgroup memory (5 GiB or less gives 2, 10 GiB
or less gives 8, above that 16), so raising `MemoryMax` later would silently multiply
concurrency on a 2 vCPU box. The file is watched live:
`~/.config/OpenBot/openbot-host-turn-limits-v1.json`.

Never run the browser suite here except to reproduce a CI failure. `pnpm check` does
not include it; `pnpm test:e2e` does, and each run used to leave a vite + workerd pair
holding a port, 260 MiB RSS and its swap inside this cgroup. `scripts/run-e2e.mjs` now
kills the process group, and `openbot-dev-sweep.timer` kills a dev server that a
finished turn left with no parent.

## Worktrees

`/srv/dev/worktrees/baobivanphat-v3/` is 2775 setgid and owned by openbot, so both
users traverse it; 2700 breaks `ubuntu` and a checkout that only the agent can read is
a checkout nobody can audit. One worktree per active task or PR, removed in the turn that merges it. Keep at
most 3 open PRs; builds are serialized with `flock`, because two full builds at once
saturate both cores. A worktree that outlives its PR still keeps a full node_modules
and a dev server alive.

## Providers: OpenCode and Antigravity only

Pi was removed on 2026-11-29. Its model catalog listed the same DeepSeek models as
the OpenCode provider, so the picker showed two entries for one model, and the agent
already ran `opencode-go/deepseek-v4.1-flash`. Two engines that serve the same model
is a choice nobody should have to make per chat.

Kept: `opencode` 2.4.3 (primary, OpenCode Go key) and `antigravity` 1.5.20 (Gemini).
The removed setup steps are in git history of this file (`git log -S "opencode-go"`),
in case Pi comes back.
