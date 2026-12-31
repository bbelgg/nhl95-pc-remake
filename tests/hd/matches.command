#!/bin/zsh
set -eu
unsetopt BG_NICE
cd "${0:A:h:h:h}"
mkdir -p tmp/hd-review
project="$PWD"
godot="$("$project/tools/find-godot.sh")"
run_match_set() {
    local log=tmp/full-games-$1.out
    "$godot" --headless --path "$project" --audio-driver Dummy --log-file "$PWD/tmp/full-games-$1.log" --script "$PWD/tests/hd/full_matches.gd" -- "$PWD" "$1" >"$log" 2>&1 || return 1
    awk '/ERROR: Condition "ret != noErr" is true/ {getline; if (/at: get_system_ca_certificates/) next; exit 1}
         /ERROR:|ObjectDB instances leaked at exit/ {print; exit 1}' "$log" || return 1
    grep -qx 'MATCHES FINISHED' "$log"
}
run_match_set original &
pid=$!
failed=0
run_match_set hd || failed=1
wait "$pid" || failed=1
if (( failed )); then tail -12 tmp/full-games-{original,hd}.out; exit 1; fi
python3 - <<'PY'
import json
from pathlib import Path
original, candidate = [json.loads(Path(f'tmp/full-games-{name}.json').read_text()) for name in ('original','hd')]
counts = [match.pop("hd_actor_ticks") for match in candidate]
modes = [match.pop("original_presentation") for match in original]
if len(original) != 3 or original != candidate:
    raise SystemExit(f'Full matches diverged\n{original}\n{candidate}')
for match, count, mode in zip(original, counts, modes):
    match["original_presentation"] = mode
    match["hd_actor_ticks"] = count
Path("tmp/hd-review/matches.json").write_text(json.dumps(original, indent=2)+"\n")
print("FULL MATCHES PASS")
PY
