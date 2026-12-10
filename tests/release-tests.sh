#!/usr/bin/env bash
# Copyright (C) 2025 Randy E. Oyarzabal <github@randyoyarzabal.com>
########################################################################
# Chief Test Suite - Release Tooling Tests (libs/dev)
#
# Exercises the dev-only release plugin end to end against a scratch copy of the
# project: a local bare repository stands in for GitHub and a stub `gh` records
# pull requests, checks, merges and releases. Nothing touches the real checkout,
# the real remote, or the user's config.
#
# Covers:
#   - the dev-tools gate (dev branch + CHIEF_CFG_DEV_TOOLS) and that main never loads it
#   - --next validation (required, format, newer than the release)
#   - dry run and status change nothing
#   - a full publish: release on main, tag, GitHub release, next -dev cycle on dev
#   - re-running after success, and resuming after a failed step
#   - chief.release retarget (and its hint in chief.release status): checks, dry run, rename, push
#   - a review-required main: stops with a hint, then merges with --admin
#   - resuming a run that stopped between starting the next -dev version and committing it
#   - release and next-dev commits hold only the bump's files; stray changes stop them
#   - the merge is pinned to the tested commit (a push to dev during CI is not released)
#   - no CI checks reported is not a pass (--no-ci skips CI explicitly)
#   - publish leaves the test suite to CI unless --no-ci or --run-tests; prepare runs it
#   - the tag goes on the release merge even after main moved on; missing notes on main stop
#     the GitHub release; an unprepared cycle whose version is already tagged is refused
#   - release-notes tidying (comments, empty sections, code fences)
#   - the step-progress helper's plain output
########################################################################

set -uo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TEMP_DIR="${TMPDIR:-/tmp}/chief-release-tests-$$"

TOTAL_TESTS=0
PASSED_TESTS=0
FAILED_TESTS=0

cleanup() { [[ -n "${CHIEF_TEST_KEEP:-}" ]] || rm -rf "$TEMP_DIR"; }  # CHIEF_TEST_KEEP=1 keeps the scratch dir
trap cleanup EXIT

log_info()    { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[PASS]${NC} $1"; PASSED_TESTS=$((PASSED_TESTS + 1)); }
log_error()   { echo -e "${RED}[FAIL]${NC} $1"; FAILED_TESTS=$((FAILED_TESTS + 1)); }

check() { # <label> <command...>
    local label="$1"; shift
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    if "$@"; then log_success "$label"; else log_error "$label"; fi
}

contains()     { grep -qF -- "$2" "$1"; }
is()           { eval "[[ $1 ]]"; }   # check "label" is '<[[ ]] expression>'; sees the caller's locals
not_contains() { ! grep -qF -- "$2" "$1"; }

# Isolated git config: no signing, fixed identity, nothing from the user's ~/.gitconfig.
# The terminal tests type commands into interactive shells (bash -i): keep them out of your
# shell history (~/.bash_history). Inherited by every shell these tests start.
export HISTFILE=/dev/null
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL="$TEMP_DIR/gitconfig"

# Build: remote.git (bare "GitHub"), work/ (Chief checkout on dev), bin/gh (stub).
# The scratch project is normalized to a synthetic version so tests never depend on the real one.
setup() {
    local start="v9.8.0-dev"
    rm -rf "$TEMP_DIR"; mkdir -p "$TEMP_DIR/bin" "$TEMP_DIR/gh"
    printf '[user]\n\tname = Release Test\n\temail = release-test@example.com\n[commit]\n\tgpgsign = false\n[tag]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n' > "$GIT_CONFIG_GLOBAL"

    local work="$TEMP_DIR/work"
    mkdir -p "$work"
    (cd "$PROJECT_ROOT" && tar --exclude=.git -cf - .) | (cd "$work" && tar -xf -)

    local current stable
    current="$(grep -o 'CHIEF_VERSION="[^"]*"' "$work/VERSION" | cut -d'"' -f2)"
    stable="${start%-dev}"
    # Version text everywhere except badge lines (badges are set by meaning below), so this
    # works whether the repo is in dev form or already holds a release commit.
    sed -i.bak -e "/img\.shields\.io\/badge\//b" -e "/badgen\.net\/static\//b" -e "s/${current//./\\.}/${start}/g" "$work/VERSION" "$work/README.md" "$work/docs/index.md"
    sed -i.bak \
        -e "s|Download%20Release-v[0-9][0-9.]*\(--dev\)\{0,1\}-|Download%20Release-v9.7.0-|g" \
        -e "s|Stable-v[0-9][0-9.]*\(--dev\)\{0,1\}-|Stable-v9.7.0-|g" \
        -e "s|Dev%20Branch-v[0-9][0-9.]*\(--dev\)\{0,1\}-|Dev%20Branch-${start//-/--}-|g" \
        -e "s|/static/Download%20Release/v[0-9][0-9.]*\(-dev\)\{0,1\}/|/static/Download%20Release/v9.7.0/|g" \
        -e "s|/static/Stable/v[0-9][0-9.]*\(-dev\)\{0,1\}/|/static/Stable/v9.7.0/|g" \
        -e "s|/static/Dev%20Branch/v[0-9][0-9.]*\(-dev\)\{0,1\}/|/static/Dev%20Branch/${start}/|g" \
        "$work/README.md"
    sed -i.bak -e "s|Download-Release%20v[0-9][0-9.]*\(--dev\)\{0,1\}-|Download-Release%20v9.7.0-|g" -e "s|/static/Download%20Release/v[0-9][0-9.]*\(-dev\)\{0,1\}/|/static/Download%20Release/v9.7.0/|g" "$work/docs/index.md"
    rm -f "$work/release-notes/"*-dev.md
    printf '# Chief %s Release Notes\n\n## What'"'"'s New\n\n- test release\n' "$start" > "$work/release-notes/${start}.md"
    find "$work" -name "*.bak" -delete

    git -C "$work" init -q -b main
    git -C "$work" add -A
    git -C "$work" commit -q -m "base"
    git init -q --bare "$TEMP_DIR/remote.git"
    git -C "$work" remote add origin "$TEMP_DIR/remote.git"
    git -C "$work" push -q origin main
    git -C "$work" checkout -q -b dev
    git -C "$work" push -q -u origin dev

    # Config for the scratch Chief
    cp "$PROJECT_ROOT/templates/chief_config_template.sh" "$TEMP_DIR/config.sh"
    sed -i.bak 's/^CHIEF_CFG_DEV_TOOLS=.*/CHIEF_CFG_DEV_TOOLS=true/' "$TEMP_DIR/config.sh"

    # gh stub: state lives in $TEMP_DIR/gh; every call is logged.
    cat > "$TEMP_DIR/bin/gh" <<'STUB'
#!/usr/bin/env bash
S="$GH_STUB_DIR"; echo "gh $*" >> "$S/calls.log"
case "$1 $2" in
  "auth status") exit 0 ;;
  "pr list")   [[ -f "$S/pr_open" ]] && echo "1 https://github.com/test/chief/pull/1"; exit 0 ;;
  "pr create") touch "$S/pr_open"; echo "https://github.com/test/chief/pull/1"; exit 0 ;;
  "pr checks")
    # push_dev_during_ci: someone pushes to dev while CI runs (once).
    if [[ -f "$S/push_dev_during_ci" ]]; then
      rm -f "$S/push_dev_during_ci"; tmp="$S/push-clone"; rm -rf "$tmp"
      git clone -q -b dev "$GH_STUB_REMOTE" "$tmp" && echo "late change" > "$tmp/late-change.txt" &&
        git -C "$tmp" add late-change.txt && git -C "$tmp" commit -q -m "Late change" && git -C "$tmp" push -q origin dev
    fi
    if [[ -f "$S/no_checks" ]]; then echo "no checks reported on the 'dev' branch" >&2; exit 1; fi
    printf 'test\tpass\t1m\thttps://example.com/run/1\n'; exit 0 ;;
  # dev_ci_passed: the test workflow passed on dev (gh run list, after --jq).
  "run list")  [[ -f "$S/dev_ci_passed" ]] && echo "completed success"; exit 0 ;;
  # required_checks: main's branch rules require one status check; otherwise not protected.
  "api repos/test/chief/branches/main/protection/required_status_checks")
    if [[ -f "$S/required_checks" ]]; then echo 1; exit 0; fi
    echo "gh: Branch not protected (HTTP 404)" >&2; exit 1 ;;
  # The same through a ruleset (required_checks_ruleset).
  "api repos/test/chief/rules/branches/main")
    if [[ -f "$S/required_checks_ruleset" ]]; then echo 1; else echo 0; fi; exit 0 ;;
  "pr view")   if [[ -f "$S/require_review" ]]; then echo REVIEW_REQUIRED; else echo APPROVED; fi; exit 0 ;;
  "pr merge")
    if [[ -f "$S/fail_merge_once" ]]; then rm -f "$S/fail_merge_once"; echo "merge blocked (stub)" >&2; exit 1; fi
    if [[ -f "$S/require_review" && " $* " != *" --admin "* ]]; then
      echo "X Pull request test/chief#1 is not mergeable: the base branch policy prohibits the merge." >&2; exit 1
    fi
    # Like GitHub: --match-head-commit must name dev's current head.
    want=""; prev=""; for a in "$@"; do [[ "$prev" == --match-head-commit ]] && want="$a"; prev="$a"; done
    if [[ -n "$want" && "$want" != "$(git --git-dir="$GH_STUB_REMOTE" rev-parse dev)" ]]; then
      echo "GraphQL: Head branch was modified. Review and try the merge again. (mergePullRequest)" >&2; exit 1
    fi
    tmp="$S/merge-clone"; rm -rf "$tmp"
    git clone -q "$GH_STUB_REMOTE" "$tmp" && git -C "$tmp" checkout -q main &&
      git -C "$tmp" merge -q --no-ff -m "Merge pull request #1 from test/dev" origin/dev &&
      git -C "$tmp" push -q origin main || exit 1
    rm -f "$S/pr_open"
    # merge_then_fail_once: the merge happened, but gh reports an error (e.g. network).
    if [[ -f "$S/merge_then_fail_once" ]]; then rm -f "$S/merge_then_fail_once"; echo "connection reset (stub)" >&2; exit 1; fi
    exit 0 ;;
  "release view") [[ -f "$S/release_$3" ]] && echo "https://github.com/test/chief/releases/tag/$3" && exit 0; exit 1 ;;
  "release create")
    prev=""; for a in "$@"; do [[ "$prev" == --notes-file ]] && cp "$a" "$S/notes_$3"; prev="$a"; done
    touch "$S/release_$3"; echo "https://github.com/test/chief/releases/tag/$3"; exit 0 ;;
