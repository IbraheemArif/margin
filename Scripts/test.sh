#!/bin/bash
# Runs the tests, in two processes one after the other: everything else, and then the window by itself.
# Beside hundreds of others, which take every thread there is, the window would wait seconds for its files.
#
#   Scripts/test.sh          both
#   Scripts/test.sh quick    everything but the window
#   Scripts/test.sh window   the window
#
# Anything after that goes to `swift test`. What failed is said again at the end, in a few lines.
set -uo pipefail
cd "$(dirname "$0")/.."

window='^MarginAppTests\.WindowTests/'
part="${1:-all}"
[[ $# -eq 0 ]] || shift

run() {
  local name="$1" log status
  shift
  log="$(mktemp -t "margin-tests")"
  swift test "$@" 2>&1 | tee "$log"
  status=$?
  # A process that ends before its tests do can still say that all is well.
  if ! grep -qE 'Test run with [1-9][0-9]* tests? .*passed after' "$log" && [[ $status -eq 0 ]]; then
    echo "No test ran, or they ended before they were done and said nothing about it."
    status=70
  fi
  if [[ $status -ne 0 ]]; then
    printf '\n%s\n' "What failed ($name):"
    # A test of the window can't say its name, because it doesn't work from a task. It is the last one that began.
    awk '
      /^◇ Test .* started\.$/ && !/^◇ Test (run|case)/ { last = $0; sub(/^◇ Test /, "", last); sub(/ started\.$/, "", last) }
      /^✘ Test .* recorded an issue/ {
        line = substr($0, 1, 400)
        sub(/^✘ Test («unknown»|.unknown.) recorded an issue/, "✘ " last, line)
        isNew = !(line in said); said[line] = 1
        if (isNew && ++count <= 25) print line
        next
      }
      /^↳/ { if (isNew && count <= 12) print "    " substr($0, 1, 300); next }
      { isNew = 0 }
      END { if (count > 25) print "and " count - 25 " more" }
    ' "$log"
    grep -aE 'error:|Fatal error|unexpected signal' "$log" | cut -c1-300 | sort -u | head -5
    grep -aE 'Test run with' "$log" | tail -1
    grep -q 'Test run with' "$log" || { echo "It stopped here:"; tail -5 "$log" | cut -c1-300; }
  fi
  rm -f "$log"
  return "$status"
}

case "$part" in
quick) run "all but the window" --skip "$window" "$@" ;;
window) run "the window" --filter "$window" "$@" ;;
all)
  failed=0
  run "all but the window" --skip "$window" "$@" || failed=1
  run "the window" --filter "$window" "$@" || failed=1
  exit "$failed"
  ;;
*)
  echo "Usage: Scripts/test.sh [quick|window] [what swift test understands]" >&2
  exit 64
  ;;
esac
