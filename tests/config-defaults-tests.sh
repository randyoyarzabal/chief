#!/usr/bin/env bash
# Copyright (C) 2025 Randy E. Oyarzabal <github@randyoyarzabal.com>
########################################################################
# Chief Test Suite - Config defaults and upgrade behavior
#
#   - Core plugins: one rule ("loaded unless in CHIEF_CFG_PLUGINS_DISABLED_CORE");
#     the template ships aws/k8s/vault disabled, older configs keep them on.
#   - SSH keys: CHIEF_CFG_SSH_LOAD_KEYS switches auto-load; the keys path defaults to ~/.ssh;
#     older configs that only set CHIEF_CFG_SSH_KEYS_PATH keep auto-loading.
#   - Update branch: "auto" (default) follows the checkout's branch; a name pins it.
########################################################################

set -uo pipefail
GREEN='\033[0;32m'; RED='\033[0;31m'; CYAN='\033[0;36m'; NC='\033[0m'
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0; FAIL=0

# Evaluate <expr> in a shell with the library loaded and the given config lines applied.
# Usage: expect <label> <want-exit-code> <config-lines> <expr>
expect() {
    local label="$1" want="$2" cfg="$3" expr="$4" got
    CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null "$BASH" -c '
        source "$CHIEF_PATH/VERSION"
        source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
        unset CHIEF_CFG_SSH_LOAD_KEYS CHIEF_CFG_SSH_KEYS_PATH
        eval "$1"; eval "$2"' _ "$cfg" "$expr" >/dev/null 2>&1
    got=$?
    if [[ $got -eq $want ]]; then echo -e "${GREEN}[PASS]${NC} $label"; PASS=$((PASS + 1))
    else echo -e "${RED}[FAIL]${NC} $label (exit $got, wanted $want)"; FAIL=$((FAIL + 1)); fi
}

TEMPLATE="source '$PROJECT_ROOT/templates/chief_config_template.sh'"

echo -e "${CYAN}CONFIG DEFAULTS TESTS${NC}"
expect "template: aws off by default"            0 "$TEMPLATE" "__chief_plugin_disabled core aws"
expect "template: vault off by default"          0 "$TEMPLATE" "__chief_plugin_disabled core vault"
expect "template: git on by default"             1 "$TEMPLATE" "__chief_plugin_disabled core git"
expect "older config (empty list): aws stays on" 1 'CHIEF_CFG_PLUGINS_DISABLED_CORE=""' "__chief_plugin_disabled core aws"
expect "template has no ENABLED_CORE setting"    1 "" "grep -q PLUGINS_ENABLED_CORE '$PROJECT_ROOT/templates/chief_config_template.sh'"

expect "keys path defaults to ~/.ssh"            0 "" '[[ "$(__chief_ssh_keys_path)" == "$HOME/.ssh" ]]'
expect "keys path override honored"              0 'CHIEF_CFG_SSH_KEYS_PATH=/tmp/k' '[[ "$(__chief_ssh_keys_path)" == /tmp/k ]]'
expect "template: SSH auto-load off"             1 "$TEMPLATE" "__chief_ssh_autoload_on"
expect "switch on: auto-load"                    0 'CHIEF_CFG_SSH_LOAD_KEYS=true' "__chief_ssh_autoload_on"
expect "switch off wins over a set path"         1 'CHIEF_CFG_SSH_LOAD_KEYS=false; CHIEF_CFG_SSH_KEYS_PATH=/tmp/k' "__chief_ssh_autoload_on"
expect "older config with only a path: auto-load" 0 'CHIEF_CFG_SSH_KEYS_PATH=/tmp/k' "__chief_ssh_autoload_on"
expect "older config with neither: no auto-load" 1 "" "__chief_ssh_autoload_on"

# Update branch: "auto" follows the checkout; a branch name pins it.
REPO="$(mktemp -d "${TMPDIR:-/tmp}/chief-branch-test.XXXXXX")"
cp "$PROJECT_ROOT/VERSION" "$REPO/VERSION"
(cd "$REPO" && git init -q -b main && git -c user.name=t -c user.email=t@e -c commit.gpgsign=false add -A \
   && git -c user.name=t -c user.email=t@e -c commit.gpgsign=false commit -qm base && git branch dev) >/dev/null 2>&1
branch_is() { # <label> <checkout> <config-value|-unset-> <expected>
    local label="$1" ref="$2" cfg="$3" want="$4" got
    git -C "$REPO" checkout -q "$ref" 2>/dev/null
    got="$(CHIEF_PATH="$REPO" CHIEF_CONFIG=/dev/null "$BASH" -c '
        source "'"$PROJECT_ROOT"'/libs/core/chief_library.sh" >/dev/null 2>&1
        if [[ "$1" == -unset- ]]; then unset CHIEF_CFG_UPDATE_BRANCH; else CHIEF_CFG_UPDATE_BRANCH="$1"; fi
        __chief_update_branch' _ "$cfg" 2>/dev/null)"
    if [[ "$got" == "$want" ]]; then echo -e "${GREEN}[PASS]${NC} $label"; PASS=$((PASS + 1))
    else echo -e "${RED}[FAIL]${NC} $label (got '$got', wanted '$want')"; FAIL=$((FAIL + 1)); fi
}
branch_is "auto follows dev checkout"        dev  auto     dev
branch_is "auto follows main checkout"       main auto     main
branch_is "empty setting means auto"         dev  ""       dev
branch_is "unset setting means auto"         dev  -unset-  dev
branch_is "pinned main wins over checkout"   dev  main     main
branch_is "detached checkout falls back to main" "$(git -C "$REPO" rev-parse HEAD)" auto main
rm -rf "$REPO"
expect "template: update branch is auto"   0 "$TEMPLATE" '[[ "$CHIEF_CFG_UPDATE_BRANCH" == auto ]]'