esac
echo "gh stub: unhandled: $*" >&2; exit 1
STUB
    chmod +x "$TEMP_DIR/bin/gh"
}

# Run a release command in the scratch Chief. Output -> $TEMP_DIR/out.log
run_chief() { # <cmd...>
    local work="$TEMP_DIR/work"
    PATH="$TEMP_DIR/bin:$PATH" GH_STUB_DIR="$TEMP_DIR/gh" GH_STUB_REMOTE="$TEMP_DIR/remote.git" \
    CHIEF_PATH="$work" CHIEF_CONFIG="$TEMP_DIR/config.sh" CHIEF_STEPS_PLAIN=1 \
    CHIEF_RELEASE_REPO="test/chief" CHIEF_RELEASE_CI_INTERVAL=1 CHIEF_RELEASE_TEST_CMD="true" \
    "$BASH" -c '
        source "$CHIEF_PATH/VERSION"
        source "$CHIEF_CONFIG"
        source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
        __chief_load_dev_tools
        "$@"
    ' _ "$@" </dev/null >"$TEMP_DIR/out.log" 2>&1
}

remote_file() { git -C "$TEMP_DIR/remote.git" show "$1" 2>/dev/null; }
# Commit to a branch of the bare remote, as another machine would: <branch> <message> <shell>
remote_commit() {
    local tmp="$TEMP_DIR/other-clone"; rm -rf "$tmp"
    git clone -q -b "$1" "$TEMP_DIR/remote.git" "$tmp" &&
        (cd "$tmp" && eval "$3") && git -C "$tmp" add -A && git -C "$tmp" commit -q -m "$2" &&
        git -C "$tmp" push -q origin "$1"
}
# Files changed by a commit of the remote: <rev>
remote_commit_files() { git -C "$TEMP_DIR/remote.git" show --name-only --format= "$1" | sort | tr '\n' ' '; }
# 0 when every file of <rev> is one of the remaining arguments
only_files() {
    local rev="$1" f; shift
    for f in $(git -C "$TEMP_DIR/remote.git" show --name-only --format= "$rev"); do
        [[ " $* " == *" $f "* ]] || return 1
    done
}
gh_calls() { grep -c -- "$1" "$TEMP_DIR/gh/calls.log" 2>/dev/null || true; }
remote_version() { remote_file "$1:VERSION" | grep -o 'CHIEF_VERSION="[^"]*"' | cut -d'"' -f2; }
show_out() { sed 's/^/    | /' "$TEMP_DIR/out.log" | tail -${1:-25}; }

test_steps_helper() {
    log_info "step-progress helper (plain output)"
    CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null CHIEF_STEPS_PLAIN=1 "$BASH" -c '
        source "$CHIEF_PATH/VERSION"; source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
        __chief_steps_begin "T" "One" "Two" "Three" "Four"
        __chief_steps_start; __chief_steps_done "ok"
        __chief_steps_exec true && __chief_steps_done
        __chief_steps_start; __chief_steps_skip "already"
        __chief_steps_exec false || __chief_steps_fail "nope" "hint line"
        __chief_steps_end "Done" "summary line"
    ' >"$TEMP_DIR/out.log" 2>&1
    check "done step prints ✓ with detail" contains "$TEMP_DIR/out.log" "  ✓ One (ok)"
    check "exec step prints ✓"              contains "$TEMP_DIR/out.log" "  ✓ Two"
    check "skipped step prints ↷"           contains "$TEMP_DIR/out.log" "  ↷ Three (already)"
    check "failed step prints ✗ and hint"   contains "$TEMP_DIR/out.log" "  ✗ Four: nope"
    check "summary printed"                 contains "$TEMP_DIR/out.log" "summary line"
    echo ""
}

# Live (terminal) mode: a step command that writes straight to /dev/tty must not shift the
# redrawn list (it used to duplicate the first line). Runs under a real pseudo-terminal.
test_steps_live_redraw() {
    log_info "step-progress helper (live redraw under a terminal)"
    if ! command -v python3 >/dev/null 2>&1; then
        echo "    python3 not installed; skipping"; echo ""; return 0
    fi
    # Narrow (55 columns), no UTF-8 locale, a prompt to answer, long lines, and a step that
    # writes straight to /dev/tty: the conditions that used to duplicate lines.
    cat > "$TEMP_DIR/live-steps.sh" <<LIVE
export CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null TERM=xterm-256color
unset LANG LC_ALL LC_CTYPE COLUMNS
source "\$CHIEF_PATH/VERSION"; source "\$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
set -m
__chief_steps_begin "Live" "First" "Second" "Commit \"Release v9.8.0\" and push dev" "Open pull request dev → main" "Last"
__chief_steps_start; __chief_steps_done "ok, with a fairly long detail that does not fit"
__chief_steps_exec bash -c 'sleep 0.3; echo stray-tty-write > /dev/tty; sleep 0.3'; __chief_steps_done "ran"
__chief_steps_start
__chief_steps_ask "Commit \"Release v9.8.0\" and push dev to origin?" "    Changes:\n       M README.md\n       M VERSION" && __chief_steps_done "answered"
__chief_steps_start; __chief_steps_done "test/chief#1 with a long repository name"
__chief_steps_start; __chief_steps_done
__chief_steps_end
LIVE
    python3 - "$BASH" "$TEMP_DIR/live-steps.sh" > "$TEMP_DIR/out.log" 2>&1 <<'PY'
import fcntl, os, pty, re, select, struct, sys, termios, time
W = 55
pid, fd = pty.fork()
if pid == 0:
    os.execv(sys.argv[1], [sys.argv[1], "--norc", "-i", sys.argv[2]])
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 24, W, 0, 0))
buf, t0, sent = b"", time.time(), False
while time.time() - t0 < 25:
    r, _, _ = select.select([fd], [], [], 0.2)
    if r:
        try:
            d = os.read(fd, 65536)
        except OSError:
            break
        if not d:
            break
        buf += d
        if not sent and b"]o): " in buf:
            time.sleep(0.3); os.write(fd, b"y\n"); sent = True
    elif os.waitpid(pid, os.WNOHANG)[0]:
        break
