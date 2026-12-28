#!/usr/bin/env bash
# Copyright (C) 2025 Randy E. Oyarzabal <github@randyoyarzabal.com>
########################################################################
# Chief Test Suite - Integration Tests
# 
# This script tests end-to-end functionality and integration scenarios.
########################################################################

set -e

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
TEMP_DIR="${TMPDIR:-/tmp}/chief-integration-tests-$$"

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

# Test installation script dry run
test_install_script() {
    local install_script="$PROJECT_ROOT/tools/install.sh"
    
    if [[ ! -f "$install_script" ]]; then
        log_warning "Install script not found, skipping test"
        return 0
    fi
    
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    
    if [[ ${CHIEF_TEST_VERBOSE:-0} -eq 1 ]]; then
        log_info "Testing install script help"
    fi
    
    # Test that install script shows help without errors
    if "$install_script" --help >/dev/null 2>&1; then
        log_success "Install script help OK"
        return 0
    else
        log_error "Install script help FAILED"
        return 1
    fi
}

# Test uninstall script if it exists
test_uninstall_script() {
    local uninstall_script="$PROJECT_ROOT/tools/uninstall.sh"
    
    if [[ ! -f "$uninstall_script" ]]; then
        log_warning "Uninstall script not found, skipping test"
        return 0
    fi
    
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    
    if [[ ${CHIEF_TEST_VERBOSE:-0} -eq 1 ]]; then
        log_info "Testing uninstall script help"
    fi
    
    # Test that uninstall script shows help without errors
    if "$uninstall_script" --help >/dev/null 2>&1; then
        log_success "Uninstall script help OK"
        return 0
    else
        log_error "Uninstall script help FAILED"
        return 1
    fi
}

# Install into a throwaway home, then check which shells load Chief and that uninstall cleans up.
test_shell_startup_files() {
    local home="$TEMP_DIR/startup-home" bash_bin="${BASH:-bash}" ok=true n mode
    TOTAL_TESTS=$((TOTAL_TESTS + 1))

    mkdir -p "$home"
    # The usual ~/.bash_profile sources ~/.bashrc: Chief must still load only once there.
    printf '[ -f ~/.bashrc ] && . ~/.bashrc\n' > "$home/.bash_profile"
    printf 'export MINE=1' > "$home/.bashrc"   # no newline at the end, on purpose
    in_home() { env -i HOME="$home" USER=tester TERM=dumb SHELL=/bin/zsh PATH="$PATH" "$bash_bin" "$@" 2>&1; }

    # Twice: the second run must not add the line again. (The y answers "Overwrite?".)
    in_home "$PROJECT_ROOT/tools/install.sh" --local </dev/null >/dev/null || true
    yes y 2>/dev/null | head -5 | in_home "$PROJECT_ROOT/tools/install.sh" --local >/dev/null || true
    n="$(grep -c '/chief\.sh; fi$' "$home/.bashrc" || true)"
    [[ "$n" == 1 ]] || { log_error "$home/.bashrc has $n Chief lines (want 1)"; ok=false; }
    grep -qx 'export MINE=1' "$home/.bashrc" || { log_error "install changed the last line of ~/.bashrc"; ok=false; }

    # One mark each time chief.sh is sourced.
    { echo 'echo x >> "$HOME/loads"'; cat "$PROJECT_ROOT/chief.sh"; } > "$home/.chief/chief.sh"
    for mode in -ic -lic; do
        rm -f "$home/loads"
        in_home "$mode" 'type -t chief.help' </dev/null | grep -qx function \
            || { log_error "Chief doesn't load in 'bash ${mode%c}'"; ok=false; }
        n="$(grep -c x "$home/loads" 2>/dev/null || true)"
        [[ "$n" == 1 ]] || { log_error "Chief loaded ${n:-0} times in 'bash ${mode%c}' (want 1)"; ok=false; }
    done
    in_home -c 'type -t chief.help' </dev/null | grep -qx function && { log_error "Chief loaded in a script"; ok=false; }

    in_home "$PROJECT_ROOT/tools/uninstall.sh" <<<"y" >/dev/null || true
    grep -q 'chief\.sh' "$home/.bashrc" "$home/.bash_profile" && { log_error "uninstall left Chief lines behind"; ok=false; }
    grep -qx 'export MINE=1' "$home/.bashrc" || { log_error "uninstall removed a line that isn't Chief's"; ok=false; }

    $ok || return 1
    log_success "Chief loads in login and non-login shells; uninstall cleans both files"
}

# --default-shell: runs chsh only when asked, and only for a Bash listed in /etc/shells.
test_default_shell_option() {
    local home="$TEMP_DIR/chsh-home" bash_bin="${BASH:-bash}" ok=true out want
    TOTAL_TESTS=$((TOTAL_TESTS + 1))

    mkdir -p "$home/bin"; touch "$home/.bash_profile"
    printf '#!/bin/sh\necho "$@" >> "$HOME/chsh.log"\n' > "$home/bin/chsh"; chmod +x "$home/bin/chsh"
    # A stand-in that passes the "Bash 4+" check, so the result doesn't depend on this host's Bash.
    want="$home/bin/bash"
    printf '#!/bin/sh\nexit 0\n' > "$want"; chmod +x "$want"
    run_install() {
        rm -rf "$home/.chief" "$home/chsh.log"
        env -i HOME="$home" USER=tester TERM=dumb SHELL=/bin/zsh PATH="$home/bin:$PATH" \
            CHIEF_TEST_SHELLS_FILE="$home/shells" "$bash_bin" "$PROJECT_ROOT/tools/install.sh" --local "$@" </dev/null 2>&1
    }
    : > "$home/shells"
    run_install >/dev/null || true
    [[ ! -e "$home/chsh.log" ]] || { log_error "install.sh ran chsh without being asked"; ok=false; }
    out="$(run_install --default-shell)" || true
    [[ ! -e "$home/chsh.log" && "$out" == *"sudo tee -a"* ]] \
        || { log_error "--default-shell should print the commands when Bash isn't in /etc/shells"; ok=false; }
    echo "$want" > "$home/shells"
    out="$(run_install --default-shell)" || true
    [[ "$(cat "$home/chsh.log" 2>/dev/null)" == "-s $want" && "$out" == *"To go back: chsh -s /bin/zsh"* ]] \
        || { log_error "--default-shell didn't run chsh -s $want"; ok=false; }

    $ok || return 1
    log_success "The default shell changes only when asked"
}