# Stale-version hint: the banner notes when the files on disk changed since Chief loaded.
STALE="$(mktemp -d "${TMPDIR:-/tmp}/chief-stale-test.XXXXXX")"
cp "$PROJECT_ROOT/VERSION" "$STALE/VERSION"
stale_out() { # <loaded-version> -> hint output
    CHIEF_PATH="$STALE" CHIEF_CONFIG=/dev/null "$BASH" -c '
        source "'"$PROJECT_ROOT"'/libs/core/chief_library.sh" >/dev/null 2>&1
        CHIEF_VERSION="$1"; __chief_stale_hint' _ "$1" 2>/dev/null
}
on_disk="$(grep -o 'CHIEF_VERSION="[^"]*"' "$STALE/VERSION" | cut -d'"' -f2)"
check_out() { # <label> <expect-hint:yes|no> <output>
    if [[ "$2" == yes && "$3" == *"chief.reload"* ]] || [[ "$2" == no && -z "$3" ]]; then
        echo -e "${GREEN}[PASS]${NC} $1"; PASS=$((PASS + 1))
    else echo -e "${RED}[FAIL]${NC} $1 (output: '$3')"; FAIL=$((FAIL + 1)); fi
}
check_out "stale hint when disk version differs" yes "$(stale_out v0.0.1)"
check_out "no hint when versions match"          no  "$(stale_out "$on_disk")"
rm -rf "$STALE"

# chief.config set says when a setting only takes effect in a new terminal.
CFGDIR="$(mktemp -d "${TMPDIR:-/tmp}/chief-cfgset-test.XXXXXX")"
cfgset_out() { # <name> <value> -> chief.config set output, against a throwaway config
    printf 'CHIEF_CFG_BANNER=false\nCHIEF_CFG_HINTS=false\nCHIEF_CFG_PROMPT=false\nCHIEF_CFG_MULTILINE_PROMPT=false\nCHIEF_CFG_PLUGINS_TYPE=local\nCHIEF_CFG_CONFIG_UPDATE_BACKUP=false\n' > "$CFGDIR/config.sh"
    NO_COLOR=1 CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="$CFGDIR/config.sh" "$BASH" -c '
        source "$CHIEF_CONFIG"; source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
        chief.config set -y "$1" "$2"' _ "$1" "$2" </dev/null 2>&1
}
note_is() { # <label> <expect:yes|no> <output>
    # yes: note shown, no reload (it couldn't apply the change). no: no note, normal reload.
    if [[ "$2" == yes && "$3" == *"Open a new terminal"* && "$3" != *"Reloading Chief configuration"* && "$3" == *"Confirmed:"* ]] \
       || [[ "$2" == no && "$3" != *"Note:"* && "$3" == *"Configuration reloaded successfully"* && "$3" == *"Confirmed:"* ]]; then
        echo -e "${GREEN}[PASS]${NC} $1"; PASS=$((PASS + 1))
    else echo -e "${RED}[FAIL]${NC} $1 (output: '$3')"; FAIL=$((FAIL + 1)); fi
}
note_is "config-set prompt: no reload, says to open a new terminal" yes "$(cfgset_out prompt true)"
note_is "config-set multiline_prompt: reloads, no note (applies now)" no  "$(cfgset_out multiline_prompt true)"
out="$(cfgset_out hints true)"
if [[ "$out" != *"local: "* && "$out" == *"Confirmed: CHIEF_CFG_HINTS"* ]]; then
    echo -e "${GREEN}[PASS]${NC} config-set: runs cleanly (no shell errors from its help text)"; PASS=$((PASS + 1))
else echo -e "${RED}[FAIL]${NC} config-set printed a shell error (output: '$out')"; FAIL=$((FAIL + 1)); fi
out="$(cfgset_out ssh_load_keys true)"
if [[ "$out" == *"chief.ssh_load-keys"* && "$out" != *"Reloading Chief configuration"* ]]; then
    echo -e "${GREEN}[PASS]${NC} config-set ssh_load_keys: points to chief.ssh_load-keys"; PASS=$((PASS + 1))
else echo -e "${RED}[FAIL]${NC} config-set ssh_load_keys (output: '$out')"; FAIL=$((FAIL + 1)); fi
rm -rf "$CFGDIR"

# Banner indicators: which, in what order, how many lines, and the compact style.
banner_out() { # <env assignments...> -> banner text (no color)
    env NO_COLOR=1 CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null CHIEF_CFG_PLUGINS_TYPE=remote CHIEF_CFG_PLUGINS_CHECK_UPDATES=false "$@" "$BASH" -c '
        source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1; __chief.banner' </dev/null 2>/dev/null
}
bcheck() { # <label> <0|1 result>
    if [[ "$2" == 0 ]]; then echo -e "${GREEN}[PASS]${NC} $1"; PASS=$((PASS + 1))
    else echo -e "${RED}[FAIL]${NC} $1"; FAIL=$((FAIL + 1)); fi
}
out="$(banner_out)"
bcheck "banner default: plugins then tracking, 5 lines" "$( [[ "$out" == *"plugins:"*"tracking:"* && $(wc -l <<<"$out") -eq 5 ]]; echo $?)"
bcheck "banner plugins: counts and 'manual update', no red 'disabled'" "$( grep -q 'plugins: [0-9]* on.* · git, manual update' <<<"$out" && ! grep -q 'disabled' <<<"$out"; echo $?)"
out="$(banner_out CHIEF_CFG_BANNER_INDICATORS="tracking")"
bcheck "banner indicators=tracking: no plugins line" "$( [[ "$out" == *"tracking:"* && "$out" != *"plugins:"* ]]; echo $?)"
out="$(banner_out CHIEF_CFG_BANNER_INDICATORS="")"
bcheck "banner indicators empty: logo and version only" "$( [[ "$out" != *"plugins:"* && "$out" != *"tracking:"* && $(wc -l <<<"$out") -eq 5 ]]; echo $?)"
out="$(banner_out CHIEF_CFG_BANNER_SHOW_PLUGINS=false)"
bcheck "banner: legacy BANNER_SHOW_PLUGINS=false still hides plugins" "$( [[ "$out" != *"plugins:"* && "$out" == *"tracking:"* ]]; echo $?)"
out="$(banner_out CHIEF_CFG_ALIAS=cf CHIEF_CFG_BANNER_INDICATORS="alias plugins tracking plugins tracking")"
bcheck "banner: 5 indicators still 5 lines, extras share the last line" "$( [[ $(wc -l <<<"$out") -eq 5 && "$(sed -n 1p <<<"$out")" == *"alias: cf"* && "$(sed -n 4p <<<"$out")" == *"plugins:"*" · "*"tracking:"* ]]; echo $?)"
out="$(banner_out CHIEF_CFG_BANNER_STYLE=compact)"
bcheck "banner compact: small logo, indicators beside it, version under it" "$( [[ "$(head -1 <<<"$out")" == *"┌─┐"* && "$out" == *"plugins:"* && "$(tail -1 <<<"$out")" == v* && $(wc -l <<<"$out") -eq 4 ]]; echo $?)"

# chief.config update must not turn the template's commented examples into real settings
# (CHIEF_CFG_PLUGINS_GIT_PATH has three "#   CHIEF_CFG_PLUGINS_GIT_PATH=..." examples).
DUPDIR="$(mktemp -d "${TMPDIR:-/tmp}/chief-dup-test.XXXXXX")"
cfgupdate() { # <config file>
    NO_COLOR=1 CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="$1" "$BASH" -c '
        source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
        chief.config update --force --no-backup >/dev/null 2>&1' </dev/null
}
gitpath_counts() { echo "$(grep -c '^CHIEF_CFG_PLUGINS_GIT_PATH=' "$1") active, $(grep -c '^#   CHIEF_CFG_PLUGINS_GIT_PATH=' "$1") examples"; }
cp "$PROJECT_ROOT/templates/chief_config_template.sh" "$DUPDIR/healthy.sh"
sed -i.bak 's|^CHIEF_CFG_PLUGINS_GIT_PATH=""|CHIEF_CFG_PLUGINS_GIT_PATH="deep/folder"|' "$DUPDIR/healthy.sh"
cfgupdate "$DUPDIR/healthy.sh"; cfgupdate "$DUPDIR/healthy.sh"
got="$(gitpath_counts "$DUPDIR/healthy.sh")"
if [[ "$got" == "1 active, 3 examples" ]] && grep -q '^CHIEF_CFG_PLUGINS_GIT_PATH="deep/folder"$' "$DUPDIR/healthy.sh"; then
    echo -e "${GREEN}[PASS]${NC} config-update: template examples stay comments, no duplicated settings (run twice)"; PASS=$((PASS + 1))
else echo -e "${RED}[FAIL]${NC} config-update duplicated a setting (got: $got)"; FAIL=$((FAIL + 1)); fi
# A config already damaged by the old bug (4 copies, examples gone) is repaired.
grep -v '^#   CHIEF_CFG_PLUGINS_GIT_PATH=' "$DUPDIR/healthy.sh" | awk '{print} /^CHIEF_CFG_PLUGINS_GIT_PATH=/{print; print; print}' > "$DUPDIR/broken.sh"
cfgupdate "$DUPDIR/broken.sh"
got="$(gitpath_counts "$DUPDIR/broken.sh")"
if [[ "$got" == "1 active, 3 examples" ]] && grep -q '^CHIEF_CFG_PLUGINS_GIT_PATH="deep/folder"$' "$DUPDIR/broken.sh"; then
    echo -e "${GREEN}[PASS]${NC} config-update: repairs a config with duplicated settings, keeping the value"; PASS=$((PASS + 1))
else echo -e "${RED}[FAIL]${NC} config-update didn't repair duplicates (got: $got)"; FAIL=$((FAIL + 1)); fi
# A name the template no longer has is left out. A rename still moves to the new name.
cat > "$DUPDIR/retired.sh" <<'EOF'
CHIEF_CFG_BANNER=true
CHIEF_CFG_AUTOCHECK_UPDATES=false
#CHIEF_CFG_PLUGINS="${CHIEF_CFG_PLUGINS_GIT_PATH}/library/bash/chief"
CHIEF_CFG_BANNER_SHOW_TRACKING=false
CHIEF_CFG_BANNER_SHOW_PLUGINS=false
EOF
cfgupdate "$DUPDIR/retired.sh"
if ! grep -Eq '^#?[[:space:]]*CHIEF_CFG_PLUGINS=' "$DUPDIR/retired.sh" \
  && ! grep -Eq '^#?[[:space:]]*CHIEF_CFG_BANNER_SHOW_TRACKING=' "$DUPDIR/retired.sh" \
  && ! grep -Eq '^#?[[:space:]]*CHIEF_CFG_BANNER_SHOW_PLUGINS=' "$DUPDIR/retired.sh" \
  && ! grep -Eq '^#?[[:space:]]*CHIEF_CFG_AUTOCHECK_UPDATES=' "$DUPDIR/retired.sh" \
  && ! grep -q 'Custom user variable' "$DUPDIR/retired.sh" \
  && grep -q '^CHIEF_CFG_BANNER=true$' "$DUPDIR/retired.sh" \
  && grep -q '^CHIEF_CFG_CHECK_UPDATES=false$' "$DUPDIR/retired.sh"; then
    echo -e "${GREEN}[PASS]${NC} config-update: leaves out settings the template no longer has"; PASS=$((PASS + 1))
else echo -e "${RED}[FAIL]${NC} config-update kept a retired setting"; FAIL=$((FAIL + 1)); fi
# The rewrite follows the template's order, not the order of the file it read.
tpl_names="$(grep -E '^#?CHIEF_CFG_[A-Z_]+=' "$PROJECT_ROOT/templates/chief_config_template.sh" | sed -E 's/^#?([A-Z_]+)=.*/\1/')"
out_names="$(grep -E '^#?CHIEF_CFG_[A-Z_]+=' "$DUPDIR/healthy.sh" | sed -E 's/^#?([A-Z_]+)=.*/\1/')"
if [[ "$tpl_names" == "$out_names" ]]; then
    echo -e "${GREEN}[PASS]${NC} config-update: writes settings in the template's order"; PASS=$((PASS + 1))
else echo -e "${RED}[FAIL]${NC} config-update order drifted from the template"; FAIL=$((FAIL + 1)); fi
# Under Bash < 4 the merge can't work (no associative arrays): config-update must refuse and
# leave the config exactly as it was. CHIEF_TEST_BASH_VERSINFO_MAJOR simulates Bash 3.2.
cp "$PROJECT_ROOT/templates/chief_config_template.sh" "$DUPDIR/oldbash.sh"
cp "$DUPDIR/oldbash.sh" "$DUPDIR/oldbash.orig"
out="$(NO_COLOR=1 CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="$DUPDIR/oldbash.sh" CHIEF_TEST_BASH_VERSINFO_MAJOR=3 "$BASH" -c '
    source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
    chief.config update --force --no-backup' </dev/null 2>&1)"; rc=$?
if [[ $rc -ne 0 && "$out" == *"needs Bash 4"* && "$out" != *"update complete"* ]] && cmp -s "$DUPDIR/oldbash.sh" "$DUPDIR/oldbash.orig" \
   && [[ -z "$(find "$DUPDIR" -name 'oldbash.sh?*' ! -name oldbash.orig)" ]]; then
    echo -e "${GREEN}[PASS]${NC} config-update under Bash < 4: refuses and leaves the config unchanged"; PASS=$((PASS + 1))
else echo -e "${RED}[FAIL]${NC} config-update under Bash < 4 (rc=$rc, output: '$out')"; FAIL=$((FAIL + 1)); fi
# The user's own lines (not CHIEF_CFG_ settings) are kept in their own section; retired
# CHIEF_CFG_ settings are dropped; a second run doesn't add them again.
cat > "$DUPDIR/own.sh" <<'EOF'
CHIEF_CFG_BANNER=false
export MY_THING=1
# my own note
CHIEF_CFG_BANNER_SHOW_TRACKING=false
alias ll="ls -l"
EOF
cfgupdate "$DUPDIR/own.sh"; cfgupdate "$DUPDIR/own.sh"
own_section="$(sed -n '/^# Your own lines, kept from your previous config/,$p' "$DUPDIR/own.sh")"
if [[ "$own_section" == *$'\nexport MY_THING=1'* && "$own_section" == *$'\n# my own note'* && "$own_section" == *$'\nalias ll="ls -l"'* ]] \
   && [[ "$(grep -c '^# Your own lines, kept from your previous config' "$DUPDIR/own.sh")" -eq 1 ]] \
   && [[ "$(grep -c '^export MY_THING=1$' "$DUPDIR/own.sh") $(grep -c '^# my own note$' "$DUPDIR/own.sh") $(grep -c '^alias ll=' "$DUPDIR/own.sh")" == "1 1 1" ]] \
   && ! grep -Eq '^#?[[:space:]]*CHIEF_CFG_BANNER_SHOW_TRACKING=' "$DUPDIR/own.sh" \
   && grep -q '^CHIEF_CFG_BANNER=false$' "$DUPDIR/own.sh"; then
    echo -e "${GREEN}[PASS]${NC} config-update: keeps your own lines once (run twice), drops retired settings"; PASS=$((PASS + 1))
else echo -e "${RED}[FAIL]${NC} config-update own lines (section: '$own_section')"; FAIL=$((FAIL + 1)); fi

# chief.config set writes a value that reads back exactly: sed and shell metacharacters
# (& \ | / quotes, backquotes) are not interpreted. ($ is left to expand, like a path setting.)
cp "$PROJECT_ROOT/templates/chief_config_template.sh" "$DUPDIR/set.sh"
roundtrip() { # <value> -> 0 when CHIEF_CFG_USER reads back as <value>
    NO_COLOR=1 CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="$DUPDIR/set.sh" "$BASH" -c '
        source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
        chief.config set -y user "$1" >/dev/null 2>&1 || exit 2
        line="$(grep "^CHIEF_CFG_USER=" "$CHIEF_CONFIG")"; [[ $(grep -c "^CHIEF_CFG_USER=" "$CHIEF_CONFIG") -eq 1 ]] || exit 3
        unset CHIEF_CFG_USER; eval "$line"; [[ "$CHIEF_CFG_USER" == "$1" ]]' _ "$1" </dev/null
}
for v in 'a&b' 'back\slash \\ \n' 'pipe|bar /slash/ #hash' 'dq"sq'"'"'mix' 'tick `id` &&|\'; do
    if roundtrip "$v"; then printf '%b config-set round-trips: %s\n' "${GREEN}[PASS]${NC}" "$v"; PASS=$((PASS + 1))
    else printf '%b config-set round-trip failed for: %s (written: %s)\n' "${RED}[FAIL]${NC}" "$v" "$(grep '^CHIEF_CFG_USER=' "$DUPDIR/set.sh")"; FAIL=$((FAIL + 1)); fi
done

# An on/off setting is compared, never run: CHIEF_CFG_BANNER=yes must not run `yes` and
# counts as off. A `yes` on PATH leaves a marker if anything runs it.
mkdir -p "$DUPDIR/bin" "$DUPDIR/plugins"
printf '#!/bin/sh\ntouch "%s/yes-ran"\n' "$DUPDIR" > "$DUPDIR/bin/yes"; chmod +x "$DUPDIR/bin/yes"
banner_cfg() { # <banner value> -> output of a full chief.sh load
    printf 'CHIEF_CFG_BANNER=%s\nCHIEF_CFG_HINTS=false\nCHIEF_CFG_SSH_LOAD_KEYS=false\nCHIEF_CFG_CHECK_UPDATES=false\nCHIEF_CFG_PLUGINS_TYPE=local\nCHIEF_CFG_PLUGINS_PATH=%s\nCHIEF_CFG_PLUGINS_CHECK_UPDATES=false\n' "$1" "$DUPDIR/plugins" > "$DUPDIR/banner.sh"
    PATH="$DUPDIR/bin:$PATH" NO_COLOR=1 CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="$DUPDIR/banner.sh" "$BASH" --norc --noprofile -c '
        source "$CHIEF_PATH/chief.sh"; __chief_true "$CHIEF_CFG_BANNER" && echo "BANNER_ON" || echo "BANNER_OFF"' </dev/null 2>&1
}
out_yes="$(banner_cfg yes)"; out_true="$(banner_cfg true)"
if [[ ! -e "$DUPDIR/yes-ran" && "$out_yes" == *BANNER_OFF* && "$out_true" == *BANNER_ON* && "$out_yes" != *"tracking:"* ]]; then
    echo -e "${GREEN}[PASS]${NC} CHIEF_CFG_BANNER=yes is not run as a command and counts as off"; PASS=$((PASS + 1))
else echo -e "${RED}[FAIL]${NC} CHIEF_CFG_BANNER=yes (ran yes: $([[ -e "$DUPDIR/yes-ran" ]] && echo yes || echo no); output: '$out_yes')"; FAIL=$((FAIL + 1)); fi

# More chief.config update cases. cfgupdate_out prints its output and "rc=N".
cfgupdate_out() { # <config file> [chief path]
    NO_COLOR=1 HOME="$DUPDIR" CHIEF_PATH="${2:-$PROJECT_ROOT}" CHIEF_CONFIG="$1" "$BASH" -c '
        source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
        chief.config update --force --no-backup; echo "rc=$?"' </dev/null 2>&1
}
pass_fail() { # <label> <0|1> [detail]
    if [[ "$2" == 0 ]]; then echo -e "${GREEN}[PASS]${NC} $1"; PASS=$((PASS + 1))
    else echo -e "${RED}[FAIL]${NC} $1${3:+ ($3)}"; FAIL=$((FAIL + 1)); fi
}
# A setting inside an if/fi block: the block is kept whole, the file still parses, and the
# setting is not reported as a new option.
cat > "$DUPDIR/ifblock.sh" <<'EOF'
CHIEF_CFG_BANNER=false
if [[ "$(hostname)" == work* ]]; then
  CHIEF_CFG_VERBOSE=true
fi
EOF
out="$(cfgupdate_out "$DUPDIR/ifblock.sh")"
block=$'if [[ "$(hostname)" == work* ]]; then\n  CHIEF_CFG_VERBOSE=true\nfi'
pass_fail "config-update: an if/fi block with a setting is kept whole, file parses, not listed as new" \
    "$( [[ "$out" == *"rc=0"* && "$(cat "$DUPDIR/ifblock.sh")" == *"$block"* && "$out" != *"• CHIEF_CFG_VERBOSE"* ]] \
        && "$BASH" -n "$DUPDIR/ifblock.sh" 2>/dev/null; echo $?)" "$out"
# A value over two lines is written back as it was.
printf 'CHIEF_CFG_BANNER=false\nCHIEF_CFG_BANNER_INDICATORS="alias\nplugins tracking"\n' > "$DUPDIR/multiline.sh"
out="$(cfgupdate_out "$DUPDIR/multiline.sh")"
pass_fail "config-update: a multi-line value is written back unchanged" \
    "$( [[ "$out" == *"rc=0"* && "$(cat "$DUPDIR/multiline.sh")" == *$'\nCHIEF_CFG_BANNER_INDICATORS="alias\nplugins tracking"\n'* ]] \
        && [[ "$(grep -c 'CHIEF_CFG_BANNER_INDICATORS="alias' "$DUPDIR/multiline.sh")" -eq 1 ]]; echo $?)" "$out"
# Your own variable used by a setting stays directly above it, and a second run is a no-op.
printf 'CHIEF_CFG_BANNER=false\nMY_ROOT="$HOME/code"\nCHIEF_CFG_PLUGINS_PATH="${MY_ROOT}/x"\n' > "$DUPDIR/myroot.sh"
cfgupdate_out "$DUPDIR/myroot.sh" >/dev/null; cp "$DUPDIR/myroot.sh" "$DUPDIR/myroot.first"
cfgupdate_out "$DUPDIR/myroot.sh" >/dev/null
pass_fail "config-update: MY_ROOT stays directly above the setting that uses it" \
    "$(grep -B1 '^CHIEF_CFG_PLUGINS_PATH=' "$DUPDIR/myroot.sh" | head -1 | grep -qx 'MY_ROOT="$HOME/code"'; echo $?)"
pass_fail "config-update: a second run gives an identical file" "$(cmp -s "$DUPDIR/myroot.sh" "$DUPDIR/myroot.first"; echo $?)"
# A config with a syntax error: refused, unchanged, and the message names the line.
printf 'CHIEF_CFG_BANNER=false\nif true; then\n  CHIEF_CFG_HINTS=false\n' > "$DUPDIR/broken-syntax.sh"
cp "$DUPDIR/broken-syntax.sh" "$DUPDIR/broken-syntax.orig"
out="$(cfgupdate_out "$DUPDIR/broken-syntax.sh")"
pass_fail "config-update: a config with a syntax error is refused, unchanged, line named" \
    "$( [[ "$out" == *"rc=1"* && "$out" == *"syntax error"* && "$out" =~ line\ [0-9]+ ]] && cmp -s "$DUPDIR/broken-syntax.sh" "$DUPDIR/broken-syntax.orig"; echo $?)" "$out"
# An old template's config, in a copy of Chief without .git: nothing counts as your own lines.
if git -C "$PROJECT_ROOT" cat-file -e b5d48df:templates/chief_config_template.sh 2>/dev/null; then
    mkdir -p "$DUPDIR/nogit"
    (cd "$PROJECT_ROOT" && tar --exclude=.git -cf - .) | (cd "$DUPDIR/nogit" && tar -xf -)
    git -C "$PROJECT_ROOT" show b5d48df:templates/chief_config_template.sh > "$DUPDIR/oldtpl.sh"
    out="$(cfgupdate_out "$DUPDIR/oldtpl.sh" "$DUPDIR/nogit")"
    pass_fail "config-update: an old template's config (no .git) keeps no own lines" \
        "$( [[ "$out" == *"rc=0"* && "$out" != *"Kept your own lines"* ]] && ! grep -q '^# Your own lines' "$DUPDIR/oldtpl.sh"; echo $?)" "$out"
else
    echo "    (old template b5d48df not in this clone, e.g. a shallow CI checkout; skipped)"
fi

# Prompt, start-up and version output.
lib_eval() { # <code> -> output with the library loaded
    NO_COLOR=1 CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null "$BASH" -c '
        source "$CHIEF_PATH/VERSION"; source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
        eval "$1"' _ "$1" </dev/null 2>&1
}
out="$(lib_eval '__git_ps1() { :; }; false; __chief_build_git_prompt; echo "rc=$?"; true; __chief_build_git_prompt; echo "rc=$?"')"
pass_fail "__chief_build_git_prompt keeps the previous exit status" "$( [[ "$out" == *"rc=1"*"rc=0"* ]]; echo $?)" "$out"

# Prompt styles (CHIEF_CFG_PROMPT_STYLE), the right side, and showing the host and user.
pstyle() { # <settings and code before the build> -> PS1 and __CHIEF_PS
    lib_eval "PLATFORM=Linux; LANG=en_US.UTF-8; COLUMNS=100; unset SSH_CONNECTION SSH_CLIENT SSH_TTY; CHIEF_HOST=box; USER=me; $1; __chief_build_git_prompt; printf 'PS1=[%s]\n' \"\$PS1\"; printf 'PS=[%s]\n' \"\${__CHIEF_PS[@]}\""
}
out="$(pstyle 'CHIEF_CFG_PROMPT_STYLE=legacy')"
pass_fail "Prompt: legacy is Chief's original prompt" "$( [[ "$out" == *'PS1=[\u@box:\w\$ ]'* ]]; echo $?)" "$out"
out="$(pstyle 'CHIEF_CFG_PROMPT_STYLE=legacy; CHIEF_CFG_PROMPT_HOST=auto; CHIEF_CFG_PROMPT_USER=auto')"
pass_fail "Prompt: host and user on auto are hidden on this computer" "$( [[ "$out" == *'PS1=[\w\$ ]'* ]]; echo $?)" "$out"
out="$(pstyle 'CHIEF_CFG_PROMPT_STYLE=legacy; CHIEF_CFG_PROMPT_HOST=auto; CHIEF_CFG_PROMPT_USER=never; SSH_CONNECTION="1 2 3 4"')"
pass_fail "Prompt: host on auto shows over SSH; user never stays hidden" "$( [[ "$out" == *'PS1=[box:\w\$ ]'* ]]; echo $?)" "$out"
for st in chief ""; do
    out="$(pstyle "CHIEF_CFG_PROMPT_STYLE=$st")"
    pass_fail "Prompt: chief (also the default) draws [user@host][path] and the prompt character" \
        "$( [[ "$out" == *"PS=[me@box]"* && "$out" == *"PS1=["*'[${__CHIEF_PS[0]}'*']'*"❯ ]"* ]]; echo $?)" "$out"
done
out="$(pstyle 'CHIEF_CFG_PROMPT_STYLE=chief; LANG=C; LC_ALL=; LC_CTYPE=')"
pass_fail "Prompt: chief without UTF-8 uses only ASCII" "$( [[ "$out" == *'] $ ]'* && "$out" != *"❯"* ]]; echo $?)" "$out"
out="$(pstyle 'CHIEF_CFG_PROMPT_STYLE=chief; CHIEF_CFG_MULTILINE_PROMPT=true; CHIEF_CFG_PROMPT_RIGHT=true; __CHIEF_CMD_T0=$((SECONDS - 5)); ( exit 3 )')"
pass_fail "Prompt: the right side shows the failed status, the time taken and the clock, on two lines" \
    "$( [[ "$out" == *"PS=[✘ 3]"* && "$out" == *"PS=[5s]"* && "$out" == *'\A'*'\n'* ]]; echo $?)" "$out"
out="$(pstyle 'CHIEF_CFG_PROMPT_STYLE=chief; CHIEF_CFG_GIT_PROMPT=true; GIT_PS1_SHOWCOLORHINTS=true; __git_ps1() { [[ -n "${GIT_PS1_SHOWCOLORHINTS-}" ]] && printf "\\[\\e[32m\\]main\\[\\e[0m\\]" || printf main; }')"
pass_fail "Prompt: the git segment is plain text even with git's color hints on" "$( [[ "$out" == *"PS=[main]"* ]]; echo $?)" "$out"
out="$(pstyle 'CHIEF_CFG_PROMPT_STYLE=chief; HOME=/tmp/h; PWD=/tmp/h')"
pass_fail "Prompt: home shows as ~/ (like / for the root)" "$( [[ "$out" == *"PS=[~/]"* ]]; echo $?)" "$out"
out="$(pstyle 'CHIEF_CFG_PROMPT_STYLE=chief; HOME=/tmp/h; PWD=/tmp/hx/a')"
pass_fail "Prompt: a folder that only starts like home is not shown as ~" "$( [[ "$out" == *"PS=[/tmp/hx/a]"* ]]; echo $?)" "$out"
out="$(pstyle 'CHIEF_CFG_PROMPT_STYLE=chief; HOME=/tmp/h; PWD=/tmp/h/a')"
pass_fail "Prompt: a folder under home starts with ~/" "$( [[ "$out" == *"PS=[~/a]"* ]]; echo $?)" "$out"
out="$(pstyle 'CHIEF_CFG_PROMPT_STYLE=chief; CHIEF_CFG_PROMPT_RIGHT=true; CHIEF_CFG_PROMPT_CLOCK=12')"
pass_fail "Prompt: a 12-hour clock shows the hour without a leading zero and a or p" \
    "$( [[ "$out" =~ PS=\[(1[0-2]|[1-9]):[0-5][0-9][ap]\] && "$out" != *'\A'* ]]; echo $?)" "$out"
out="$(pstyle 'd="$(mktemp -d)"; mkdir -p "$d/\$(touch PWNED)"; cd "$d/\$(touch PWNED)"; CHIEF_CFG_PROMPT_STYLE=chief')"
pass_fail "Prompt: a folder name goes in __CHIEF_PS as text, not into PS1 where it would run" \
    "$( ps1_line="$(grep '^PS1=' <<<"$out")"; [[ "$out" == *'PS=['*'$(touch PWNED)]'* && -n "$ps1_line" && "$ps1_line" != *'$(touch'* ]]; echo $?)" "$out"
out="$(pstyle 'CHIEF_CFG_PROMPT_STYLE=blocks')"
pass_fail "Prompt: a removed or unknown style uses chief" "$( [[ "$out" == *"PS=[me@box]"* && "$out" == *"❯ ]"* ]]; echo $?)" "$out"
out="$(lib_eval 'CHIEF_CFG_PROMPT_STYLE=blocks; __chief_prompt_style_note; CHIEF_CFG_PROMPT_STYLE=legacy; __chief_prompt_style_note; echo end')"
pass_fail "Prompt: a removed style warns once that chief is used; legacy says nothing" \
    "$( [[ "$out" == *"isn't a prompt style (chief or legacy); using chief"* && "$(grep -c Warning <<<"$out")" == 1 ]]; echo $?)" "$out"
out="$(pstyle '__chief_prompt_right_ok() { return 1; }; CHIEF_CFG_PROMPT_STYLE=chief; CHIEF_CFG_PROMPT_RIGHT=true; ( exit 2 )')"
pass_fail "Prompt: on Bash older than 4.4 chief has no right side (the status leads the left)" "$( [[ "$out" == *"PS=[✘ 2]"* && "$out" != *'\A'* ]]; echo $?)" "$out"
out="$(pstyle 'CHIEF_CFG_PROMPT_STYLE=legacy; CHIEF_CFG_GIT_PROMPT=true; __git_ps1() { PS1="$1 (main)$2"; }')"
pass_fail "Prompt: legacy shows git through git-prompt.sh" "$( [[ "$out" == *'PS1=[\u@box:\w (main)\$ ]'* ]]; echo $?)" "$out"

# Type-ahead suggestions (CHIEF_CFG_BLESH): off by default, never outside a terminal, right side through ble.sh.
pass_fail "ble.sh: the template has CHIEF_CFG_BLESH=false" \
    "$(grep -q '^CHIEF_CFG_BLESH=false$' "$PROJECT_ROOT/templates/chief_config_template.sh"; echo $?)"
out="$(lib_eval '__chief_blesh_wanted; echo "off=$?"; CHIEF_CFG_BLESH=true; __chief_blesh_wanted; echo "noterm=$?"')"
pass_fail "ble.sh: not loaded by default, nor without a terminal" "$( [[ "$out" == *"off=1"*"noterm=1"* ]]; echo $?)" "$out"
out="$(lib_eval 'XDG_DATA_HOME="$(mktemp -d)"; mkdir "$XDG_DATA_HOME/blesh"; touch "$XDG_DATA_HOME/blesh/ble.sh"; __chief_blesh_file | sed "s|^$XDG_DATA_HOME|X|"')"
pass_fail "ble.sh: Chief's own install is found first" "$( [[ "$out" == "X/blesh/ble.sh" ]]; echo $?)" "$out"
out="$(pstyle 'BLE_VERSION=0.4; bleopt() { echo "bleopt $*"; }; CHIEF_CFG_PROMPT_STYLE=chief; CHIEF_CFG_PROMPT_RIGHT=true; ( exit 4 )')"
pass_fail "ble.sh: the right side goes to prompt_rps1 (status and clock)" \
    "$( [[ "$out" == *'bleopt prompt_rps1='*'${__CHIEF_PS['*'\A'* && "$out" == *"PS=[✘ 4]"* ]]; echo $?)" "$out"
out="$(pstyle 'BLE_VERSION=0.4; bleopt() { echo "bleopt $*"; }; CHIEF_CFG_PROMPT_STYLE=legacy; CHIEF_CFG_PROMPT_RIGHT=true')"
pass_fail "ble.sh: legacy clears the right side" "$( [[ "$(grep 'bleopt' <<<"$out")" == "bleopt prompt_rps1=" ]]; echo $?)" "$out"
out="$(env -u CHIEF_PATH -u CHIEF_CONFIG "$BASH" -c 'source "$1/chief.sh"; echo "rc=$?"; echo CONTINUED' _ "$PROJECT_ROOT" </dev/null 2>&1)"
pass_fail "source chief.sh without CHIEF_PATH/CHIEF_CONFIG returns 1 and the shell goes on" \
    "$( [[ "$out" == *"rc=1"*"CONTINUED"* ]]; echo $?)" "$out"
out="$(lib_eval 'CHIEF_VERSION=v9.8.0-dev; ${BASH_ALIASES[chief.ver]}')"
pass_fail "chief.ver ends with the dev release-notes link, then where to report a bug" \
    "$( [[ "$(tail -2 <<<"$out" | head -1)" == "Release notes: "*"/blob/dev/release-notes/v9.8.0-dev.md" && "$(tail -1 <<<"$out")" == "Report a bug: "*"/issues"* ]]; echo $?)" "$out"
out="$(lib_eval '__chief_notes_url v3.3.1')"
pass_fail "__chief_notes_url for a release is the GitHub release" "$( [[ "$out" == *"/releases/tag/v3.3.1" ]]; echo $?)" "$out"
out="$(lib_eval 'CHIEF_VERSION=v9.8.0-dev; ${BASH_ALIASES[chief.banner]}')"
pass_fail "chief.banner has no Release notes line" "$( [[ -n "$out" && "$out" != *"Release notes"* ]]; echo $?)" "$out"
rm -rf "$DUPDIR"

# Step logs: a log left by a shell that has exited is removed when the next step run starts;
# this shell's own log is removed by __chief_steps_cleanup.
LOGS="$(mktemp -d "${TMPDIR:-/tmp}/chief-steplog-test.XXXXXX")"
: > "$LOGS/chief-steps.999999.log"
steplog_out="$(CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null TMPDIR="$LOGS/" CHIEF_STEPS_PLAIN=1 "$BASH" -c '
    source "$CHIEF_PATH/VERSION"; source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
    __chief_steps_begin "" "One"
    [[ -e "$TMPDIR/chief-steps.999999.log" ]] && echo "STALE_KEPT" || echo "STALE_REMOVED"
    [[ -e "$__CHIEF_STEPS_LOG" ]] && echo "OWN_PRESENT"
    __chief_steps_cleanup
    [[ -e "$__CHIEF_STEPS_LOG" ]] && echo "OWN_KEPT" || echo "OWN_REMOVED"' 2>/dev/null)"
for want in STALE_REMOVED OWN_PRESENT OWN_REMOVED; do
    if [[ "$steplog_out" == *"$want"* ]]; then echo -e "${GREEN}[PASS]${NC} step log: $want"; PASS=$((PASS + 1))
    else echo -e "${RED}[FAIL]${NC} step log: $want (got: $steplog_out)"; FAIL=$((FAIL + 1)); fi
done
rm -rf "$LOGS"

# Shared settings files follow the template: order, unset commented, options above, own code at the end.
SRF="$(mktemp "${TMPDIR:-/tmp}/chief-shared-refresh.XXXXXX")"
cat > "$SRF" <<'EOF'
# My header.

if chief.host_is box; then
  CHIEF_CFG_BANNER=false
fi
# About the style.
CHIEF_CFG_PROMPT_STYLE=legacy
CHIEF_CFG_BANNER_STYLE="compact" # any of
CHIEF_CFG_RSA_KEYS_PATH="$HOME/keys"
EOF
out="$(lib_eval "__chief_shared_settings_refresh '$SRF'; echo rc=\$?; __chief_shared_settings_refresh '$SRF'; echo rc2=\$?")"
pass_fail "shared refresh: changes the file once, then nothing" "$( [[ "$out" == *"rc=0"*"rc2=1"* ]]; echo $?)" "$out"
pass_fail "shared refresh: header kept, settings in the template's order, own code at the end" \
  "$( head -1 "$SRF" | grep -qx '# My header.' &&
      awk '/^CHIEF_CFG_BANNER_STYLE=/{a=NR} /^CHIEF_CFG_PROMPT_STYLE=legacy$/{b=NR} /^CHIEF_CFG_SSH_KEYS_PATH=/{c=NR} /^if chief.host_is box/{d=NR} END{exit !(a && a<b && b<c && c<d)}' "$SRF"; echo $?)" "$(cat "$SRF")"
pass_fail "shared refresh: unset settings commented with the default; options above; old names renamed" \
  "$( grep -qx '#CHIEF_CFG_HINTS=true' "$SRF" && grep -B1 -x 'CHIEF_CFG_PROMPT_STYLE=legacy' "$SRF" | grep -qx '# Options: chief | legacy' &&
      ! grep -q 'RSA_KEYS_PATH\|About the style' "$SRF" && ! grep -q 'CHIEF_CFG_USER=' "$SRF"; echo $?)" "$(cat "$SRF")"
