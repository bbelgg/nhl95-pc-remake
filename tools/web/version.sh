#!/usr/bin/env bash
# What a build was made of, for version.json beside it (tools/build-web.sh, tools/web/build-server.sh).
#   tools/web/version.sh state                 "<commit> <clean|dirty> <commit of private/ or none> <GAME_VERSION>"
#                                              (dirty: also when private/ has changes or is no repository)
#   tools/web/version.sh write <file> <state>  the file; <state> is that of before the build: a tree
#                                              that changed during it counts as dirty
#   tools/web/version.sh get <file> <key>      commit, dirty, private, packs, date or game_version of such a file
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
state() {
  local commit tree=clean private=none game
  commit="$(git -C "$root" rev-parse HEAD 2>/dev/null)" || commit=unknown
  [ "$commit" != unknown ] && [ -z "$(git --no-optional-locks -C "$root" status --porcelain)" ] || tree=dirty
  if [ -d "$root/private" ]; then
    # (git would answer for the outer repository if this were none of its own)
    private="$([ -e "$root/private/.git" ] && git -C "$root/private" rev-parse --verify -q HEAD)" || private=unknown
    [ "$private" != unknown ] && [ -z "$(git --no-optional-locks -C "$root/private" status --porcelain)" ] || tree=dirty
  fi
  game="$(sed -nE 's/^const GAME_VERSION := "([^"]+)".*/\1/p' "$root/net/LobbyClient.gd")"
  [[ "$game" =~ ^[A-Za-z0-9._-]+$ ]] || { echo "version: no GAME_VERSION in net/LobbyClient.gd" >&2; return 1; }
  echo "$commit $tree $private $game"
}
# the roster packs that a build has inside, as "id version, ..."
packs() {
  local f all=''
  for f in "$root"/private/packs/*/pack.json; do
    [ -f "$f" ] || continue
    all="$all${all:+, }$(basename "$(dirname "$f")") $(sed -nE 's/^[[:space:]]*"version": ([0-9]+),?$/\1/p' "$f" | head -1)"
  done
  echo "${all:-none}"
}
case "${1:-}" in
  state) state ;;
  write)
    read -r commit tree private game <<< "$3"
    now="$(state)"
    dirty=true
    [ "$tree" != clean ] || [ "$now" != "$3" ] || dirty=false
    [ "${now##* }" = "$game" ] || { echo "version: GAME_VERSION changed during the build: build again" >&2; exit 1; }
    printf '{\n  "commit": "%s",\n  "dirty": %s,\n  "private": "%s",\n  "packs": "%s",\n  "date": "%s",\n  "game_version": "%s"\n}\n' \
      "$commit" "$dirty" "$private" "$(packs)" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$game" > "$2"
    ;;
  get) sed -nE "s/^ *\"$3\": \"([^\"]*)\",?\$/\\1/p; s/^ *\"$3\": ([^\",]*),?\$/\\1/p" "$2" ;;
  *) sed -n '2,7p' "$0"; exit 2 ;;
esac
