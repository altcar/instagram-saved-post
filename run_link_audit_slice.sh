#!/usr/bin/env bash
# One day-slice of the link audit.
#
# The full audit touches ~26,000 URLs; doing that in one burst is effectively a
# small DoS against Hugging Face.  This wrapper checks one tenth of each source
# per day (day-of-year modulo 10) with low concurrency, so the whole archive is
# verified roughly every ten days without hammering the dataset.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

SHARDS="${AUDIT_SHARDS:-10}"
SHARD=$(( 10#$(date +%j) % SHARDS ))
PYTHON="${PYTHON:-/mnt/friendly/igmlvenv/bin/python}"
[ -x "$PYTHON" ] || PYTHON=python3
mkdir -p publish/audits

# Never run two audits at once.
if pgrep -f '[a]udit_links.py' >/dev/null; then
  echo "$(date -Is) audit already running, skipping shard $SHARD"
  exit 0
fi

echo "$(date -Is) link audit shard $SHARD/$SHARDS"
"$PYTHON" publish/audit_links.py \
  --shards "$SHARDS" --shard "$SHARD" --workers 3 \
  --out-json "publish/audits/link_audit_shard${SHARD}.json" \
  --out-md "publish/audits/LINK_AUDIT_shard${SHARD}.md"
echo "$(date -Is) shard $SHARD done"