rm -f "$SRF"
out="$(lib_eval 'set -o noclobber; f=$(mktemp); printf "# H\nCHIEF_CFG_HINTS=false\n" >| "$f"; __chief_shared_settings_refresh "$f"; echo rc=$?; grep -c "cannot overwrite" <<<"$(__chief_shared_settings_refresh "$f" 2>&1)"; rm -f "$f"')"
pass_fail "shared refresh: noclobber does not refuse the temp file" "$( [[ "$out" == *"rc=0"* && "$out" != *cannot\ overwrite* ]]; echo $?)" "$out"

# A syntax error must not be sourced, and a bad edit must not replace a good file.
out="$(lib_eval '
  d=$(mktemp -d); mkdir -p "$d/users/me"
  printf "if true; then\n  # comment only\nfi\n" > "$d/.chief_shared-profile.sh"
  printf "export FROM_PERSONAL=1\n" > "$d/users/me/profile.sh"
  printf "if true; then\nfi\n" > "$d/.chief_shared-config.sh"
  printf "CHIEF_CFG_HINTS=false\n" > "$d/users/me/config.sh"
  CHIEF_CFG_PLUGINS_TYPE=local CHIEF_CFG_PLUGINS_PATH="$d" CHIEF_CFG_USER=me CHIEF_CFG_HINTS=true
  unset __CHIEF_PROFILE_RAN FROM_PERSONAL
  __chief_run_shared_profile
  echo "profile_layers=${CHIEF_PROFILE_LAYERS-} personal=${FROM_PERSONAL-}"
  __chief_apply_layered_config
  echo "config_layers=${CHIEF_CONFIG_LAYERS-} hints=${CHIEF_CFG_HINTS-}"
  good=$(mktemp); bad=$(mktemp); prev=$(mktemp)
  printf "export OK=1\n" >| "$good"; printf "export OK=1\n" >| "$prev"; printf "if true; then\nfi\n" >| "$bad"
  __chief_shell_syntax "$good"; echo "good_rc=$?"
  __chief_shell_syntax "$bad"; echo "bad_rc=$?"
  command cp -f "$prev" "$bad"
  echo "restored=$(grep -c "^export OK=1$" "$bad")"
  rm -rf "$d" "$good" "$bad" "$prev"
