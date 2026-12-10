#!/usr/bin/env bash
# Copyright (C) 2025 Randy E. Oyarzabal <github@randyoyarzabal.com>
########################################################################
# Chief Test Suite - Main Test Runner
# 
# This script runs the complete test suite for the Chief project.
# It can be run locally or in GitHub Actions CI/CD pipeline.
########################################################################

set -e

# Chief needs Bash 4+, and every suite (and the shells the suites start) runs the first "bash" on
# PATH. On macOS that is /bin/bash 3.2 unless Homebrew's comes first, and then most suites fail
# for that reason alone. So run on Bash 4+ (re-exec under Homebrew's when started by an older
# one), and put this Bash first on PATH so everything below uses it too.
if (( BASH_VERSINFO[0] < 4 )); then
    for __chief_bash in /opt/homebrew/bin/bash /usr/local/bin/bash; do
        if [[ -x $__chief_bash ]] && "$__chief_bash" -c '(( BASH_VERSINFO[0] >= 4 ))'; then
            exec "$__chief_bash" "$0" "$@"
        fi
    done
    echo "Error: the Chief tests need Bash 4 or newer (this is Bash ${BASH_VERSION}). On macOS: brew install bash" >&2
    exit 1
fi
export PATH="$(dirname "$BASH"):$PATH"
# No test writes to your shell history: shells the suites start (some interactive) inherit this.
export HISTFILE=/dev/null

# Many tests check for "no terminal" by opening /dev/tty. Started from a real terminal, that
# works, so code under test asks its question there and waits forever. Run the suites in a new
# session with no terminal (setsid, or python3's os.setsid on macOS), with output through a
# pipe. Ctrl+C still stops them: this wrapper stays in the foreground and passes it on.
if [[ -z ${CHIEF_TESTS_DETACHED:-} ]] && { : </dev/tty; } 2>/dev/null; then
    export CHIEF_TESTS_DETACHED=1
    # A script's "&" starts the command with Ctrl+C ignored, and a shell that starts that way
    # can't trap it (tests do). python3 puts Ctrl+C back to normal before starting the suites;
    # with only setsid, job control does it (setsid then forks: the suites are its child).
    __chief_mode="${CHIEF_TESTS_DETACH_MODE:-}"   # python or setsid; set it to try one
    if [[ -n $__chief_mode ]]; then
        :
    elif command -v python3 >/dev/null 2>&1; then
        __chief_mode=python
    elif command -v setsid >/dev/null 2>&1; then
        __chief_mode=setsid
    fi
    if [[ -n $__chief_mode ]]; then
        # Output through a pipe too, as in CI: some tests take their interactive path when
        # output is a terminal.
        exec 3> >(cat)
        __chief_cat=$!
        if [[ $__chief_mode == python ]]; then
            python3 -c 'import os, signal, sys
os.setsid()
for s in (signal.SIGINT, signal.SIGQUIT): signal.signal(s, signal.SIG_DFL)
os.execvp(sys.argv[1], sys.argv[1:])' "$BASH" "$0" "$@" </dev/null >&3 2>&3 &
        else
            set -m
            setsid -w "$BASH" "$0" "$@" </dev/null >&3 2>&3 &
            set +m
        fi
        __chief_pid=$!
        exec 3>&-
        # Stop the whole new session: python's process is its leader; setsid's child is.
        # The child first: once setsid is gone, its child no longer shows up as its child.
        __chief_stop() {
            local c
            # (|| true: set -e is on, and a child that leads no group of its own makes kill fail.)
            for c in $(pgrep -P "$__chief_pid" 2>/dev/null || true); do kill -TERM -- "-$c" 2>/dev/null || true; done
            kill -TERM -- "-$__chief_pid" 2>/dev/null || true
        }
        __chief_sig=""
        trap '__chief_sig=130; __chief_stop' INT
        trap '__chief_sig=143; __chief_stop' TERM HUP
        while :; do
            wait "$__chief_pid" && __chief_rc=0 || __chief_rc=$?
            kill -0 "$__chief_pid" 2>/dev/null || break
        done
        wait "$__chief_cat" 2>/dev/null || true
        exit "${__chief_sig:-$__chief_rc}"
    fi
fi

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Test configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TEST_DIR="$SCRIPT_DIR"
TEMP_DIR="${TMPDIR:-/tmp}/chief-tests-$$"

# Test counters - ensure they're properly initialized
declare -i TOTAL_TESTS=0
declare -i PASSED_TESTS=0
declare -i FAILED_TESTS=0

# Cleanup function
cleanup() {
    if [[ -d "$TEMP_DIR" ]]; then
        rm -rf "$TEMP_DIR"
    fi
}
trap cleanup EXIT

# Logging functions
log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[PASS]${NC} $1"
    PASSED_TESTS=$((PASSED_TESTS + 1))
}

log_error() {
    echo -e "${RED}[FAIL]${NC} $1"
    FAILED_TESTS=$((FAILED_TESTS + 1))
}

log_warning() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