# Replay on a W-column virtual screen: wrap, newline, CR, cursor-up, clear-to-end.
lines, row, col, wrapped = [], 0, 0, False
def put(ch):
    global row, col, wrapped
    if col >= W:
        row, col, wrapped = row + 1, 0, True
    while len(lines) <= row:
        lines.append("")
    l = lines[row].ljust(col)
    lines[row] = l[:col] + ch + l[col + 1:]
    col += 1
for t in re.split(r"(\x1b\[[0-9;]*[A-Za-z]|\r\n|\r|\n)", buf.decode("utf-8", "replace")):
    if not t:
        continue
    if t in ("\n", "\r\n"):
        row, col = row + 1, 0
    elif t == "\r":
        col = 0
    elif t.startswith("\x1b["):
        m = re.match(r"\x1b\[(\d*)([A-Za-z])", t)
        if m and m.group(2) == "A":
            row = max(0, row - int(m.group(1) or 1))
        elif m and m.group(2) == "K":
            if row < len(lines):
                lines[row] = lines[row][:col]
        elif m and m.group(2) == "J":
            del lines[row + 1:]
            if row < len(lines):
                lines[row] = lines[row][:col]
    else:
        for ch in t:
            put(ch)
print("PROMPT_SEEN" if sent else "PROMPT_NOT_SEEN")
print("A_LINE_WRAPPED" if wrapped else "NO_LINE_WRAPPED")
for l in lines:
    if l.strip():
        print(l)
PY
    check "prompt showed ([y]es or [N]o) and was answered" contains "$TEMP_DIR/out.log" "PROMPT_SEEN"
    check "live list shows every step once"   [ "$(grep -c '✓ First' "$TEMP_DIR/out.log")" -eq 1 ]
    check "answered step completed once"      [ "$(grep -c '✓ Commit' "$TEMP_DIR/out.log")" -eq 1 ]
    check "live list finished all steps"      contains "$TEMP_DIR/out.log" "  ✓ Last"
    check "long finished line kept in full"   bash -c "tr -d '\\n' < '$TEMP_DIR/out.log' | grep -qF 'fairly long detail that does not fit'"
    check "prompt cleared after the answer"   not_contains "$TEMP_DIR/out.log" "]o): "
    check "step output kept off the screen"   not_contains "$TEMP_DIR/out.log" "stray-tty-write"
    echo ""
}

# A list taller than the terminal: the live view windows around the current step instead of
# redrawing past the top of the screen (which left copies of the first line behind).
test_steps_short_terminal() {
    log_info "step-progress helper (list taller than the terminal)"
    if ! command -v python3 >/dev/null 2>&1; then
        echo "    python3 not installed; skipping"; echo ""; return 0
    fi
    cat > "$TEMP_DIR/tall-steps.sh" <<LIVE
export CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null TERM=xterm-256color
unset LANG LC_ALL LC_CTYPE COLUMNS LINES
source "\$CHIEF_PATH/VERSION"; source "\$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
__chief_steps_begin "Tall" "First" "Two" "Three" "Four" "Five" "Six" "Merge" "Tag" "Nine" "Ten" "Eleven" "Twelve"
__chief_steps_start; __chief_steps_done "ok"
for i in 2 3 4 5 6; do __chief_steps_start; __chief_steps_skip "done before"; done
__chief_steps_start; __chief_steps_ask "Merge into main?" && __chief_steps_done "merged"
__chief_steps_start; __chief_steps_ask "Tag and release?" && __chief_steps_done "tagged"
for i in 9 10 11 12; do __chief_steps_start; __chief_steps_done; done
__chief_steps_end "Done"
LIVE
    python3 - "$BASH" "$TEMP_DIR/tall-steps.sh" > "$TEMP_DIR/out.log" 2>&1 <<'PY'
import fcntl, os, pty, re, select, struct, sys, termios, time
W, H = 55, 10
pid, fd = pty.fork()
if pid == 0:
    os.execv(sys.argv[1], [sys.argv[1], "--norc", "-i", sys.argv[2]])
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", H, W, 0, 0))
buf, t0, answered = b"", time.time(), 0
while time.time() - t0 < 30:
    r, _, _ = select.select([fd], [], [], 0.2)
    if r:
        try:
            d = os.read(fd, 65536)
        except OSError:
            break
        if not d:
            break
        buf += d
        if buf.count(b"]o): ") > answered:
            answered = buf.count(b"]o): "); time.sleep(0.3); os.write(fd, b"y\n")
    elif os.waitpid(pid, os.WNOHANG)[0]:
        break
# Virtual H-row screen with scrollback: the cursor can't go above the visible top.
lines, row, col, top = [], 0, 0, 0
def nl():
    global row, col, top
    row, col = row + 1, 0
    if row >= top + H:
        top = row - H + 1
def put(ch):
    global col
    if col >= W:
        nl()
    while len(lines) <= row:
        lines.append("")
    l = lines[row].ljust(col)
    lines[row] = l[:col] + ch + l[col + 1:]
    col += 1
for t in re.split(r"(\x1b\[[0-9;]*[A-Za-z]|\r\n|\r|\n)", buf.decode("utf-8", "replace")):
    if not t:
        continue
    if t in ("\n", "\r\n"):
        nl()
    elif t == "\r":
        col = 0
    elif t.startswith("\x1b["):
        m = re.match(r"\x1b\[(\d*)([A-Za-z])", t)
        if m and m.group(2) == "A":
            row = max(top, row - int(m.group(1) or 1))
        elif m and m.group(2) == "K":
            if row < len(lines):
                lines[row] = lines[row][:col]
        elif m and m.group(2) == "J":
            del lines[row + 1:]
            if row < len(lines):
                lines[row] = lines[row][:col]
    else:
        for ch in t:
            put(ch)
print("ANSWERED=%d" % answered)
for l in lines:
    if l.strip():
        print(l)
PY
    check "both questions answered"            contains "$TEMP_DIR/out.log" "ANSWERED=2"
    check "first line appears once"            [ "$(grep -c '✓ First (ok)' "$TEMP_DIR/out.log")" -eq 1 ]
    check "full list printed at the end"       [ "$(grep -cE '^  (✓|↷) ' "$TEMP_DIR/out.log")" -eq 12 ]
    check "no leftover window markers"         not_contains "$TEMP_DIR/out.log" "more step(s)"
    echo ""
}

# Typed at a real interactive prompt (like a user's terminal): starting a step's command
# must not make bash print job notices ("[1] 12345"), and exit codes must come through.
test_steps_no_job_notices() {
    log_info "step-progress helper (no job notices at an interactive prompt)"
    if ! command -v python3 >/dev/null 2>&1; then
        echo "    python3 not installed; skipping"; echo ""; return 0
    fi
    cat > "$TEMP_DIR/jobs-setup.sh" <<LIVE
export CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null TERM=xterm-256color
source "\$CHIEF_PATH/VERSION"; source "\$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
demo() {
  __chief_steps_begin "Demo" "One" "Two"
  __chief_steps_exec sleep 0.3 && __chief_steps_done "ok"
  __chief_steps_exec bash -c 'exit 7'; echo "RC=\$?"
  __chief_steps_end
}
LIVE
    python3 - "$BASH" "$TEMP_DIR/jobs-setup.sh" > "$TEMP_DIR/out.log" 2>&1 <<'PY'
import os, pty, select, sys, time
pid, fd = pty.fork()
if pid == 0:
    os.environ["PS1"] = "PROMPT$ "
    os.execv(sys.argv[1], [sys.argv[1], "--norc", "-i"])
def pump(t):
    out, end = b"", time.time() + t
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.1)
        if r:
            try:
                out += os.read(fd, 65536)
            except OSError:
                break
    return out
