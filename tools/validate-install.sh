#!/usr/bin/env bash
# Copyright (C) 2025 Randy E. Oyarzabal <github@randyoyarzabal.com>
########################################################################
# validate-install.sh: check a fresh Chief install, as the user it was installed for.
#
# Meant for a throwaway account (for example a new Linux user) right after:
#   bash <src>/tools/install.sh --local
# It checks the install, a new login shell, the fixes that only show on a real install
# (no leftover temp files, private secrets temp files, --local refusing to overwrite its own
# source), and optionally runs the test suite and the uninstaller.
#
# Usage: bash validate-install.sh [--src <dir>] [--tests] [--uninstall]
#   --src <dir>   the copy Chief was installed from (needed for --tests and the --local check)
#   --tests       also run <src>/tests/run-tests.sh (takes a few minutes)
#   --uninstall   at the end, run the uninstaller and check it removed only Chief's lines
#
# It changes only this account's files, and puts back everything it changes except with
# --uninstall. Exit status: 0 when nothing failed.
########################################################################

SRC="" RUN_TESTS=false RUN_UNINSTALL=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --src) [[ -n "${2:-}" ]] || { echo "Error: --src needs a folder" >&2; exit 2; }; SRC="$(cd "$2" && pwd -P)" || exit 2; shift 2 ;;
    --tests) RUN_TESTS=true; shift ;;
    --uninstall) RUN_UNINSTALL=true; shift ;;
    -\?|-h|--help) sed -n '3,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Error: unknown option: $1 (see --help)" >&2; exit 2 ;;
  esac
done

if [[ -t 1 ]]; then G=$'\e[32m' R=$'\e[31m' Y=$'\e[33m' B=$'\e[1m' N=$'\e[0m'; else G="" R="" Y="" B="" N=""; fi
PASS=0 FAIL=0 SKIP=0
pass() { echo "  ${G}PASS${N} $*"; PASS=$((PASS + 1)); }
fail() { echo "  ${R}FAIL${N} $*"; FAIL=$((FAIL + 1)); }
skip() { echo "  ${Y}SKIP${N} $*"; SKIP=$((SKIP + 1)); }
section() { echo; echo "${B}$*${N}"; }

CHIEF_PATH="${CHIEF_PATH:-$HOME/.chief}"
CHIEF_CONFIG="${CHIEF_CONFIG:-$HOME/.chief_config.sh}"
PROFILE="$HOME/.bash_profile"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/chief-validate.XXXXXX")" || { echo "Error: cannot make a temp folder" >&2; exit 2; }
CONFIG_BACKUP=""
cleanup() {
  [[ -n "$CONFIG_BACKUP" && -f "$CONFIG_BACKUP" ]] && cat "$CONFIG_BACKUP" >| "$CHIEF_CONFIG"
  command -v gpgconf >/dev/null 2>&1 && [[ -d "$WORK/gnupg" ]] && GNUPGHOME="$WORK/gnupg" gpgconf --kill gpg-agent >/dev/null 2>&1
  rm -rf "$WORK"
}
trap cleanup EXIT

# Runs a new login shell the way a terminal would (interactive, login), with <cmd> after
# start-up. Its stdout and stderr go to $WORK/out and $WORK/err.
login_shell() {
  env -i HOME="$HOME" USER="${USER:-$(id -un)}" LOGNAME="${LOGNAME:-$(id -un)}" TERM="${TERM:-xterm}" \
    PATH="/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" SHELL="${BASH:-/bin/bash}" \
    "${BASH:-bash}" -lic "$1" </dev/null >"$WORK/out" 2>"$WORK/err"
}
# Temp files this account owns that Chief may leave behind.
leftovers() {
  find "${TMPDIR:-/tmp}" /tmp -maxdepth 1 -user "$(id -un)" \
    \( -name '._*' -o -name 'chief.*' -o -name 'chief-secrets.*' -o -name 'chief-steps.*' -o -name 'chief-spin.*' \) \
    2>/dev/null | sort -u
}

echo "${B}Chief install check${N} for $(id -un) on $(hostname) ($(uname -s), Bash ${BASH_VERSION})"
leftovers >"$WORK/leftovers.before"

