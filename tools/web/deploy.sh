#!/usr/bin/env bash
# Publishes build/web (tools/build-web.sh) to the site of private/site.env. For a new version of the
# game use tools/web/release.sh, which brings the match server's pack along; this one is for a page
# with the same GAME_VERSION as the pack that is there.
#   tools/web/deploy.sh [--dry-run | --check]    --dry-run prints every step on the server instead
#                                                of doing it, --check only looks whether it can be done
# A release is a new folder under /opt/nhl95-web/releases; `current` is switched last,
# so a failed copy never serves half a release, and the last 3 releases are kept for a
# rollback. The build holds the original game files: the site serves it only to
# invited players (tools/web/nhl95-web.nginx), and this script refuses to run if the
# site's invite check is missing. The HD graphics (hd/, 20 MB with the team logos and the zip) go
# along with NHL95_WEB_HD=1: without them the menu does not offer the download.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$root/tools/web/site.sh"
need NHL95_WEB_HOST NHL95_WEB_KEY
HOST="$NHL95_WEB_HOST"
KEY="$NHL95_WEB_KEY"
build="$root/build/web"
SSH=(ssh -i "$KEY" -o BatchMode=yes "$HOST")
dry='' check=''
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry=1 ;;
    --check) check=1 ;;
    *) sed -n '2,7p' "$0"; exit 2 ;;
  esac
done
refuse() { echo "deploy: $1" >&2; [ -n "$dry" ] || exit 1; refused=1; }
refused=''
# remote <what it does> <script>: on the server, or printed with --dry-run
remote() {
  if [ -n "$dry" ]; then printf '\n# %s\nssh %s bash -s <<'\''STEP'\''\n%s\nSTEP\n' "$1" "$HOST" "$2"; return 0; fi
  "${SSH[@]}" bash -s <<< "$2"
}

for f in index.html index.js shell.js hd.js screen.js code.js index.wasm index.pck index.wasm.gz index.pck.gz version.json; do
  [ -f "$build/$f" ] || refuse "missing $build/$f (run tools/build-web.sh)"
done
if [ "${NHL95_WEB_HD:-0}" = 1 ] && [ ! -f "$build/hd/index.json" ]; then
  refuse "NHL95_WEB_HD=1, but the build has no HD graphics (build/web/hd/index.json): build with hd_pack/ there, or the players lose them."
fi
# The menu offers Online by what the page was built with.
online="$([ "${NHL95_WEB_ONLINE:-1}" = 1 ] && echo yes || echo no)"
grep -q "data-online=\"$online\"" "$build/index.html" 2>/dev/null \
  || refuse "NHL95_WEB_ONLINE is ${NHL95_WEB_ONLINE:-1}, but the page was built otherwise: run tools/build-web.sh again"
game="$("$root/tools/web/version.sh" get "$build/version.json" game_version 2>/dev/null || true)"
[ -n "$game" ] || refuse "no game_version in $build/version.json"

remote "the site has its invite check" "grep -q 'nhl95_member = \"\"' /etc/nginx/sites-enabled/nhl95-web" \
  || { echo "deploy: the site has no invite check: run tools/web/install-site.sh first" >&2; exit 1; }
# Without this the players who have the HD graphics would lose them.
if [ -z "${NHL95_WEB_HD:-}" ]; then
  remote "the site does not offer the HD graphics now (else NHL95_WEB_HD must say what happens to them)" \
    "[ ! -f /opt/nhl95-web/current/hd/index.json ]" || {
    echo "deploy: the site offers the HD graphics now. Run this with NHL95_WEB_HD=1 to keep them, or NHL95_WEB_HD=0 to take them off." >&2
    exit 1
  }
fi
[ -z "$check" ] || exit "${refused:-0}"
remote "the match server's pack is of the same game version" "set -eu
v=/opt/nhl95-server/nhl95.version.json
if [ ! -f \$v ]; then echo 'deploy: the version of the server pack is not known (it came before version files)' >&2; exit 0; fi
grep -q '\"game_version\": \"$game\"' \$v" \
  || { echo "deploy: this page has GAME_VERSION $game and the server's pack another one: use tools/web/release.sh" >&2; exit 1; }

stamp="$(date -u +%Y%m%dT%H%M%SZ)"
rel="/opt/nhl95-web/releases/$stamp"
# nginx serves the .br copies to browsers that take Brotli (brotli_static) and .gz to the rest
hd=(--exclude ./hd)
[ "${NHL95_WEB_HD:-0}" = 1 ] && hd=()
# A file that did not change keeps its time, which nginx makes the ETag of: nobody downloads it again.
# A copy that fails is taken away.
unpack="set -e; T=\$(mktemp -d)
  switched=0
  trap 'rm -rf \$T; [ \$switched = 1 ] || sudo rm -rf $rel' EXIT
  tar -C \$T -xzf -
  sudo mkdir -p $rel; sudo cp -r \$T/. $rel/
  (cd $rel && find . -type f) | while IFS= read -r f; do
    if sudo cmp -s \"$rel/\$f\" \"/opt/nhl95-web/current/\$f\"; then sudo touch -r \"/opt/nhl95-web/current/\$f\" \"$rel/\$f\"; fi
  done
  sudo chown -R root:root $rel; sudo find $rel -type d -exec chmod 755 {} +; sudo find $rel -type f -exec chmod 644 {} +
  sudo ln -sfn $rel /opt/nhl95-web/current.new && sudo mv -T /opt/nhl95-web/current.new /opt/nhl95-web/current
  switched=1
  # the page is out: what fails from here on is not a failed release
  { cd /opt/nhl95-web/releases && ls -1d */ | sort | head -n -3 | xargs -r sudo rm -rf; } || echo 'deploy: old releases were not removed' >&2
  ls -la /opt/nhl95-web/current/ || true"
if [ -n "$dry" ]; then
  printf '\n# the page, as a new release that is switched to last\n(cd build/web && tar %s -czf - .) | ssh %s '\''\n%s\n'\''\n' "${hd[*]-}" "$HOST" "$unpack"
  echo "deploy: dry run, nothing was sent"
  [ -z "$refused" ] || { echo "deploy: it would have been refused (above)" >&2; exit 3; }
  exit 0
fi
COPYFILE_DISABLE=1 tar --no-xattrs ${hd[@]+"${hd[@]}"} -C "$build" -czf - . | "${SSH[@]}" "$unpack"
echo "deploy: released $stamp"
