#!/usr/bin/env bash
# Daily media repair + pagination guard, run after the 05:35 site publish.
# Media is repaired first so the pagination check can publish the result.
set -u
ROOT="/mnt/friendly/save/devdrive/_organized/archives/instagram save"
PY="${IGPY:-/mnt/friendly/igmlvenv/bin/python}"
LOG_DIR=/tmp/opencode
mkdir -p "$LOG_DIR"
cd "$ROOT" || exit 1
exec 9>"$LOG_DIR/daily_repairs.lock"
flock -n 9 || exit 0

if [ -f "$LOG_DIR/hf.env" ]; then
  set -a; . "$LOG_DIR/hf.env"; set +a
fi
if [ -f "$LOG_DIR/drive_secrets.json" ] && [ -z "${HF_TOKEN:-}" ]; then
  HF_TOKEN=$("$PY" -c 'import json;print(json.load(open("/tmp/opencode/drive_secrets.json")).get("HF_TOKEN") or "")')
  export HF_TOKEN
fi
export HF_HUB_DISABLE_PROGRESS_BARS=1

echo "=== $(date -Is) fix_media start ===" >> "$LOG_DIR/fix_media.log"
"$PY" scripts/fix_media.py --apply --platform all >> "$LOG_DIR/fix_media.log" 2>&1
media_rc=$?
echo "=== $(date -Is) fix_media exit=$media_rc ===" >> "$LOG_DIR/fix_media.log"

echo "=== $(date -Is) pagination start ===" >> "$LOG_DIR/pagination.log"
"$PY" scripts/check_pagination.py --fix >> "$LOG_DIR/pagination.log" 2>&1
pagination_rc=$?
echo "=== $(date -Is) pagination exit=$pagination_rc ===" >> "$LOG_DIR/pagination.log"

exit "$pagination_rc"
