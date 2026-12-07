#!/usr/bin/env bash
# Copyright (C) 2025 Randy E. Oyarzabal <github@randyoyarzabal.com>
########################################################################
# Chief Test Suite - Source/Loading Tests
# 
# This script tests that all bash scripts can be sourced properly
# without errors in isolated environments.
########################################################################

# No set -e: a failing check is counted and reported, and the run goes on to the next one.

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
TEMP_DIR="${TMPDIR:-/tmp}/chief-source-tests-$$"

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

# Test if a script can be sourced in isolation
test_source_script() {
    local file="$1"
    local relative_path="${file#$PROJECT_ROOT/}"
    local test_name="$2"
    
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    
    if [[ ${CHIEF_TEST_VERBOSE:-0} -eq 1 ]]; then
        log_info "Testing source: $test_name"
    fi
    
    # Create a test script that tries to source the file
    local test_script="$TEMP_DIR/test_source.sh"
    
    cat > "$test_script" << 'EOF'
#!/usr/bin/env bash
set -e

# Capture any output or errors
exec 2>&1

# Try to source the file
source "$1" 2>/dev/null || exit 1

# Exit successfully if we get here
exit 0
EOF
    
    chmod +x "$test_script"
    
    # Run the test in a clean subshell
    if "$BASH" "$test_script" "$file" >/dev/null 2>&1; then
        log_success "Source OK: $test_name"
        return 0
    else
        log_error "Source FAILED: $test_name"
        # Show the actual error for debugging
        echo -e "${RED}Error details:${NC}"
        "$BASH" "$test_script" "$file" 2>&1 | head -10 | sed 's/^/  /'
        return 1
    fi
}

# Template files are excluded from testing (they're meant to be customized)

# Test chief.sh with lib-only mode
test_chief_lib_only() {
    local chief_file="$PROJECT_ROOT/chief.sh"
    
    if [[ ! -f "$chief_file" ]]; then
        log_warning "chief.sh not found, skipping lib-only test"
        return 0
    fi
    
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    
    if [[ "${CHIEF_TEST_VERBOSE:-0}" -eq 1 ]]; then
        log_info "Testing chief.sh --lib-only mode"
    fi
    
    # Create a test script for chief.sh lib-only mode
    local test_script="$TEMP_DIR/test_chief_lib.sh"
    
    if [[ ${CHIEF_TEST_VERBOSE:-0} -eq 1 ]]; then
        log_info "Creating test script: $test_script"
        log_info "Temp directory: $TEMP_DIR"
    fi
    
    # Ensure temp directory exists
    if [[ ! -d "$TEMP_DIR" ]]; then
        log_error "Temp directory does not exist: $TEMP_DIR"
        return 1
    fi
    
    cat > "$test_script" << 'EOF'
#!/usr/bin/env bash
set -e

chief_file="$1"

# Get the absolute path to chief.sh and then get its parent directory
chief_abs_path="$(cd "$(dirname "$chief_file")" && pwd)/$(basename "$chief_file")"
export CHIEF_PATH="$(dirname "$chief_abs_path")"
export CHIEF_CONFIG="$CHIEF_PATH/templates/chief_config_template.sh"

# Set minimal config for testing environment
export CHIEF_CFG_BANNER=false
export CHIEF_CFG_VERBOSE=false
export CHIEF_CFG_HINTS=false
export CHIEF_CFG_CHECK_UPDATES=false
export CHIEF_CFG_COLORED_LS=false

# Try to source chief.sh in lib-only mode
# Redirect output to suppress any loading messages
source "$chief_abs_path" --lib-only >/dev/null 2>&1 || exit 1

exit 0
EOF
    
    chmod +x "$test_script"
    
    # Run the test with timeout using background process and kill
    local test_pid
    local timeout_seconds=30
    
    # Start the test in background
    "$BASH" "$test_script" "$chief_file" 2>/dev/null &
    test_pid=$!
    
    # Wait for completion or timeout
    local count=0
    while [[ $count -lt $timeout_seconds ]]; do
        if ! kill -0 "$test_pid" 2>/dev/null; then
            # Process has completed
            local exit_code=0
            wait "$test_pid" || exit_code=$?
            if [[ $exit_code -eq 0 ]]; then
                log_success "Chief lib-only mode OK"
                return 0
            else
                log_error "Chief lib-only mode FAILED (exit code: $exit_code)"
                return 1
            fi
        fi
        sleep 1
        count=$((count + 1))
    done
    
    # Timeout reached - kill the process
    if kill -0 "$test_pid" 2>/dev/null; then
        kill -TERM "$test_pid" 2>/dev/null || true
        sleep 2
        kill -KILL "$test_pid" 2>/dev/null || true
        wait "$test_pid" 2>/dev/null || true
    fi
    
    log_error "Chief lib-only mode TIMED OUT after ${timeout_seconds} seconds"
    echo -e "${RED}This suggests a hang during plugin loading or configuration${NC}"
    return 1
}

# Main execution
main() {
    echo -e "${CYAN}========================================${NC}"
    echo -e "${CYAN}       SOURCE/LOADING TESTS${NC}"
    echo -e "${CYAN}========================================${NC}"
    echo ""
    
    # Create temp directory
    mkdir -p "$TEMP_DIR"
    
    log_info "Setting up test environment..."
    
    # Test chief.sh lib-only mode first
    test_chief_lib_only
    echo ""
    
    # Individual plugin sourcing is covered by plugin-tests.sh (load/unload),
    # so it is intentionally not repeated here.

    echo ""
    echo -e "${CYAN}========================================${NC}"
    echo -e "${CYAN}        SOURCE/LOADING SUMMARY${NC}"
    echo -e "${CYAN}========================================${NC}"
    echo -e "${BLUE}Total Tests:${NC} $TOTAL_TESTS"
    echo -e "${GREEN}Passed:${NC} $PASSED_TESTS"
    if [[ $FAILED_TESTS -gt 0 ]]; then
        echo -e "${RED}Failed:${NC} $FAILED_TESTS"
    fi
    echo ""
    
    if [[ $FAILED_TESTS -eq 0 ]]; then
        echo -e "${GREEN}🎉 ALL SOURCE/LOADING TESTS PASSED!${NC}"
        return 0
    else
        echo -e "${RED}❌ $FAILED_TESTS SOURCE/LOADING TEST(S) FAILED${NC}"
        return 1
    fi
}

# Show help
show_help() {
    echo "Chief Test Suite - Source/Loading Tests"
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
    echo "This script tests that all bash scripts can be sourced properly"
    echo "without errors in isolated environments. It includes special handling"
    echo "for plugins, templates, and the main chief.sh script."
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
