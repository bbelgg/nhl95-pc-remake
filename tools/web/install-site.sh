#!/usr/bin/env bash
# One-time setup of the site of private/site.env on its server, which may have other sites too:
# the ACME folder, a Let's Encrypt certificate, the invite map and the nginx site
# (tools/web/nhl95-web.nginx, with the site's name in place of @SITE@). It adds files of its own and touches no other site:
# nginx is reloaded only after `nginx -t` passes. Safe to run again (it updates the site).
# certbot renews the certificate by itself, but nginx reads it only when it is reloaded: a deploy
# hook does that, for this certificate only.
#   tools/web/install-site.sh
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$root/tools/web/site.sh"
need NHL95_SITE NHL95_WEB_HOST NHL95_WEB_KEY
HOST="$NHL95_WEB_HOST"
KEY="$NHL95_WEB_KEY"
DOMAIN="$NHL95_SITE"
SSH=(ssh -i "$KEY" -o BatchMode=yes "$HOST")

# One connection for all of it: a file with a known name in /tmp could be another user's of that server.
sed "s/@SITE@/$DOMAIN/g" "$root/tools/web/nhl95-web.nginx" | "${SSH[@]}" "set -euo pipefail
tmp=\$(mktemp -d)
trap 'rm -rf \"\$tmp\"' EXIT
cat > \$tmp/new
[ -s \$tmp/new ] || { echo 'NOT installed: the configuration did not arrive' >&2; exit 1; }
sudo mkdir -p /var/lib/nhl95-web-acme /opt/nhl95-web/releases
sudo touch /etc/nginx/nhl95-invites.map
# nginx reads it as root: the other sites' programs on this server (www-data) have no business in it
sudo chown root:root /etc/nginx/nhl95-invites.map
sudo chmod 600 /etc/nginx/nhl95-invites.map
# certbot runs what is in this folder after each renewal, also for a certificate made before the hook
hook=/etc/letsencrypt/renewal-hooks/deploy/nhl95-web-reload.sh
sudo mkdir -p /etc/letsencrypt/renewal-hooks/deploy
printf '%s\n' '#!/bin/sh' '# tools/web/install-site.sh: nginx takes the renewed certificate of $DOMAIN' \
  'case \"\$RENEWED_LINEAGE\" in */$DOMAIN) nginx -t -q && systemctl reload nginx ;; esac' | sudo tee \$hook >/dev/null
sudo chmod 755 \$hook
if [ ! -f /etc/letsencrypt/live/$DOMAIN/fullchain.pem ]; then
  # port 80 only, to answer the ACME challenge
  printf '%s\n' 'server { listen 80; listen [::]:80; server_name $DOMAIN; access_log off;' \
    '  location /.well-known/acme-challenge/ { root /var/lib/nhl95-web-acme; }' \
    '  location / { return 404; } }' | sudo tee /etc/nginx/sites-available/nhl95-web >/dev/null
  sudo ln -sfn /etc/nginx/sites-available/nhl95-web /etc/nginx/sites-enabled/nhl95-web
  sudo nginx -t && sudo systemctl reload nginx
  sudo certbot certonly --webroot -w /var/lib/nhl95-web-acme -d $DOMAIN --key-type ecdsa --non-interactive --keep-until-expiring --deploy-hook \$hook
fi
site=/etc/nginx/sites-available/nhl95-web
[ ! -f \$site ] || cp \$site \$tmp/before
sudo install -m 644 \$tmp/new \$site
sudo ln -sfn \$site /etc/nginx/sites-enabled/nhl95-web
if ! sudo nginx -t; then
  # A broken file left there would stop nginx, and the other sites of this server, at the next restart.
  if [ -f \$tmp/before ]; then sudo install -m 644 \$tmp/before \$site; else sudo rm -f /etc/nginx/sites-enabled/nhl95-web; fi
  echo 'NOT installed: nginx refused the new configuration (above). The one before is back.' >&2
  exit 1
fi
sudo systemctl reload nginx
echo installed $DOMAIN"