section "1. Install"
if (( BASH_VERSINFO[0] >= 4 )); then pass "Bash ${BASH_VERSION} (4 or newer)"; else fail "Bash ${BASH_VERSION}: Chief needs 4 or newer"; fi
[[ -f "$CHIEF_PATH/chief.sh" ]] && pass "Chief is in $CHIEF_PATH" || fail "no $CHIEF_PATH/chief.sh"
[[ -f "$CHIEF_CONFIG" ]] && pass "config at $CHIEF_CONFIG" || fail "no config at $CHIEF_CONFIG"
[[ -d "$CHIEF_PATH/.git" ]] && echo "  (git checkout)" || echo "  (no .git: a --local install)"
if [[ -f "$PROFILE" ]]; then
  bad=0
  for line in "export CHIEF_PATH=$CHIEF_PATH" "export CHIEF_CONFIG=$CHIEF_CONFIG" "source $CHIEF_PATH/chief.sh"; do
    n="$(grep -cxF -- "$line" "$PROFILE")"
    [[ "$n" == 1 ]] || { fail "$PROFILE has '$line' $n times (want 1)"; bad=1; }
  done
  (( bad == 0 )) && pass "$PROFILE has each Chief line exactly once"
  [[ -z "$(tail -c1 "$PROFILE")" ]] && pass "$PROFILE ends with a newline" || fail "$PROFILE doesn't end with a newline"
else
  fail "no $PROFILE"
fi

section "2. A new login shell"
if login_shell 'type -t chief.status; echo "CHIEF_VERSION=$CHIEF_VERSION"'; then
  grep -qx function "$WORK/out" && pass "Chief loads (chief.status is defined)" || fail "chief.status isn't defined after start-up"
  echo "  $(grep '^CHIEF_VERSION=' "$WORK/out")"
else
  fail "the login shell exited with an error"
fi
if grep -qiE 'declare:|command not found|syntax error|unbound variable|No such file|invalid option' "$WORK/err"; then
  fail "start-up printed errors:"; grep -iE 'declare:|command not found|syntax error|unbound variable|No such file|invalid option' "$WORK/err" | head -5 | sed 's/^/       /'
else
  pass "start-up printed no errors"
fi
login_shell 'pwd' && [[ "$(tail -1 "$WORK/out")" == "$HOME" ]] && pass "start-up leaves you in your home folder" || fail "start-up changed the folder to $(tail -1 "$WORK/out")"
login_shell 'chief.whereis CHIEF_PATH' && ! grep -qF -- "$CHIEF_PATH" <(grep -i 'variable' "$WORK/out") \
  && pass "chief.whereis doesn't print variable values" || fail "chief.whereis printed a value"

# "bash" typed in another shell (zsh): interactive, not login, so it reads ~/.bashrc only.
env -i HOME="$HOME" USER="${USER:-$(id -un)}" TERM="${TERM:-xterm}" PATH="/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
  "${BASH:-bash}" -ic 'type -t chief.status' </dev/null >"$WORK/out" 2>"$WORK/err"
grep -qx function "$WORK/out" && pass "Chief also loads when you type 'bash' (non-login shell)" \
  || fail "Chief doesn't load in a non-login shell (run install.sh again to add its line to ~/.bashrc)"

section "3. --local refuses to install onto its own source"
before="$(ls -A "$CHIEF_PATH" | wc -l)"
if bash "$CHIEF_PATH/tools/install.sh" --local --path "$CHIEF_PATH" </dev/null >"$WORK/out" 2>&1; then
  fail "install.sh --local onto itself succeeded (it should refuse)"
else
  grep -qi 'overlap' "$WORK/out" && pass "it refused (\"overlap\")" || fail "it failed, but not with the overlap message: $(tail -1 "$WORK/out")"
fi
[[ -f "$CHIEF_PATH/chief.sh" && "$(ls -A "$CHIEF_PATH" | wc -l)" == "$before" ]] && pass "the install is untouched" || fail "the install changed"

section "4. No temp files left behind (alias on, then a reload)"
CONFIG_BACKUP="$WORK/config.backup"; cp -p "$CHIEF_CONFIG" "$CONFIG_BACKUP"
if grep -q '^#\{0,1\}CHIEF_CFG_ALIAS=' "$CHIEF_CONFIG"; then
  sed 's/^#\{0,1\}CHIEF_CFG_ALIAS=.*/CHIEF_CFG_ALIAS="cf"/' "$CONFIG_BACKUP" >| "$CHIEF_CONFIG"
else
  printf '\nCHIEF_CFG_ALIAS="cf"\n' >> "$CHIEF_CONFIG"
fi
login_shell 'type -t cf.status; chief.reload >/dev/null 2>&1; true'
grep -qx function "$WORK/out" && pass "the alias works (cf.status)" || fail "cf.status isn't defined with CHIEF_CFG_ALIAS=cf"
cat "$CONFIG_BACKUP" >| "$CHIEF_CONFIG"; CONFIG_BACKUP=""
new="$(comm -13 "$WORK/leftovers.before" <(leftovers))"
[[ -z "$new" ]] && pass "no new temp files in /tmp" || { fail "new temp files:"; echo "$new" | sed 's/^/       /'; }

