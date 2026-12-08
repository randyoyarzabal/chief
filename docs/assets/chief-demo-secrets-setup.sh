#!/bin/bash
# Throwaway shared secrets file for the docs clip. Sourced inside Hide, after
# chief-demo-shell.sh --setup. Does not read or write this machine's secrets,
# its keychain, or ~/.chief_config.sh.
#
# The only secrets file is <plugins>/.chief_shared-secrets. No password is saved at
# first, so the first load asks; chief.secrets_password-save then "saves" it in a
# stand-in keychain under $HOME (never the real one), and the next load does not ask.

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

__chief_demo_secrets_encrypt "$HOME/plugins/.chief_shared-secrets" 'export DEPLOY_TOKEN=demo-token-1234'
# The Secrets clip (CHIEF_DEMO_SECRETS_ASK=1) shows the password prompt, so the
# password file only built the demo file there. The hero and indicators clips keep it.
if [[ "${CHIEF_DEMO_SECRETS_ASK:-}" == 1 ]]; then
  rm -f "$CHIEF_SECRETS_PASSWORD_FILE"
  unset CHIEF_SECRETS_PASSWORD_FILE
fi

export CHIEF_CFG_PLUGINS_TYPE=local
export CHIEF_CFG_PLUGINS_PATH="$HOME/plugins"
export CHIEF_CFG_PLUGINS_GIT_PATH=
export CHIEF_CFG_USER=riley

# shellcheck disable=SC1090
source "${CHIEF_PATH}/libs/core/plugins/secrets_chief-plugin.sh"

# A stand-in keychain: a folder in the sandbox. The clip never calls `security`
# and never reads this machine's keychain or file store.
__demo_kc="$HOME/.demo-keychain"
mkdir -p "$__demo_kc"
__chief_secrets_keychain_kind() { printf '%s' macos; }
__chief_secrets_keychain_moved_account() { return 1; }
__chief_secrets_keychain_pw() {
  local f="$__demo_kc/$(printf '%s' "$1" | shasum | cut -c1-16)"
  [[ -s "$f" ]] && cat "$f"
}
__chief_secrets_store_put() {
  local pw; IFS= read -r pw
  printf '%s' "$pw" > "$__demo_kc/$(printf '%s' "$1" | shasum | cut -c1-16)"
  unset pw
}
__chief_secrets_store_del() { rm -f "$__demo_kc/$(printf '%s' "$1" | shasum | cut -c1-16)"; }

cd "$HOME" || return 1
__chief_demo_prompt