')"
pass_fail "syntax: a broken shared profile and config are skipped; the other layer still runs" \
  "$( [[ "$out" == *"syntax error"* && "$out" == *"profile_layers=personal"* && "$out" == *"personal=1"* \
      && "$out" == *"config_layers=local personal"* && "$out" == *"hints=false"* \
      && "$out" == *"good_rc=0"* && "$out" == *"bad_rc=1"* && "$out" == *"restored=1"* ]]; echo $?)" "$out"

# Tab completion (CHIEF_CFG_COMPLETION): off by default; when on, chief.* commands complete.
comp() { # <settings> <words...> -> COMPREPLY after __chief_complete
    local w q=""
    for w in "${@:2}"; do q+=" $(printf '%q' "$w")"; done
    lib_eval "$1; __chief_complete_register; COMP_WORDS=($q); "'COMP_CWORD=$(( ${#COMP_WORDS[@]} - 1 )); __chief_complete; echo "[${COMPREPLY[*]}]"'
}
out="$(lib_eval '__chief_complete_register; complete -p | grep -c " -F __chief_complete " || true')"
pass_fail "completion is off by default (nothing registered)" "$( [[ "$out" == 0 ]]; echo $?)" "$out"
out="$(lib_eval 'CHIEF_CFG_COMPLETION=true; __chief_complete_register; complete -p chief.config')"
pass_fail "completion on registers chief.* commands" "$( [[ "$out" == *"-F __chief_complete chief.config"* ]]; echo $?)" "$out"
out="$(lib_eval '__chief_is_wsl() { return 0; }; CHIEF_CFG_COMPLETION=true; __chief_complete_register; complete -p -I; COMP_WORDS=(chief.h); COMP_CWORD=0; __chief_complete_initial; echo "[${COMPREPLY[*]}]"')"
pass_fail "WSL: the command name completes from functions, not PATH" "$( [[ "$out" == *"-F __chief_complete_initial"* && "$out" == *"[chief.help"* ]]; echo $?)" "$out"
out="$(lib_eval 'complete -F mine chief.help; CHIEF_CFG_COMPLETION=true; __chief_complete_register; complete -p chief.help')"
pass_fail "completion keeps a command's existing completion" "$( [[ "$out" == *"-F mine chief.help"* ]]; echo $?)" "$out"
out="$(lib_eval 'CHIEF_CFG_COMPLETION=true; __chief_complete_register; CHIEF_CFG_COMPLETION=false; __chief_complete_register; complete -p | grep -c " -F __chief_complete " || true')"
pass_fail "turning completion off removes Chief's completions" "$( [[ "$out" == 0 ]]; echo $?)" "$out"
out="$(comp 'CHIEF_CFG_COMPLETION=true' chief.config set prompt_st)"
pass_fail "config-set completes setting names" "$( [[ "$out" == "[prompt_style]" ]]; echo $?)" "$out"
out="$(comp 'CHIEF_CFG_COMPLETION=true' chief.config set prompt_style '')"
pass_fail "config-set completes a setting's values" "$( [[ "$out" == "[chief legacy]" ]]; echo $?)" "$out"
out="$(comp 'CHIEF_CFG_COMPLETION=true' chief.config set prompt_host = '')"
pass_fail "config-set completes name=value, without notes in parentheses" "$( [[ "$out" == "[always never auto]" ]]; echo $?)" "$out"
out="$(comp 'CHIEF_CFG_COMPLETION=true' chief.config set prompt_clock '')"
pass_fail "config-set completes number values (prompt_clock)" "$( [[ "$out" == "[24 12]" ]]; echo $?)" "$out"
out="$(comp 'CHIEF_CFG_COMPLETION=true' chief.config --)"
pass_fail "options that only print an error are not offered" "$( [[ "$out" == *--code* && "$out" != *--shared* ]]; echo $?)" "$out"
out="$(comp 'CHIEF_CFG_COMPLETION=true' chief.config set hints '')"
pass_fail "config set completes true/false settings" "$( [[ "$out" == "[true false]" ]]; echo $?)" "$out"
out="$(comp 'CHIEF_CFG_COMPLETION=true' chief.config set --shared plugins_t)"
pass_fail "config set --shared leaves out host-only settings" "$( [[ "$out" == "[]" ]]; echo $?)" "$out"
out="$(comp 'CHIEF_CFG_COMPLETION=true' chief.config set --)"
pass_fail "options come from the command's code" "$( [[ "$out" == *--shared* && "$out" == *--personal* && "$out" == *--list* ]]; echo $?)" "$out"
out="$(comp 'CHIEF_CFG_COMPLETION=true' chief.plugin disable core.ss)"
pass_fail "plugin enable/disable completes core plugins" "$( [[ "$out" == "[core.ssh core.ssl]" ]]; echo $?)" "$out"
out="$(comp 'CHIEF_CFG_COMPLETION=true' chief.config s)"
pass_fail "config completes its commands" "$( [[ "$out" == "[set shared]" ]]; echo $?)" "$out"
out="$(comp 'CHIEF_CFG_COMPLETION=true' chief.config shared --)"
pass_fail "config shared options come from the shared command" "$( [[ "$out" == *--personal* && "$out" == *--code* ]]; echo $?)" "$out"
out="$(comp 'CHIEF_CFG_COMPLETION=true; chief.complete mytools.vm start stop status' mytools.vm st)"
pass_fail "chief.complete adds words for a plugin command" "$( [[ "$out" == "[start stop status]" ]]; echo $?)" "$out"
out="$(comp 'CHIEF_CFG_COMPLETION=true; chief.complete mytools.term help' mytools.term help '')"
pass_fail "chief.complete doesn't offer a word already typed (no help help help)" "$( [[ "$out" == "[]" ]]; echo $?)" "$out"
out="$(comp 'CHIEF_CFG_COMPLETION=true; chief.complete mytools.vm start stop status' mytools.vm start '')"
pass_fail "chief.complete still offers the words not typed yet" "$( [[ "$out" == "[stop status]" ]]; echo $?)" "$out"
out="$(lib_eval 'chief.complete mytools.vm start; complete -p mytools.vm 2>/dev/null || echo none')"
pass_fail "chief.complete registers nothing while completion is off" "$( [[ "$out" == none ]]; echo $?)" "$out"

# Command history (CHIEF_CFG_HISTORY): on by default, one setting turns it off, never lowers or removes what you set.
hist_eval() { # <code> -> output, from an interactive bash with the library loaded and a throwaway HOME and history file
    local th; th="$(mktemp -d)"
    NO_COLOR=1 CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null HOME="$th" "$BASH" --norc --noprofile -i -c '
        source "$CHIEF_PATH/VERSION"; source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
        HISTFILE="$HOME/h"; unset HISTSIZE HISTFILESIZE HISTCONTROL HISTTIMEFORMAT PROMPT_COMMAND; shopt -u histappend
        eval "$1"' _ "$1" </dev/null 2>&1
    rm -rf "$th"
}
out="$(hist_eval '__chief_history_apply; shopt -q histappend && echo ha=1; echo "size=$HISTSIZE file=$HISTFILESIZE ctl=$HISTCONTROL fmt=[$HISTTIMEFORMAT] pc=[$PROMPT_COMMAND]"')"
pass_fail "history: on by default, with no setting in the config: histappend, sizes, HISTCONTROL, time format and the save hook" \
    "$( [[ "$out" == *"ha=1"* && "$out" == *"size=100000 file=200000"* && "$out" == *"ctl=ignoredups:erasedups"* && "$out" == *"fmt=[%F %T  ]"* && "$out" == *"pc=[__chief_history_save]"* ]]; echo $?)" "$out"
out="$(hist_eval 'CHIEF_CFG_HISTORY=false; __chief_history_apply; shopt -q histappend && echo ha=1 || echo ha=0; echo "size=${HISTSIZE-unset} ctl=${HISTCONTROL-unset} fmt=${HISTTIMEFORMAT-unset} pc=[${PROMPT_COMMAND-}]"')"
pass_fail "history: CHIEF_CFG_HISTORY=false changes nothing" \
    "$( [[ "$out" == *"ha=0"* && "$out" == *"size=unset ctl=unset fmt=unset pc=[]"* ]]; echo $?)" "$out"
out="$(lib_eval '__chief_history_apply; shopt -q histappend && echo ha=1 || echo ha=0; echo "pc=[${PROMPT_COMMAND-}]"')"
pass_fail "history: a non-interactive shell is left alone" "$( [[ "$out" == *"ha=0"* && "$out" == *"pc=[]"* ]]; echo $?)" "$out"
out="$(hist_eval 'HISTSIZE=500000; HISTFILESIZE=-1; HISTCONTROL=ignorespace; HISTTIMEFORMAT="%T "; __chief_history_apply; echo "size=$HISTSIZE file=$HISTFILESIZE ctl=$HISTCONTROL fmt=[$HISTTIMEFORMAT]"')"
pass_fail "history: a bigger size, unlimited, your HISTCONTROL entries and your time format are kept" \
    "$( [[ "$out" == *"size=500000 file=-1"* && "$out" == *"ctl=ignorespace:ignoredups:erasedups"* && "$out" == *"fmt=[%T ]"* ]]; echo $?)" "$out"
out="$(hist_eval 'HISTCONTROL=ignoreboth; __chief_history_apply; echo "ctl=$HISTCONTROL"')"
pass_fail "history: ignoreboth already covers ignoredups, so only erasedups is added" "$( [[ "$out" == *"ctl=ignoreboth:erasedups"* ]]; echo $?)" "$out"
out="$(hist_eval '__chief_history_apply; __chief_history_apply; echo "pc=[$PROMPT_COMMAND]"')"
pass_fail "history: running it twice (chief.reload) adds the save hook once" "$( [[ "$out" == *"pc=[__chief_history_save]"* ]]; echo $?)" "$out"
out="$(hist_eval 'PROMPT_COMMAND="direnv_hook"; __chief_history_apply; echo "pc=[$PROMPT_COMMAND]"')"
pass_fail "history: the save hook goes in front of an existing PROMPT_COMMAND, which stays" "$( [[ "$out" == *"pc=[__chief_history_save; direnv_hook]"* ]]; echo $?)" "$out"
out="$(hist_eval 'PROMPT_COMMAND=(one two); __chief_history_apply; echo "pc=[${PROMPT_COMMAND[*]}] n=${#PROMPT_COMMAND[@]}"')"
pass_fail "history: the save hook goes first in an array PROMPT_COMMAND, the others stay in order" "$( [[ "$out" == *"pc=[__chief_history_save one two] n=3"* ]]; echo $?)" "$out"
out="$(hist_eval 'false; __chief_history_save; echo "rc=$?"; true; __chief_history_save; echo "rc=$?"')"
pass_fail "history: the save hook keeps the previous exit status" "$( [[ "$out" == *"rc=1"*"rc=0"* ]]; echo $?)" "$out"
out="$(hist_eval '__chief_history_apply; history -s "echo saved-before-a-crash"; __chief_history_save; grep -c "echo saved-before-a-crash" "$HISTFILE"')"
pass_fail "history: the save hook writes the command to the history file at once" "$( [[ "${out##*$'\n'}" == 1 ]]; echo $?)" "$out"
pass_fail "history: the config template turns it on, and says what it adds" \
    "$( grep -qx 'CHIEF_CFG_HISTORY=true' "$PROJECT_ROOT/templates/chief_config_template.sh" && grep -q 'histappend' "$PROJECT_ROOT/templates/chief_config_template.sh"; echo $?)"

# Free-form values: versions, SSH hosts/keys, git branches and tags (no network on Tab).
out="$(lib_eval 'echo "[$(__chief_complete_versions v3.3.1)]"')"
pass_fail "complete versions: next patch, minor and major after a release" \
    "$( [[ "$out" == "[v3.3.2 v3.4.0 v4.0.0]" ]]; echo $?)" "$out"
out="$(lib_eval 'CHIEF_CFG_COMPLETION=true; __chief_complete_register; COMP_WORDS=(chief.release publish --next ""); COMP_CWORD=3; __chief_complete; echo "[${COMPREPLY[*]}]"')"
pass_fail "complete: chief.release publish --next offers the next versions" \
    "$( [[ "$out" == *v3.* && "$out" == *v4.0.0* ]]; echo $?)" "$out"
# Isolate HOME so these fixtures never write the developer's real ~/.ssh.
out="$(lib_eval 'th=$(mktemp -d); export HOME="$th"; mkdir -p "$HOME/.ssh"; printf "Host github.com lab-* *.example\n  HostName x\nHost rackpi wolfman\n" >"$HOME/.ssh/config"; echo "[$(__chief_complete_ssh_hosts)]"; rm -rf "$th"')"
pass_fail "complete SSH hosts: Host names, not wildcards" \
    "$( [[ "$out" == *github.com* && "$out" == *rackpi* && "$out" == *wolfman* && "$out" != *lab-* && "$out" != *'*.example'* ]]; echo $?)" "$out"
out="$(lib_eval 'th=$(mktemp -d); export HOME="$th"; unset CHIEF_CFG_SSH_KEYS_PATH; d=$(__chief_ssh_keys_path); mkdir -p "$d"; touch "$d/github.key" "$d/work.key"; echo "[$(__chief_complete_ssh_keys)]"; rm -rf "$th"')"
pass_fail "complete SSH keys: *.key names and the name without .key" \
    "$( [[ "$out" == *github.key* && "$out" == *' github '* && "$out" == *work.key* && "$out" == *' work'* ]]; echo $?)" "$out"
out="$(lib_eval 'td=$(mktemp -d); git -C "$td" init -q -b main; git -C "$td" -c user.name=test -c user.email=test@example.com commit -q --allow-empty -m one; git -C "$td" tag v1; git -C "$td" checkout -q -b feature/x; cd "$td"; echo "b=[$(__chief_complete_git branches)] t=[$(__chief_complete_git tags)]"; cd /; rm -rf "$td"')"
pass_fail "complete git: local branches and tags, quiet" \
    "$( [[ "$out" == *'b='*main* && "$out" == *feature/x* && "$out" == *'t='*v1* ]]; echo $?)" "$out"

# Start-up speed: the plugin-list helpers run in Bash (no tr/xargs), with the same results.
out="$(lib_eval '__chief_plugin_in_list Vault "aws, openshift,VAULT" && echo in1
__chief_plugin_in_list git "$(printf "ssh\ngit")" && echo in2
__chief_plugin_in_list ss "ssh ssl" || echo out1
__chief_plugin_in_list "" "a b" || echo out2
echo "[$(__chief_plugin_normalize_disabled_list "  bb   workmac,,cg ")]"
echo "[$(__chief_format_plugin_list "|a|b c|")]"')"
pass_fail "plugin lists: case-insensitive, comma/space/newline separated, normalized and formatted" \
    "$( [[ "$out" == *in1*in2*out1*out2*"[bb workmac cg]"*"[a, b, c]"* ]]; echo $?)" "$out"
out="$(lib_eval 'cd "$CHIEF_PATH"; echo "[$(__chief_this_file chief.sh)] [$(__chief_this_file "$CHIEF_PATH/libs/../chief.sh")] [$(__chief_this_file /etc/hosts)]"')"
pass_fail "__chief_this_file gives the absolute path for relative, .. and absolute paths" \
    "$( [[ "$out" == "[$PROJECT_ROOT/chief.sh] [$PROJECT_ROOT/chief.sh] [/etc/hosts]" ]]; echo $?)" "$out"

# The alias (CHIEF_CFG_ALIAS) set in the shared settings: every chief.* command gets the alias
# form, the library's own commands included, and chief.status says whether it's on.
mkdir -p "$DUPDIR/aliasrepo"
alias_load() { # <alias line for the shared settings> <code> -> output of a full chief.sh load
    printf '%s\n' "$1" > "$DUPDIR/aliasrepo/.chief_shared-config.sh"
    printf 'CHIEF_CFG_BANNER=false\nCHIEF_CFG_HINTS=false\nCHIEF_CFG_SSH_LOAD_KEYS=false\nCHIEF_CFG_CHECK_UPDATES=false\nCHIEF_CFG_PLUGINS_TYPE=local\nCHIEF_CFG_PLUGINS_PATH=%s\nCHIEF_CFG_PLUGINS_CHECK_UPDATES=false\n' "$DUPDIR/aliasrepo" > "$DUPDIR/alias.sh"
    NO_COLOR=1 HOME="$DUPDIR" CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="$DUPDIR/alias.sh" "$BASH" --norc --noprofile -c '
        source "$CHIEF_PATH/chief.sh" >/dev/null 2>&1; eval "$1"' _ "$2" </dev/null 2>&1
}
out="$(alias_load 'CHIEF_CFG_ALIAS=cf' 'n=0; for f in $(compgen -A function chief.); do declare -F "cf.${f#chief.}" >/dev/null || { echo "missing cf.${f#chief.}"; n=1; }; done; declare -F cf.help cf.config >/dev/null && echo lib-ok; alias cf.ver >/dev/null 2>&1 && echo alias-ok; echo "n=$n"')"
pass_fail "alias in the shared settings: every chief.* function and alias has a cf.* form" \
    "$( [[ "$out" == *lib-ok*alias-ok*"n=0"* ]]; echo $?)" "$out"
out="$(alias_load 'CHIEF_CFG_ALIAS=cf' 'chief.status')"
pass_fail "chief.status reports the alias as on" "$( [[ "$out" == *"Alias: on: cf.* = chief.*"* ]]; echo $?)" "$out"
out="$(alias_load '#CHIEF_CFG_ALIAS=' 'chief.status; declare -F cf.help || echo no-cf')"
pass_fail "chief.status reports the alias as off, and no cf.* commands exist" \
    "$( [[ "$out" == *"Alias: off"* && "$out" == *no-cf* ]]; echo $?)" "$out"

# chief.config migrate: an older setup (renamed settings, vault file names, old commands in
# ~/.bash_profile, a symlinked plugin) is carried forward, the shared repo change is committed.
MIG="$(mktemp -d "${TMPDIR:-/tmp}/chief-migrate-test.XXXXXX")"
mkdir -p "$MIG/repo" "$MIG/pkgs/mig"
printf '#!/usr/bin/env bash\nfunction mig.hi() { echo hi; }\n' > "$MIG/pkgs/mig/mig_chief-plugin.sh"
printf 'CHIEF_CFG_AUTOCHECK_UPDATES=false\nCHIEF_CFG_BANNER_SHOW_TRACKING=false\nif chief.host_is nowhere; then\n  CHIEF_CFG_PLUGINS_GIT_AUTOUPDATE=true\nfi\n' > "$MIG/repo/.chief_shared-config.sh"
echo 'secret' > "$MIG/repo/.chief_shared-vault"
ln -s "$MIG/pkgs/mig" "$MIG/repo/mig"
git -C "$MIG/repo" init -q && git -C "$MIG/repo" add -A \
    && git -C "$MIG/repo" -c user.name=t -c user.email=t@t commit -q -m init
printf 'CHIEF_CFG_BANNER=false\nCHIEF_CFG_HINTS=false\nCHIEF_CFG_SSH_LOAD_KEYS=false\nCHIEF_CFG_PLUGINS_TYPE=local\nCHIEF_CFG_PLUGINS_PATH=%s\nCHIEF_CFG_RSA_KEYS_PATH="/keys"\n' "$MIG/repo" > "$MIG/config.sh"
printf 'source ~/.chief/chief.sh\nchief.secrets_file-load --quiet\nexport CHIEF_SECRETS_FILE=~/.chief_user-vault\necho chief.config-settings\n' > "$MIG/.bash_profile"
echo 'mine' > "$MIG/.chief_user-vault"
mig_run() { # <code> -> output, after a full chief.sh load with no terminal
    # Source into this shell (a pipeline would load Chief only in a subshell). Start-up
    # lines that mention migrate are kept; the rest of start-up is dropped.
    NO_COLOR=1 HOME="$MIG" CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="$MIG/config.sh" GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
        GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t "$BASH" --norc --noprofile -c '
        start=$(mktemp)
        source "$CHIEF_PATH/chief.sh" >"$start" 2>&1
        grep "chief.config migrate" "$start" || true
        rm -f "$start"
        __chief_confirm() { return 1; }; eval "$1"' _ "$1" </dev/null 2>&1
}
out="$(mig_run 'chief.config migrate --dry-run')"
pass_fail "migrate: start-up without a terminal prints one reminder" \
    "$( [[ "$(grep -c 'Run chief.config migrate in a terminal' <<<"$out")" == 1 ]]; echo $?)" "$out"
pass_fail "migrate --dry-run lists every kind of change and changes nothing" \
    "$( [[ "$out" == *"CHIEF_CFG_RSA_KEYS_PATH → CHIEF_CFG_SSH_KEYS_PATH"* && "$out" == *"CHIEF_CFG_AUTOCHECK_UPDATES → CHIEF_CFG_CHECK_UPDATES"* \
        && "$out" == *'CHIEF_CFG_BANNER_INDICATORS="alias plugins secrets"'* && "$out" == *".chief_user-vault → .chief_user-secrets"* \
        && "$out" == *"→ chief.secrets load --quiet"* && "$out" == *"chief.plugin link"* && "$out" == *"Dry run"* \
        && -f "$MIG/.chief_user-vault" && ! -f "$MIG/.config/chief/migrations" ]]; echo $?)" "$out"
out="$(mig_run 'chief.config migrate --yes >/dev/null 2>&1; chief.config migrate')"
shared="$(cat "$MIG/repo/.chief_shared-config.sh")"
profile="$(cat "$MIG/.bash_profile")"
pass_fail "migrate renames settings in the host config and the shared settings (indented too)" \
    "$( grep -q '^CHIEF_CFG_SSH_KEYS_PATH="/keys"' "$MIG/config.sh" && [[ "$shared" == *"CHIEF_CFG_CHECK_UPDATES=false"* \
        && "$shared" == *"  CHIEF_CFG_PLUGINS_CHECK_UPDATES=true"* && "$shared" != *AUTOCHECK* ]]; echo $?)" "$shared"
pass_fail "migrate turns BANNER_SHOW_TRACKING=false into BANNER_INDICATORS" \
    "$( [[ "$shared" == *'CHIEF_CFG_BANNER_INDICATORS="alias plugins secrets"'* && "$shared" != *SHOW_TRACKING* ]]; echo $?)" "$shared"
pass_fail "migrate renames the vault files (git mv in the shared repo)" \
    "$( [[ -f "$MIG/.chief_user-secrets" && ! -e "$MIG/.chief_user-vault" && -f "$MIG/repo/.chief_shared-secrets" ]] \
        && git -C "$MIG/repo" ls-files --error-unmatch .chief_shared-secrets >/dev/null 2>&1; echo $?)" "$(ls -a "$MIG" "$MIG/repo")"
pass_fail "migrate rewrites old commands in ~/.bash_profile, word for word only, with a backup" \
    "$( [[ "$profile" == *"chief.secrets load --quiet"* && "$profile" == *"~/.chief_user-secrets"* && "$profile" == *"chief.config-settings"* ]] \
        && ls "$MIG/.config/chief/backups/" | grep -q '^bash_profile\.'; echo $?)" "$profile"
pass_fail "migrate links a symlinked plugin and removes the symlink" \
    "$( [[ ! -L "$MIG/repo/mig" ]] && grep -q '^CHIEF_CFG_PLUGINS_EXTRA_PATHS=' "$MIG/config.sh" \
        && grep -q 'pkgs/mig"' "$MIG/config.sh"; echo $?)" "$(cat "$MIG/config.sh")"
pass_fail "migrate commits the shared repo change (and doesn't push without a yes)" \
    "$( [[ "$(git -C "$MIG/repo" log --oneline | wc -l | tr -d ' ')" == 2 && -z "$(git -C "$MIG/repo" status --porcelain)" ]]; echo $?)" \
    "$(git -C "$MIG/repo" status --short)"
pass_fail "migrate records the level and a second run has nothing to do" \
    "$( [[ "$out" == *"Nothing to migrate"* && "$(cat "$MIG/.config/chief/migrations" 2>/dev/null)" == level=* ]]; echo $?)" "$out"
out="$(mig_run 'echo loaded')"
pass_fail "migrate: start-up is silent once migrated" "$( [[ "$out" != *"chief.config migrate"* ]]; echo $?)" "$out"
rm -rf "$MIG"
echo "Passed: $PASS  Failed: $FAIL"
[[ $FAIL -eq 0 ]]
