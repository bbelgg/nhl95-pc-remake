#!/usr/bin/env bash
# The checks that need neither the game's files nor Godot: every script can be read by its own
# language, the site's invite gate holds and its scripts find their settings. A few seconds; .github/workflows/checks.yml runs the same.
# A tool that is not installed is left out and named. The game's own tests: tools/test.sh.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
bad=0
said() { if [ "$1" -eq 0 ]; then echo "ok   $2"; else echo "FAIL $2"; bad=1; fi; }
skip() { echo "SKIP $1"; }
# files <pattern>...: those that git has or would take
files() { git ls-files -z --cached --others --exclude-standard -- "$@" | while IFS= read -r -d '' f; do [ -f "$f" ] && printf '%s\0' "$f"; done; }
# each <what> <command>... : the command with every file of stdin as its last word
each() {
  local what="$1" rc=0 n=0 f; shift
  while IFS= read -r -d '' f; do n=$((n + 1)); "$@" "$f" || { echo "     in $f"; rc=1; }; done
  [ "$n" -gt 0 ] || { echo "     no files"; rc=1; }
  said "$rc" "$what ($n files)"
}

# shell <zsh|other>: the shell scripts for zsh (by their first line), or the rest
shell() {
  local f line is
  while IFS= read -r -d '' f; do
    IFS= read -r line < "$f" || true
    case "$line" in '#!'*zsh*) is=zsh ;; *) is=other ;; esac
    [ "$is" != "$1" ] || printf '%s\0' "$f"
  done < <(files '*.sh' '*.command')
}

each "bash -n" bash -n < <(shell other)
if command -v zsh >/dev/null; then each "zsh -n" zsh -n < <(shell zsh); else skip "zsh is not installed: its scripts were not read"; fi
if command -v shellcheck >/dev/null; then each "shellcheck, errors" shellcheck -S error < <(shell other)
else skip "shellcheck is not installed"; fi

each "node --check" node --check < <(files '*.js' '*.mjs')

pycache="$(mktemp -d)"
trap 'rm -rf "$pycache"' EXIT
export PYTHONPYCACHEPREFIX="$pycache"
each "python -m py_compile" python3 -m py_compile < <(files '*.py')

if command -v pwsh >/dev/null; then
  parse() {
    FILE="$1" pwsh -NoProfile -NonInteractive -Command '$e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path -LiteralPath $env:FILE).ProviderPath, [ref]$null, [ref]$e); $e | ForEach-Object { "     line $($_.Extent.StartLineNumber): $($_.Message)" }; exit [int]($e.Count -gt 0)'
  }
  each "PowerShell parse" parse < <(files '*.ps1')
else skip "pwsh is not installed: the .ps1 files were not read"; fi

# The site's Content-Security-Policy forbids eval: such a call works on this computer and not there.
if files '*.gd' | xargs -0 grep -nE '^[^#]*JavaScriptBridge\.eval\('; then said 1 "no JavaScriptBridge.eval"; else said 0 "no JavaScriptBridge.eval"; fi

# The browser's engine is built without the deprecated functions (docs/WEB.md): a script with one does not load there.
if files '*.gd' ':!tests/*' ':!tools/*' | xargs -0 grep -nE '^[^#]*(\bColor8\(|\bImage\.create\()'; then said 1 "no deprecated functions, which the browser lacks"; else said 0 "no deprecated functions, which the browser lacks"; fi

# Paths of somebody's own computer say nothing to others.
if files '*' ':!tools/check.sh' | xargs -0 grep -nIE '/Users/[A-Za-z]|/Volumes/[A-Za-z]|/home/[a-z]+/src' 2>/dev/null; then said 1 "no paths of one computer"; else said 0 "no paths of one computer"; fi

# What the graphics need of the original game comes from each player's own files (tools/web/hd-originals.gd).
if files 'hd/pack/*' | tr '\0' '\n' | grep -E '/baked/(3-0|14-1)-[0-9]|/(logos|faces|masks)/'; then said 1 "hd/pack holds only our own pictures"; else said 0 "hd/pack holds only our own pictures"; fi

tools/web/version.sh state >/dev/null; said $? "GAME_VERSION can be read for the builds"

node tests/web/gate.mjs | grep -v '^ok '
said "${PIPESTATUS[0]}" "the invite gate (node tests/web/gate.mjs)"

tests/web/site.sh | grep -v '^ok '
said "${PIPESTATUS[0]}" "the site's settings (tests/web/site.sh)"

python3 tests/tools/pack_tools.py 2>&1 | grep -v '^\.*$\|^-*$\|^Ran\|^OK'
said "${PIPESTATUS[0]}" "the tools for roster packs (python3 tests/tools/pack_tools.py)"

if command -v node >/dev/null; then
  node --test $(ls tests/maker/*.mjs | grep -v '/\(lib\|game\)\.mjs') 2>&1 | grep '^✖\|^  [A-Z]'
  said "${PIPESTATUS[0]}" "the league maker's core (node --test tests/maker/...)"
fi

[ "$bad" -eq 0 ] && echo "CHECKS PASS" || echo "CHECKS FAIL"
exit "$bad"
