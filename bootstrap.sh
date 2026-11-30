#!/usr/bin/env bash
# Idempotent host bootstrap for VPS-Cloud. Rebuilds the layout in runbook.md.
# Run as ubuntu: bash /srv/dev/ops/bootstrap.sh
set -euo pipefail

SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo"
GROUP=dev
REPO=/srv/dev/projects/baobivanphat-v3

say() { printf '%-28s %s\n' "$1" "$2"; }

getent group "$GROUP" >/dev/null || $SUDO groupadd "$GROUP"
$SUDO usermod -aG "$GROUP" ubuntu
id openbot >/dev/null 2>&1 && $SUDO usermod -aG "$GROUP" openbot

$SUDO install -d -o root -g "$GROUP" -m 2775 /srv/dev
for d in projects worktrees artifacts ops cache; do
  $SUDO install -d -o ubuntu -g "$GROUP" -m 2775 "/srv/dev/$d"
done
$SUDO install -d -o root -g root -m 2700 /srv/dev/secrets
$SUDO install -d -o ubuntu -g "$GROUP" -m 2775 /srv/dev/cache/pnpm-store
$SUDO install -d -o root   -g "$GROUP" -m 2775 /srv/dev/cache/ms-playwright

for d in projects worktrees artifacts cache; do
  $SUDO chgrp -R "$GROUP" "/srv/dev/$d"
  $SUDO chmod -R g+rwX "/srv/dev/$d"
  $SUDO find "/srv/dev/$d" -type d -exec chmod g+s {} +
done
$SUDO chmod -R g+rX /srv/dev/cache/ms-playwright

command -v corepack >/dev/null 2>&1 || $SUDO npm i -g corepack
$SUDO corepack enable --install-directory /usr/local/bin >/dev/null

if [ -f "$REPO/package.json" ]; then
  pm=$(node -p "require('$REPO/package.json').packageManager")
  ( cd "$REPO" && corepack prepare "$pm" --activate >/dev/null )
  say "pnpm" "$(cd "$REPO" && pnpm -v)"
else
  say "pnpm" "repo missing at $REPO"
fi

if id openbot >/dev/null 2>&1 && [ -d "$REPO" ]; then
  $SUDO chown -R openbot:"$GROUP" "$REPO"
  say "repo owner" "openbot:$GROUP"
  $SUDO -u openbot git -C "$REPO" config core.sharedRepository group
fi

[ -f /etc/profile.d/dev-env.sh ] || printf 'export PLAYWRIGHT_BROWSERS_PATH=/srv/dev/cache/ms-playwright\n' | $SUDO tee /etc/profile.d/dev-env.sh >/dev/null

say "group" "$(getent group "$GROUP" | cut -d: -f4)"
say "tree" "$(stat -c '%A %U:%G' /srv/dev /srv/dev/projects | tr '\n' ' ')"
say "store" "$(cd "$REPO" 2>/dev/null && pnpm store path || echo missing)"
if systemctl is-active --quiet openbot 2>/dev/null; then say "openbot" "active"; else say "openbot" "not installed"; fi
say "disk free" "$(df -h / | awk 'NR==2 {print $4}')"

case "$(systemctl is-active openbot 2>/dev/null || true)" in
  active|activating) exit 0 ;;
  *) echo "openbot is not running; finish the fresh-install checklist in runbook.md" ;;
esac
