#!/usr/bin/env bash
# Copyright (C) 2025 Randy E. Oyarzabal <github@randyoyarzabal.com>
########################################################################
# Chief Test Suite - team mode and onboarding
#
# A shared plugins repo (a local bare git repo standing in for a git server,
# with the plugins folder deep inside it) holding team and personal settings,
# profiles and secrets. Covers: layered settings, profiles running before
# plugins and once, chief.on_startup, chief.host_is, CHIEF_CFG_USER checks,
# layered secrets, chief.plugin repo and install.sh --repo.
# Everything runs in a scratch HOME; nothing touches the user's setup.
########################################################################

set -uo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

PASSED=0
FAILED=0
SKIPPED=0
pass() { echo -e "${GREEN}[PASS]${NC} $1"; PASSED=$((PASSED + 1)); }
fail() { echo -e "${RED}[FAIL]${NC} $1"; FAILED=$((FAILED + 1)); }
skip() { echo -e "${YELLOW}[SKIP]${NC} $1"; SKIPPED=$((SKIPPED + 1)); }
check() { if [[ "$2" == 0 ]]; then pass "$1"; else fail "$1${3:+ (got: $3)}"; fi; }

WORK="$(mktemp -d)"
export GNUPGHOME="$WORK/gnupg"
mkdir -p "$GNUPGHOME" && chmod 700 "$GNUPGHOME"
cleanup() {
  command -v gpgconf >/dev/null 2>&1 && gpgconf --kill gpg-agent >/dev/null 2>&1
  rm -rf "$WORK"
}
trap cleanup EXIT

echo -e "${BLUE}[INFO]${NC} Team mode tests (bash ${BASH_VERSION})"

GIT=(git -c user.name=Test -c user.email=test@example.com -c init.defaultBranch=main)
FOLDER="path/to/plugins"

# --- The shared repo ---------------------------------------------------
BARE="$WORK/common.git"
"${GIT[@]}" init -q --bare "$BARE"
SEED="$WORK/seed"
"${GIT[@]}" clone -q "$BARE" "$SEED" 2>/dev/null
mkdir -p "$SEED/$FOLDER/users/alice"
D="$SEED/$FOLDER"
cat > "$D/.chief_shared-config.sh" <<'EOF'
CHIEF_CFG_HINTS=true
CHIEF_CFG_BANNER=false
CHIEF_CFG_PLUGINS_PATH=/somewhere/else
EOF
printf 'CHIEF_CFG_BANNER=true\nCHIEF_CFG_BANNER_INDICATORS=""\n' > "$D/users/alice/config.sh"
cat > "$D/.chief_shared-profile.sh" <<'EOF'
export TEAM_VAR=team
if chief.host_is '*'; then export HOST_VAR=matched; fi
PROFILE_RUNS=$(( ${PROFILE_RUNS:-0} + 1 ))
EOF
cat > "$D/users/alice/profile.sh" <<'EOF'
export TEAM_VAR=personal
chief.on_startup 'STARTUP_ORDER="${STARTUP_ORDER:-}on_startup;"'
EOF
printf 'SEEN_AT_LOAD="$TEAM_VAR/${HOST_VAR:-}"\nSTARTUP_ORDER="${STARTUP_ORDER:-}plugin;"\n' > "$D/probe_chief-plugin.sh"
( cd "$SEED" && "${GIT[@]}" add -A && "${GIT[@]}" commit -qm seed && "${GIT[@]}" push -q origin main ) >/dev/null 2>&1

# A host already pointed at the repo (as chief.plugin repo / install.sh --repo would leave it).
HOMEA="$WORK/home-a"
mkdir -p "$HOMEA"
"${GIT[@]}" clone -q "$BARE" "$HOMEA/chief_plugins" 2>/dev/null
write_cfg() { # <home> [user]
  cat > "$1/.chief_config.sh" <<EOF
CHIEF_CFG_BANNER=false
CHIEF_CFG_HINTS=false
CHIEF_CFG_SSH_LOAD_KEYS=false
CHIEF_CFG_CHECK_UPDATES=false
CHIEF_CFG_PLUGINS_TYPE="remote"
CHIEF_CFG_PLUGINS_GIT_REPO="$BARE"
CHIEF_CFG_PLUGINS_GIT_BRANCH="main"
CHIEF_CFG_PLUGINS_GIT_PATH="$FOLDER"
CHIEF_CFG_PLUGINS_PATH="$1/chief_plugins"
CHIEF_CFG_PLUGINS_CHECK_UPDATES=false
CHIEF_CFG_USER="${2-alice}"
EOF
}
write_cfg "$HOMEA"

# Start Chief on a host. Usage: start <home> <-c|-ic> <code after start-up> [env...]
start() {
  local home="$1" mode="$2" code="$3"; shift 3
  env -i PATH="$PATH" TERM=dumb NO_COLOR=1 HOME="$home" USER=alice GNUPGHOME="$GNUPGHOME" \
    CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="$home/.chief_config.sh" "$@" \
    "$BASH" --norc --noprofile "$mode" 'source "$CHIEF_PATH/chief.sh" >/dev/null 2>"$HOME/startup.err"; '"$code" </dev/null 2>&1
}

