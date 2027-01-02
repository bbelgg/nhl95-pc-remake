#!/usr/bin/env bash
# The lobby of NHL 95 alone, on the site's server: the program of recomp-net-server with a folder, settings
# and a service (nhl95-lobby) of its own. It listens on 127.0.0.1:8768 only, so the one way to it is the
# invite-only site (tools/web/nhl95-web.nginx). The program and the TURN settings are copied from
# NHL95_LOBBY_FROM of private/site.env, a folder on the server that may be another game's lobby, which is not
# changed. Safe to run again: that takes the program that is there now, and is refused while an
# NHL 95 match runs, as it restarts this lobby.
#   tools/web/install-lobby.sh        then tools/web/install-site.sh, if the site does not lead to it yet
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$root/tools/web/site.sh"
need NHL95_WEB_HOST NHL95_WEB_KEY NHL95_LOBBY_FROM NHL95_LOBBY_DIR
HOST="$NHL95_WEB_HOST"
KEY="$NHL95_WEB_KEY"
for dir in "$NHL95_LOBBY_FROM" "$NHL95_LOBBY_DIR"; do
  [[ "$dir" =~ ^/[A-Za-z0-9._/-]+$ ]] || { echo "not a folder on the server: $dir" >&2; exit 2; }
done

ssh -i "$KEY" -o BatchMode=yes "$HOST" bash -s -- "$NHL95_LOBBY_FROM" "$NHL95_LOBBY_DIR" <<'REMOTE'
set -euo pipefail
from=$1
to=$2
port=8768
if pgrep -f -- '--host-room' >/dev/null; then echo 'NOT installed: an NHL 95 match is running' >&2; exit 1; fi

mkdir -p $to/bin $to/run/host-logs $to/run/home
chmod 700 $to $to/run
cp $from/bin/recomp-net-server $to/bin/recomp-net-server.new
mv $to/bin/recomp-net-server.new $to/bin/recomp-net-server   # (a running program's file cannot be written to)

# The settings. The STUN/TURN ones are those of the folder that the program is from.
(
  umask 077
  {
    echo "# written by nhl95pc/tools/web/install-lobby.sh"
    echo "BIND_ADDR=127.0.0.1:$port"
    echo "ADMIN_BIND_ADDR=off"
    echo "REQUIRE_AUTH=false"
    echo "# nginx on this machine sets X-Forwarded-For"
    echo "TRUST_PROXY_HEADER=1"
    echo "LOBBY_GAME_ALLOWLIST=nhl95"
    echo "NHL94_HOST_LOG_DIR=$to/run/host-logs"
    echo "GAME_HOST_NAME=nhl95"
    echo "GAME_HOST_EXE=/opt/nhl95-server/godot"
    echo 'GAME_HOST_ARGS="--headless --main-pack /opt/nhl95-server/nhl95.pck -- --host-room"'
    echo "GAME_HOST_HOME=$to/run/home"
    grep '^COTURN_' $from/run/.env
  } > $to/run/.env.new
)
mv $to/run/.env.new $to/run/.env

sudo tee /etc/systemd/system/nhl95-lobby.service >/dev/null <<UNIT
# written by nhl95pc/tools/web/install-lobby.sh
[Unit]
Description=NHL 95 lobby (recomp-net-server), behind the invite-only site
After=network-online.target
Wants=network-online.target

[Service]
User=$(id -un)
WorkingDirectory=$to/run
ExecStart=$to/bin/recomp-net-server
Environment=RUST_LOG=info
Restart=on-failure
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ReadWritePaths=$to/run
# of the home folders it sees nothing but its own two
ProtectHome=tmpfs
BindReadOnlyPaths=$to/bin
BindPaths=$to/run
PrivateDevices=true
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectKernelLogs=true
ProtectControlGroups=true
ProtectClock=true
ProtectHostname=true
RestrictSUIDSGID=true
RestrictRealtime=true
RestrictNamespaces=true
LockPersonality=true
RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6
CapabilityBoundingSet=
SystemCallArchitectures=native
UMask=0077

[Install]
WantedBy=multi-user.target
UNIT
sudo systemctl daemon-reload
sudo systemctl enable --quiet nhl95-lobby
sudo systemctl restart nhl95-lobby

# It answers a WebSocket handshake, and nowhere but on this machine.
for _ in $(seq 1 20); do
  code=$(curl -s -m 2 -o /dev/null -w '%{http_code}' --http1.1 -H 'Connection: Upgrade' -H 'Upgrade: websocket' \
    -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: bmhsOTUtbG9iYnktdGVzdA==' "http://127.0.0.1:$port/ws" || true)
  [ "$code" != 101 ] || break
  sleep 0.5
done
if [ "$code" != 101 ]; then
  echo "NOT working: the lobby answers '$code'. Its log:" >&2
  sudo journalctl -u nhl95-lobby -n 20 --no-pager -o cat >&2
  exit 1
fi
ss -ltnH "( sport = :$port )" | awk '{print "listens on " $4}'
echo "installed nhl95-lobby"
REMOTE
