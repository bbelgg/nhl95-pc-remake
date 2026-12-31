#!/usr/bin/env bash
# Runs the headless test suite with the Godot found by tools/find-godot.sh.
#   tools/test.sh                     # everything
#   tools/test.sh DumpDropPassTests   # one suite (tests/suites/<name>.gd)
#   tools/test.sh _drop_up_down       # one test method
# TEST_LOG names another log than tmp/test.log, so that several suites can run side by side.
# Output goes to the terminal and to tmp/test.log; exit status 0 = no failures
# and no unexpected script errors (4 = only script errors).
# Every run has an empty user:// of its own, so the tests never touch the player's
# settings and saved games. The game files come from NHL_GAME_DIR or the project.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
godot="$("$root/tools/find-godot.sh")" || { echo "Godot 4 not found (set NHL_GODOT)" >&2; exit 2; }
mkdir -p "$root/tmp"
[ -d "$root/.godot" ] || "$godot" --headless --path "$root" --import >/dev/null 2>&1
log="${TEST_LOG:-$root/tmp/test.log}"
: > "$log"
user="$(mktemp -d "$root/tmp/test-user.XXXXXX")" || exit 2
pid=""
# also when the run is stopped from outside: Godot first, it writes there
trap '[ -n "$pid" ] && kill -9 "$pid" 2>/dev/null && wait "$pid" 2>/dev/null; rm -rf "$user"' EXIT
trap 'exit 130' INT TERM HUP
HOME="$user" XDG_DATA_HOME="$user/data" TEST_ONLY="${1:-}" "$godot" --headless --log-file "$log.godot" --path "$root" --script tests/run_tests.gd > "$log" 2>&1 &
pid=$!
# Watchdog: a broken script can make Godot repeat an error forever, so stop the
# run if it takes longer than TEST_TIMEOUT seconds (default 900) or the log
# grows past 200 MB.
limit="${TEST_TIMEOUT:-900}"; start=$SECONDS; killed=""
while kill -0 "$pid" 2>/dev/null; do
    size=$(cat "$log" "$log.godot" 2>/dev/null | wc -c | tr -d ' ')
    if [ "$size" -gt 209715200 ]; then killed="log over 200 MB"; fi
    if [ $((SECONDS - start)) -gt "$limit" ]; then killed="over ${limit}s"; fi
    if [ -n "$killed" ]; then
        kill "$pid" 2>/dev/null; sleep 1; kill -9 "$pid" 2>/dev/null
        head -c 2000000 "$log" > "$log.head" && mv "$log.head" "$log"
        break
    fi
    sleep 2
done
wait "$pid"; rc=$?; pid=""
rm -f "$log.godot"   # same text as tmp/test.log
grep -E '^(FAIL|KNOWN|SKIP) |tests finished|tests aborted' "$log"
if [ -n "$killed" ]; then echo "-- stopped: $killed (first 2 MB of output kept in tmp/test.log)"; rc=5; fi
# A script error does not count as a test failure inside Godot (the broken
# test just stops), so treat any unexpected one as a failure here. The only
# expected one: MenuView.show on a headless view without a canvas, triggered
# on purpose by FrontScreenTests (SyncCounterView).
unexpected="$(grep -A1 'SCRIPT ERROR' "$log" | grep -E '^\s+at:' | grep -v 'SyncCounterView.show (res://frontend/MenuView.gd' || true)"
if [ -n "$unexpected" ]; then
    echo "-- unexpected script errors:"; echo "$unexpected" | sort | uniq -c
    [ "$rc" -eq 0 ] && rc=4
fi
echo "-- failures: $(grep -c "^FAIL" "$log"), known: $(grep -c "^KNOWN" "$log") (full log: ${log#"$root/"})"
exit $rc
