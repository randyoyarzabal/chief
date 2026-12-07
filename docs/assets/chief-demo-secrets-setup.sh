#!/bin/bash
# Throwaway shared secrets file for the docs clip. Sourced inside Hide, after
# chief-demo-shell.sh --setup. Does not read or write this machine's secrets,
# its keychain, or ~/.chief_config.sh.
#
# The only secrets file is <plugins>/.chief_shared-secrets.

__chief_demo_secrets_encrypt() {
  local dest="$1" body="$2" plain
  plain="$(mktemp "${TMPDIR:-/tmp}/chief-demo-plain.XXXXXX")"
  printf '%s\n' "$body" > "$plain"
  gpg --batch --yes --pinentry-mode loopback \
    --passphrase-file "${CHIEF_SECRETS_PASSWORD_FILE}" \
    --armor --symmetric --cipher-algo AES256 \
    -o "$dest" "$plain"
  rm -f "$plain"
}

# The demo shell already loaded Chief from the real home. Point the rest at
# a sandbox so the path stays off this machine.
export HOME=/tmp/riley
rm -rf "$HOME"
mkdir -p "$HOME/plugins"
export CHIEF_SECRETS_PASSWORD_FILE="$HOME/pw"
printf '%s\n' 'demo-pass' > "$CHIEF_SECRETS_PASSWORD_FILE"
unset ANSIBLE_VAULT_PASSWORD_FILE
unset CHIEF_SECRETS_FILE

__chief_demo_secrets_encrypt "$HOME/plugins/.chief_shared-secrets" 'export DEMO_LAYER=shared'

export CHIEF_CFG_PLUGINS_TYPE=local
export CHIEF_CFG_PLUGINS_PATH="$HOME/plugins"
export CHIEF_CFG_PLUGINS_GIT_PATH=
export CHIEF_CFG_USER=riley

# shellcheck disable=SC1090
source "${CHIEF_PATH}/libs/core/plugins/secrets_chief-plugin.sh"

# Status asks the keychain whether a password is saved. These stand in so the
# clip never calls `security` or reads a saved password.
__chief_secrets_keychain_kind() { printf '%s' macos; }
__chief_secrets_store_where() { return 0; }
__chief_secrets_keychain_pw() { return 1; }
__chief_secrets_keychain_moved_account() { return 1; }
__chief_secrets_store_get() { return 1; }

cd "$HOME" || return 1
__chief_demo_prompt