# Test that VERSION file exists and is valid
test_version_file() {
    local version_file="$PROJECT_ROOT/VERSION"
    
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    
    if [[ ${CHIEF_TEST_VERBOSE:-0} -eq 1 ]]; then
        log_info "Testing VERSION file"
    fi
    
    if [[ ! -f "$version_file" ]]; then
        log_error "VERSION file not found"
        return 1
    fi
    
    # Test that VERSION file can be sourced
    if source "$version_file" 2>/dev/null; then
        # Check for required variables
        if [[ -n "${CHIEF_VERSION:-}" ]]; then
            log_success "VERSION file OK (version: ${CHIEF_VERSION})"
            return 0
        else
            log_error "VERSION file missing CHIEF_VERSION variable"
            return 1
        fi
    else
        log_error "VERSION file cannot be sourced"
        return 1
    fi
}

# Test that required directories exist
test_directory_structure() {
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    
    if [[ ${CHIEF_TEST_VERBOSE:-0} -eq 1 ]]; then
        log_info "Testing directory structure"
    fi
    
    local required_dirs=(
        "$PROJECT_ROOT/libs"
        "$PROJECT_ROOT/libs/core"
        "$PROJECT_ROOT/libs/core/plugins"
        "$PROJECT_ROOT/templates"
        "$PROJECT_ROOT/tools"
    )
    
    local missing_dirs=()
    for dir in "${required_dirs[@]}"; do
        if [[ ! -d "$dir" ]]; then
            missing_dirs+=("${dir#$PROJECT_ROOT/}")
        fi
    done
    
    if [[ ${#missing_dirs[@]} -eq 0 ]]; then
        log_success "Directory structure OK"
        return 0
    else
        log_error "Directory structure FAILED (missing: ${missing_dirs[*]})"
        return 1
    fi
}

# Test that core files exist
test_core_files() {
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    
    if [[ ${CHIEF_TEST_VERBOSE:-0} -eq 1 ]]; then
        log_info "Testing core files"
    fi
    
    local required_files=(
        "$PROJECT_ROOT/chief.sh"
        "$PROJECT_ROOT/libs/core/chief_library.sh"
        "$PROJECT_ROOT/templates/chief_config_template.sh"
        "$PROJECT_ROOT/tools/install.sh"
    )
    
    local missing_files=()
    for file in "${required_files[@]}"; do
        if [[ ! -f "$file" ]]; then
            missing_files+=("${file#$PROJECT_ROOT/}")
        fi
    done
    
    if [[ ${#missing_files[@]} -eq 0 ]]; then
        log_success "Core files OK"
        return 0
    else
        log_error "Core files FAILED (missing: ${missing_files[*]})"
        return 1
    fi
}

# Main execution
main() {
    echo -e "${CYAN}========================================${NC}"
    echo -e "${CYAN}        INTEGRATION TESTS${NC}"
    echo -e "${CYAN}========================================${NC}"
    echo ""
    
    # Create temp directory
    mkdir -p "$TEMP_DIR"
    
    log_info "Running integration tests..."
    echo ""
    
    # Run integration tests
    # (chief.sh --lib-only loading is covered by source-tests.sh; not repeated here)
    test_directory_structure
    test_core_files
    test_version_file
    test_install_script
    test_uninstall_script
    test_shell_startup_files
    test_default_shell_option
    
    echo ""
    echo -e "${CYAN}========================================${NC}"
    echo -e "${CYAN}       INTEGRATION TEST SUMMARY${NC}"
    echo -e "${CYAN}========================================${NC}"
    echo -e "${BLUE}Total Tests:${NC} $TOTAL_TESTS"
    echo -e "${GREEN}Passed:${NC} $PASSED_TESTS"
    if [[ $FAILED_TESTS -gt 0 ]]; then
        echo -e "${RED}Failed:${NC} $FAILED_TESTS"
    fi
    echo ""
    
    if [[ $FAILED_TESTS -eq 0 ]]; then
        echo -e "${GREEN}🎉 ALL INTEGRATION TESTS PASSED!${NC}"
        return 0
    else
        echo -e "${RED}❌ $FAILED_TESTS INTEGRATION TEST(S) FAILED${NC}"
        return 1
    fi
}

# Show help
show_help() {
    echo "Chief Test Suite - Integration Tests"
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
    echo "This script tests end-to-end functionality and integration scenarios:"
    echo "  - Directory structure"
    echo "  - Core file presence"
    echo "  - VERSION file validity"
    echo "  - Installation and uninstall script help"
    echo "  - Which shells load Chief after an install, and what uninstall removes"
    echo "  - The installer's --default-shell option"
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
