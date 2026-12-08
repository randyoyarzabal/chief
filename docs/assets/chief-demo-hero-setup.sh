#!/bin/bash
# Hidden setup for the README clip. Sources after chief-demo-shell.sh --setup and
# chief-demo-secrets-setup.sh (which moves HOME to /tmp/riley and makes a throwaway,
# gpg-encrypted shared secrets file). Adds a made-up "ship" plugin to the throwaway
# plugins repo, which is a git checkout with a local remote so chief.git_commit can push.
# Nothing here reads or writes this machine's plugins, secrets, keychain or config.

# Temp files (the decrypted copy chief.secrets_file-edit opens) stay in the sandbox, so
# the editor's status line shows no path from this machine.
export TMPDIR="$HOME/tmp"
mkdir -p "$TMPDIR"

# The shared secrets: made-up values, encrypted at rest.
__chief_demo_secrets_encrypt "$HOME/plugins/.chief_shared-secrets" 'export DEPLOY_TOKEN="demo-7f3a9c41e2"
export DB_PASSWORD="not-a-real-one"'

cat > "$HOME/plugins/ship_chief-plugin.sh" <<'PLUGIN'
#!/usr/bin/env bash
# ship: deploy helpers (a made-up plugin for the README clip).

function ship.deploy() {
  echo "Deploying ${1:-api} to ${2:-staging} with \$DEPLOY_TOKEN..."
}
function ship.status() {
  printf '  %-8s %-10s %s\n' api staging healthy web staging healthy worker prod healthy
}
function ship.logs() { echo "Tailing ${1:-api} logs..."; }
function ship.rollback() { echo "Rolling back ${1:-api}..."; }
PLUGIN

git -C "$HOME/plugins" init -q -b main
git -C "$HOME/plugins" add -A
git -C "$HOME/plugins" -c user.email=riley@example.com -c user.name=Riley commit -q -m "Shared plugins"
git clone -q --bare "$HOME/plugins" "$HOME/plugins.git"
git -C "$HOME/plugins" remote add origin "$HOME/plugins.git"
git -C "$HOME/plugins" fetch -q origin
git -C "$HOME/plugins" branch -q -u origin/main
git -C "$HOME/plugins" config user.email riley@example.com
git -C "$HOME/plugins" config user.name Riley
# The change the clip commits and pushes.
printf '%s\n' 'function ship.promote() { echo "Promoting ${1:-api} from staging to prod..."; }' >> "$HOME/plugins/ship_chief-plugin.sh"

# shellcheck disable=SC1091
source "$HOME/plugins/ship_chief-plugin.sh"
__chief_get_plugins() { echo "ship|tf|helm|logs"; }
# The hints then say what Tab completes, and use the alias.
export CHIEF_CFG_COMPLETION=true CHIEF_CFG_HINTS=true
# The c.* alias (CHIEF_CFG_ALIAS=c): Chief makes these when it loads; the demo shell
# loaded the library once, so make them here.
for __f in $(compgen -A function chief.); do
  eval "c.${__f#chief.}() { ${__f} \"\$@\"; }"
done
unset __f
# The hints' Tracking line would name this machine's checkout; show the stable branch.
__chief_update_branch() { echo main; }
__chief_update_branch_auto() { return 1; }
# The git plugin (chief.git_commit); the demo shell loads only the library.
# shellcheck disable=SC1091
source "${CHIEF_PATH}/libs/core/plugins/git_chief-plugin.sh"
cd "$HOME" || return 1
