#!/usr/bin/env bash
# Invites for the site of private/site.env (it lets in only browsers that opened an invite link).
#   tools/web/invite.sh add <name>      prints the new invite link for <name>
#   tools/web/invite.sh list            names with an invite
#   tools/web/invite.sh revoke <name>   that link and its cookie stop working
# The tokens live only in /etc/nginx/nhl95-invites.map on the server.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$root/tools/web/site.sh"
need NHL95_SITE NHL95_WEB_HOST NHL95_WEB_KEY
HOST="$NHL95_WEB_HOST"
KEY="$NHL95_WEB_KEY"
MAP=/etc/nginx/nhl95-invites.map
SSH=(ssh -i "$KEY" -o BatchMode=yes "$HOST")
cmd="${1:-}"; name="${2:-}"
re="${name//./\\.}"      # the name in a grep or sed pattern: its dots are dots
case "$cmd" in
  add)
    [[ "$name" =~ ^[A-Za-z0-9._-]{1,40}$ ]] || { echo "name: letters, digits, . _ - (max 40)" >&2; exit 2; }
    token="$(openssl rand -base64 32 | tr '+/' '-_' | tr -d '=\n')"
    "${SSH[@]}" "set -e; sudo grep -q ' \"$re\";\$' $MAP && { echo '$name already has an invite (revoke it first)' >&2; exit 3; }
      sudo tee -a $MAP >/dev/null
      if ! { sudo nginx -t -q && sudo systemctl reload nginx; }; then
        sudo sed -i '/ \"$re\";\$/d' $MAP
        echo 'NOT added: nginx was not reloaded (above)' >&2; exit 4
      fi" <<< "\"$token\" \"$name\";"      # (not in the command, which every user of the server can see)
    echo "https://$NHL95_SITE/join?invite=$token"
    ;;
  list)
    "${SSH[@]}" "sudo sed -E 's/^\"[^\"]*\" \"([^\"]*)\";\$/\\1/' $MAP"
    ;;
  revoke)
    [[ "$name" =~ ^[A-Za-z0-9._-]{1,40}$ ]] || { echo "usage: invite.sh revoke <name>" >&2; exit 2; }
    # nginx keeps the old list in memory until it is reloaded: only then is the link dead. It is
    # reloaded also when the name is gone already, to finish an earlier revoke that failed here.
    "${SSH[@]}" "set -e; found=1; sudo grep -q ' \"$re\";\$' $MAP || found=0
      sudo sed -i '/ \"$re\";\$/d' $MAP
      if ! { sudo nginx -t -q && sudo systemctl reload nginx; }; then
        echo 'NOT revoked: nginx was not reloaded, so the link and cookie of $name still work. Fix the error above and run this again.' >&2; exit 4
      fi
      if [ \$found = 0 ]; then echo '$name is not on the list, so no link of that name works (see: invite.sh list)' >&2; exit 3; fi
      echo revoked $name"
    ;;
  *) sed -n '2,6p' "$0"; exit 2 ;;
esac
