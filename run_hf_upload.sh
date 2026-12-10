#!/usr/bin/env bash
# Keep uploading Instagram media to Hugging Face until everything is there.
#
# The uploader does one ~1 GB commit per invocation, so this loops batches for
# up to ~55 minutes per run (cron re-invokes it every 10 minutes, and the lock
# makes overlapping runs impossible).  It stops early only when a batch makes
# no progress or the account quota is reached.
set -u

ROOT="/mnt/friendly/save/devdrive/_organized/archives/instagram save"
cd "$ROOT" || exit 1

if [ -f /tmp/opencode/hf.env ]; then
    set -a
    . /tmp/opencode/hf.env
    set +a
fi

# Keep the log readable: the bucket mirror and upload progress bars are huge.
export HF_HUB_DISABLE_PROGRESS_BARS=1

exec 9>/tmp/opencode/hf_upload.lock
if ! flock -n 9; then
    exit 0
fi

LOG=/tmp/opencode/hf_resume.log
END=$((SECONDS + 3300))
while [ "$SECONDS" -lt "$END" ]; do
    out=$(timeout 900 /mnt/friendly/igmlvenv/bin/python publish/hf_bulk_upload.py \
        --platform instagram-archive --resume --target-mb 1000 --apply 2>&1)
    printf '%s\n' "$out" >> "$LOG"
    if printf '%s' "$out" | grep -q "committed:"; then
        continue
    fi
    if printf '%s' "$out" | grep -qi "quota\|402\|403\|repository limit"; then
        echo "=== $(date -Is) stopping: hub quota/limits ===" >> "$LOG"
        break
    fi
    echo "=== $(date -Is) stopping: batch made no progress ===" >> "$LOG"
    break
done

# Reconcile the public bucket against the dataset (server-side copy, no
# bandwidth).  The uploader mirrors each batch inline; this catches anything a
# failed mirror call left behind.
if [ -n "${SAVED_USE_BUCKET:-}" ]; then
    timeout 900 /mnt/friendly/igmlvenv/bin/python publish/sync_bucket.py --apply --quiet \
        >> "$LOG" 2>&1 || true
fi