pump(1)
os.write(fd, ("source " + sys.argv[2] + "\n").encode()); pump(2)
os.write(fd, b"demo\n"); out = pump(5)
os.write(fd, b"exit\n"); pump(1)
sys.stdout.write(out.decode("utf-8", "replace"))
PY
    check "no job notices printed"            bash -c "! grep -qE '\[[0-9]+\] [0-9]+' '$TEMP_DIR/out.log'"
    check "step ran and finished"             contains "$TEMP_DIR/out.log" "One (ok)"
    check "exit code passed through"          contains "$TEMP_DIR/out.log" "RC=7"
    echo ""
}

# The one-command spinner (__chief_spin, wrapped by chief.etc_spinner).
test_spinner() {
    log_info "spinner (__chief_spin and chief.etc_spinner)"
    CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null "$BASH" -c '
        source "$CHIEF_PATH/VERSION"; source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
        source "$CHIEF_PATH/libs/core/plugins/etc_chief-plugin.sh" >/dev/null 2>&1
        __chief_spin "Working" "echo hello; echo oops >&2; exit 3" out; echo "rc=$? out=[$out]"
        __chief_spin "Quotes" "echo \"it'"'"'s fine\"" q; echo "q=[$q]"
        chief.etc_spinner "Wrapped" "echo wrapped; exit 4" w; echo "wrc=$? w=[$w]"
        chief.etc_spinner --legacy "Classic" "echo classic; exit 5" c; echo "lrc=$? c=[$c]"
    ' > "$TEMP_DIR/out.log" 2>&1
    check "exit code passed through"          contains "$TEMP_DIR/out.log" "rc=3"
    check "stdout and stderr captured"        bash -c "tr '\n' ' ' < '$TEMP_DIR/out.log' | grep -qF 'out=[hello oops]'"
    check "output with quotes kept"           contains "$TEMP_DIR/out.log" "q=[it's fine]"
    check "chief.etc_spinner wraps it"        contains "$TEMP_DIR/out.log" "wrc=4 w=[wrapped]"
    check "--legacy keeps output and code"    contains "$TEMP_DIR/out.log" "lrc=5 c=[classic]"

    if command -v python3 >/dev/null 2>&1; then
        cat > "$TEMP_DIR/spin-setup.sh" <<LIVE
export CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null TERM=xterm-256color
source "\$CHIEF_PATH/VERSION"; source "\$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
spindemo() { __chief_spin "Spinning a bit" "sleep 0.5; echo done-output" o; echo "AFTER=[\$o]"; }
classicdemo() { __chief_spin --legacy "Classic look" "sleep 3.2; echo classic-output" o; echo "CLASSIC=[\$o]"; }
LIVE
        python3 - "$BASH" "$TEMP_DIR/spin-setup.sh" > "$TEMP_DIR/out.log" 2>&1 <<'PY'
import os, pty, select, sys, time
pid, fd = pty.fork()
if pid == 0:
    os.environ["PS1"] = "PROMPT$ "
    os.execv(sys.argv[1], [sys.argv[1], "--norc", "-i"])
def pump(t):
    out, end = b"", time.time() + t
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.1)
        if r:
            try:
                out += os.read(fd, 65536)
            except OSError:
                break
    return out
pump(1)
os.write(fd, ("source " + sys.argv[2] + "\n").encode()); pump(2)
os.write(fd, b"spindemo\n"); out = pump(3)
os.write(fd, b"classicdemo\n"); out += pump(5)
os.write(fd, b"exit\n"); pump(1)
sys.stdout.write(out.decode("utf-8", "replace"))
PY
        check "spinner shows at a prompt"         contains "$TEMP_DIR/out.log" "Spinning a bit"
        check "no job notices from the spinner"   bash -c "! grep -qE '\[[0-9]+\] [0-9]+' '$TEMP_DIR/out.log'"
        check "output available after spinning"  contains "$TEMP_DIR/out.log" "AFTER=[done-output]"
        check "--legacy shows all four frames"    bash -c "for f in '[|]' '[/]' '[-]' '[\\]'; do grep -qF \"Classic look \$f\" '$TEMP_DIR/out.log' || exit 1; done"
        check "--legacy output after spinning"    contains "$TEMP_DIR/out.log" "CLASSIC=[classic-output]"
    fi
    echo ""
}

# Ctrl+C at an interactive prompt during a step run and during the spinner: the background
# command is stopped, temp files are removed, the command stops, and the shell's previous
# Ctrl+C handling is back (including a trap the user had set).
test_ctrl_c() {
    log_info "Ctrl+C during a step run and the spinner"
    if ! command -v python3 >/dev/null 2>&1; then
        echo "    python3 not installed; skipping"; echo ""; return 0
    fi
    if ((BASH_VERSINFO[0] < 4)); then
        echo "    interactive Chief needs Bash 4+; skipping under Bash ${BASH_VERSION}"; echo ""; return 0
    fi
    # Unique sleep lengths, so pgrep only sees this run's commands.
    local a_dur="31.$$1" b_dur="32.$$2"
    cat > "$TEMP_DIR/ctrlc-setup.sh" <<LIVE
export CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null TERM=xterm-256color TMPDIR="$TEMP_DIR/"
source "\$CHIEF_PATH/VERSION"; source "\$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
stepdemo() { __chief_steps_begin "Demo" "Long step" "Next"; __chief_steps_exec sleep $a_dur && __chief_steps_done; echo STEP_CONTINUED; __chief_steps_end; }
spindemo() { __chief_spin "Spinning" "sleep $b_dur; echo hi" o; echo SPIN_CONTINUED; }
LIVE
    python3 - "$BASH" "$TEMP_DIR/ctrlc-setup.sh" "$a_dur" "$b_dur" > "$TEMP_DIR/out.log" 2>&1 <<'PY'
import os, pty, select, sys, time
pid, fd = pty.fork()
if pid == 0:
    os.environ["PS1"] = "PROMPT$ "
    os.execv(sys.argv[1], [sys.argv[1], "--norc", "-i"])
def pump(t):
    out, end = b"", time.time() + t
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.1)
        if r:
            try:
                out += os.read(fd, 65536)
            except OSError:
                break
    return out
def say(s, t=1.0):
    os.write(fd, (s + "\n").encode()); return pump(t)
def start(s, token, t=10.0):
    # Type a command and wait until <token> is on screen (the step or spinner is running),
    # so Ctrl+C never arrives before it has started, even on a slow or busy machine.
    os.write(fd, (s + "\n").encode())
    out, end = b"", time.time() + t
    while time.time() < end and token.encode() not in out:
        out += pump(0.2)
    return out + pump(0.5)
pump(1); say("source " + sys.argv[2], 2)
out = start("stepdemo", "Long step"); os.write(fd, b"\x03"); out += pump(1.5)
out += say('echo "A_TRAP=[$(trap -p INT)] A_LOGS=$(ls "$TMPDIR"chief-steps.* 2>/dev/null | wc -l | tr -d \' \') A_SLEEPS=$(pgrep -f \'sleep ' + sys.argv[3] + '\' | wc -l | tr -d \' \')"')
out += start("spindemo", "Spinning"); os.write(fd, b"\x03"); out += pump(1.5)
out += say('echo "B_TRAP=[$(trap -p INT)] B_FILES=$(ls "$TMPDIR"chief-spin.* 2>/dev/null | wc -l | tr -d \' \') B_SLEEPS=$(pgrep -f \'sleep ' + sys.argv[4] + '\' | wc -l | tr -d \' \')"')
out += say("trap 'echo SENTINEL' INT", 0.5)
out += start("stepdemo", "Long step"); os.write(fd, b"\x03"); out += pump(2)
out += say('echo "C_TRAP=[$(trap -p INT)]"')
say("exit", 0.5)
sys.stdout.write(out.decode("utf-8", "replace"))
PY
    check "step run: marked interrupted"          contains "$TEMP_DIR/out.log" "Long step: interrupted"
    check "step run: command stopped"             contains "$TEMP_DIR/out.log" "A_SLEEPS=0"
    check "step run: log removed"                 contains "$TEMP_DIR/out.log" "A_LOGS=0"
    check "step run: Ctrl+C handling restored"    contains "$TEMP_DIR/out.log" "A_TRAP=[]"
    check "spinner: command stopped"              contains "$TEMP_DIR/out.log" "B_SLEEPS=0"
    check "spinner: temp files removed"           contains "$TEMP_DIR/out.log" "B_FILES=0"
    check "spinner: Ctrl+C handling restored"     contains "$TEMP_DIR/out.log" "B_TRAP=[]"
    check "interrupted spinner stops its caller"  not_contains "$TEMP_DIR/out.log" "SPIN_CONTINUED"
    check "user's own Ctrl+C trap restored"       contains "$TEMP_DIR/out.log" "C_TRAP=[trap -- 'echo SENTINEL' SIGINT]"
    pkill -f "sleep $a_dur" 2>/dev/null; pkill -f "sleep $b_dur" 2>/dev/null
    echo ""
}

