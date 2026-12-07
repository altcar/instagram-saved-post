#!/usr/bin/env bash
# Refresh, download/unsave and upload the non-Instagram archives.
# Runs their own archivers under their existing locks, then mirrors new media
# into the public dataset.  Instagram has its own pipeline (run_accounts.py).
set -u
ROOT="/mnt/friendly/save/devdrive/_organized/archives/instagram save"
LOG=/tmp/opencode/other_pipeline.log
cd "$ROOT" || exit 1
mkdir -p /tmp/opencode
exec 9>/tmp/opencode/other_pipeline.lock
flock -n 9 || exit 0

if [ -f /tmp/opencode/hf.env ]; then
  set -a; . /tmp/opencode/hf.env; set +a
fi
export HF_HUB_DISABLE_PROGRESS_BARS=1
PY=/tmp/opencode/igvenv/bin/python

echo "=== $(date -Is) other platforms start ===" >> "$LOG"

run_archiver() {
  local dir="$1" lock="$2"
  [ -d "$dir" ] || return 0
  ( cd "$dir" && flock -n "$lock" ./cron-run.sh ) >> "$LOG" 2>&1 || true
}

run_archiver /home/over/opencode-linux-x64/x-archiver      /tmp/x-archive/cron.lock
run_archiver /home/over/opencode-linux-x64/threads-archiver /tmp/threads-archive/cron.lock
run_archiver /home/over/opencode-linux-x64/reddit-archiver  /tmp/reddit-archive/cron.lock
if [ -x /home/over/rednote-favorites/rednote_sync.py ]; then
  timeout 1800 /home/over/rednote-favorites/rednote_sync.py >> "$LOG" 2>&1 || true
fi

# Upload every platform, looping the big ones until no pending media remains.
for platform in reddit threads rednote; do
  "$PY" publish/hf_bulk_upload.py --platform "$platform" --resume \
      --target-mb 1000 --apply >> "$LOG" 2>&1 || true
done
for i in 1 2 3 4 5 6; do
  out=$("$PY" publish/hf_bulk_upload.py --platform x --resume \
        --target-mb 1000 --apply 2>&1)
  printf '%s\n' "$out" >> "$LOG"
  printf '%s' "$out" | grep -q "nothing left to upload" && break
done

echo "=== $(date -Is) other platforms done ===" >> "$LOG"

# Rebuild and deploy right after the uploads so counts and the canonical
# per-source order converge on the site the same day.  run_site_publish.sh
# takes its own lock and also runs the parity check.
"/mnt/friendly/save/devdrive/_organized/archives/instagram save/run_site_publish.sh" || true
