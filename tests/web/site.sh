#!/usr/bin/env bash
# The site's scripts take their settings from private/site.env (tools/web/site.sh) and nothing of anybody's own
# site is in this repository. Nothing is sent: an ssh that only writes down what it got stands in for the real one.
#   tests/web/site.sh
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 2
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
bad=0
check() { if [ "$1" -eq 0 ]; then echo "ok   $2"; else echo "FAIL $2"; bad=1; fi; }
mkdir "$out/bin"
printf '#!/bin/sh\n{ printf "%%s\\n" "$@"; cat; } >> "%s/sent"\n' "$out" > "$out/bin/ssh"
chmod +x "$out/bin/ssh"
# only what the settings file says
clean=(env -u NHL95_SITE -u NHL95_WEB_HOST -u NHL95_WEB_KEY -u NHL95_LOBBY_FROM -u NHL95_LOBBY_DIR "PATH=$out/bin:$PATH")
example=tools/web/site.env.example
scripts=('install-site.sh' 'install-lobby.sh' 'invite.sh list' 'release.sh --rollback --force')

for script in "${scripts[@]}"; do
  : > "$out/sent"
  # shellcheck disable=SC2086
  "${clean[@]}" NHL95_SITE_ENV="$example" tools/web/$script > "$out/said" 2>&1 < /dev/null
  [ $? -eq 0 ] && grep -qx 'deploy@nhl95.example.com' "$out/sent" && grep -qx "$HOME/.ssh/id_ed25519" "$out/sent"
  check $? "$script works with the settings of site.env.example"
  : > "$out/sent"
  # shellcheck disable=SC2086
  "${clean[@]}" NHL95_SITE_ENV="$out/none" tools/web/$script > "$out/said" 2>&1 < /dev/null
  [ $? -eq 2 ] && [ ! -s "$out/sent" ] && grep -q 'NHL95_WEB_HOST.*site.env.example' "$out/said"
  check $? "$script without settings says what is missing, and sends nothing"
done
: > "$out/sent"
"${clean[@]}" NHL95_SITE_ENV="$example" tools/web/install-site.sh > /dev/null 2>&1 < /dev/null
grep -q 'server_name nhl95.example.com;' "$out/sent" && ! grep -q '@SITE@' "$out/sent"
check $? "the site's configuration gets its name"
: > "$out/sent"
printf 'NHL95_SITE=a.example;reboot\nNHL95_WEB_HOST=-oProxyCommand=x\nNHL95_WEB_KEY=k\n' > "$out/odd"
"${clean[@]}" NHL95_SITE_ENV="$out/odd" tools/web/invite.sh list > /dev/null 2>&1 < /dev/null
[ $? -eq 2 ] && [ ! -s "$out/sent" ]
check $? "a name that is none is refused"
printf 'NHL95_SITE=nhl95.example.com\nNHL95_WEB_KEY=from-file\nnot a setting $(touch %s/ran)\n' "$out" > "$out/env"
# shellcheck disable=SC2016
said="$("${clean[@]}" NHL95_WEB_KEY=mine NHL95_SITE_ENV="$out/env" bash -c 'source tools/web/site.sh; echo "$NHL95_SITE $NHL95_WEB_KEY"')"
[ "$said" = 'nhl95.example.com mine' ] && [ ! -e "$out/ran" ]
check $? "a variable comes before the file, and nothing in the file is run"

# Your own settings, where this computer has them, are nowhere in the repository's files.
if [ -f private/site.env ]; then
  while IFS='=' read -r name value; do
    [[ "$name" =~ ^[A-Z][A-Z0-9_]*$ ]] && ! grep -qxF "$name=$value" "$example" || continue
    echo "${value#'~/'}"
    # also the domain alone
    case "$name" in NHL95_SITE|NHL95_WEB_HOST) echo "$value" | grep -oE '[^.@]+\.[^.]+$' ;; esac
  done < private/site.env | sort -u > "$out/own"
  found="$(git grep -lIF --untracked -f "$out/own" -- .)"
  [ -s "$out/own" ] && [ -z "$found" ]
  check $? "nothing of private/site.env is in the repository${found:+: $(echo "$found" | tr '\n' ' ')}"
else
  echo "SKIP there is no private/site.env here to look for"
fi
[ "$bad" -eq 0 ] && echo "SITE PASS" || echo "SITE FAIL"
exit "$bad"