# Test runner function
run_test() {
    local test_name="$1"
    local test_command="$2"
    
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    log_info "Running: $test_name"
    
    if eval "$test_command" 2>/dev/null; then
        log_success "$test_name"
        return 0
    else
        log_error "$test_name"
        return 1
    fi
}

# Print banner
print_banner() {
    echo -e "${CYAN}========================================${NC}"
    echo -e "${CYAN}         CHIEF TEST SUITE${NC}"
    echo -e "${CYAN}========================================${NC}"
    echo ""
    echo -e "${BLUE}Project Root:${NC} $PROJECT_ROOT"
    echo -e "${BLUE}Test Directory:${NC} $TEST_DIR"
    echo -e "${BLUE}Temp Directory:${NC} $TEMP_DIR"
    echo ""
}

# Print summary
print_summary() {
    echo ""
    echo -e "${CYAN}========================================${NC}"
    echo -e "${CYAN}           TEST SUMMARY${NC}"
    echo -e "${CYAN}========================================${NC}"
    echo -e "${BLUE}Test Suites Run:${NC} $TOTAL_TESTS"
    echo -e "${GREEN}Suites Passed:${NC} $PASSED_TESTS"
    if [[ $FAILED_TESTS -gt 0 ]]; then
        echo -e "${RED}Suites Failed:${NC} $FAILED_TESTS"
    fi
    echo ""
    echo -e "${YELLOW}Note:${NC} Individual test counts are shown in each suite's detailed summary above"
    echo ""
    
    if [[ $FAILED_TESTS -eq 0 ]]; then
        echo -e "${GREEN}🎉 ALL TEST SUITES PASSED!${NC}"
        return 0
    else
        echo -e "${RED}❌ $FAILED_TESTS TEST SUITE(S) FAILED${NC}"
        return 1
    fi
}

# Main execution
main() {
    print_banner
    
    # Create temp directory
    mkdir -p "$TEMP_DIR"
    
    # ShellCheck is optional locally (syntax-tests skips it when absent); CI installs it
    if command -v shellcheck >/dev/null 2>&1; then
        log_info "shellcheck found: static analysis enabled"
    else
        log_warning "shellcheck not installed: static analysis will be skipped (CI runs it)"
    fi
    echo ""
    
    # Run test suites
    log_info "Starting test execution..."
    echo ""
    
    local suite_failures=0
    
    # 1. Syntax Tests
    if [[ -f "$TEST_DIR/syntax-tests.sh" ]]; then
        log_info "Running syntax validation tests..."
        TOTAL_TESTS=$((TOTAL_TESTS + 1))
        if "$TEST_DIR/syntax-tests.sh"; then
            log_success "Syntax validation tests"
        else
            log_error "Syntax validation tests"
            suite_failures=$((suite_failures + 1))
        fi
        echo ""
    fi
    
    # 2. Source/Loading Tests
    if [[ -f "$TEST_DIR/source-tests.sh" ]]; then
        log_info "Running source/loading tests..."
        TOTAL_TESTS=$((TOTAL_TESTS + 1))
        if "$TEST_DIR/source-tests.sh"; then
            log_success "Source/loading tests"
        else
            log_error "Source/loading tests"
            suite_failures=$((suite_failures + 1))
        fi
        echo ""
    fi
    
    # 3. Plugin Tests
    if [[ -f "$TEST_DIR/plugin-tests.sh" ]]; then
        log_info "Running plugin-specific tests..."
        TOTAL_TESTS=$((TOTAL_TESTS + 1))
        if "$TEST_DIR/plugin-tests.sh"; then
            log_success "Plugin-specific tests"
        else
            log_error "Plugin-specific tests"
            suite_failures=$((suite_failures + 1))
        fi
        echo ""
    fi
    
    # 3b. Shareable user-plugin archives
    if [[ -f "$TEST_DIR/plugin-pack-tests.sh" ]]; then
        log_info "Running plugin pack/install tests..."
        TOTAL_TESTS=$((TOTAL_TESTS + 1))
        if "$TEST_DIR/plugin-pack-tests.sh"; then
            log_success "Plugin pack/install tests"
        else
            log_error "Plugin pack/install tests"
            suite_failures=$((suite_failures + 1))
        fi
        echo ""
    fi

    # 4. Integration Tests
    if [[ -f "$TEST_DIR/integration-tests.sh" ]]; then
        log_info "Running integration tests..."
        TOTAL_TESTS=$((TOTAL_TESTS + 1))
        if "$TEST_DIR/integration-tests.sh"; then
            log_success "Integration tests"
        else
            log_error "Integration tests"
            suite_failures=$((suite_failures + 1))
        fi
        echo ""
    fi

    # 5. Version Bump Tests
    if [[ -f "$TEST_DIR/bump-tests.sh" ]]; then
        log_info "Running version bump tests..."
        TOTAL_TESTS=$((TOTAL_TESTS + 1))
        if "$TEST_DIR/bump-tests.sh"; then
            log_success "Version bump tests"
        else
            log_error "Version bump tests"
            suite_failures=$((suite_failures + 1))
        fi
        echo ""
    fi
    
    # 5b. Release tooling tests (dev-only plugin, fake GitHub)
    if [[ -f "$TEST_DIR/release-tests.sh" ]]; then
        log_info "Running release tooling tests..."
        TOTAL_TESTS=$((TOTAL_TESTS + 1))
        if "$TEST_DIR/release-tests.sh"; then
            log_success "Release tooling tests"
        else
            log_error "Release tooling tests"
            suite_failures=$((suite_failures + 1))
        fi
        echo ""
    fi

    # 5c. Config defaults and upgrade behavior
    if [[ -f "$TEST_DIR/config-defaults-tests.sh" ]]; then
        log_info "Running config defaults tests..."
        TOTAL_TESTS=$((TOTAL_TESTS + 1))
        if "$TEST_DIR/config-defaults-tests.sh"; then
            log_success "Config defaults tests"
        else
            log_error "Config defaults tests"
            suite_failures=$((suite_failures + 1))
        fi
        echo ""
    fi

    # 6. Bash version warning tests
    if [[ -f "$TEST_DIR/bash-version-tests.sh" ]]; then
        log_info "Running bash version warning tests..."
        TOTAL_TESTS=$((TOTAL_TESTS + 1))
        if "$TEST_DIR/bash-version-tests.sh"; then
            log_success "Bash version warning tests"
        else
            log_error "Bash version warning tests"
            suite_failures=$((suite_failures + 1))
        fi
        echo ""
    fi

    # 8. Team mode and onboarding (shared repo, layers, chief.plugin repo, install.sh --repo)
    if [[ -f "$TEST_DIR/team-tests.sh" ]]; then
        log_info "Running team mode tests..."
        TOTAL_TESTS=$((TOTAL_TESTS + 1))
        if "$TEST_DIR/team-tests.sh"; then
            log_success "Team mode tests"
        else
            log_error "Team mode tests"
            suite_failures=$((suite_failures + 1))
        fi
        echo ""
    fi

    # 7. Secrets plugin tests (re-key; each backend skipped when its tool is missing)
    if [[ -f "$TEST_DIR/secrets-tests.sh" ]]; then
        log_info "Running secrets plugin tests..."
        TOTAL_TESTS=$((TOTAL_TESTS + 1))
        if "$TEST_DIR/secrets-tests.sh"; then
            log_success "Secrets plugin tests"
        else
            log_error "Secrets plugin tests"
            suite_failures=$((suite_failures + 1))
        fi
        echo ""
    fi

    # 8. k8s plugin tests (stub kubectl/oc; no cluster needed)
    if [[ -f "$TEST_DIR/k8s-plugin-tests.sh" ]]; then
        log_info "Running k8s plugin tests..."
        TOTAL_TESTS=$((TOTAL_TESTS + 1))
        if bash "$TEST_DIR/k8s-plugin-tests.sh"; then
            log_success "k8s plugin tests"
        else
            log_error "k8s plugin tests"
            suite_failures=$((suite_failures + 1))
        fi
        echo ""
    fi

    # Print final summary
    print_summary
}

