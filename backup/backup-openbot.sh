#!/usr/bin/env bash
# On-host backup of OpenBot app data. Runs as user openbot (no root).
# Snapshot DB consistently via sqlite3 backup API (WAL-safe), then tar
# Agents + Shared + vault + DB snapshot. Off-host copy is disabled:
# no rclone remote is configured yet.
set -euo pipefail
umask 077

SRC_DB=/var/lib/openbot/.config/OpenBot/openbot.db
SRC_VAULT=/var/lib/openbot/.config/OpenBot/openbot-vault-v1.json
SRC_DATA_DIR=/var/lib/openbot/OpenBot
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

( cd "$OUT" && sha256sum openbot-data.tgz > SHA256SUMS )
chmod 600 "$OUT/SHA256SUMS"

echo "wrote $OUT/openbot-data.tgz ($(du -h "$OUT/openbot-data.tgz" | cut -f1))"
sha256sum "$OUT/openbot-data.tgz"

# Retention: keep last KEEP_DAYS of timestamp dirs (shared DEST with backup-state.sh).
find "$DEST" -mindepth 1 -maxdepth 1 -type d -name '20*' -mtime +"$KEEP_DAYS" -exec rm -rf {} +

# 5. Off-host copy to Cloudflare R2. The bucket is private and R2 encrypts at
#    rest; the vault secret inside means the remote stays owner-only.
R2_TARGET=${BACKUP_R2_TARGET:-r2:baobivanphat-backups/openbot}
if command -v rclone >/dev/null 2>&1 && rclone listremotes 2>/dev/null | grep -qx 'r2:'; then
  # The log is still open under tee here, so leave it off the remote.
  rclone copy "$OUT" "$R2_TARGET/$STAMP" --checksum --exclude '*.log'
  echo "copied to $R2_TARGET/$STAMP"
  rclone delete "$R2_TARGET" --min-age "${KEEP_DAYS}d" 2>/dev/null || true
  rclone rmdirs "$R2_TARGET" --leave-root 2>/dev/null || true
else
  echo "off-host copy skipped: no rclone remote named r2"
fi

echo "backup-openbot done"