section "5. Secrets: the decrypted copy is private while you edit"
if command -v gpg >/dev/null 2>&1; then
  mkdir -m 700 "$WORK/gnupg"
  echo 'export CHIEF_VALIDATE_DUMMY=1' | GNUPGHOME="$WORK/gnupg" gpg -q --batch --passphrase dummy --pinentry-mode loopback \
    --armor --symmetric -o "$WORK/s.gpg" 2>/dev/null
  echo dummy > "$WORK/pw"; chmod 600 "$WORK/pw"
  printf '#!/bin/sh\nls -ln "$1" | cut -c1-10 > %s/mode\n' "$WORK" > "$WORK/ed"; chmod +x "$WORK/ed"
  # login_shell starts from an empty environment (no TMPDIR, like a fresh Linux login), so the
  # settings for this check go inside the command.
  login_shell "umask 022; export GNUPGHOME='$WORK/gnupg' EDITOR='$WORK/ed' CHIEF_SECRETS_PASSWORD_FILE='$WORK/pw' CHIEF_SECRETS_NO_KEYCHAIN=1; chief.secrets edit '$WORK/s.gpg' --no-load"
  mode="$(cat "$WORK/mode" 2>/dev/null)"
  [[ "$mode" == "-rw-------" ]] && pass "temp file was $mode (600) with TMPDIR unset and umask 022" \
    || fail "temp file mode was '${mode:-unknown}' (want -rw-------)"
else
  skip "gpg isn't installed"
fi

section "6. ssh-agent (Linux: the agent must reach your shell)"
login_shell 'echo "SOCK=${SSH_AUTH_SOCK:-}"; ssh-add -l >/dev/null 2>&1; echo "RC=$?"'
sock="$(sed -n 's/^SOCK=//p' "$WORK/out")"; rc="$(sed -n 's/^RC=//p' "$WORK/out")"
if [[ -z "$sock" ]]; then
  skip "no SSH_AUTH_SOCK after start-up (fine if you don't load SSH keys; set CHIEF_CFG_SSH_KEYS_PATH to test this)"
elif [[ "$rc" == 2 ]]; then
  fail "SSH_AUTH_SOCK is set but the agent can't be reached"
else
  pass "the agent is reachable from the shell (ssh-add -l rc $rc)"
fi

section "7. Test suite"
if $RUN_TESTS; then
  if [[ -z "$SRC" || ! -f "$SRC/tests/run-tests.sh" ]]; then
    fail "--tests needs --src <the copy you installed from>"
  else
    echo "  (takes a few minutes; each suite is listed as it starts)"
    ( cd "$SRC" && bash tests/run-tests.sh ) 2>&1 | tee "$WORK/tests.log" \
      | awk '{ gsub(/\033\[[0-9;]*m/, "") } /Running .* tests\.\.\./ { sub(/.*Running /, ""); sub(/\.\.\.$/, ""); if (!seen[$0]++) { print "    running " $0; fflush() } }'
    rc=${PIPESTATUS[0]}
    summary="$(sed 's/\x1b\[[0-9;]*m//g' "$WORK/tests.log" | grep -aE 'Suites (Run|Passed|Failed)|Test Suites' | tr '\n' ' ')"
    (( rc == 0 )) && pass "all suites passed: $summary" || { fail "tests failed (rc $rc): $summary"
      sed 's/\x1b\[[0-9;]*m//g' "$WORK/tests.log" | grep -a 'FAIL' | head -10 | sed 's/^/       /'
      cp "$WORK/tests.log" "$HOME/chief-tests.log"; echo "       full log: $HOME/chief-tests.log"; }
  fi
else
  skip "not asked for (add --src <dir> --tests)"
fi

section "8. Uninstall"
if $RUN_UNINSTALL; then
  echo '# my own line, mentions CHIEF_PATH but must stay' >> "$PROFILE"
  # Answers yes to every question the uninstaller asks.
  yes y 2>/dev/null | head -20 | bash "$CHIEF_PATH/tools/uninstall.sh" >"$WORK/out" 2>&1 || true
  for line in "export CHIEF_PATH=$CHIEF_PATH" "export CHIEF_CONFIG=$CHIEF_CONFIG" "source $CHIEF_PATH/chief.sh"; do
    grep -qxF -- "$line" "$PROFILE" && fail "uninstall left '$line' in $PROFILE"
  done
  grep -q '; source .*/chief\.sh; fi$' "$HOME/.bashrc" 2>/dev/null && fail "uninstall left its line in ~/.bashrc"
  grep -qF 'my own line, mentions CHIEF_PATH' "$PROFILE" && pass "uninstall kept your own profile line" || fail "uninstall removed your own profile line"
  [[ -d "$CHIEF_PATH" ]] && fail "$CHIEF_PATH is still there" || pass "$CHIEF_PATH was removed"
else
  skip "not asked for (add --uninstall; do it last)"
fi

echo
echo "${B}Result:${N} ${G}${PASS} passed${N}, ${R}${FAIL} failed${N}, ${Y}${SKIP} skipped${N}"
(( FAIL == 0 ))
