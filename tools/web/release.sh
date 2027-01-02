#!/usr/bin/env bash
# Publishes a new version of the online game: the match server's pack first, then the page.
#   tools/web/release.sh [--build] [--force] [--now] [--dry-run]
#   tools/web/release.sh --rollback [--force] [--now] [--dry-run]
#     --build     makes both builds first (tools/web/build-server.sh, tools/build-web.sh)
#     --force     also from a tree with changes that are not committed, or builds of another commit;
#                 with --rollback: also when the versions of what is kept there are not known
#     --now       also while a match runs on the server (it may break)
#     --dry-run   prints every step on the server and does none of them
#     --rollback  the pack and the page of before the last release again (one step back; after deploy.sh the page alone)
# The page and the pack must have the same GAME_VERSION (net/LobbyClient.gd), else matches fall apart:
# different ones are always refused.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$root/tools/web/site.sh"
need NHL95_WEB_HOST NHL95_WEB_KEY
HOST="$NHL95_WEB_HOST"
KEY="$NHL95_WEB_KEY"
SSH=(ssh -i "$KEY" -o BatchMode=yes "$HOST")
SERVER=/opt/nhl95-server
pack="$root/build/server/nhl95.pck"
pack_info="$root/build/server/nhl95.version.json"
page_info="$root/build/web/version.json"
build='' force='' now='' dry='' rollback=''
for arg in "$@"; do
  case "$arg" in
    --build) build=1 ;; --force) force=1 ;; --now) now=1 ;; --dry-run) dry=1 ;; --rollback) rollback=1 ;;
    *) sed -n '2,14p' "$0"; exit 2 ;;
  esac
