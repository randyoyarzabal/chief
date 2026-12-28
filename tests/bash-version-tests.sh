#!/usr/bin/env bash
# Copyright (C) 2025 Randy E. Oyarzabal <github@randyoyarzabal.com>
########################################################################
# Chief Test Suite - Bash version warning tests
#
# Verifies __chief_check_bash_version warns on Bash < 4, stays silent on
# Bash >= 4, and honors CHIEF_CFG_BASH_WARN=false. Uses the
# CHIEF_TEST_BASH_VERSINFO_MAJOR hook so it runs the same on any bash.
########################################################################

set -uo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

PASSED=0
FAILED=0

pass() { echo -e "${GREEN}[PASS]${NC} $1"; PASSED=$((PASSED + 1)); }
fail() { echo -e "${RED}[FAIL]${NC} $1"; FAILED=$((FAILED + 1)); }

echo -e "${BLUE}[INFO]${NC} Bash version warning tests (running under bash ${BASH_VERSION})"

# Source only the library, in a throwaway shell state, with color/NO_COLOR off for stable matching.
run_check() {
  # $1 = simulated major, $2 = CHIEF_CFG_BASH_WARN value (or empty for unset)
  NO_COLOR=1 CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="/dev/null" \
    CHIEF_TEST_BASH_VERSINFO_MAJOR="$1" CHIEF_CFG_BASH_WARN="${2-}" \
    "$BASH" -c '
      [[ -z "$CHIEF_CFG_BASH_WARN" ]] && unset CHIEF_CFG_BASH_WARN
      source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
      __chief_check_bash_version
      echo "rc=$?" >&2
    ' 2>&1
}

out="$(run_check 3 "")"
if grep -q "Chief needs Bash 4.0+" <<<"$out" && grep -q "rc=0" <<<"$out"; then
  pass "warns (and returns 0) on Bash 3"
else
  fail "expected warning and rc=0 on Bash 3; got: $out"
fi

if [[ "$(uname -s)" == "Darwin" ]]; then
  if grep -q "brew install bash\|already installed at" <<<"$out" && grep -q "bash_profile" <<<"$out"; then
    pass "macOS guidance mentions Homebrew bash and ~/.bash_profile"
  else
    fail "macOS guidance missing; got: $out"
  fi
fi

out="$(run_check 5 "")"
if ! grep -q "Chief needs Bash 4.0+" <<<"$out" && grep -q "rc=0" <<<"$out"; then
  pass "silent on Bash 5"
else
  fail "expected no warning on Bash 5; got: $out"
fi

out="$(run_check 3 "false")"
if ! grep -q "Chief needs Bash 4.0+" <<<"$out" && grep -q "rc=0" <<<"$out"; then
  pass "CHIEF_CFG_BASH_WARN=false silences the warning"
else
  fail "expected CHIEF_CFG_BASH_WARN=false to silence the warning; got: $out"
fi

# Full chief.sh load under a simulated Bash 3, in a real non-interactive or
# interactive shell. $1 = "-c" (non-interactive) or "-ic" (interactive).
run_load() {
  local cfg
  cfg="$(mktemp)"
  printf 'CHIEF_CFG_BANNER=false\nCHIEF_CFG_HINTS=false\nCHIEF_CFG_SSH_LOAD_KEYS=false\nCHIEF_CFG_CHECK_UPDATES=false\nCHIEF_CFG_PLUGINS_TYPE=local\nCHIEF_CFG_PLUGINS_PATH=%s\n' "$(mktemp -d)" >"$cfg"
  NO_COLOR=1 CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="$cfg" CHIEF_TEST_BASH_VERSINFO_MAJOR=3 \
    "$BASH" --norc --noprofile "$1" '
      source "$CHIEF_PATH/chief.sh"
      type -t chief.help >/dev/null && echo "core=yes"
      type -t chief.git_commit >/dev/null && echo "plugins=yes" || echo "plugins=no"
    ' 2>&1 </dev/null
  rm -f "$cfg"
}

out="$(run_load -c)"
if ! grep -q "Chief needs Bash 4.0+" <<<"$out" && grep -q "core=yes" <<<"$out" && grep -q "plugins=no" <<<"$out"; then
  pass "non-interactive Bash 3: core library only, no warning, no plugins"
else
  fail "expected quiet core-only load in non-interactive Bash 3; got: $out"
fi

