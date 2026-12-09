#!/usr/bin/env bash
# Copyright (C) 2025 Randy E. Oyarzabal <github@randyoyarzabal.com>
########################################################################
# Chief Test Suite - Plugin-Specific Tests
# 
# This script tests plugin-specific functionality and behavior.
# 
# SCOPE: Tests plugins shipped with Chief: core (libs/core/plugins) and contrib (libs/contrib/plugins)
# USER PLUGINS: Intentionally excluded from testing - users manage their own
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
TEMP_DIR="${TMPDIR:-/tmp}/chief-plugin-tests-$$"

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

# Test if plugin follows naming conventions
test_plugin_naming() {
    local plugin_file="$1"
    local filename="$(basename "$plugin_file")"
    
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    
    if [[ ${CHIEF_TEST_VERBOSE:-0} -eq 1 ]]; then
        log_info "Testing naming: $filename"
    fi
    
    if [[ "$filename" =~ ^[a-zA-Z0-9_]+_chief-plugin\.sh$ ]]; then
        log_success "Naming convention OK: $filename"
        return 0
    else
        log_error "Naming convention FAILED: $filename (should match *_chief-plugin.sh)"
        return 1
    fi
}

# Test if plugin has proper shebang and header
test_plugin_structure() {
    local plugin_file="$1"
    local plugin_name="$(basename "$plugin_file" _chief-plugin.sh)"
    
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    
    if [[ ${CHIEF_TEST_VERBOSE:-0} -eq 1 ]]; then
        log_info "Testing structure: $plugin_name"
    fi
    
    local has_shebang=false
    local has_execution_check=false
    local has_error_message=false
    local line_count=0
    
    while IFS= read -r line && [[ $line_count -lt 30 ]]; do
        line_count=$((line_count + 1))
        
        # Check for shebang in first few lines
        if [[ $line_count -le 3 && "$line" =~ ^#!/.*bash ]]; then
            has_shebang=true
        fi
        
        # Check for execution blocking patterns (can be on separate lines)
        if [[ "$line" =~ \$0.*BASH_SOURCE.*0 ]]; then
            has_execution_check=true
        fi
        if [[ "$line" =~ echo.*Error.*plugin.*sourced ]]; then
            has_error_message=true
        fi
        
    done < "$plugin_file"
    
    local errors=()
    if [[ "$has_shebang" != "true" ]]; then
        errors+=("missing bash shebang")
    fi
    if [[ "$has_execution_check" != "true" ]]; then
        errors+=("missing execution check")
    fi
    if [[ "$has_error_message" != "true" ]]; then
        errors+=("missing error message")
    fi
    
    if [[ ${#errors[@]} -eq 0 ]]; then
        log_success "Structure OK: $plugin_name"
        return 0
    else
        log_error "Structure FAILED: $plugin_name (${errors[*]})"
        return 1
    fi
}

# Test if plugin defines functions with proper naming
test_plugin_functions() {
    local plugin_file="$1"
    local plugin_name="$(basename "$plugin_file" _chief-plugin.sh)"
    
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    
    if [[ ${CHIEF_TEST_VERBOSE:-0} -eq 1 ]]; then
        log_info "Testing functions: $plugin_name"
    fi
    
    # Shell function definitions only. A single-quoted program (awk's
    # `function emit()`, for example) is not a command this file defines.
    local functions=() in_sq=false in_dq=false
    while IFS= read -r line; do
        local visible="" i=0 char
        local -i n=${#line}
        while (( i < n )); do
            char="${line:i:1}"
            if $in_sq; then
                [[ "$char" == "'" ]] && in_sq=false
            elif $in_dq; then
                if [[ "$char" == "\\" ]]; then
                    i=$((i + 1))
                elif [[ "$char" == '"' ]]; then
                    in_dq=false
                fi
                visible+="$char"
            elif [[ "$char" == "'" ]]; then
                in_sq=true
            elif [[ "$char" == '"' ]]; then
                in_dq=true
                visible+="$char"
            elif [[ "$char" == '#' ]]; then
                break
            elif [[ "$char" == "\\" ]]; then
                i=$((i + 1))
                (( i < n )) && visible+="${line:i:1}"
            else
                visible+="$char"
            fi
            i=$((i + 1))
        done
        if [[ "$visible" =~ ^[[:space:]]*function[[:space:]]+([a-zA-Z0-9_\.-]+)\(\) ]] ||
           [[ "$visible" =~ ^[[:space:]]*([a-zA-Z0-9_\.-]+)\(\)[[:space:]]*\{ ]]; then
            functions+=("${BASH_REMATCH[1]}")
        fi
    done < "$plugin_file"
    
    # Also look for alias definitions
    local aliases=()
    while IFS= read -r line; do
        if [[ "$line" =~ ^[[:space:]]*alias[[:space:]]+([a-zA-Z0-9_\.]+)= ]]; then
            local alias_name="${BASH_REMATCH[1]}"
            aliases+=("$alias_name")
        fi
    done < "$plugin_file"
    
    local total_definitions=$((${#functions[@]} + ${#aliases[@]}))
    
    if [[ $total_definitions -eq 0 ]]; then
        log_warning "No functions/aliases found: $plugin_name"
        return 0
    fi
    
    # Check if functions/aliases follow naming convention (should start with plugin name, chief., or __ for internal functions)
    local bad_names=()
    for func in "${functions[@]}"; do
        if [[ ! "$func" =~ ^(chief\.|${plugin_name}\.|__) ]]; then
            bad_names+=("function $func")
        fi
    done
    
    for alias in "${aliases[@]}"; do
        # Allow aliases to be more flexible - they're often convenience shortcuts
        # Only flag aliases that are clearly problematic (long names not following convention)
        if [[ ! "$alias" =~ ^(chief\.|${plugin_name}\.) ]] && [[ ${#alias} -gt 6 ]]; then
            bad_names+=("alias $alias")
        fi
    done
    
    if [[ ${#bad_names[@]} -eq 0 ]]; then
        log_success "Function naming OK: $plugin_name ($total_definitions definitions)"
        return 0
    else
        log_error "Function naming FAILED: $plugin_name (bad names: ${bad_names[*]})"
        return 1
    fi
}

# Test if plugin can be loaded and unloaded cleanly
test_plugin_load_unload() {
    local plugin_file="$1"
    local plugin_name="$(basename "$plugin_file" _chief-plugin.sh)"
    
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    
    if [[ ${CHIEF_TEST_VERBOSE:-0} -eq 1 ]]; then
        log_info "Testing load/unload: $plugin_name"
    fi
    
    # Create a test script for plugin load/unload
    local test_script="$TEMP_DIR/test_plugin_load.sh"
    
    cat > "$test_script" << 'EOF'
#!/usr/bin/env bash
set -e

plugin_file="$1"
plugin_name="$2"

# Mock Chief environment
export CHIEF_PATH="/mock/chief/path"
export CHIEF_CONFIG="/mock/chief/config"
export CHIEF_PLUGIN_NAME="$plugin_name"

# Mock color variables
export CHIEF_COLOR_RED='\033[0;31m'
export CHIEF_COLOR_GREEN='\033[0;32m'
export CHIEF_COLOR_YELLOW='\033[1;33m'
export CHIEF_COLOR_BLUE='\033[0;34m'
export CHIEF_COLOR_CYAN='\033[0;36m'
export CHIEF_NO_COLOR='\033[0m'
export NC='\033[0m'

# Mock functions
__chief_print() { return 0; }
__chief_debug() { return 0; }

# Capture functions before loading
functions_before=$(declare -F | cut -d' ' -f3 | sort)

# Load the plugin (suppress output)
source "$plugin_file" >/dev/null 2>&1 || exit 1

# Capture functions after loading
functions_after=$(declare -F | cut -d' ' -f3 | sort)

# Check if new functions were added
new_functions=$(comm -13 <(echo "$functions_before") <(echo "$functions_after"))

if [[ -n "$new_functions" ]]; then
    echo "Plugin loaded successfully and added functions: $new_functions"
else
    echo "Plugin loaded but no new functions detected"
fi

exit 0
EOF
    
    chmod +x "$test_script"
    
    # Run the test
    if output=$("$BASH" "$test_script" "$plugin_file" "$plugin_name" 2>&1); then
        log_success "Load/unload OK: $plugin_name"
        if [[ ${CHIEF_TEST_VERBOSE:-0} -eq 1 && -n "$output" ]]; then
            echo "  $output"
        fi
        return 0
    else
        log_error "Load/unload FAILED: $plugin_name"
        echo -e "${RED}Error details:${NC}"
        echo "$output" | head -5 | sed 's/^/  /'
        return 1
    fi
}

# Test Python plugin dependencies if Python plugins exist
test_python_dependencies() {
    local python_plugin="$PROJECT_ROOT/libs/core/plugins/python_chief-plugin.sh"
    local python_dir="$PROJECT_ROOT/libs/core/plugins/python"
    
    if [[ ! -f "$python_plugin" ]]; then
        return 0  # Skip if no Python plugin
    fi
    
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    
    if [[ ${CHIEF_TEST_VERBOSE:-0} -eq 1 ]]; then
        log_info "Testing Python dependencies"
    fi
    
    if [[ -d "$python_dir" ]]; then
        # Check if Python files are valid syntax
        local python_files=()
        while IFS= read -r -d '' file; do
            python_files+=("$file")
        done < <(find "$python_dir" -name "*.py" -type f -print0 2>/dev/null || true)
        
        if [[ ${#python_files[@]} -gt 0 ]]; then
            local python_errors=()
            for py_file in "${python_files[@]}"; do
                if ! python3 -m py_compile "$py_file" 2>/dev/null; then
                    python_errors+=("$(basename "$py_file")")
                fi
            done
            
            if [[ ${#python_errors[@]} -eq 0 ]]; then
                log_success "Python dependencies OK (${#python_files[@]} files)"
                return 0
            else
                log_error "Python dependencies FAILED (${python_errors[*]})"
                return 1
            fi
        else
            log_warning "Python plugin exists but no .py files found"
            return 0
        fi
    else
        log_warning "Python plugin exists but python/ directory not found"
        return 0
    fi
}

# A user plugin that is a symlink to a missing file (e.g. a link into a checkout
# that only exists on some machines) must not stop Chief loading. Interactive
# shells get a yellow warning with the disable command; non-interactive shells
# stay quiet; disabling the plugin silences the warning.
test_missing_link_plugin() {
    # Chief needs Bash 4+; under older Bash a non-interactive load is core-only by design.
    if (( BASH_VERSINFO[0] < 4 )); then
        log_warning "Missing-link plugin tests skipped (Bash ${BASH_VERSION} < 4; Chief needs 4+)"
        return 0
    fi
    local dir="$TEMP_DIR/missing-link"
    local plugins="$dir/plugins"
    mkdir -p "$plugins"
    printf 'function zzok.hello() { echo hi; }\n' > "$plugins/zzok_chief-plugin.sh"
    ln -sf ../not-here/zzgone_chief-plugin.sh "$plugins/zzgone_chief-plugin.sh"

    # $1 = shell flag (-c or -ic), $2 = CHIEF_CFG_PLUGINS_DISABLED_USER value
    _load() {
        local cfg="$dir/config.sh"
        printf 'CHIEF_CFG_BANNER=false\nCHIEF_CFG_HINTS=false\nCHIEF_CFG_SSH_LOAD_KEYS=false\nCHIEF_CFG_CHECK_UPDATES=false\nCHIEF_CFG_PLUGINS_TYPE=local\nCHIEF_CFG_PLUGINS_PATH=%s\nCHIEF_CFG_PLUGINS_DISABLED_USER="%s"\n' "$plugins" "$2" > "$cfg"
        NO_COLOR=1 CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="$cfg" \
            "$BASH" --norc --noprofile "$1" 'source "$CHIEF_PATH/chief.sh"; type -t zzok.hello >/dev/null && echo "ok-loaded"' 2>&1 </dev/null
    }

    local out
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$(_load -ic "")"
    if grep -q "ok-loaded" <<<"$out" && grep -q "skipped zzgone (link target missing)" <<<"$out"; then
        log_success "Missing-link plugin: interactive shell warns and Chief still loads"
    else
        log_error "Missing-link plugin: expected warning and a full load; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$(_load -c "")"
    if grep -q "ok-loaded" <<<"$out" && ! grep -q "link target missing" <<<"$out"; then
        log_success "Missing-link plugin: non-interactive shell loads quietly"
    else
        log_error "Missing-link plugin: expected a quiet full load; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$(_load -ic "zzgone")"
    if grep -q "ok-loaded" <<<"$out" && ! grep -q "link target missing" <<<"$out"; then
        log_success "Missing-link plugin: disabling it silences the warning"
    else
        log_error "Missing-link plugin: expected no warning once disabled; got: $out"
    fi
}

# A plugin made from the template also works without Chief: sourced on its own, it loads
# quietly, its help prints and its commands run. Chief is the best experience, not a requirement.
test_template_standalone() {
    if (( BASH_VERSINFO[0] < 4 )); then
        log_warning "Standalone template test skipped (Bash ${BASH_VERSION} < 4)"
        return 0
    fi
    local dir="$TEMP_DIR/standalone" plugin
    mkdir -p "$dir"
    plugin="$dir/zzsolo_chief-plugin.sh"
    sed -e 's/\$CHIEF_PLUGIN_NAME/zzsolo/g' "$PROJECT_ROOT/templates/chief_plugin_template.sh" > "$plugin"

    local out
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$("$BASH" --norc --noprofile -c 'source "$1"' _ "$plugin" 2>&1 </dev/null)"
    if [[ -z "$out" ]]; then
        log_success "Template without Chief: sources with no output"
    else
        log_error "Template without Chief: sourcing printed: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$("$BASH" --norc --noprofile -c 'source "$1"; zzsolo.greet -?; zzsolo.greet morning --loud; zzsolo.help' _ "$plugin" 2>&1 </dev/null)"
    if grep -q "Usage: zzsolo.greet" <<<"$out" && grep -q "GOOD MORNING!" <<<"$out" && grep -q "zzsolo.greet" <<<"$out" \
        && ! grep -q "command not found" <<<"$out"; then
        log_success "Template without Chief: help and commands work"
    else
        log_error "Template without Chief: expected help and output; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$("$BASH" --norc --noprofile -c 'source "$1"; complete -p zzsolo.greet' _ "$plugin" 2>&1 </dev/null)"
    if grep -q "morning evening" <<<"$out"; then
        log_success "Template without Chief: Tab completion is registered"
    else
        log_error "Template without Chief: expected completion words; got: $out"
    fi
}

# Extra plugin paths load like user plugins. An empty setting changes nothing.
# A missing path and a dangling symlink are skipped. A symlink in the plugins directory is
# not loaded: Chief says so once per shell and names the chief.plugin link command.
# link/unlink are idempotent.
test_extra_plugin_paths() {
    if (( BASH_VERSINFO[0] < 4 )); then
        log_warning "Extra-path plugin tests skipped (Bash ${BASH_VERSION} < 4; Chief needs 4+)"
        return 0
    fi
    local root="$TEMP_DIR/extra"
    local plugins="$root/plugins"
    local pkg="$root/zzextra"
    local other="$root/zzother"
    local clash="$root/clash"
    local real="$root/real/zzlink"
    rm -rf "$root"
    mkdir -p "$plugins" "$pkg/files" "$other" "$clash" "$real/files"
    printf 'marker\n' > "$pkg/files/marker"
    cat > "$pkg/zzextra_chief-plugin.sh" <<'EOF'
zzextra_here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
function zzextra.ping() { echo pong; }
function zzextra.where() { printf '%s\n' "$zzextra_here"; }
function zzextra.fromextra() { echo extra; }
EOF
    printf 'function zzother.ping() { echo other; }\n' > "$other/zzother_chief-plugin.sh"
    printf 'function zzok.hello() { echo hi; }\n' > "$plugins/zzok_chief-plugin.sh"
    printf 'function zzlink.ping() { echo linked; }\n' > "$real/zzlink_chief-plugin.sh"
    ln -s "$real" "$plugins/zzlink"
    local realflat="$root/realflat/zzfl_chief-plugin.sh"
    mkdir -p "$root/realflat"
    printf 'function zzfl.ping() { echo flat-linked; }\n' > "$realflat"
    ln -s "$realflat" "$plugins/zzfl_chief-plugin.sh"
    ln -sf ../not-here/zzgone_chief-plugin.sh "$plugins/zzgone_chief-plugin.sh"

    _cfg() {
        # $1 plugins dir, $2 extra paths, $3 disabled user list
        local cfg="$root/config.sh"
        printf 'CHIEF_CFG_BANNER=false\nCHIEF_CFG_HINTS=false\nCHIEF_CFG_VERBOSE=false\nCHIEF_CFG_SSH_LOAD_KEYS=false\nCHIEF_CFG_CHECK_UPDATES=false\nCHIEF_CFG_PLUGINS_CHECK_UPDATES=false\nCHIEF_CFG_PLUGINS_TYPE=local\nCHIEF_CFG_PLUGINS_PATH=%s\nCHIEF_CFG_PLUGINS_EXTRA_PATHS="%s"\nCHIEF_CFG_PLUGINS_DISABLED_USER="%s"\n' "$1" "$2" "$3" > "$cfg"
        printf '%s\n' "$cfg"
    }

    _run() {
        # $1 shell flags, $2 config, $3 script
        NO_COLOR=1 CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG="$2" \
            "$BASH" --norc --noprofile $1 'source "$CHIEF_PATH/chief.sh"; '"$3" 2>&1 </dev/null || true
    }

    local cfg out n
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    cfg="$(_cfg "$plugins" "" "")"
    out="$(_run -c "$cfg" 'type -t zzok.hello || echo no-ok; type -t zzextra.ping || echo no-extra')"
    if grep -q '^function$' <<<"$out" && grep -q "no-extra" <<<"$out" && ! grep -q "skipped extra plugin path" <<<"$out"; then
        log_success "Empty extra paths: only the plugins directory loads"
    else
        log_error "Empty extra paths: expected zzok only; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    cfg="$(_cfg "$plugins" "$pkg" "")"
    out="$(_run -c "$cfg" 'zzextra.ping; zzextra.where; test -f "$(zzextra.where)/files/marker" && echo marker-ok')"
    local pkg_phys
    pkg_phys="$(cd "$pkg" && pwd)"
    if grep -q "pong" <<<"$out" && grep -q "marker-ok" <<<"$out" && grep -q "$pkg_phys" <<<"$out"; then
        log_success "Extra path: plugin loads and BASH_SOURCE finds its files"
    else
        log_error "Extra path: expected the package dir and its files; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    cfg="$(_cfg "$plugins" "$pkg:$other" "")"
    out="$(_run -c "$cfg" 'zzother.ping')"
    if grep -q "other" <<<"$out"; then
        log_success "Extra paths: colon-separated list loads each package"
    else
        log_error "Extra paths: colon-separated list did not load; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    cfg="$(_cfg "$plugins" "$root/missing/zzmiss" "")"
    out="$(_run -ic "$cfg" 'echo loaded-ok; chief.reload >/dev/null; echo reloaded-ok')"
    n="$(grep -c "skipped extra plugin path" <<<"$out" || true)"
    if grep -q "loaded-ok" <<<"$out" && grep -q "reloaded-ok" <<<"$out" && [[ "$n" -eq 1 ]]; then
        log_success "Missing extra path: one warning per shell, reload stays quiet, load continues"
    else
        log_error "Missing extra path: expected one warning and a full load; got (count=$n): $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$(_run -c "$cfg" 'echo loaded-ok')"
    if grep -q "loaded-ok" <<<"$out" && ! grep -q "skipped extra plugin path" <<<"$out"; then
        log_success "Missing extra path: non-interactive shell does not warn and does not fail"
    else
        log_error "Missing extra path: expected a quiet load; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    local clash_plugins="$root/plugins-clash"
    local clash_pkg="$root/vendor/zzextra"
    mkdir -p "$clash_plugins" "$clash_pkg"
    printf 'function zzok.hello() { echo hi; }\n' > "$clash_plugins/zzok_chief-plugin.sh"
    printf 'function zzextra.fromdir() { echo dir; }\n' > "$clash_plugins/zzextra_chief-plugin.sh"
    printf 'function zzextra.fromextra() { echo extra; }\n' > "$clash_pkg/zzextra_chief-plugin.sh"
    cfg="$(_cfg "$clash_plugins" "$clash_pkg" "")"
    out="$(_run -ic "$cfg" 'type -t zzextra.fromdir || echo no-dir; type -t zzextra.fromextra || echo no-extra; chief.reload >/dev/null')"
    n="$(grep -c "not loading both" <<<"$out" || true)"
    if grep -q "function" <<<"$out" && grep -q "no-extra" <<<"$out" && [[ "$n" -eq 1 ]] && grep -q "$clash_plugins/zzextra_chief-plugin.sh" <<<"$out" && grep -q "$clash_pkg" <<<"$out"; then
        log_success "Name clash: plugins directory wins, one warning names both paths"
    else
        log_error "Name clash: expected the plugins dir copy only; got (count=$n): $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    cfg="$(_cfg "$plugins" "$other" "zzother")"
    out="$(_run -c "$cfg" 'type -t zzother.ping || echo absent; chief.plugin enable zzother >/dev/null; type -t zzother.ping; unset -f zzother.ping; chief.plugin disable zzother >/dev/null; type -t zzother.ping || echo disabled-again')"
    if grep -q "absent" <<<"$out" && grep -q "function" <<<"$out" && grep -q "disabled-again" <<<"$out"; then
        log_success "Enable and disable apply to a plugin loaded from an extra path"
    else
        log_error "Enable/disable on an extra path failed; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    cfg="$(_cfg "$plugins" "" "")"
    out="$(_run -c "$cfg" "chief.plugin link --yes '$pkg'; chief.plugin link --yes '$pkg'; type -t zzextra.ping")"
    n="$(grep -c "$pkg_phys" "$cfg" || true)"
    if grep -q "function" <<<"$out" && grep -q "Already linked" <<<"$out" && [[ "$n" -eq 1 ]]; then
        log_success "link adds the folder once and a second link changes nothing"
    else
        log_error "link was not idempotent (lines=$n); got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$(_run -c "$cfg" "unset -f zzextra.ping zzextra.where zzextra.fromextra; chief.plugin unlink --yes zzextra; type -t zzextra.ping || echo unlinked")"
    if grep -q "unlinked" <<<"$out" && ! grep -q 'CHIEF_CFG_PLUGINS_EXTRA_PATHS=.*zzextra' "$cfg"; then
        log_success "unlink by name removes the extra path and stops loading it"
    else
        log_error "unlink by name failed; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$(_run -c "$cfg" "chief.plugin link --yes '$pkg'; unset -f zzextra.ping zzextra.where zzextra.fromextra; chief.plugin unlink --yes '$pkg'; type -t zzextra.ping || echo unlinked-dir")"
    if grep -q "unlinked-dir" <<<"$out" && [[ -f "$pkg/zzextra_chief-plugin.sh" ]]; then
        log_success "unlink by folder leaves the package on disk"
    else
        log_error "unlink by folder failed; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$(_run -c "$cfg" "chief.plugin link --yes '$pkg'; chief.plugin delete --yes zzextra; echo delete-done")"
    if grep -q "chief.plugin unlink zzextra" <<<"$out" && [[ -f "$pkg/zzextra_chief-plugin.sh" ]] && grep -q "delete-done" <<<"$out"; then
        log_success "delete refuses a linked plugin and points at unlink"
    else
        log_error "delete should refuse a linked plugin; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    cfg="$(_cfg "$plugins" "" "")"
    out="$(_run -ic "$cfg" 'echo "ZZLINK=[$(type -t zzlink.ping)]"; chief.plugin status; chief.reload >/dev/null')"
    n="$(grep -c "plugin 'zzlink' is a symlink in the plugins directory, so it was not loaded" <<<"$out" || true)"
    if grep -q '^ZZLINK=\[\]$' <<<"$out" && grep -q "zzlink  *not loaded (symlink; use chief.plugin link" <<<"$out" && [[ "$n" -eq 1 ]] \
       && ! grep -q "v3.5.0" <<<"$out" && ! grep -q "deprecated symlink" <<<"$out"; then
        log_success "Symlinked package is not loaded, status says so, and the warning is once per shell"
    else
        log_error "Symlinked package: expected not loaded and one warning; got (count=$n): $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$(_run -c "$cfg" 'echo "ZZFL=[$(type -t zzfl.ping)]"; chief.plugin status')"
    if grep -q '^ZZFL=\[\]$' <<<"$out" && grep -q "zzfl  *not loaded (symlink; use chief.plugin link [^)]*/realflat/zzfl_chief-plugin.sh)" <<<"$out"; then
        log_success "Symlinked flat plugin file is not loaded; the suggestion names the target file"
    else
        log_error "Symlinked flat plugin file: expected not loaded and the target named; got: $out"
    fi

    # chief.plugin <name> <script> no longer makes a symlink; it points at chief.plugin link.
    local src="$root/src"
    mkdir -p "$src"
    printf 'function zzx.ping() { :; }\n' > "$src/zzx_chief-plugin.sh"
    printf 'function zzx.ping() { :; }\n' > "$src/other.sh"
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$(_run -c "$cfg" "chief.plugin zzx '$src/zzx_chief-plugin.sh'; echo \"rc=\$?\"")"
    if grep -q '^rc=1$' <<<"$out" && grep -qF "chief.plugin link $src/zzx_chief-plugin.sh" <<<"$out" \
       && [[ ! -e "$plugins/zzx_chief-plugin.sh" && ! -L "$plugins/zzx_chief-plugin.sh" && ! -e "$plugins/zzx" && ! -L "$plugins/zzx" ]]; then
        log_success "chief.plugin <name> <file> refuses, suggests chief.plugin link <file>, makes no symlink"
    else
        log_error "chief.plugin <name> <file> should refuse and suggest link; got: $out"
    fi
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$(_run -c "$cfg" "chief.plugin zzx '$src/other.sh'; echo \"rc=\$?\"")"
    if grep -q '^rc=1$' <<<"$out" && grep -qF "zzx_chief-plugin.sh" <<<"$out" && [[ ! -e "$plugins/zzx_chief-plugin.sh" && ! -L "$plugins/zzx_chief-plugin.sh" ]]; then
        log_success "chief.plugin <name> <other file> refuses and says to name it <name>_chief-plugin.sh"
    else
        log_error "chief.plugin <name> <other file> should refuse and name the file; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$(_run -c "$cfg" 'chief.plugin status; type -t zzgone.ping || echo gone-absent')"
    if grep -q "gone-absent" <<<"$out" && grep -q "skipped, link target missing" <<<"$out" && grep -q "zzgone" <<<"$out" && ! grep -q "Error:" <<<"$out"; then
        log_success "Dangling symlink is skipped, marked in status, and is not an error"
    else
        log_error "Dangling symlink status failed; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    local flat_dir="$root/loose" flat="$root/loose/zzflat_chief-plugin.sh"
    mkdir -p "$flat_dir"
    cat > "$flat" <<'EOF'
zzflat_here="${BASH_SOURCE[0]}"
function zzflat.ping() { echo flat; }
function zzflat.where() { printf '%s\n' "$zzflat_here"; }
EOF
    cfg="$(_cfg "$plugins" "" "")"
    out="$(_run -c "$cfg" "chief.plugin link --yes '$flat'; chief.plugin link --yes '$flat'; zzflat.ping; zzflat.where")"
    if grep -q "flat" <<<"$out" && grep -q "Already linked" <<<"$out" && grep -q "zzflat_chief-plugin.sh" <<<"$out" && [[ -f "$flat" ]]; then
        log_success "link loads a bare plugin file and a second link changes nothing"
    else
        log_error "Bare plugin file link failed; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    out="$(_run -c "$cfg" "unset -f zzflat.ping zzflat.where; chief.plugin unlink --yes zzflat; type -t zzflat.ping || echo unlinked-file")"
    if grep -q "unlinked-file" <<<"$out" && [[ -f "$flat" ]] && ! grep -q 'CHIEF_CFG_PLUGINS_EXTRA_PATHS=.*zzflat' "$cfg"; then
        log_success "unlink by name removes a linked bare plugin file and leaves it on disk"
    else
        log_error "unlink of a bare plugin file failed; got: $out"
    fi

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    cfg="$(_cfg "$plugins" "$root/loose/zzmissing_chief-plugin.sh" "")"
    out="$(_run -c "$cfg" 'type -t zzok.hello || echo no-ok')"
    if grep -q "function" <<<"$out" && ! grep -q "Error:" <<<"$out"; then
        log_success "A missing bare plugin file is skipped and does not stop loading"
    else
        log_error "Missing bare plugin file stopped the load; got: $out"
    fi

    # A dangling link in the plugins directory does not block the same name on an extra path.
    local dead_plugins="$root/plugins-dead" moved="$root/moved/zzmoved"
    mkdir -p "$dead_plugins" "$moved"
    ln -s "$root/gone/zzmoved" "$dead_plugins/zzmoved"
    printf 'function zzmoved.ping() { echo moved; }\n' > "$moved/zzmoved_chief-plugin.sh"
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    cfg="$(_cfg "$dead_plugins" "$moved" "")"
    out="$(_run -ic "$cfg" 'zzmoved.ping')"
    if grep -q "^moved$" <<<"$out" && ! grep -q "not loading both" <<<"$out"; then
        log_success "A dangling link does not block the same plugin on an extra path"
    else
        log_error "Dangling link blocked the extra path; got: $out"
    fi

    # The same name on two extra paths: the first loads, the second is reported once.
    local dup1="$root/dup1/zzdup" dup2="$root/dup2/zzdup"
    mkdir -p "$dup1" "$dup2"
    printf 'function zzdup.which() { echo first; }\n' > "$dup1/zzdup_chief-plugin.sh"
    printf 'function zzdup.which() { echo second; }\n' > "$dup2/zzdup_chief-plugin.sh"
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    cfg="$(_cfg "$plugins" "$dup1 $dup2" "")"
    out="$(_run -ic "$cfg" 'zzdup.which; chief.reload >/dev/null; chief.plugin status')"
    n="$(grep -c "is linked twice" <<<"$out" || true)"
    if grep -q "^first$" <<<"$out" && [[ "$n" -eq 1 ]] && grep -q "same name as" <<<"$out"; then
        log_success "Same name on two extra paths: first wins, one warning, status shows the second"
    else
        log_error "Duplicate extra name: expected first + one warning; got (count=$n): $out"
    fi

    # link refuses a path the space- and colon-separated setting can't hold.
    local spaced="$root/with space/zzspace"
    mkdir -p "$spaced"
    printf 'function zzspace.ping() { echo s; }\n' > "$spaced/zzspace_chief-plugin.sh"
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    cfg="$(_cfg "$plugins" "" "")"
    out="$(_run -c "$cfg" "chief.plugin link --yes '$spaced'; echo rc=\$?")"
    if grep -q "space or a colon" <<<"$out" && grep -q "rc=1" <<<"$out" && ! grep -q 'zzspace' "$cfg"; then
        log_success "link refuses a path with a space"
    else
        log_error "link accepted a path with a space; got: $out"
    fi

    # Editing a linked plugin opens its own file; nothing is created in the plugins directory.
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    cfg="$(_cfg "$plugins" "$pkg" "")"
    out="$(_run -c "$cfg" '__chief_edit_file() { echo "EDIT $1"; }; chief.plugin zzextra')"
    if grep -q "EDIT .*zzextra/zzextra_chief-plugin.sh" <<<"$out" && [[ ! -e "$plugins/zzextra" && ! -e "$plugins/zzextra_chief-plugin.sh" ]]; then
        log_success "Editing a linked plugin opens the linked file"
    else
        log_error "Editing a linked plugin did not open its file; got: $out"
    fi

    # Extra paths load with no plugins directory set.
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    cfg="$(_cfg "" "$pkg" "")"
    out="$(_run -c "$cfg" 'zzextra.ping')"
    if grep -q "pong" <<<"$out"; then
        log_success "Extra paths load when CHIEF_CFG_PLUGINS_PATH is empty"
    else
        log_error "Extra paths did not load without a plugins directory; got: $out"
    fi
}

# Main execution
main() {
    echo -e "${CYAN}========================================${NC}"
    echo -e "${CYAN}        PLUGIN-SPECIFIC TESTS${NC}"
    echo -e "${CYAN}========================================${NC}"
    echo ""
    
    # Create temp directory
    mkdir -p "$TEMP_DIR"
    
    # Find all shipped plugin files: core and contrib (users' own plugins are intentionally excluded)
    log_info "Discovering core and contrib plugin files..."
    local plugin_files=()
    while IFS= read -r -d '' file; do
        plugin_files+=("$file")
    done < <(find "$PROJECT_ROOT/libs/core/plugins" "$PROJECT_ROOT/libs/contrib/plugins" -name "*_chief-plugin.sh" -type f -print0 2>/dev/null || true)
    
    if [[ ${#plugin_files[@]} -eq 0 ]]; then
        log_warning "No core plugin files found to test"
        echo ""
        echo -e "${YELLOW}⚠️  NO PLUGIN TESTS RUN${NC}"
        return 0
    fi
    
    log_info "Found ${#plugin_files[@]} core plugin file(s) to test (user plugins excluded)"
    echo ""
    
    # Test each plugin
    for plugin_file in "${plugin_files[@]}"; do
        local plugin_name="$(basename "$plugin_file" _chief-plugin.sh)"
        
        # Test plugin naming conventions
        test_plugin_naming "$plugin_file"
        
        # Test plugin structure
        test_plugin_structure "$plugin_file"
        
        # Test plugin function naming
        test_plugin_functions "$plugin_file"
        
        # Test plugin loading/unloading
        test_plugin_load_unload "$plugin_file"
    done
    
    echo ""
    
    # Test Python dependencies if applicable
    test_python_dependencies

    # A plugin symlink with a missing target warns but never blocks loading
    test_missing_link_plugin
    echo ""
    test_template_standalone

    # Extra paths, link/unlink, and symlinks in the plugins directory (not loaded)
    test_extra_plugin_paths

    echo ""
    echo -e "${CYAN}========================================${NC}"
    echo -e "${CYAN}         PLUGIN TEST SUMMARY${NC}"
    echo -e "${CYAN}========================================${NC}"
    echo -e "${BLUE}Plugins Tested:${NC} ${#plugin_files[@]}"
    echo -e "${BLUE}Total Tests:${NC} $TOTAL_TESTS"
    echo -e "${GREEN}Passed:${NC} $PASSED_TESTS"
    if [[ $FAILED_TESTS -gt 0 ]]; then
        echo -e "${RED}Failed:${NC} $FAILED_TESTS"
    fi
    echo ""
    
    if [[ $FAILED_TESTS -eq 0 ]]; then
        echo -e "${GREEN}🎉 ALL PLUGIN TESTS PASSED!${NC}"
        return 0
    else
        echo -e "${RED}❌ $FAILED_TESTS PLUGIN TEST(S) FAILED${NC}"
        return 1
    fi
}

# Show help
show_help() {
    echo "Chief Test Suite - Plugin-Specific Tests"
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
    echo "This script tests plugin-specific functionality including:"
    echo "  - Naming conventions"
    echo "  - Plugin structure (shebang, execution blocking)"
    echo "  - Function/alias naming conventions"
    echo "  - Load/unload behavior"
    echo "  - Python dependencies (if applicable)"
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
