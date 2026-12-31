#!/usr/bin/env bash
# Runs tests/bench/net_feel.gd, its cases side by side (JOBS at a time, default 3), and prints the table.
#   tests/bench/net_feel.sh [project folder]     another copy of the project, to compare two versions
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
project="${1:-$root}"
godot="$("$root/tools/find-godot.sh")" || exit 2
out="$(mktemp -d "$root/tmp/net-feel.XXXXXX")"
trap 'rm -rf "$out"' EXIT
cases=("server_near" "server_typical" "server_uneven" "server_far" "server_bad_wifi" "direct_near" "direct_far")
export godot project out
printf '%s\n' "${cases[@]}" | xargs -P "${JOBS:-3}" -I{} bash -c '
	perl -e "alarm 120; exec @ARGV" "$godot" --headless --log-file "$out/{}.godot" --path "$project" \
		--script tests/bench/net_feel.gd -- $(echo {} | tr _ " ") > "$out/{}" 2>&1'
for c in "${cases[@]}"; do
	grep -v -e "^WARN" -e "^ERROR: .* resources still" -e "^   at: \(clear\|cleanup\)" -e "^$" -e "^Godot" -e "^offline" "$out/$c"
done
grep -h "^offline" "$out/server_near"