# Ctrl+C in the spinner while the user has their own INT trap: __chief_spin returns 130 to its
# caller, the user's trap runs exactly once, and it is still set afterwards.
test_spin_ctrl_c_user_trap() {
    log_info "Ctrl+C in the spinner with a user INT trap"
    if ! command -v python3 >/dev/null 2>&1; then
        echo "    python3 not installed; skipping"; echo ""; return 0
    fi
    if ((BASH_VERSINFO[0] < 4)); then
        echo "    interactive Chief needs Bash 4+; skipping under Bash ${BASH_VERSION}"; echo ""; return 0
    fi
    local dur="33.$$3"
    cat > "$TEMP_DIR/spintrap-setup.sh" <<LIVE
export CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null TERM=xterm-256color TMPDIR="$TEMP_DIR/"
source "\$CHIEF_PATH/VERSION"; source "\$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
spintrap() { __chief_spin "Spinning" "sleep $dur; echo hi" o; echo "SPIN_RC=\$?"; }
LIVE
    python3 - "$BASH" "$TEMP_DIR/spintrap-setup.sh" "$dur" > "$TEMP_DIR/spintrap.log" 2>&1 <<'PY'
import os, pty, select, sys, time
pid, fd = pty.fork()
if pid == 0:
    os.environ["PS1"] = "PROMPT$ "
    os.execv(sys.argv[1], [sys.argv[1], "--norc", "-i"])
def pump(t):
    out, end = b"", time.time() + t
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.1)
        if r:
            try:
                out += os.read(fd, 65536)
            except OSError:
                break
    return out
def say(s, t=1.0):
    os.write(fd, (s + "\n").encode()); return pump(t)
def start(s, token, t=10.0):
    # Type a command and wait until <token> is on screen (the step or spinner is running),
    # so Ctrl+C never arrives before it has started, even on a slow or busy machine.
    os.write(fd, (s + "\n").encode())
    out, end = b"", time.time() + t
    while time.time() < end and token.encode() not in out:
        out += pump(0.2)
    return out + pump(0.5)
pump(1); say("source " + sys.argv[2], 2)
# The trap's text is split in the typed command so only the trap's own output matches.
out = say("trap 'echo USER''TRAP_RAN' INT", 0.5)
out += start("spintrap", "Spinning"); os.write(fd, b"\x03"); out += pump(2)
out += say('echo "T_TRAP=[$(trap -p INT)] T_FILES=$(ls "$TMPDIR"chief-spin.* 2>/dev/null | wc -l | tr -d \' \') T_SLEEPS=$(pgrep -f \'sleep ' + sys.argv[3] + '\' | wc -l | tr -d \' \')"')
say("exit", 0.5)
sys.stdout.write(out.decode("utf-8", "replace"))
PY
    check "spinner returns 130 to its caller"     contains "$TEMP_DIR/spintrap.log" "SPIN_RC=130"
    # Every "USERTRAP_RAN" minus the one in the trap -p output ("echo USERTRAP_RAN").
    check "user's trap ran exactly once"          [ $(( $(grep -o 'USERTRAP_RAN' "$TEMP_DIR/spintrap.log" | wc -l) - $(grep -o 'echo USERTRAP_RAN' "$TEMP_DIR/spintrap.log" | wc -l) )) -eq 1 ]
    check "user's trap still set afterwards"      contains "$TEMP_DIR/spintrap.log" "T_TRAP=[trap -- 'echo USERTRAP_RAN' SIGINT]"
    check "spinner command stopped"               contains "$TEMP_DIR/spintrap.log" "T_SLEEPS=0"
    check "spinner temp files removed"            contains "$TEMP_DIR/spintrap.log" "T_FILES=0"
    contains "$TEMP_DIR/spintrap.log" "SPIN_RC=130" || tr -d '\r' < "$TEMP_DIR/spintrap.log" | tail -15 | sed 's/^/    | /'
    pkill -f "sleep $dur" 2>/dev/null
    echo ""
}

test_gate() {
    log_info "dev-tools gate"
    local work="$TEMP_DIR/work" state
    gate() { # <switch> -> prints state and whether chief.release is defined
        CHIEF_PATH="$work" CHIEF_CONFIG=/dev/null CHIEF_CFG_VERBOSE=false "$BASH" -c '
            source "$CHIEF_PATH/VERSION"; source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
            CHIEF_CFG_DEV_TOOLS='"$1"'; __chief_load_dev_tools
            echo "$(__chief_dev_tools_state) $(type -t chief.release || echo none)"'
    }
    state="$(gate true)";  check "dev + switch on: active and loaded" [ "$state" == "active function" ]
    state="$(gate false)"; check "dev + switch off: not loaded"       [ "$state" == "off none" ]
    git -C "$work" checkout -q main
    state="$(gate true)";  check "main + switch on: never loaded"     [ "$state" == "branch none" ]
    git -C "$work" checkout -q dev
    check "release archives exclude libs/dev" grep -q '^libs/dev export-ignore' "$PROJECT_ROOT/.gitattributes"
    echo ""
}

test_next_validation() {
    log_info "--next validation"
    local before; before="$(git -C "$TEMP_DIR/work" rev-parse HEAD)"
    run_chief chief.release publish --yes
    check "missing --next fails"                [ $? -ne 0 ]
    check "missing --next lists candidates"     contains "$TEMP_DIR/out.log" "chief.release publish --next v9.8.1"
    run_chief chief.release publish --next v9.8.0 --yes
    check "--next equal to the release fails"   [ $? -ne 0 ]
    run_chief chief.release publish --next 9.9 --yes
    check "--next without v fails"              [ $? -ne 0 ]
    check "nothing committed by failed runs"    [ "$(git -C "$TEMP_DIR/work" rev-parse HEAD)" == "$before" ]
    check "no gh calls by failed runs"          [ ! -s "$TEMP_DIR/gh/calls.log" ]
    echo ""
}

test_dry_run_and_status() {
    log_info "dry run and status change nothing"
    local before; before="$(git -C "$TEMP_DIR/work" rev-parse HEAD) $(git -C "$TEMP_DIR/work" status --porcelain)"
    run_chief chief.release publish --next v9.8.1 --dry-run
    check "dry run exits 0"                       [ $? -eq 0 ] || show_out
    check "dry run marks steps as would"          contains "$TEMP_DIR/out.log" "○ Would: Merge into main"
    check "dry run says nothing changed"          contains "$TEMP_DIR/out.log" "Nothing was changed"
    check "publish leaves the tests to CI"        contains "$TEMP_DIR/out.log" "↷ Run the test suite (CI runs them on the pull request)"
    run_chief chief.release publish --next v9.8.1 --dry-run --run-tests
    check "--run-tests runs them here too"        contains "$TEMP_DIR/out.log" "○ Would: Run the test suite"
    run_chief chief.release publish --next v9.8.1 --dry-run --no-ci
    check "--no-ci runs them here"                contains "$TEMP_DIR/out.log" "○ Would: Run the test suite"
    run_chief chief.release prepare --next v9.8.1 --dry-run
    check "prepare runs them here"                contains "$TEMP_DIR/out.log" "○ Would: Run the test suite"
    run_chief chief.release status
    check "status exits 0"                        [ $? -eq 0 ] || show_out
    check "status shows pending steps"            contains "$TEMP_DIR/out.log" "· Run the test suite"
    check "status suggests the publish command"   contains "$TEMP_DIR/out.log" "chief.release publish --next v9.9.0"
    check "working tree unchanged"                [ "$(git -C "$TEMP_DIR/work" rev-parse HEAD) $(git -C "$TEMP_DIR/work" status --porcelain)" == "$before" ]
    check "no release created by dry run/status"  not_contains "$TEMP_DIR/gh/calls.log" "release create"
    echo ""
}