# --- Layered settings and profiles --------------------------------------
out="$(start "$HOMEA" -c 'echo "banner=$CHIEF_CFG_BANNER hints=$CHIEF_CFG_HINTS path=$CHIEF_CFG_PLUGINS_PATH layers=[$CHIEF_CONFIG_LAYERS]"')"
check "Settings: host < shared < personal (personal banner wins, shared hints apply)" \
  "$( [[ "$out" == *"banner=true hints=true"* && "$out" == *"layers=[local shared personal]"* ]]; echo $?)" "$out"
check "Settings: the repo can't redirect where it is (PLUGINS_PATH stays local)" \
  "$( [[ "$out" == *"path=$HOMEA/chief_plugins "* ]]; echo $?)" "$out"

out="$(start "$HOMEA" -c 'echo "seen=$SEEN_AT_LOAD runs=$PROFILE_RUNS order=$STARTUP_ORDER profile=[$CHIEF_PROFILE_LAYERS]"; __chief_load_library >/dev/null 2>&1; echo "after-reload runs=$PROFILE_RUNS"')"
check "Profile: shared then personal run before plugins load (plugin saw personal/matched)" \
  "$( [[ "$out" == *"seen=personal/matched"* && "$out" == *"profile=[shared personal]"* ]]; echo $?)" "$out"
check "Profile: chief.on_startup runs after plugins, at the end of start-up" \
  "$( [[ "$out" == *"order=plugin;on_startup;"* ]]; echo $?)" "$out"
check "Profile: runs once; chief.reload doesn't re-run it" \
  "$( [[ "$out" == *"runs=1 "* && "$out" == *"after-reload runs=1"* ]]; echo $?)" "$out"

out="$(start "$HOMEA" -c 'chief.on_startup "echo ran-now"')"
check "chief.on_startup after start-up runs the command right away" "$( [[ "$out" == *"ran-now"* ]]; echo $?)" "$out"

# --- chief.host_is -------------------------------------------------------
out="$(start "$HOMEA" -c '
  chief.host_is my-laptop && echo A
  chief.host_is "my-*" && echo B
  chief.host_is "alice@my-laptop" && echo C
  chief.host_is "deploy@*" || echo D
  chief.host_is other "*-laptop" && echo E
  chief.host_is other || echo F
  if ! chief.host_is other "deploy@*"; then echo G; fi
  if ! chief.host_is other my-laptop; then echo X; fi' CHIEF_HOST=my-laptop)"
check "chief.host_is: name, wildcard, user@host, several patterns, no match, ! negation" \
  "$( [[ "$(tr -d '\n' <<<"$out")" == "ABCDEFG" ]]; echo $?)" "$out"

# --- CHIEF_CFG_USER is required in a team repo (one with users/) -------
HOMEB="$WORK/home-b"; mkdir -p "$HOMEB"
"${GIT[@]}" clone -q "$BARE" "$HOMEB/chief_plugins" 2>/dev/null
write_cfg "$HOMEB" ""
start "$HOMEB" -ic 'echo "layers=[$CHIEF_CONFIG_LAYERS] profile=[$CHIEF_PROFILE_LAYERS]" > "$HOME/out"' >/dev/null
out="$(cat "$HOMEB/out" "$HOMEB/startup.err" 2>/dev/null)"
check "User unset: shared layers still load, personal ones don't, and a warning says how to fix it" \
  "$( [[ "$out" == *"layers=[local shared]"* && "$out" == *"profile=[shared]"* && "$out" == *"CHIEF_CFG_USER isn't set"*"chief.config set user"* ]]; echo $?)" "$out"
write_cfg "$HOMEB" "nobody"
start "$HOMEB" -ic 'true' >/dev/null
out="$(cat "$HOMEB/startup.err" 2>/dev/null)"
check "User with no folder in the repo: a note suggests a typo or creating one" \
  "$( [[ "$out" == *"No personal folder for 'nobody'"* ]]; echo $?)" "$out"
out="$(start "$HOMEA" -c 'chief.status')"
check "chief.status: shows the user and the layers in use" \
  "$( [[ "$out" == *"Team repo: user alice · settings: local shared personal · profile: shared personal"* ]]; echo $?)" "$out"

# --- chief.config set notes a setting the shared layers override --------
out="$(start "$HOMEA" -c 'chief.config set -y hints false')"
check "config-set: says when the shared settings also set it (and take precedence)" \
  "$( [[ "$out" == *"also set in the shared repo's shared settings"* ]]; echo $?)" "$out"

# --- chief.config / chief.config shared warn when a later layer wins -------
# The editors wait a second first: chief.config spots a save by its modification time,
# which macOS reports to the second.
printf '#!/bin/sh\nsleep 1\nprintf "CHIEF_CFG_HINTS=false\\nCHIEF_CFG_BANNER=false\\nCHIEF_CFG_VERBOSE=false\\n" >> "$1"\n' > "$WORK/cfg-editor.sh"
printf '#!/bin/sh\nsleep 1\nprintf "CHIEF_CFG_BANNER=true\\n" >> "$1"\n' > "$WORK/cfg-same-editor.sh"
chmod +x "$WORK/cfg-editor.sh" "$WORK/cfg-same-editor.sh"
out="$(start "$HOMEA" -c 'chief.config' EDITOR="$WORK/cfg-editor.sh")"
check "chief.config: warns when the shared settings override a setting you changed" \
  "$( [[ "$out" == *"⚠ Warning: 2 settings you changed have no effect"*'CHIEF_CFG_HINTS="false" here, but the shared settings set it to "true"'*"chief.config shared"* ]]; echo $?)" "$out"
