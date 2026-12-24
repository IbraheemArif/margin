#!/bin/bash
# Asks GitHub for its checks of exactly one commit, and fails unless they ended with success.
# Use: check-github.sh [commit]. Without one it is about the commit that is checked out. Needs gh, signed in.
#
# A run that was called off or ran out of time has not passed, whatever it had got to by then, and the same step on
# another Mac doesn't make up for it. Of each kind of run the newest counts, so one that was started again can.
# Prints a line for each: what started it, and where it is.
set -euo pipefail
cd "$(dirname "$0")/.."

commit="$(git rev-parse --verify "${1:-HEAD}^{commit}")"
runs="$(gh run list --workflow ci.yml --commit "$commit" --limit 100 \
  --json event,status,conclusion,url,createdAt \
  --jq 'group_by(.event) | map(max_by(.createdAt)) | .[] | [.event, .status, .conclusion, .url] | join("|")')"

grep -q "^push|" <<<"$runs" || {
  echo "GitHub has no checks of a push of $commit. Push it and wait for them." >&2
  exit 1
}
failed=0
while IFS="|" read -r event status conclusion url; do
  if [[ "$status" != completed ]]; then
    echo "The checks on GitHub aren't over yet ($event): $url" >&2
    failed=1
  elif [[ "$conclusion" != success ]]; then
    echo "The checks on GitHub ended with \"$conclusion\" and not with success ($event): $url" >&2
    failed=1
  else
    echo "$event: $url"
  fi
done <<<"$runs"
exit "$failed"