# Help function
show_help() {
    echo "Chief Test Suite - Main Test Runner"
    echo ""
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Options:"
    echo "  -h, --help    Show this help message"
    echo "  -v, --verbose Enable verbose output"
    echo ""
    echo "Environment Variables:"
    echo "  CHIEF_TEST_VERBOSE  Enable verbose output (same as -v)"
    echo ""
    echo "This script runs the complete test suite for the Chief project."
    echo "Individual test scripts can also be run separately:"
    echo "  ./tests/syntax-tests.sh     - Bash syntax validation"
    echo "  ./tests/source-tests.sh     - Script loading validation"
    echo "  ./tests/plugin-tests.sh     - Plugin-specific tests"
    echo "  ./tests/plugin-pack-tests.sh - pack and install a shareable user plugin"
    echo "  ./tests/integration-tests.sh - End-to-end functionality"
    echo "  ./tests/bump-tests.sh       - version bump (release/next-dev) on a scratch copy"
    echo "  ./tests/release-tests.sh    - dev-only release tooling end to end (fake GitHub)"
    echo "  ./tests/config-defaults-tests.sh - plugin defaults and SSH auto-load (incl. upgrades)"
    echo "  ./tests/bash-version-tests.sh - Bash < 4 start-up warning"
    echo "  ./tests/secrets-tests.sh    - secrets re-key (GPG and Ansible Vault)"
    echo "  ./tests/team-tests.sh       - team mode: shared repo layers, chief.plugin repo, install.sh --repo"
    echo "  ./tests/k8s-plugin-tests.sh - k8s plugin: kubectl/oc choice, OpenShift-only gating (stub CLIs)"
}

# Parse command line arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            exit 0
            ;;
        -v|--verbose)
            export CHIEF_TEST_VERBOSE=1
            shift
            ;;
        *)
            echo "Unknown option: $1"
            echo "Use --help for usage information"
            exit 1
            ;;
    esac
done

# Run main function
main "$@"
