# shellcheck shell=bash
# The settings of your own site, for the scripts here and tools/build-engine.sh: private/site.env, or the file that
# NHL95_SITE_ENV names. tools/web/site.env.example tells what goes into it. A variable that is set already wins.
# Source it, then name what the script cannot do without:
#   source "$root/tools/web/site.sh"
#   need NHL95_WEB_HOST NHL95_WEB_KEY
site_env="${NHL95_SITE_ENV:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/private/site.env}"
if [ -f "$site_env" ]; then
  # (read as text and not run: a line is NAME=value)
  while IFS='=' read -r name value || [ -n "$name" ]; do
    [[ "$name" =~ ^[A-Z][A-Z0-9_]*$ ]] && [ -z "${!name+set}" ] || continue
    value="${value%$'\r'}"
    case "$value" in '~/'*) value="$HOME/${value#'~/'}" ;; esac
    export "$name=$value"
  done < "$site_env"
  unset name value
fi
need() {
  local name missing=''
  for name in "$@"; do [ -n "${!name:-}" ] || missing="$missing $name"; done
  if [ -n "$missing" ]; then
    echo "$(basename "$0"): not set:$missing. Copy tools/web/site.env.example to private/site.env and fill it in (docs/WEB.md)." >&2
    exit 2
  fi
  # these two end up in commands and in the site's configuration
  if [ -n "${NHL95_SITE:-}" ] && ! [[ "$NHL95_SITE" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*$ ]]; then echo "NHL95_SITE is no host name: $NHL95_SITE" >&2; exit 2; fi
  if [ -n "${NHL95_WEB_HOST:-}" ] && ! [[ "$NHL95_WEB_HOST" =~ ^[A-Za-z0-9][A-Za-z0-9._@-]*$ ]]; then echo "NHL95_WEB_HOST is no user@host: $NHL95_WEB_HOST" >&2; exit 2; fi
}
