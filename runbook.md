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
| Vendor software | `/opt/openbot` | root | yes, reinstall |
| Service state | `/var/lib/openbot` (home), `/srv/openbot-hosted` | openbot | yes, after vault export |
| Assets | `/srv/dev` | group `dev` | no |

The agent's home is cache, not storage. Nothing authoritative lives under
`/var/lib/openbot`.

## Tree

```
/opt/openbot/                        app + hosted launcher          root:root 755
/var/lib/openbot/                    db, vault, provider-runtimes   openbot:openbot 700
/srv/dev/                            root:dev 2775 setgid
  projects/baobivanphat-v3/          canonical checkout             ubuntu:dev 2770
  worktrees/baobivanphat-v3/<slug>/  one worktree per task          ubuntu:dev 2775
  artifacts/<date>-<slug>/           evidence that outlives a task  ubuntu:dev 2775
  ops/                               this runbook, bootstrap, units ubuntu:dev 2775
  cache/pnpm-store, ms-playwright    reinstall survives             ubuntu:dev / root:dev
  backups/<UTC stamp>/               daily state + ops bundle       ubuntu:dev 2775
  secrets/                           age-encrypted vault export     root:root 2700
```

`dev` = `ubuntu` + `openbot`. Setgid dirs and `umask 002` keep new files in `dev`.

## Where work goes

- Code: `/srv/dev/projects/baobivanphat-v3` stays clean on `main`.
- A task: `git worktree add /srv/dev/worktrees/baobivanphat-v3/<slug> origin/main`, then
  work and commit there. Never commit on the main checkout.
- Evidence: `/srv/dev/artifacts/<date>-<slug>/`, never inside the repo.
- Nothing new goes in `~/OpenBot/Shared`; it is agent state and dies on reinstall.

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

## Backup

`backup-state.timer` runs `ops/backup/backup-state.sh` once a day. It archives
`.cloudflare/state`, bundles the ops git history, writes SHA256SUMS, keeps 7 days,
and copies off-host only when `BACKUP_RCLONE_REMOTE` names an rclone remote.

The script prints the D1 payload size every run. On 2026-11-29 it was 45 KB, which
means the local state holds scaffolding, not imported data: nothing valuable to
protect yet, and the ops bundle is the real reason to run it until data arrives.
Production data is protected by Cloudflare (D1 Time Travel and exports), not by this.

| What | Where |
| --- | --- |
| Repo | GitHub `HoangHuy-cgv/baobivanphat-v3`; `main` pushed, worktrees ephemeral |
| `.cloudflare/state` (gitignored miniflare state) | `/srv/dev/backups/<UTC stamp>/`, daily 02:30 UTC, 7 kept; off-host when `BACKUP_RCLONE_REMOTE` is set |
| Vault | age-encrypted, off-host |
| Ops (this dir) | GitHub `HoangHuy-cgv/vps-ops` (public, sanitized: no host address, no account email) |

`d1-backup.timer` was removed on 2026-11-29: it pointed at a script that no longer
existed. Replace it with a timer that exports `.cloudflare/state`; do not re-add a
timer without checking `systemctl --user list-timers`.

## Routine

- `pnpm store prune` monthly; `pnpm store path` must stay on `/srv/dev/cache`.
- `journalctl --disk-usage` under 500M (`SystemMaxUse=500M`).
- `df -h /` above 20% free; `free -m` shows build headroom.
- `docker` is intentionally absent.

## Verify

```bash
ls -ld /srv/dev /srv/dev/projects /srv/dev/secrets
getent group dev
sudo -u ubuntu git -C /srv/dev/projects/baobivanphat-v3 status -sb
sudo -u ubuntu bash -lc 'cd /srv/dev/projects/baobivanphat-v3 && pnpm -v && pnpm store path'
echo "$PLAYWRIGHT_BROWSERS_PATH"
systemctl is-active openbot 2>/dev/null || echo "openbot not installed"
```

## Installed 2026-11-29

| Item | Value |
| --- | --- |
| OpenBot | 0.81.1, self-hosted (`/opt/openbot/hosted/mode` = `self`) |
| Account | the owner's OpenBot account |
| Server name | `VPS-Cloud`, online |
| Units | `openbot.service` + `openbot-update*.timer/path` |
| GitHub | agent runs `gh` as `HoangHuy-cgv`; token copied to `~/.config/gh/hosts.yml` (0600) plus the credential helper, so `git push` from the agent works |
| Managed runtimes | `opencode` 2.4.2 and `bun` 1.4.5 under `~/.config/OpenBot/provider-runtimes` |

`/opt/engines` was deleted on 2026-11-29 (opencode 2.4.2, bun 1.4.5, pi 1.7.0,
agy 1.5.20). Pi and Gemini are downloaded from the app when they are first connected.

Memory: `MemoryMax=90%`, so the server starts 8 turns at a time on this 8 GiB box.
That is too many for a 2 vCPU build host; set `MemoryMax=5G` in a drop-in to get the
2-turn tier before running agent builds.

Steps that only the app can do: add `/srv/dev/projects` as a library folder,
connect the OpenCode provider, and import the vault.

## Division of labour

| Layer | Where | What it owns |
| --- | --- | --- |
| Brain | this VPS | agent turns, edits, targeted checks, evidence, routines |
| CI | GitHub Actions | `pnpm check`, the browser suite, the gate before merge |
| CD | Cloudflare | deploy on merge |

The VPS has 2 vCPU. A full `pnpm check` (build + browser suite) on it costs minutes
of both cores and blocks every other turn, and it proves nothing that CI does not
prove better. Agents run a targeted check (`vitest run <file>`, `tsc` on the touched
project) and let CI run the gate. Use the local browser suite only to reproduce a CI
failure that needs a running app.

## Concurrency

Measured 2026-11-29: OpenBot idles at about 1.1 GB RSS (Electron + Xvfb + cua-driver),
6.3 GB available, 2 GB swap. The binding limit is the 2 vCPU, not RAM.

- Set Server settings > Agent defaults > Threads at the same time to 4.
- Keep `MemoryMax=90%`. It is the guard that stops an OOM, not a budget to spend.
  Lowering it to 5 GB would cap the app below four turns plus a test spike.

## Providers: OpenCode and Antigravity only

Pi was removed on 2026-11-29. Its model catalog listed the same DeepSeek models as
the OpenCode provider, so the picker showed two entries for one model, and the agent
already ran `opencode-go/deepseek-v4.1-flash`. Two engines that serve the same model
is a choice nobody should have to make per chat.

Kept: `opencode` 2.4.2 (primary, OpenCode Go key) and `antigravity` 1.5.20 (Gemini).
The removed setup steps are in git history of this file (`git log -S "opencode-go"`),
in case Pi comes back.
