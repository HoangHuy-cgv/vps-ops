#!/usr/bin/env bash
# Back up what this host cannot rebuild: the local Cloudflare state and the ops repo.
# The app repo is on GitHub; these two are not.
set -euo pipefail
umask 077

REPO=/srv/dev/projects/baobivanphat-v3
DEST=/srv/dev/backups
KEEP_DAYS=7
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
OUT=$DEST/$STAMP

mkdir -p "$OUT"

# 1. Miniflare state: D1, KV, R2, Durable Objects, traces. Gitignored; some of it
#    is imported real data once a dev server has run.
tar -C "$REPO" -czf "$OUT/cloudflare-state.tgz" .cloudflare/state
tar -tzf "$OUT/cloudflare-state.tgz" > "$OUT/state-files.txt"
grep -q 'd1/miniflare-D1DatabaseObject/metadata.sqlite' "$OUT/state-files.txt" \
  || { echo "state archive has no D1 object; refusing to call this a backup" >&2; exit 1; }

# State the D1 payload size, so the log says whether there is data to protect or only scaffolding.
d1_bytes=$(find "$REPO/.cloudflare/state/v3/d1" -type f -printf '%s\n' | awk '{s+=$1} END {print s+0}')
if [ "$d1_bytes" -gt 65536 ]; then
  echo "d1 payload: ${d1_bytes} bytes (has data)"
else
  echo "d1 payload: ${d1_bytes} bytes (empty: nothing imported yet)"
fi

# 2. Ops: runbook, bootstrap, units, this script. No remote yet, so the bundle is the copy.
git -C /srv/dev/ops bundle create "$OUT/ops.bundle" --all >/dev/null
git bundle list-heads "$OUT/ops.bundle" >/dev/null

( cd "$OUT" && sha256sum cloudflare-state.tgz ops.bundle > SHA256SUMS )
echo "wrote $OUT ($(du -sh "$OUT" | cut -f1))"

# 3. Retention. Only this user's stamp dirs: openbot's backup-openbot.sh dirs
#    are 700 openbot:dev, so rm as ubuntu fails and `set -e` would skip step 4.
#    backup-openbot.sh prunes its own dirs on the same retention.
find "$DEST" -mindepth 1 -maxdepth 1 -type d -name '20*' -user "$(id -un)" -mtime +"$KEEP_DAYS" -exec rm -rf {} +

# 4. Off-host copy, only when a remote is configured.
if [ -n "${BACKUP_RCLONE_REMOTE:-}" ]; then
  rclone copy "$OUT" "${BACKUP_RCLONE_REMOTE}:vps-cloud/$STAMP" --checksum
  echo "copied to ${BACKUP_RCLONE_REMOTE}:vps-cloud/$STAMP"
else
  echo "off-host copy skipped: set BACKUP_RCLONE_REMOTE (rclone remote) to enable it"
fi