check "chief.config: names your settings in the repo when they are the ones that win" \
  "$( [[ "$out" == *'CHIEF_CFG_BANNER="false" here, but your settings in the shared repo set it to "true"'*"chief.config shared --personal"* ]]; echo $?)" "$out"
check "chief.config: no warning for a setting that takes effect" \
  "$( [[ "$out" != *"CHIEF_CFG_VERBOSE="* ]]; echo $?)" "$out"
write_cfg "$HOMEA"
out="$(start "$HOMEA" -c 'chief.config' EDITOR="$WORK/cfg-same-editor.sh")"
check "chief.config: no warning when your value is the one in effect" \
  "$( [[ "$out" != *"Warning:"* ]]; echo $?)" "$out"
write_cfg "$HOMEA"
out="$(start "$HOMEA" -c 'chief.config shared' EDITOR="$WORK/cfg-editor.sh")"
check "chief.config shared: warns when your personal settings override the shared one" \
  "$( [[ "$out" == *"⚠ Warning: 1 setting you changed has no effect"*'CHIEF_CFG_BANNER="false" here, but your settings'*"chief.config shared --personal"* && "$out" != *"CHIEF_CFG_HINTS="* ]]; echo $?)" "$out"
"${GIT[@]}" -C "$HOMEA/chief_plugins" checkout -q -- "$FOLDER/.chief_shared-config.sh" 2>/dev/null

