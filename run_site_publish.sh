#!/usr/bin/env bash
# Rebuild the unified site from the current HF manifest and deploy to gh-pages.
set -u
ROOT="/mnt/friendly/save/devdrive/_organized/archives/instagram save"
cd "$ROOT" || exit 1
LOG=/tmp/opencode/site_publish.log
exec 9>/tmp/opencode/site_publish.lock
flock -n 9 || exit 0
{
  echo "=== $(date -Is) build ==="
  /mnt/friendly/igmlvenv/bin/python publish/build_unified.py
  echo "=== $(date -Is) deploy ==="
  bash publish/deploy_unified.sh
  echo "=== $(date -Is) parity ==="
  /mnt/friendly/igmlvenv/bin/python publish/verify_parity.py \
    >> /tmp/opencode/parity.log 2>&1 || true
} >> "$LOG" 2>&1
