#!/bin/zsh
# HD parity, two modes at a time. Needs hd_pack and hd_pack/stage5.
set -eu
unsetopt BG_NICE
cd "${0:A:h:h:h}"
mkdir -p tmp/hd-review
godot="$(tools/find-godot.sh)"
check() {
    local out=tmp/hd-review/stage5-$1
    "$godot" --headless --path . --audio-driver Dummy --log-file "$PWD/$out.log" --script tests/hd/stage5.gd -- "$PWD" "--$1" >$out.out 2>&1 || { tail -30 $out.out; return 1; }
    awk '/ERROR: Condition "ret != noErr" is true/ {getline; if (/at: get_system_ca_certificates/) next; exit 1}
         /ERROR:/ {print; exit 1}' $out.out || return 1
    grep -E '^(VERIFY|SHARED|CENTERS|SKATING|OFFICIALS|REFEREE|ARRIVALS|BANK|CONTROLS|REPLAY|POSE|SCRUB|HIGHLIGHT)' $out.out
}
failed=0
for pair in "verify cpu" "two shots"; do
    pids=()
    for mode in ${=pair}; do check $mode & pids+=($!); done
    for pid in $pids; do wait $pid || failed=1; done
done
(( failed )) && { echo "STAGE 5 FAIL"; exit 1; }
echo "STAGE 5 PASS"