# --- chief.config set --shared / --personal ---------------------------------
SCF="$HOMEA/chief_plugins/$FOLDER/.chief_shared-config.sh"
PCF="$HOMEA/chief_plugins/$FOLDER/users/alice/config.sh"
out="$(start "$HOMEA" -c 'chief.config set --shared -y prompt_style legacy; echo "rc=$? style=$CHIEF_CFG_PROMPT_STYLE"')"
check "config-set --shared: sets it in the shared settings, applies it, and says how to push (--yes)" \
  "$( grep -qx 'CHIEF_CFG_PROMPT_STYLE=legacy' "$SCF" && [[ "$out" == *"rc=0 style=legacy"* && "$out" == *"Not pushed (--yes doesn't push)"*"git -C"*"push"* ]]; echo $?)" "$out
$(cat "$SCF")"
check "config-set --shared: the line takes the setting's place, under its Options comment" \
  "$( grep -B1 -x 'CHIEF_CFG_PROMPT_STYLE=legacy' "$SCF" | grep -qx '# Options: chief | legacy' && ! grep -q '^#CHIEF_CFG_PROMPT_STYLE=' "$SCF"; echo $?)" "$(cat "$SCF")"
out="$(start "$HOMEA" -c 'chief.config list; echo ===; chief.config set --list')"
check "chief.config list and config-set --list: the value in effect, from the shared layer" \
  "$( [[ "$(echo "$out" | grep -cE 'PROMPT_STYLE.*shared.*"legacy"')" == 2 && "$out" == *"layers: host shared"* ]]; echo $?)" "$out"
check "chief.config list: a setting no layer sets shows default" \
  "$( echo "$out" | grep -qE 'PROMPT_CLOCK.*default'; echo $?)" "$out"
check "chief.config list: true/false are not quoted, other values are" \
  "$( echo "$out" | grep -qE '^ +BANNER +[a-z]+ +(true|false)( |$)' && echo "$out" | grep -qE 'PROMPT_CLOCK +default +"24"'; echo $?)" "$out"
out="$(start "$HOMEA" -c 'chief.config set --shared -y prompt_style chief; chief.config set --shared -y prompt_style legacy')"
check "config-set --shared: setting it again replaces the line instead of adding one" \
  "$( [[ "$(grep -c '^CHIEF_CFG_PROMPT_STYLE=' "$SCF")" == 1 ]]; echo $?)" "$(cat "$SCF")"
out="$(start "$HOMEA" -c 'chief.config set --personal -y banner_style compact')"
check "config-set --personal: sets it in your settings in the repo" \
  "$( grep -qx 'CHIEF_CFG_BANNER_STYLE=compact' "$PCF"; echo $?)" "$out"
out="$(start "$HOMEA" -c 'chief.config set --shared -y plugins_git_branch dev; echo "rc=$?"')"
check "config-set --shared: refuses a setting that comes from each host's own config" \
  "$( [[ "$out" == *"can't go in the shared settings"*"rc=1"* ]] && ! grep -q '^CHIEF_CFG_PLUGINS_GIT_BRANCH=' "$SCF"; echo $?)" "$out"
"${GIT[@]}" -C "$HOMEA/chief_plugins" checkout -q -- "$FOLDER/.chief_shared-config.sh" "$FOLDER/users/alice/config.sh" 2>/dev/null

# --- The shared settings files list the settings they can use -------------
SCF="$HOMEA/chief_plugins/$FOLDER/.chief_shared-config.sh"
out="$(start "$HOMEA" -c 'chief.config shared' EDITOR=true)"
check "chief.config shared: every setting in order, unset ones commented with options above, local-only left out" \
  "$( grep -B1 -x '#CHIEF_CFG_PROMPT_STYLE="chief"' "$SCF" | grep -qx '# Options: chief | legacy' && ! grep -q 'CHIEF_CFG_PLUGINS_GIT_REPO\|CHIEF_CFG_USER=' "$SCF" && grep -qx 'CHIEF_CFG_HINTS=true' "$SCF" && ! grep -q '^# ---- Settings you can use' "$SCF"; echo $?)" "$(cat "$SCF")"
check "chief.config shared: with no edits, says the file was updated and offers to share it" \
  "$( [[ "$out" == *"Chief updated"*"template's order"* ]]; echo $?)" "$out"
printf '#!/bin/sh\nsleep 1\nsed -i.bak "s/^#CHIEF_CFG_COLORED_LS=false$/CHIEF_CFG_COLORED_LS=true/" "$1"; rm -f "$1.bak"\n' > "$WORK/uncomment-editor.sh"; chmod +x "$WORK/uncomment-editor.sh"
out="$(start "$HOMEA" -c 'chief.config shared' EDITOR="$WORK/uncomment-editor.sh")"
check "chief.config shared: a setting uncommented in place is kept there" \
  "$( grep -qx 'CHIEF_CFG_COLORED_LS=true' "$SCF" && ! grep -q '^#CHIEF_CFG_COLORED_LS=' "$SCF"; echo $?)" "$(cat "$SCF")"
"${GIT[@]}" -C "$HOMEA/chief_plugins" checkout -q -- "$FOLDER/.chief_shared-config.sh" 2>/dev/null

# --- Unset settings get the template's defaults --------------------------
# A host config that leaves settings out (because the shared settings set them)
# must behave like a fresh install, not treat a missing on/off setting as "on".
HOMEU="$WORK/home-u"; mkdir -p "$HOMEU"
printf 'CHIEF_CFG_BANNER=false\nCHIEF_CFG_PLUGINS_TYPE="local"\nCHIEF_CFG_PLUGINS_PATH=""\nCHIEF_CFG_SSH_KEYS_PATH="$HOME/.ssh"\n' > "$HOMEU/.chief_config.sh"
out="$(start "$HOMEU" -ic 'echo "autocheck=[$CHIEF_CFG_CHECK_UPDATES] hints=[$CHIEF_CFG_HINTS] ls=[$CHIEF_CFG_COLORED_LS] multi=[$CHIEF_CFG_MULTILINE_PROMPT] banner=[$CHIEF_CFG_BANNER] sshload=[${CHIEF_CFG_SSH_LOAD_KEYS-unset}] repo=[${CHIEF_CFG_PLUGINS_GIT_REPO-unset}] user=[${CHIEF_CFG_USER-unset}]"')"
check "Unset settings: on/off settings get the template's defaults (an update check doesn't turn on)" \
  "$( [[ "$out" == *"autocheck=[false] hints=[true] ls=[false] multi=[false] banner=[false]"* ]]; echo $?)" "$out"
check "Unset settings: the repo location, CHIEF_CFG_USER and SSH_LOAD_KEYS stay unset" \
  "$( [[ "$out" == *"sshload=[unset] repo=[unset] user=[unset]"* ]]; echo $?)" "$out"

# --- Colors survive a reload with its output silenced -----------------------
# chief.config shared and chief.plugin repo reload with >/dev/null; that used to turn every
# color (prompt included) off until a new terminal, since stdout wasn't a TTY for that call.
out="$(env -i PATH="$PATH" TERM=xterm HOME="$HOMEU" CHIEF_FORCE_COLOR=1 CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="$HOMEU/.chief_config.sh" \
  "$BASH" --norc --noprofile -ic 'source "$CHIEF_PATH/chief.sh" >/dev/null 2>&1; unset CHIEF_FORCE_COLOR
    __chief_load_library >/dev/null 2>&1; echo "kept=[${CHIEF_NO_COLOR:+on}]"
    export NO_COLOR=1; __chief_load_library >/dev/null 2>&1; echo "no_color=[${CHIEF_NO_COLOR:+on}]"' </dev/null 2>/dev/null)"
check "Colors: a silenced reload in an interactive shell keeps them; NO_COLOR still turns them off" \
  "$( [[ "$out" == *"kept=[on]"* && "$out" == *"no_color=[]"* ]]; echo $?)" "$out"

# --- chief.config update and the shared settings ------------------------
# alice's personal settings set CHIEF_CFG_BANNER_INDICATORS; this host's config doesn't have it.
out="$(echo n | env -i PATH="$PATH" TERM=dumb NO_COLOR=1 HOME="$HOMEA" USER=alice CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="$HOMEA/.chief_config.sh" \
  "$BASH" --norc --noprofile -c 'source "$CHIEF_PATH/chief.sh" --lib-only >/dev/null 2>&1; CHIEF_CFG_CONFIG_UPDATE_BACKUP=false chief.config update' 2>&1)"
newpart="$(sed -n '/New options to be added/,/Set in the shared settings/p' <<<"$out")"
check "config-update: an option the shared/personal settings set isn't 'new'; it's listed as set there" \
  "$( [[ "$out" == *"Set in the shared settings (chief.config shared), so not needed here:"*"CHIEF_CFG_BANNER_INDICATORS"* && "$newpart" != *"CHIEF_CFG_BANNER_INDICATORS"* ]]; echo $?)" "$out"
check "config-update: local-only settings in the shared file don't count (PLUGINS_PATH)" \
  "$( [[ "$(sed -n '/Set in the shared settings/,$p' <<<"$out")" != *"CHIEF_CFG_PLUGINS_PATH"* ]]; echo $?)" "$out"

# --- Layered secrets ---------------------------------------------------
if command -v gpg >/dev/null 2>&1; then
  printf 'teampass\n' > "$WORK/team.pass"; printf 'mypass\n' > "$WORK/my.pass"
  enc() { printf '%s\n' "$2" | gpg --batch --yes --armor --passphrase-file "$3" --symmetric --cipher-algo AES256 -o "$1" 2>/dev/null; }
  HA="$HOMEA/chief_plugins/$FOLDER"
  enc "$HA/.chief_shared-secrets" 'export S_TEAM=1; export S_WHO=team' "$WORK/team.pass"
  enc "$HA/users/alice/secrets" 'export S_MINE=1; export S_WHO=personal' "$WORK/my.pass"
  enc "$HOMEA/.chief_user-secrets" 'export S_HOST=1' "$WORK/my.pass"
  # Saved passwords (file store) so loading doesn't prompt; the team file gets the wrong one first.
  save() { start "$HOMEA" -c "__chief_secrets_store_put '$1' file <<<'$2'" CHIEF_SECRETS_NO_KEYCHAIN=1 CHIEF_SECRETS_STORE_DIR="$WORK/store" >/dev/null; }
  save "$HA/users/alice/secrets" mypass; save "$HOMEA/.chief_user-secrets" mypass; save "$HA/.chief_shared-secrets" wrongpass
  out="$(start "$HOMEA" -c 'chief.secrets load --quiet; echo "rc=$? team=${S_TEAM:-} mine=${S_MINE:-} host=${S_HOST:-}"' CHIEF_SECRETS_NO_KEYCHAIN=1 CHIEF_SECRETS_STORE_DIR="$WORK/store")"
  check "Secrets: a failing shared file doesn't stop personal and host secrets (rc=1, says which)" \
    "$( [[ "$out" == *"rc=1 team= mine=1 host=1"* && "$out" == *"Skipped the shared secrets"* ]]; echo $?)" "$out"
  save "$HA/.chief_shared-secrets" teampass
  out="$(start "$HOMEA" -c 'chief.secrets load --quiet; echo "rc=$? team=$S_TEAM mine=$S_MINE host=$S_HOST who=$S_WHO"; __chief_banner_secrets' CHIEF_SECRETS_NO_KEYCHAIN=1 CHIEF_SECRETS_STORE_DIR="$WORK/store")"
  check "Secrets: no file name loads shared AND personal AND host; personal overrides shared" \
    "$( [[ "$out" == *"rc=0 team=1 mine=1 host=1 who=personal"* && "$out" == *"secrets: loaded (3)"* ]]; echo $?)" "$out"
  out="$(start "$HOMEA" -c 'chief.secrets load --personal --quiet; echo "team=${S_TEAM:-} mine=${S_MINE:-}"' CHIEF_SECRETS_NO_KEYCHAIN=1 CHIEF_SECRETS_STORE_DIR="$WORK/store")"
  check "Secrets: --personal loads just yours" "$( [[ "$out" == *"team= mine=1"* ]]; echo $?)" "$out"
  # Start-up load (CHIEF_CFG_SECRETS_LOAD / _NONINTERACTIVE), with the saved passwords above.
  SENV=(CHIEF_SECRETS_NO_KEYCHAIN=1 CHIEF_SECRETS_STORE_DIR="$WORK/store")
  report='echo "n=${#CHIEF_SECRETS_LOADED[@]} team=${S_TEAM:-} mine=${S_MINE:-} host=${S_HOST:-}"; for f in "${!CHIEF_SECRETS_LOADED[@]}"; do echo "rec=${CHIEF_SECRETS_LOADED[$f]}"; done; echo "err=[$(cat "$HOME/startup.err")]"'
  write_cfg "$HOMEA"
  out="$(start "$HOMEA" -ic "$report" "${SENV[@]}")"
  check "Start-up load: off by default (nothing loaded)" "$( [[ "$out" == *"n=0 "* ]]; echo $?)" "$out"
  write_cfg "$HOMEA"; echo 'CHIEF_CFG_SECRETS_LOAD=true' >> "$HOMEA/.chief_config.sh"
  out="$(start "$HOMEA" -ic "$report" "${SENV[@]}")"
  check "Start-up load: true loads shared, personal and host in an interactive shell, quietly" \
    "$( [[ "$out" == *"n=3 team=1 mine=1 host=1"* && "$out" != *"Success"* ]]; echo $?)" "$out"
  check "Start-up load: recorded as 'at start-up (CHIEF_CFG_SECRETS_LOAD)'" \
    "$( [[ "$out" == *"|at start-up (CHIEF_CFG_SECRETS_LOAD)|"* ]]; echo $?)" "$out"
  check "Start-up load: quiet without verbose (no 'Secrets loaded' line)" \
    "$( [[ "$out" != *"Secrets loaded:"* ]]; echo $?)" "$out"
  echo 'CHIEF_CFG_VERBOSE=true' >> "$HOMEA/.chief_config.sh"
  out="$(env -i PATH="$PATH" TERM=dumb NO_COLOR=1 HOME="$HOMEA" USER=alice GNUPGHOME="$GNUPGHOME" CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="$HOMEA/.chief_config.sh" "${SENV[@]}" \
    "$BASH" --norc --noprofile -ic 'source "$CHIEF_PATH/chief.sh" 2>/dev/null; for f in "${!CHIEF_SECRETS_LOADED[@]}"; do echo "rec=${CHIEF_SECRETS_LOADED[$f]}"; done' </dev/null 2>&1)"
  check "Start-up load: verbose names the files by layer, and doesn't mark them silent" \
    "$( [[ "$out" == *"Secrets loaded: shared ("*"personal ("*"this host ("* && "$out" == *"|no"* && "$out" != *"|yes"* ]]; echo $?)" "$out"
  write_cfg "$HOMEA"; echo 'CHIEF_CFG_SECRETS_LOAD=true' >> "$HOMEA/.chief_config.sh"
  out="$(start "$HOMEA" -c "$report" "${SENV[@]}")"
  check "Start-up load: true doesn't load in a non-interactive shell" "$( [[ "$out" == *"n=0 "* ]]; echo $?)" "$out"
  # saved: a file without a saved password is skipped with a note, never prompted for.
  start "$HOMEA" -c "__chief_secrets_store_del '$HOMEA/.chief_user-secrets'" "${SENV[@]}" >/dev/null
  write_cfg "$HOMEA"; echo 'CHIEF_CFG_SECRETS_LOAD=saved' >> "$HOMEA/.chief_config.sh"
  out="$(start "$HOMEA" -ic "$report" "${SENV[@]}")"
  check "Start-up load: saved skips a file with no saved password (with a note), never prompts" \
    "$( [[ "$out" == *"n=2 team=1 mine=1 host="* && "$out" == *"has no saved password"* && "$out" != *"GPG password"* && "$out" != *"Skipped the local"* ]]; echo $?)" "$out"
  write_cfg "$HOMEA"; printf 'CHIEF_CFG_SECRETS_LOAD=true\nCHIEF_CFG_SECRETS_LOAD_NONINTERACTIVE=true\n' >> "$HOMEA/.chief_config.sh"
  out="$(start "$HOMEA" -c "$report" "${SENV[@]}")"
  check "Start-up load: _NONINTERACTIVE=true loads saved-password files in scripts, with no output" \
    "$( [[ "$out" == *"n=2 team=1 mine=1 host="* && "$out" == *"err=[]"* ]]; echo $?)" "$out"
  write_cfg "$HOMEA"; echo 'CHIEF_CFG_SECRETS_LOAD=yes' >> "$HOMEA/.chief_config.sh"
  out="$(start "$HOMEA" -ic "$report" "${SENV[@]}")"
  check "Start-up load: an unknown value warns and loads nothing" \
    "$( [[ "$out" == *"n=0 "* && "$out" == *"isn't one of false, true or saved"* ]]; echo $?)" "$out"
  write_cfg "$HOMEA"
  save "$HOMEA/.chief_user-secrets" mypass

  out="$(start "$HOMEA" -c 'chief.secrets edit')"
  check "Secrets: with several files and no terminal, edit asks for --shared/--personal/--local" \
    "$( [[ "$out" == *"Pass --shared, --personal, --local or a path"* ]]; echo $?)" "$out"

  # Creating personal secrets on a host for a new user: lands in users/<user>/secrets, encrypted,
  # with no plaintext left in the repo folder.
  printf '#!/bin/sh\nprintf "export NEW_ONE=1\\n" > "$1"\n' > "$WORK/fake-editor.sh"; chmod +x "$WORK/fake-editor.sh"
  write_cfg "$HOMEA" "newbie"
  out="$(start "$HOMEA" -c 'chief.secrets edit --personal' EDITOR="$WORK/fake-editor.sh" CHIEF_SECRETS_PASSWORD_FILE="$WORK/my.pass")"
  nf="$HA/users/newbie/secrets"
  check "Secrets: --personal creates users/<user>/secrets, encrypted, with a password reminder" \
    "$( [[ -f "$nf" ]] && head -1 "$nf" | grep -q 'BEGIN PGP' && [[ "$out" == *"long, unique password"* ]]; echo $?)" "$out"
  check "Secrets: no plaintext copy is left in the repo folder" \
    "$( ! grep -rq 'NEW_ONE' "$HA/users/newbie" 2>/dev/null; echo $?)"
  write_cfg "$HOMEA"
else
  skip "Layered secrets tests (gpg not installed)"
fi

# --- Editing shared files: closing the editor without changes --------------
# (No terminal here, so a commit offer would only show its question; it must not appear at all.)
printf '#!/bin/sh\nprintf "export ADDED=1\\n" >> "$1"\n' > "$WORK/append-editor.sh"; chmod +x "$WORK/append-editor.sh"
HAP="$HOMEA/chief_plugins/$FOLDER"
write_cfg "$HOMEA" "bob"
out="$(start "$HOMEA" -c 'chief.config profile --personal' EDITOR=true)"
check "shared-profile: an untouched new personal profile isn't kept (no users/bob, no commit offer)" \
  "$( [[ ! -e "$HAP/users/bob" && "$out" == *"wasn't kept"* && "$out" != *"Not pushed"* ]]; echo $?)" "$out"
out="$(start "$HOMEA" -c 'chief.config shared --personal' EDITOR=true)"
check "config --personal: same for an untouched new personal settings file" \
  "$( [[ ! -e "$HAP/users/bob" && "$out" == *"wasn't kept"* && "$out" != *"Not pushed"* ]]; echo $?)" "$out"
out="$(start "$HOMEA" -c 'chief.config profile --personal' EDITOR="$WORK/append-editor.sh")"
check "shared-profile: an edited new profile is kept and offered for commit (declined: no terminal)" \
  "$( grep -q 'ADDED=1' "$HAP/users/bob/profile.sh" && [[ "$out" == *"Not pushed"* ]]; echo $?)" "$out"
rm -rf "$HAP/users/bob"
write_cfg "$HOMEA"
sum="$(cksum < "$HAP/.chief_shared-profile.sh")"
out="$(start "$HOMEA" -c 'chief.config profile' EDITOR=true)"
check "shared-profile: closing an existing profile without changes doesn't offer a commit" \
  "$( [[ "$(cksum < "$HAP/.chief_shared-profile.sh")" == "$sum" && "$out" != *"Not pushed"* ]]; echo $?)" "$out"
printf '# local tweak\n' >> "$HAP/.chief_shared-profile.sh"
out="$(start "$HOMEA" -c 'chief.config profile' EDITOR=true)"
check "shared-profile: earlier unpushed changes get a how-to-share note, not a question" \
  "$( [[ "$out" == *"earlier changes that aren't pushed"* && "$out" != *"Not pushed"* ]]; echo $?)" "$out"
git -C "$HOMEA/chief_plugins" checkout -q -- "$FOLDER/.chief_shared-profile.sh"
if command -v gpg >/dev/null 2>&1; then
  sum="$(cksum < "$HAP/users/alice/secrets")"
  out="$(start "$HOMEA" -c 'chief.secrets edit --personal' EDITOR=true CHIEF_SECRETS_PASSWORD_FILE="$WORK/my.pass")"
  check "Secrets: closing the editor without changes leaves the file as it was (no re-encrypt, no commit offer)" \
    "$( [[ "$(cksum < "$HAP/users/alice/secrets")" == "$sum" && "$out" == *"No changes"* && "$out" != *"Not pushed"* ]]; echo $?)" "$out"
fi

# --personal in a repo without users/ warns that it would make it a team repo (and keeps nothing).
mv "$HAP/users" "$WORK/users.aside"
write_cfg "$HOMEA" "bob"
out="$(start "$HOMEA" -c 'chief.config profile --personal' EDITOR=true)"
check "shared-profile --personal: the repo's first users/ gets a team-repo note, and nothing is kept" \
  "$( [[ "$out" == *"makes it a team repo"* && ! -e "$HAP/users" ]]; echo $?)" "$out"
mv "$WORK/users.aside" "$HAP/users"
write_cfg "$HOMEA"

# --- chief.plugin repo (a host that already has Chief) ------------------
HOMEC="$WORK/home-c"; mkdir -p "$HOMEC"
printf 'CHIEF_CFG_BANNER=false\nCHIEF_CFG_HINTS=false\nCHIEF_CFG_PLUGINS_TYPE="local"\nCHIEF_CFG_PLUGINS_PATH=""\n#CHIEF_CFG_USER=""\n' > "$HOMEC/.chief_config.sh"
out="$(start "$HOMEC" -c "chief.plugin repo '$BARE' --path $FOLDER")"
cfg="$(cat "$HOMEC/.chief_config.sh")"
check "plugin repo: without --user (no terminal) it still sets up, and warns that this is a team repo" \
  "$( [[ -d "$HOMEC/chief_plugins/.git" && "$out" == *"This is a team repo"*"chief.config set user"* ]] && ! grep -q '^CHIEF_CFG_USER="[^"]' <<<"$cfg"; echo $?)" "$out"
out="$(start "$HOMEC" -c "chief.plugin repo '$BARE' --path $FOLDER/ --user alice; echo \"layers=[\$CHIEF_CONFIG_LAYERS]\"")"
cfg="$(cat "$HOMEC/.chief_config.sh")"
check "plugin repo: clones the repo and points the config at the deep folder, as the user" \
  "$( [[ -d "$HOMEC/chief_plugins/.git" && "$cfg" == *"CHIEF_CFG_PLUGINS_TYPE=\"remote\""* && "$cfg" == *"CHIEF_CFG_PLUGINS_GIT_PATH=\"$FOLDER\""* && "$cfg" == *"CHIEF_CFG_USER=\"alice\""* && "$cfg" == *"CHIEF_CFG_PLUGINS_GIT_REPO=\"$BARE\""* ]]; echo $?)" "$cfg"
check "plugin repo: reports what the repo holds and applies the shared settings right away" \
  "$( [[ "$out" == *"Found: shared settings, shared profile"*"your settings, your profile"* && "$out" == *"layers=[local shared personal]"* ]]; echo $?)" "$out"
out="$(start "$HOMEC" -c "chief.plugin repo '$WORK/other.git' --user alice")"
check "plugin repo: with no terminal to ask, refuses to reuse a clone of another repo and leaves it as it was" \
  "$( [[ "$out" == *"is a clone of"*"not"*"other.git"* && "$out" == *"Refusing to reuse a clone of another repo"* && "$(git -C "$HOMEC/chief_plugins" remote get-url origin)" == "$BARE" ]]; echo $?)" "$out"
# Non-empty local plugins (not a git clone): move aside, then clone.
HOMEC2="$WORK/home-c2"; mkdir -p "$HOMEC2/chief_plugins/home"
printf 'local\n' > "$HOMEC2/chief_plugins/home/keep-me"
printf 'CHIEF_CFG_BANNER=false\nCHIEF_CFG_HINTS=false\nCHIEF_CFG_PLUGINS_TYPE="local"\nCHIEF_CFG_PLUGINS_PATH=""\n#CHIEF_CFG_USER=""\n' > "$HOMEC2/.chief_config.sh"
out="$(start "$HOMEC2" -c "chief.plugin repo '$BARE' --path $FOLDER --user alice")"
bak=( "$HOMEC2"/chief_plugins_backup_* )
check "plugin repo: backs up a non-empty local plugins folder, then clones" \
  "$( [[ -d "$HOMEC2/chief_plugins/.git" && -f "${bak[0]}/home/keep-me" && "$out" == *"backed up"* ]]; echo $?)" "$out"
out2="$(start "$HOMEC2" -c "chief.plugin repo '$BARE' --path $FOLDER --user alice")"
check "plugin repo: second run is idempotent (already using, no Next:)" \
  "$( [[ "$out2" == *"Already using"* && "$out2" != *"Next:"* ]]; echo $?)" "$out2"

# --- A repo only you use (no users/ folder): never asks for a user -------
PBARE="$WORK/personal.git"
"${GIT[@]}" init -q --bare "$PBARE"
PSEED="$WORK/pseed"; "${GIT[@]}" clone -q "$PBARE" "$PSEED" 2>/dev/null
mkdir -p "$PSEED/$FOLDER"
printf 'export MINE=1\n' > "$PSEED/$FOLDER/.chief_shared-profile.sh"
( cd "$PSEED" && "${GIT[@]}" add -A && "${GIT[@]}" commit -qm seed && "${GIT[@]}" push -q origin main ) >/dev/null 2>&1
HOMEP="$WORK/home-p"; mkdir -p "$HOMEP"
"${GIT[@]}" clone -q "$PBARE" "$HOMEP/chief_plugins" 2>/dev/null
write_cfg "$HOMEP" ""
sed -i.bak "s|$BARE|$PBARE|" "$HOMEP/.chief_config.sh"
start "$HOMEP" -ic 'echo "mine=${MINE:-} team=$(__chief_team_mode && echo yes || echo no)" > "$HOME/out"; chief.status >> "$HOME/out"' >/dev/null
out="$(cat "$HOMEP/out" "$HOMEP/startup.err" 2>/dev/null)"
check "Personal repo (no users/): its profile runs, no user warning, status shows the shared repo, no user" \
  "$( [[ "$out" == *"mine=1 team=no"* && "$out" != *"CHIEF_CFG_USER"* && "$out" != *"Team repo:"* && "$out" == *"Shared repo: settings: local"*"profile: shared"* ]]; echo $?)" "$out"

# --- install.sh --repo (a brand-new host) --------------------------------
HOMED0="$WORK/home-d0"; mkdir -p "$HOMED0"; touch "$HOMED0/.bash_profile"
out="$(env -i PATH="$PATH" HOME="$HOMED0" USER=alice TERM=dumb "$BASH" "$PROJECT_ROOT/tools/install.sh" --local --path "$HOMED0/.chief" --config "$HOMED0/.chief_config.sh" --repo "$BARE" --repo-path "$FOLDER" </dev/null 2>&1)"
cfg="$(cat "$HOMED0/.chief_config.sh" 2>/dev/null)"
check "install.sh --repo without --user (no terminal): installs, and warns that this is a team repo" \
  "$( [[ -d "$HOMED0/.chief" && -d "$HOMED0/chief_plugins/.git" && "$out" == *"This is a team repo"* ]] && ! grep -q '^CHIEF_CFG_USER="[^"]' <<<"$cfg"; echo $?)" "$(grep -iE 'team repo|error' <<<"$out")"
HOMED="$WORK/home-d"; mkdir -p "$HOMED"; touch "$HOMED/.bash_profile"
out="$(env -i PATH="$PATH" HOME="$HOMED" USER=alice TERM=dumb "$BASH" "$PROJECT_ROOT/tools/install.sh" --local --path "$HOMED/.chief" --config "$HOMED/.chief_config.sh" --repo "$BARE" --repo-path "$FOLDER" --user alice </dev/null 2>&1)"
cfg="$(cat "$HOMED/.chief_config.sh" 2>/dev/null)"
check "install.sh --repo: installs Chief, clones the repo and writes the repo settings and user" \
  "$( [[ -d "$HOMED/.chief" && -d "$HOMED/chief_plugins/.git" && "$cfg" == *"CHIEF_CFG_PLUGINS_GIT_PATH=\"$FOLDER\""* && "$cfg" == *"CHIEF_CFG_USER=\"alice\""* && "$cfg" == *"CHIEF_CFG_PLUGINS_TYPE=\"remote\""* ]]; echo $?)" "$(tail -5 <<<"$out")"
check "install.sh --repo: says what it found in the repo" \
  "$( [[ "$out" == *"Found shared settings, shared profile"* ]]; echo $?)" "$(grep -i found <<<"$out")"
out="$(env -i PATH="$PATH" TERM=dumb NO_COLOR=1 HOME="$HOMED" USER=alice CHIEF_PATH="$HOMED/.chief" CHIEF_CONFIG="$HOMED/.chief_config.sh" "$BASH" --norc --noprofile -c 'source "$CHIEF_PATH/chief.sh" >/dev/null 2>&1; echo "seen=$SEEN_AT_LOAD layers=[$CHIEF_CONFIG_LAYERS]"' </dev/null 2>&1)"
check "install.sh --repo: the new host's first shell gets the shared settings, profile and plugins" \
  "$( [[ "$out" == *"seen=personal/matched layers=[local shared personal]"* ]]; echo $?)" "$out"

echo ""
echo "Team mode tests: ${PASSED} passed, ${FAILED} failed, ${SKIPPED} skipped"
[[ $FAILED -eq 0 ]]