out="$(run_load -ic)"
if grep -q "Chief needs Bash 4.0+" <<<"$out" && grep -q "plugins=yes" <<<"$out"; then
  pass "interactive Bash 3: warns and still loads plugins"
else
  fail "expected warning and plugins in interactive Bash 3; got: $out"
fi

# Switching to a newer Bash needs a terminal, so run the shell in one (python3's pty). The "newer
# Bash" is a stand-in that passes the version check and otherwise prints how it was started.
# $1 = CHIEF_CFG_BASH_WARN, $2 = what ~/.bashrc holds, the rest = arguments for bash.
SWITCH_HOME="$(mktemp -d)"
trap 'rm -rf "$SWITCH_HOME"' EXIT
printf '#!/bin/sh\n[ "$1" = -c ] && exit 0\necho "SWITCHED[$*]"\n' > "$SWITCH_HOME/newbash"
chmod +x "$SWITCH_HOME/newbash"
ln -s "$BASH" "$SWITCH_HOME/bash"
cat > "$SWITCH_HOME/rc" <<'RC'
CHIEF_CFG_BASH_WARN="$WARN_VALUE"
source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
__chief_switch_bash
echo "STAYED"
exit 0
RC
echo 'echo "SCRIPT RAN"' > "$SWITCH_HOME/script.sh"
# Runs a command in a new terminal and prints its output; gives up after 15 seconds.
# (Not pty.spawn: on macOS it can hang once the command has ended.)
cat > "$SWITCH_HOME/interminal.py" <<'PY'
import os, pty, select, signal, sys, time
pid, fd = pty.fork()
if pid == 0:
    os.execv(sys.argv[1], sys.argv[1:])
out, end = b"", time.time() + 15
while time.time() < end:
    if select.select([fd], [], [], 0.2)[0]:
        try:
            data = os.read(fd, 4096)
        except OSError:
            break
        if not data:
            break
        out += data
else:
    out += b"TIMED OUT"
    os.kill(pid, signal.SIGKILL)
os.close(fd)
os.waitpid(pid, 0)
sys.stdout.write(out.decode(errors="replace"))
PY
run_switch() {
  local warn="$1"
  printf '%s\n' "$2" > "$SWITCH_HOME/.bashrc"
  shift 2
  env -i HOME="$SWITCH_HOME" PATH="$PATH" TERM=dumb NO_COLOR=1 CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null \
    CHIEF_TEST_BASH_VERSINFO_MAJOR="${SWITCH_MAJOR:-3}" CHIEF_TEST_NEWER_BASH="$SWITCH_HOME/newbash" WARN_VALUE="$warn" \
    python3 "$SWITCH_HOME/interminal.py" "$SWITCH_HOME/bash" --rcfile "$SWITCH_HOME/rc" "$@" </dev/null 2>&1
}
expect_switch() {
  # $1 = test name, $2 = text that must be in the output, $3 = text that must not be
  if [[ "$out" == *"$2"* && "$out" != *"$3"* ]]; then pass "$1"; else fail "$1; got: $out"; fi
}
if command -v python3 >/dev/null 2>&1; then
  out="$(run_switch true 'source ~/.chief/chief.sh' -i)"
  expect_switch "Bash 3 in a terminal: switches to the newer Bash" "SWITCHED[]" "STAYED"
  out="$(run_switch true '# nothing here' -i)"
  expect_switch "switches to a login shell when ~/.bashrc doesn't load Chief" "SWITCHED[-l]" "STAYED"
  out="$(run_switch false 'source ~/.chief/chief.sh' -i)"
  expect_switch "CHIEF_CFG_BASH_WARN=false: stays on the old Bash" "STAYED" "SWITCHED"
  out="$(run_switch true 'source ~/.chief/chief.sh' -ic 'echo COMMAND RAN')"
  expect_switch "bash -ic: never switches (the command would be lost)" "STAYED" "SWITCHED"
  out="$(run_switch true 'source ~/.chief/chief.sh' -i "$SWITCH_HOME/script.sh")"
  expect_switch "bash -i script: never switches" "STAYED" "SWITCHED"
  out="$(SWITCH_MAJOR=5 run_switch true 'source ~/.chief/chief.sh' -i)"
  expect_switch "Bash 5: nothing to switch" "STAYED" "SWITCHED"
else
  echo "[SKIP] switching to a newer Bash: python3 isn't installed"
fi

echo ""
echo "Bash version tests: ${PASSED} passed, ${FAILED} failed"
[[ $FAILED -eq 0 ]]