test_publish_with_resume() {
    log_info "publish: fails at merge, then resumes"
    touch "$TEMP_DIR/gh/fail_merge_once"
    run_chief chief.release publish --next v9.8.1 --yes
    check "first run stops at the merge"          [ $? -ne 0 ]
    check "failed step is shown"                  contains "$TEMP_DIR/out.log" "✗ Merge into main: merge failed"
    check "release commit already on remote dev"  [ "$(remote_version dev)" == "v9.8.0" ]
    check "main not released yet"                 [ "$(remote_version main)" != "v9.8.0" ]

    run_chief chief.release publish --next v9.8.1 --yes
    check "re-run completes"                      [ $? -eq 0 ] || show_out 40
    check "re-run skips finished steps"           contains "$TEMP_DIR/out.log" "↷ Commit \"Release v9.8.0\" and push dev"
    check "re-run reuses the open pull request"   contains "$TEMP_DIR/out.log" "↷ Open pull request dev → main (#1 already open)"
    check "main is on v9.8.0"                     [ "$(remote_version main)" == "v9.8.0" ]
    check "tag v9.8.0 pushed"                     bash -c "git -C '$TEMP_DIR/remote.git' rev-parse -q --verify refs/tags/v9.8.0 >/dev/null"
    check "GitHub release created"                [ -f "$TEMP_DIR/gh/release_v9.8.0" ]
    check "release notes renamed on main"         bash -c "git -C '$TEMP_DIR/remote.git' cat-file -e main:release-notes/v9.8.0.md"
    check "dev is on v9.8.1-dev"                  [ "$(remote_version dev)" == "v9.8.1-dev" ]
    check "next release notes created on dev"     bash -c "git -C '$TEMP_DIR/remote.git' cat-file -e dev:release-notes/v9.8.1-dev.md"
    check "dev badge shows next dev version"      bash -c "git -C '$TEMP_DIR/remote.git' show dev:README.md | grep -qF '/static/Dev%20Branch/v9.8.1-dev/'"
    check "stable badge shows the release"        bash -c "git -C '$TEMP_DIR/remote.git' show dev:README.md | grep -qF '/static/Download%20Release/v9.8.0/'"
    check "main's Dev badge shows --next"         bash -c "git -C '$TEMP_DIR/remote.git' show main:README.md | grep -qF '/static/Dev%20Branch/v9.8.1-dev/'"
    check "install commands intact on main"       bash -c "! git -C '$TEMP_DIR/remote.git' show main:README.md | grep -q 'bash -c \"[0-9]'"
    check "install commands intact on dev"        bash -c "! git -C '$TEMP_DIR/remote.git' show dev:README.md | grep -q 'bash -c \"[0-9]'"
    check "install section not duplicated on dev" [ "$(git -C "$TEMP_DIR/remote.git" show dev:README.md | grep -c 'bash -c "$(curl')" -eq "$(grep -c 'bash -c "$(curl' "$PROJECT_ROOT/README.md")" ]
    check "summary lists the release"             contains "$TEMP_DIR/out.log" "Released Chief v9.8.0"
    check "config not touched without --track"   not_contains "$TEMP_DIR/config.sh" 'CHIEF_CFG_UPDATE_BRANCH="dev"'
    echo ""
}

test_rerun_after_success() {
    log_info "re-run after success is a no-op"
    local before; before="$(git -C "$TEMP_DIR/remote.git" rev-parse dev main)"
    run_chief chief.release publish --yes
    check "re-run without --next exits 0"         [ $? -eq 0 ] || show_out
    check "only the checks ran; every other step skipped" [ "$(grep -c '  ✓ ' "$TEMP_DIR/out.log")" -eq 1 ] && contains "$TEMP_DIR/out.log" "  ✓ Checks"
    check "remote unchanged"                      [ "$(git -C "$TEMP_DIR/remote.git" rev-parse dev main)" == "$before" ]
    run_chief chief.release status
    check "status reports the cycle complete"     contains "$TEMP_DIR/out.log" "Release v9.8.0 is complete; dev is on v9.8.1-dev."
    echo ""
}

# A run that stopped after step 11 (next -dev bump) and before step 12 (its commit): answered
# "no", the push failed, or Ctrl+C. Status and the printed resume command must pick it up.
test_resume_after_next_dev_bump() {
    log_info "resume: stopped after starting v9.8.1-dev, before committing it"
    local work="$TEMP_DIR/work" merges_before releases_before
    # Undo the "Start" commit but keep its files; remote dev goes back to the release commit
    # (the merge-back of main is a fast-forward to main's merge, whose 2nd parent it is).
    git -C "$work" reset -q --soft HEAD~1 && git -C "$work" reset -q
    git -C "$TEMP_DIR/remote.git" update-ref refs/heads/dev "$(git -C "$work" rev-parse HEAD^2)"
    merges_before="$(gh_calls 'pr merge')"; releases_before="$(gh_calls 'release create')"

    run_chief chief.release status
    check "status exits 0"                         [ $? -eq 0 ] || show_out
    check "status: still the v9.8.0 release"      contains "$TEMP_DIR/out.log" "Chief release status: v9.8.0"
    check "status: the commit is pending"          contains "$TEMP_DIR/out.log" "· Commit and push dev"
    check "status: says how to finish"             contains "$TEMP_DIR/out.log" "finish starting v9.8.1-dev with:"
    check "status: bump files are not a problem"   not_contains "$TEMP_DIR/out.log" "Uncommitted changes"

    echo "draft" > "$work/docs/wip-draft.md"
    run_chief chief.release publish --next v9.8.1 --yes
    check "a stray change stops the Start commit"  [ $? -ne 0 ]
    check "it names the stray file"                contains "$TEMP_DIR/out.log" "docs/wip-draft.md"
    rm -f "$work/docs/wip-draft.md"

    run_chief chief.release publish --next v9.8.1 --yes
    check "printed resume command completes"       [ $? -eq 0 ] || show_out 30
    check "dev is on v9.8.1-dev"                   [ "$(remote_version dev)" == "v9.8.1-dev" ]
    check "Start commit pushed"                    [ "$(git -C "$TEMP_DIR/remote.git" log -1 --format=%s dev)" == "Start v9.8.1-dev development (after v9.8.0)" ]
    check "Start commit has only the bump's files" only_files dev VERSION README.md docs/index.md docs/getting-started.md release-notes/v9.8.1-dev.md \
        || echo "    files: $(remote_commit_files dev)"
    check "nothing merged or released again"       [ "$(gh_calls 'pr merge') $(gh_calls 'release create')" == "$merges_before $releases_before" ]
    run_chief chief.release status
    check "status reports the cycle complete"      contains "$TEMP_DIR/out.log" "Release v9.8.0 is complete; dev is on v9.8.1-dev."
    echo ""
}

# On a fresh scratch project: no CI checks, --no-ci, a merge whose gh call fails after
# merging, main moving on (a hotfix that also drops the release notes), then recovery.
test_ci_skip() {
    log_info "publish: skips the CI wait when dev's CI already passed (and only then)"
    setup
    touch "$TEMP_DIR/gh/dev_ci_passed" "$TEMP_DIR/gh/required_checks" "$TEMP_DIR/gh/fail_merge_once"
    run_chief chief.release publish --next v9.8.1 --yes
    check "main requires checks: it waits"         contains "$TEMP_DIR/out.log" "✓ Wait for CI (1 of 1 checks passed)"

    rm -f "$TEMP_DIR/gh/required_checks"; touch "$TEMP_DIR/gh/fail_merge_once"
    run_chief chief.release publish --next v9.8.1 --yes
    check "dev passed, version-only commit: skipped" contains "$TEMP_DIR/out.log" "↷ Wait for CI (not needed: dev's CI passed on"
    check "and it still merges after that"         contains "$TEMP_DIR/out.log" "✗ Merge into main"

    touch "$TEMP_DIR/gh/required_checks_ruleset" "$TEMP_DIR/gh/fail_merge_once"
    run_chief chief.release publish --next v9.8.1 --yes
    check "a ruleset requires checks: it waits"    contains "$TEMP_DIR/out.log" "✓ Wait for CI (1 of 1 checks passed)"
    rm -f "$TEMP_DIR/gh/required_checks_ruleset"

    touch "$TEMP_DIR/gh/fail_merge_once"
    run_chief chief.release publish --next v9.8.1 --yes --wait-ci
    check "--wait-ci always waits"                 contains "$TEMP_DIR/out.log" "✓ Wait for CI (1 of 1 checks passed)"

    rm -f "$TEMP_DIR/gh/dev_ci_passed"; touch "$TEMP_DIR/gh/fail_merge_once"
    run_chief chief.release publish --next v9.8.1 --yes
    check "dev's CI not passed: it waits"          contains "$TEMP_DIR/out.log" "✓ Wait for CI (1 of 1 checks passed)"

    touch "$TEMP_DIR/gh/dev_ci_passed" "$TEMP_DIR/gh/fail_merge_once"
    remote_commit main "Hotfix on main" "echo fix > hotfix.txt && git add hotfix.txt"
    run_chief chief.release publish --next v9.8.1 --yes
    check "main has a commit dev lacks: it waits"  contains "$TEMP_DIR/out.log" "✓ Wait for CI (1 of 1 checks passed)"
    rm -f "$TEMP_DIR/gh/fail_merge_once" "$TEMP_DIR/gh/dev_ci_passed"
    echo ""
}

test_recovery() {
    log_info "recovery: no CI checks, merge reported failed, main moved on, notes missing"
    setup
    local work="$TEMP_DIR/work" merge_sha
    touch "$TEMP_DIR/gh/no_checks"
    CHIEF_RELEASE_CI_TIMEOUT=2 run_chief chief.release publish --next v9.8.1 --yes
    check "no checks reported: the release stops"  [ $? -ne 0 ]
    check "it says no checks were reported"        contains "$TEMP_DIR/out.log" "✗ Wait for CI: no checks reported after"
    check "it offers --no-ci"                      contains "$TEMP_DIR/out.log" "add --no-ci"
    check "nothing merged without CI"              [ "$(remote_version main)" != "v9.8.0" ]

    touch "$TEMP_DIR/gh/merge_then_fail_once"
    local rc
    run_chief chief.release publish --next v9.8.1 --yes --no-ci; rc=$?
    check "--no-ci skips CI"                       contains "$TEMP_DIR/out.log" "↷ Wait for CI (skipped (--no-ci))"
    check "merge pinned to the tested commit"      contains "$TEMP_DIR/gh/calls.log" "--match-head-commit $(git -C "$work" rev-parse HEAD)"
    check "gh error after the merge stops the run" [ "$rc" -ne 0 ]
    check "main is on v9.8.0"                      [ "$(remote_version main)" == "v9.8.0" ]
    merge_sha="$(git -C "$TEMP_DIR/remote.git" rev-parse main)"

    remote_commit main "Hotfix" 'echo fix > hotfix.txt; git rm -q release-notes/v9.8.0.md'
    run_chief chief.release publish --next v9.8.1 --yes
    check "missing notes on main stop the release" [ $? -ne 0 ]
    check "it says the notes are missing"          contains "$TEMP_DIR/out.log" "release-notes/v9.8.0.md is missing or empty on main"
    check "no GitHub release with empty notes"     [ ! -f "$TEMP_DIR/gh/release_v9.8.0" ]
    check "tag is on the release merge, not the hotfix" [ "$(git -C "$TEMP_DIR/remote.git" rev-parse 'v9.8.0^{}')" == "$merge_sha" ]

    remote_commit main "Restore release notes" "git show $merge_sha:release-notes/v9.8.0.md > release-notes/v9.8.0.md"
    run_chief chief.release publish --next v9.8.1 --yes
    check "re-run completes"                       [ $? -eq 0 ] || show_out 30
    check "GitHub release created with the notes"  contains "$TEMP_DIR/gh/notes_v9.8.0" "test release"
    check "tag still on the release merge"         [ "$(git -C "$TEMP_DIR/remote.git" rev-parse 'v9.8.0^{}')" == "$merge_sha" ]
    check "dev has the hotfix"                     bash -c "git -C '$TEMP_DIR/remote.git' cat-file -e dev:hotfix.txt"
    check "dev is on v9.8.1-dev"                   [ "$(remote_version dev)" == "v9.8.1-dev" ]

    # The new cycle's version is already tagged (e.g. a bad retarget): refuse, don't "release".
    echo "- some work" >> "$work/release-notes/v9.8.1-dev.md"
    git -C "$work" commit -qam "work on v9.8.1" && git -C "$work" push -q origin dev
    git -C "$TEMP_DIR/remote.git" tag v9.8.1 main
    local prs_before; prs_before="$(gh_calls 'pr create')"
    run_chief chief.release publish --next v9.8.2 --yes
    check "an already-tagged cycle is refused"     [ $? -ne 0 ]
    check "it says the version is tagged"          contains "$TEMP_DIR/out.log" "v9.8.1 is already tagged"
    check "no pull request opened"                 [ "$(gh_calls 'pr create')" == "$prs_before" ]
    check "not reported as released"               not_contains "$TEMP_DIR/out.log" "Released Chief"
    git -C "$TEMP_DIR/remote.git" tag -d v9.8.1 >/dev/null
    echo ""
}

test_tidy_notes() {
    log_info "release notes tidying"
    local out
    out="$(CHIEF_PATH="$PROJECT_ROOT" "$BASH" -c 'source "$CHIEF_PATH/libs/dev/plugins/release_chief-plugin.sh"; __chief_release_tidy_notes' <<'NOTES'
# Chief v9.8.0 Release Notes

<!-- One or two sentences. -->


Intro line.

## Added
<!-- New features. --> See the list below.
- added entry

## Changed
<!-- Changes to existing behavior. -->

## Fixed
- fixed entry

```bash
## not a section
a


b
```

## Removed
### Only a heading

## Security
<!-- a comment
     over two lines -->
- security entry <!-- inline --> kept

---

**Full details**: see release-notes.
NOTES
)"
    check "text after an inline comment kept"     is '"$out" == *"See the list below."*'
    check "entries after it kept"                 is '"$out" == *"- added entry"* && "$out" == *"- fixed entry"*'
    check "no comments left"                      is '"$out" != *"<!--"* && "$out" != *"-->"* && "$out" != *"over two lines"*'
    check "empty section dropped"                 is '"$out" != *"## Changed"*'
    check "heading-only section dropped"          is '"$out" != *"## Removed"* && "$out" != *"Only a heading"*'
    check "## inside a code fence kept as code"   is '"$out" == *$'\''```bash\n## not a section\na\n\n\nb\n```'\''*'
    check "section after a multi-line comment"    is '"$out" == *"## Security"*"- security entry  kept"*'
    check "blank lines squeezed outside fences"   is '"$out" != *$'\''\n\n\n'\''"Intro line."*'
    check "text after --- kept"                   is '"$out" == *"**Full details**: see release-notes."*'
    echo ""
}