done
info() { "$root/tools/web/version.sh" get "$1" "$2"; }
refused=''
refuse() {
  echo "release: $1" >&2
  [ -n "$dry" ] || exit 1
  refused=1
}
# remote <what it does> <script>: on the server, or printed with --dry-run
remote() {
  if [ -n "$dry" ]; then printf '\n# %s\nssh %s bash -s <<'\''STEP'\''\n%s\nSTEP\n' "$1" "$HOST" "$2"; return 0; fi
  echo "release: $1"
  "${SSH[@]}" bash -s <<< "$2"
}
# Godot opens the pack again for every file it reads: a match that runs must not get another one.
no_match="running=\$(pgrep -fc -- '--host-room' || true)
if [ \"\$running\" != 0 ] && [ -z '$now' ]; then echo \"\$running match(es) are being played on the server: wait, or add --now\" >&2; exit 5; fi"
# The pack and the one of before change places; there is one under the name at every moment.
swap="cd $SERVER
[ -f nhl95.pck.previous ] || { echo 'no earlier pack is kept here' >&2; exit 6; }
sudo cp -p nhl95.pck nhl95.pck.swap
sudo mv nhl95.pck.previous nhl95.pck
sudo mv nhl95.pck.swap nhl95.pck.previous
f=nhl95.version.json
if [ -f \$f ]; then sudo mv \$f \$f.swap; fi
if [ -f \$f.previous ]; then sudo mv \$f.previous \$f; fi
if [ -f \$f.swap ]; then sudo mv \$f.swap \$f.previous; fi"

if [ -n "$rollback" ]; then
  remote "back to the pack and the page of before" "set -euo pipefail
$no_match
web=/opt/nhl95-web
now=\$(basename \"\$(readlink -f \$web/current)\")
# deploy.sh tells which page was there before; a site of before 2 January 2027 has only the dates
if [ -L \$web/previous ]; then before=\$(basename \"\$(readlink -f \$web/previous)\")
else before=\$(ls -1 \$web/releases | sort | awk -v now=\"\$now\" '\$0 < now' | tail -n 1); fi
[ \"\$before\" != \"\$now\" ] || { echo 'the last release has been taken back already' >&2; exit 6; }
[ -n \"\$before\" ] && [ -d \$web/releases/\$before ] || { echo 'no earlier page is kept here' >&2; exit 6; }
say() { sed -nE 's/^ *\"'\$1'\": \"([^\"]*)\".*/\\1/p' \"\$2\" 2>/dev/null || true; }
page=\$(say game_version \$web/releases/\$before/version.json)
# the page alone was published last (deploy.sh), when it is of another commit than the pack: then the pack stays
info=$SERVER/nhl95.version.json
has=\$(say commit \$info)
if [ -n \"\$has\" ] && [ \"\$has\" != \"\$(say commit \$web/current/version.json)\" ]; then stays=1; else stays=''; info=\$info.previous; fi
pack=\$(say game_version \$info)
echo \"the page of \$before has GAME_VERSION \${page:-unknown}, the pack \${stays:+that stays }\${pack:-unknown}\"
if [ -n \"\$page\" ] && [ -n \"\$pack\" ] && [ \"\$page\" != \"\$pack\" ]; then echo 'they do not fit together: nothing was changed' >&2; exit 7; fi
if [ -z \"\$page\" ] || [ -z \"\$pack\" ]; then [ -n '$force' ] || { echo 'not known whether they fit together: add --force if you know it' >&2; exit 7; }; fi
if [ -z \"\$stays\" ]; then
$swap
fi
sudo ln -sfn \$web/releases/\$before \$web/previous      # (the same as the page: there is no step further back)
sudo ln -sfn \$web/releases/\$before \$web/current.new
sudo mv -T \$web/current.new \$web/current
echo \"the page is \$before again\""
  if [ -n "$dry" ]; then echo "release: dry run, nothing was done"; else echo "release: rolled back"; fi
  exit 0
fi

# --- everything that can be checked before anything changes ---
state="$("$root/tools/web/version.sh" state)"
read -r commit tree private game <<< "$state"
if [ "$tree" != clean ] && [ -z "$force" ]; then
  refuse "there are changes that are not committed, here or in private/ (or --force)"
fi
if [ -n "$build" ]; then
  if [ -n "$dry" ]; then echo "release: --build is left out of a dry run"; else
    "$root/tools/web/build-server.sh"
    "$root/tools/build-web.sh"
  fi
fi
for f in "$pack" "$pack_info" "$page_info"; do
  if [ ! -f "$f" ]; then refuse "missing ${f#"$root/"} (tools/web/build-server.sh, tools/build-web.sh, or --build)"; fi
done
pack_game="$(info "$pack_info" game_version 2>/dev/null || true)"
page_game="$(info "$page_info" game_version 2>/dev/null || true)"
echo "release: the source has GAME_VERSION $game, the pack ${pack_game:-none}, the page ${page_game:-none}"
if [ -z "$pack_game" ] || [ "$pack_game" != "$page_game" ]; then
  refuse "the pack and the page have different GAME_VERSIONs: build both again"
fi
# Players and the server need the same roster packs.
pack_sets="$(info "$pack_info" packs 2>/dev/null || true)"
page_sets="$(info "$page_info" packs 2>/dev/null || true)"
echo "release: roster packs: ${page_sets:-none}"
if [ "$pack_sets" != "$page_sets" ]; then
  refuse "the server's pack has other roster packs (${pack_sets:-none}) than the page: build both again"
fi
for f in "$pack_info" "$page_info"; do
  [ -f "$f" ] && [ -z "$force" ] || continue
  if [ "$(info "$f" commit)" != "$commit" ] || [ "$(info "$f" private)" != "$private" ] || [ "$(info "$f" dirty)" != false ]; then
    refuse "${f#"$root/"} is of another commit than this tree, or of a changed one: build again (or --force)"
  fi
done
deploy=("$root/tools/web/deploy.sh")
echo "release: the page's own checks"
if [ -n "$dry" ]; then deploy+=(--dry-run); "${deploy[@]}" --check || refuse "the page can't be published (above)"
else "${deploy[@]}" --check; fi

# --- the pack ---
sum="$(shasum -a 256 "$pack" 2>/dev/null | cut -d ' ' -f 1 || true)"
if [ -n "$dry" ]; then
  printf '\n# the pack and its version, beside those in use\n'
  printf 'ssh %s "sudo tee %s/nhl95.pck.new >/dev/null" < build/server/nhl95.pck\n' "$HOST" "$SERVER"
  printf 'ssh %s "sudo tee %s/nhl95.version.json.new >/dev/null" < build/server/nhl95.version.json\n' "$HOST" "$SERVER"
else
  echo "release: sending the pack"
  "${SSH[@]}" "sudo tee $SERVER/nhl95.pck.new >/dev/null" < "$pack"
  "${SSH[@]}" "sudo tee $SERVER/nhl95.version.json.new >/dev/null" < "$pack_info"
fi
remote "the pack arrived whole and starts; it takes the place of the present one, which is kept" "set -euo pipefail
cd $SERVER
done=0
user=\$(mktemp -d)
trap 'rm -rf \$user; [ \$done = 1 ] || sudo rm -f nhl95.pck.new nhl95.version.json.new' EXIT
echo '$sum  nhl95.pck.new' | sha256sum -c -
sudo chmod 644 nhl95.pck.new nhl95.version.json.new
$no_match
said=\$(HOME=\$user timeout 90 ./godot --headless --main-pack nhl95.pck.new --audio-driver Dummy -- --host-room </dev/null 2>&1 || true)
grep -q 'host-room: no launch on stdin' <<< \"\$said\" || { echo \"\$said\" | tail -n 20 >&2; echo 'the new pack does not start' >&2; exit 8; }
# (one may have begun meanwhile)
$no_match
if [ -f nhl95.pck ]; then sudo cp -p nhl95.pck nhl95.pck.previous; fi
if [ -f nhl95.version.json ]; then sudo cp -p nhl95.version.json nhl95.version.json.previous; else sudo rm -f nhl95.version.json.previous; fi
sudo mv nhl95.pck.new nhl95.pck
sudo mv nhl95.version.json.new nhl95.version.json
done=1
cat nhl95.version.json"

# --- the page ---
if [ -n "$dry" ]; then
  "${deploy[@]}" || refused=1
elif ! "${deploy[@]}"; then
  echo "release: the page was not published" >&2
  if remote "the pack of before again, which fits the page that is there" "set -euo pipefail
if grep -q '\"date\": \"$(info "$page_info" date)\"' /opt/nhl95-web/current/version.json 2>/dev/null; then
  echo 'but the page is there after all: the new pack stays' >&2; exit 9
fi
$swap"; then echo "release: nothing changed for the players" >&2
  else echo "release: THE NEW PACK IS STILL THERE: look which page is out (current/version.json). If it is the old one, publish the page or put $SERVER/nhl95.pck.previous back" >&2; fi
  exit 1
fi
if [ -n "$dry" ]; then
  echo "release: dry run, nothing was done"
  [ -z "$refused" ] || { echo "release: it would have been refused (above)" >&2; exit 3; }
else
  echo "release: done, GAME_VERSION $page_game. To go back: tools/web/release.sh --rollback"
fi
