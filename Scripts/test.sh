#!/bin/bash
# Runs the tests, in two processes one after the other: everything else, and then the window by itself.
# Beside hundreds of others, which take every thread there is, the window would wait seconds for its files.
#
#   Scripts/test.sh          both
#   Scripts/test.sh quick    everything but the window
#   Scripts/test.sh quick 1  a third of that, for three Macs side by side: 1, 2 or 3
#   Scripts/test.sh window   the window
#   Scripts/test.sh window 1 a third of that: 1, 2 or 3
#   Scripts/test.sh fast     whatever makes a copy, optimized as in the finished app
#
# Anything after that goes to `swift test`. What failed is said again at the end, in a few lines.
set -uo pipefail
cd "$(dirname "$0")/.."

# Otherwise more than a thousand begin at once. On a Mac with three cores, those with a clock then run out of time while
# they wait for their turn. Tests that make a copy hold a thread until it is ready, and Vision needs one that is free.
cores="$(sysctl -n hw.ncpu)"
export SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH="${SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH:-$((cores > 2 ? cores - 1 : 1))}"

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
quick)
  first='^MarginAppTests\.[A-K]'
  case "${1:-}" in
  1) shift && run "the app, A to K" --filter "$first" "$@" ;;
  2) shift && run "the app, the others" --filter '^MarginAppTests\.' --skip "$first" --skip "$window" "$@" ;;
  # Whatever isn't in the first two, so that nothing is left out when a target or a suite is added.
  3) shift && run "all but the app" --skip '^MarginAppTests\.' "$@" ;;
  *) run "all but the window" --skip "$window" "$@" ;;
  esac
  ;;
window)
  # By the first letter of the file that a test is in.
  first='/[A-G][A-Za-z]*\.swift:' second='/[H-P][A-Za-z]*\.swift:'
  case "${1:-}" in
  1) shift && run "the window, A to G" --filter "$window.*$first" "$@" ;;
  2) shift && run "the window, H to P" --filter "$window.*$second" "$@" ;;
  # Whatever isn't in the first two.
  3) shift && run "the window, the others" --filter "$window" --skip "$first" --skip "$second" "$@" ;;
  *) run "the window" --filter "$window" "$@" ;;
  esac
  ;;
fast)
  # Optimized code can do other things than the rest, and has crashed where all else was well.
  run "copies, optimized" -c release -Xswiftc -enable-testing \
    --filter '^[A-Za-z]+\.(ManyCopies|CopyProgress|LastLook|SeveralPages|PrintedPage|HelpedWork)Tests/' "$@"
  ;;
all)
  failed=0
  run "all but the window" --skip "$window" "$@" || failed=1
  run "the window" --filter "$window" "$@" || failed=1
  exit "$failed"
  ;;
*)
  echo "Usage: Scripts/test.sh [quick [1|2|3]|window [1|2|3]|fast] [what swift test understands]" >&2
  exit 64
  ;;
esac