test_retarget_hint() {
    log_info "chief.release retarget: switch the cycle from v9.8.1 to v9.9.0, then release it"
    local work="$TEMP_DIR/work"
    # Some work on the cycle, including release notes we must not lose
    echo "- retarget marker note" >> "$work/release-notes/v9.8.1-dev.md"
    git -C "$work" commit -qam "work in progress" && git -C "$work" push -q origin dev

    run_chief chief.release status
    check "status shows the retarget hint"        contains "$TEMP_DIR/out.log" "Change the version this cycle releases (e.g. v9.8.1 → v9.9.0)"
    check "hint names the command"                contains "$TEMP_DIR/out.log" "chief.release retarget v9.9.0"
    run_chief chief.release retarget v9.8.0 --yes
    check "retarget refuses a version not newer than main" [ $? -ne 0 ]
    run_chief chief.release retarget v9.9.0 --dry-run
    check "retarget --dry-run succeeds"           [ $? -eq 0 ]
    check "dry run changes nothing"               is '-f "$work/release-notes/v9.8.1-dev.md" && "$(remote_version dev)" == "v9.8.1-dev"'
    run_chief chief.release retarget v9.9.0
    check "retarget without --yes (no terminal) stops" [ $? -ne 0 ]
    check "and changes nothing"                   [ -f "$work/release-notes/v9.8.1-dev.md" ]
    echo "- uncommitted" >> "$work/release-notes/v9.8.1-dev.md"
    run_chief chief.release retarget v9.9.0 --yes
    check "uncommitted notes stop the retarget"   [ $? -ne 0 ]
    git -C "$work" checkout -q -- release-notes/v9.8.1-dev.md
    echo "draft" > "$work/docs/wip-draft.md"
    run_chief chief.release retarget v9.9.0 --yes
    check "retarget ran cleanly"                  [ $? -eq 0 ]
    check "a stray file is not committed"         bash -c "! git -C '$TEMP_DIR/remote.git' show dev:docs/wip-draft.md >/dev/null 2>&1"
    rm -f "$work/docs/wip-draft.md"
    check "dev is now v9.9.0-dev"                 [ "$(remote_version dev)" == "v9.9.0-dev" ]
    check "notes renamed with content kept"       bash -c "git -C '$TEMP_DIR/remote.git' show dev:release-notes/v9.9.0-dev.md | grep -qF 'retarget marker note'"
    check "dev badge retargeted"                  bash -c "git -C '$TEMP_DIR/remote.git' show dev:README.md | grep -qF '/static/Dev%20Branch/v9.9.0-dev/'"
    check "stable badge untouched"                bash -c "git -C '$TEMP_DIR/remote.git' show dev:README.md | grep -qF '/static/Download%20Release/v9.8.0/'"

    # Without --yes (no terminal to ask) prepare stops at the commit, leaving the bump uncommitted.
    run_chief chief.release prepare --next v9.9.1
    check "prepare without --yes stops at the commit" [ $? -ne 0 ]
    check "bump left uncommitted"                 [ "$(grep -o 'CHIEF_VERSION="[^"]*"' "$work/VERSION" | cut -d'"' -f2)" == "v9.9.0" ]
    echo "draft" > "$work/docs/wip-draft.md"
    run_chief chief.release prepare --next v9.9.1 --yes
    check "a stray change stops the release commit" [ $? -ne 0 ]
    check "it names the stray file"               contains "$TEMP_DIR/out.log" "docs/wip-draft.md"
    rm -f "$work/docs/wip-draft.md"
    # Backups kept by the bump's --backup (<file>.backup.<epoch>) are not stray changes; they
    # stay untracked through the rest of this release (prepared phase included).
    echo old > "$work/VERSION.backup.1700000000"; echo old > "$work/docs/index.md.backup.1700000001"
    run_chief chief.release prepare --next v9.9.1 --yes
    check "prepare commits once it is gone"       [ $? -eq 0 ] || show_out
    check "--backup files don't block the release" not_contains "$TEMP_DIR/out.log" "outside the version bump"
    check "release commit has only the bump's files" only_files dev VERSION README.md docs/index.md docs/getting-started.md release-notes/v9.9.0.md release-notes/v9.9.0-dev.md \
        || echo "    files: $(remote_commit_files dev)"

    # main requires a review (like a solo maintainer's repo): stop with a hint, then --admin
    touch "$TEMP_DIR/gh/require_review"
    run_chief chief.release publish --next v9.9.1 --yes
    check "review-required merge stops"           [ $? -ne 0 ]
    check "it explains the review rule"           contains "$TEMP_DIR/out.log" "✗ Merge into main: needs an approving review"
    check "it suggests --admin"                   contains "$TEMP_DIR/out.log" "chief.release publish --next v9.9.1 --admin"
    check "nothing merged without --admin"        [ "$(remote_version main)" == "v9.8.0" ]

    # Someone pushes to dev while CI runs: the merge is pinned to what was tested, so it stops.
    touch "$TEMP_DIR/gh/push_dev_during_ci"
    run_chief chief.release publish --next v9.9.1 --yes --admin
    check "a push to dev during CI stops the merge" [ $? -ne 0 ]
    check "it says dev changed"                   contains "$TEMP_DIR/out.log" "✗ Merge into main: dev changed after it was tested"
    check "nothing merged"                        [ "$(remote_version main)" == "v9.8.0" ]
    git -C "$work" pull -q --ff-only origin dev

    run_chief chief.release publish --next v9.9.1 --yes --admin
    check "publish after retarget completes"      [ $? -eq 0 ] || show_out 30
    check "merge used admin rights"               contains "$TEMP_DIR/gh/calls.log" "pr merge 1 --repo test/chief --merge --admin"
    check "merge step says admin bypass"          contains "$TEMP_DIR/out.log" "(admin bypass)"
    check "main released as v9.9.0"               [ "$(remote_version main)" == "v9.9.0" ]
    check "release notes kept the cycle's notes"  bash -c "git -C '$TEMP_DIR/remote.git' show main:release-notes/v9.9.0.md | grep -qF 'retarget marker note'"
    check "GitHub release v9.9.0 created"         [ -f "$TEMP_DIR/gh/release_v9.9.0" ]
    check "dev moved on to v9.9.1-dev"            [ "$(remote_version dev)" == "v9.9.1-dev" ]
    check "--backup files stayed untracked"        [ "$(git -C "$work" status --porcelain -- VERSION.backup.1700000000 docs/index.md.backup.1700000001 | cut -c1-2 | sort -u)" == "??" ]
    check "--backup files never committed"         bash -c "! git -C '$TEMP_DIR/remote.git' log --all --name-only --format= | grep -q '\.backup\.'"
    rm -f "$work/VERSION.backup.1700000000" "$work/docs/index.md.backup.1700000001"
    check "the late change was released after pulling" bash -c "git -C '$TEMP_DIR/remote.git' cat-file -e v9.9.0:late-change.txt"
    echo ""
}

main() {
    echo -e "${CYAN}========================================${NC}"
    echo -e "${CYAN}        RELEASE TOOLING TESTS${NC}"
    echo -e "${CYAN}========================================${NC}"
    echo ""
    if ! command -v git >/dev/null 2>&1; then
        echo "git not installed; skipping"; return 0
    fi
    setup
    test_steps_helper
    test_steps_live_redraw
    test_steps_short_terminal
    test_steps_no_job_notices
    test_spinner
    test_ctrl_c
    test_spin_ctrl_c_user_trap
    test_gate
    test_next_validation
    test_dry_run_and_status
    test_publish_with_resume
    test_rerun_after_success
    test_resume_after_next_dev_bump
    test_retarget_hint
    test_ci_skip
    test_recovery
    test_tidy_notes

    echo -e "${CYAN}========================================${NC}"
    echo -e "${BLUE}Total Tests:${NC} $TOTAL_TESTS"
    echo -e "${GREEN}Passed:${NC} $PASSED_TESTS"
    [[ $FAILED_TESTS -gt 0 ]] && echo -e "${RED}Failed:${NC} $FAILED_TESTS"
    echo ""
    if [[ $FAILED_TESTS -eq 0 ]]; then
        echo -e "${GREEN}🎉 ALL RELEASE TOOLING TESTS PASSED!${NC}"; return 0
    else
        echo -e "${RED}❌ $FAILED_TESTS RELEASE TOOLING TEST(S) FAILED${NC}"; return 1
    fi
}

case "${1:-}" in
    -h|--help) echo "Usage: $0   Runs the dev-only release tooling end to end on a scratch copy."; exit 0 ;;
esac
main
