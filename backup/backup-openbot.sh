#!/usr/bin/env bash
# On-host + off-host backup of OpenBot app data. Runs as user openbot (no root).
# Snapshot DB consistently via sqlite3 backup API (WAL-safe, never a raw `cp`),
# tar `.cloudflare/state` (validated: must contain D1 metadata, same check as
# backup-state.sh), then pack the DB snapshot + vault + Agents + Shared into
# /srv/dev/backups/<UTC stamp>/ with SHA256SUMS. Stamp dirs/files are
# owner-only (700/600) because the vault secret is inside.
# Off-host: `rclone copy` + `rclone check` to r2:baobivanphat-backups/openbot
# using the stable rclone at ~/.local/bin (1.76.0); the distro 1.60.1-DEV
# build gets R2 `501 NotImplemented` on the S3 upload path (see artifacts
# backup-restore-drill/rclone-501-probe.txt). Override with BACKUP_R2_TARGET
# or RCLONE_BIN. Retention: 7 days, on-host and on R2.
set -euo pipefail
umask 077

SRC_DB=/var/lib/openbot/.config/OpenBot/openbot.db
SRC_VAULT=/var/lib/openbot/.config/OpenBot/openbot-vault-v1.json
SRC_DATA_DIR=/var/lib/openbot/OpenBot
REPO=/srv/dev/projects/baobivanphat-v3
DEST=/srv/dev/backups
KEEP_DAYS=7
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
OUT=$DEST/$STAMP
LOG=$OUT/backup-openbot.log

mkdir -p "$OUT"
chmod 700 "$OUT"
: > "$LOG"
chmod 600 "$LOG"

exec > >(tee -a "$LOG") 2>&1

echo "backup-openbot start $STAMP host=$(hostname) user=$(whoami)"

for f in "$SRC_DB" "$SRC_VAULT" "$SRC_DATA_DIR/Agents" "$SRC_DATA_DIR/Shared"; do
  [ -e "$f" ] || { echo "missing source: $f" >&2; exit 1; }
done

RCLONE_BIN="${RCLONE_BIN:-$HOME/.local/bin/rclone}"
[ -x "$RCLONE_BIN" ] || RCLONE_BIN="$(command -v rclone || true)"
echo "rclone: ${RCLONE_BIN:-none} ($("$RCLONE_BIN" --version 2>/dev/null | head -1 || echo 'not runnable'))"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
chmod 700 "$STAGE"

echo "snapshotting DB via sqlite3 backup API..."
python3 - "$SRC_DB" "$STAGE/openbot.db" <<'PY'
import sqlite3, sys
src, dst = sys.argv[1], sys.argv[2]
s = sqlite3.connect(f"file:{src}?mode=ro", uri=True, timeout=30)
d = sqlite3.connect(dst, timeout=30)
with d:
    s.backup(d)
d.close()
s.close()
PY
chmod 600 "$STAGE/openbot.db"

cp -p "$SRC_VAULT" "$STAGE/openbot-vault-v1.json"
chmod 600 "$STAGE/openbot-vault-v1.json"

echo "creating openbot-data.tgz..."
tar -czf "$OUT/openbot-data.tgz" \
  -C "$STAGE" openbot.db openbot-vault-v1.json \
  -C "$SRC_DATA_DIR" Agents Shared
chmod 600 "$OUT/openbot-data.tgz"

if [ -d "$REPO/.cloudflare/state" ]; then
  echo "packing .cloudflare/state..."
  tar -C "$REPO" -czf "$OUT/cloudflare-state.tgz" .cloudflare/state
  chmod 600 "$OUT/cloudflare-state.tgz"
  tar -tzf "$OUT/cloudflare-state.tgz" > "$STAGE/state-files.txt"
  grep -q 'd1/miniflare-D1DatabaseObject/metadata.sqlite' "$STAGE/state-files.txt" \
    || { echo "state archive has no D1 object; refusing to ship it" >&2; exit 1; }
  echo "state payload: $(du -h "$OUT/cloudflare-state.tgz" | cut -f1)"
else
  echo "WARNING: $REPO/.cloudflare/state missing; shipping app data only" >&2
fi

( cd "$OUT" && sha256sum openbot-data.tgz cloudflare-state.tgz > SHA256SUMS )
chmod 600 "$OUT/SHA256SUMS"

echo "wrote $OUT ($(du -sh "$OUT" | cut -f1))"
sha256sum "$OUT"/openbot-data.tgz "$OUT"/cloudflare-state.tgz

# Retention: keep last KEEP_DAYS of timestamp dirs (shared DEST with backup-state.sh).
find "$DEST" -mindepth 1 -maxdepth 1 -type d -name '20*' -mtime +"$KEEP_DAYS" -exec rm -rf {} +

# Off-host copy to Cloudflare R2. The bucket is private and R2 encrypts at
# rest; the vault secret inside means the remote stays owner-only.
R2_TARGET=${BACKUP_R2_TARGET:-r2:baobivanphat-backups/openbot}
if [ -n "${RCLONE_BIN:-}" ] && "$RCLONE_BIN" listremotes 2>/dev/null | grep -qx 'r2:'; then
  # The log is still open under tee here, so leave it off the remote.
  "$RCLONE_BIN" copy "$OUT" "$R2_TARGET/$STAMP" --checksum --exclude '*.log' \
    --retries 5 --low-level-retries 10
  echo "copied to $R2_TARGET/$STAMP"
  "$RCLONE_BIN" check "$OUT" "$R2_TARGET/$STAMP" --exclude '*.log'
  echo "rclone check: 0 differences"
  "$RCLONE_BIN" delete "$R2_TARGET" --min-age "${KEEP_DAYS}d" 2>/dev/null || true
  "$RCLONE_BIN" rmdirs "$R2_TARGET" --leave-root 2>/dev/null || true
else
  echo "off-host copy skipped: no rclone remote named r2"
fi

echo "backup-openbot done"
