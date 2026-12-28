#!/usr/bin/env bash
# Copyright (C) 2025 Randy E. Oyarzabal <github@randyoyarzabal.com>
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.
########################################################################

# Core Chief user functionality such as settings and various helper functions.
# Chief - A Bash-based configuration and management tool for Linux/MacOS
# https://github.com/randyoyarzabal/chief

########################################################################
#             NO USER-SERVICEABLE PARTS BEYOND THIS POINT
# This file is part of the Chief configuration and management tool.
# It is designed to be sourced, not executed directly.
########################################################################

########################################################################
# WARNING: This file is not meant to be edited/configured/used directly. 
# All settings and commands are available via 'chief.*'' commands when 
# "${CHIEF_PATH}/chief.sh" is sourced.
# Use the 'chief.config' command to configure and manage Chief.
########################################################################

# CHIEF DEFAULTS
########################################################################

# Source version and constants from centralized file
source "${CHIEF_PATH}/VERSION"
CHIEF_PLUGINS_CORE="${CHIEF_PATH}/libs/core/plugins"
CHIEF_PLUGIN_SUFFIX="_chief-plugin.sh"
# Core plugins that need tools or accounts most users don't have (aws, k8s, vault) are
# simply listed in the template's CHIEF_CFG_PLUGINS_DISABLED_CORE, so new installs start with
# them off. One rule for every core plugin: loaded unless it's in the disabled list.
# (k8s was openshift before v3.3.2; chief.config migrate rewrites the old name in disabled lists.)
# Contrib plugins: optional plugins shipped with Chief for specific teams or workflows.
# Chief scans this directory on every load, but every contrib plugin is OFF until
# `chief.plugin enable contrib.<name>` (persisted in CHIEF_CFG_PLUGINS_ENABLED_CONTRIB).
CHIEF_PLUGINS_CONTRIB="${CHIEF_PATH}/libs/contrib/plugins"
# Dev plugins: maintainer tooling (chief.release). Never loaded for users: only when
# Chief's own checkout is on the "dev" branch AND CHIEF_CFG_DEV_TOOLS=true. See __chief_dev_tools_state.
CHIEF_PLUGINS_DEV="${CHIEF_PATH}/libs/dev/plugins"
CHIEF_DEFAULT_PLUGINS_TYPE="local" 
CHIEF_DEFAULT_PLUGINS_GIT_BRANCH="main"
CHIEF_DEFAULT_PLUGINS="${HOME}/chief_plugins"
CHIEF_DEFAULT_PLUGIN_TEMPLATE="${CHIEF_PATH}/templates/chief_plugin_template.sh"

# Block interactive execution
if [[ $0 == "${BASH_SOURCE[0]}" ]]; then
  echo "Error: $0 (Chief Library) must be sourced; not executed interactively."
  exit 1
fi

# CORE HELPER FUNCTIONS
########################################################################

# Usage: __chief_true "<value>"
# Returns 0 only when <value> is "true" (any case). Chief's on/off settings are tested with this,
# never run as a command: a typo such as CHIEF_CFG_BANNER=yes counts as off instead of running
# `yes`. Bash-3.2-safe (no ${1,,}).
function __chief_true() {
  case "$1" in
    true|TRUE|True) return 0 ;;
  esac
  return 1
}

# Detect platform
uname_out="$(uname -s)"
case "${uname_out}" in
  Linux*) 
    # Detect Linux distribution from /etc/os-release
    if [[ -f /etc/os-release ]]; then
      # Extract PRETTY_NAME or NAME from os-release
      if grep -q "PRETTY_NAME=" /etc/os-release; then
        PLATFORM=$(grep "PRETTY_NAME=" /etc/os-release | cut -d'"' -f2 | cut -d' ' -f1-2)
      elif grep -q "NAME=" /etc/os-release; then
        PLATFORM=$(grep "^NAME=" /etc/os-release | cut -d'"' -f2 | cut -d' ' -f1-2)
      else
        PLATFORM='Linux'
      fi
    else
      PLATFORM='Linux'
    fi
    ;;
  Darwin*) PLATFORM='MacOS' ;;
  CYGWIN*) PLATFORM='Cygwin' ;;
  MINGW*) PLATFORM='MinGw' ;;
  *) PLATFORM="UNKNOWN:${uname_out}" ;;
esac
unset uname_out

# Detect if Chief is running in disconnected mode
function __chief_is_disconnected_mode() {
  # Check if Chief directory is not a git repository
  if [[ -d "${CHIEF_PATH}" ]] && ! [[ -d "${CHIEF_PATH}/.git" ]]; then
    return 0  # true - disconnected mode (no git repository)
  fi
  
  return 1  # false - connected mode (git repository present)
}

function __chief_load_file() {
  # Usage: __chief_load_file <source_file>
  #
  # Developer usage: Sources a file once, then refreshes the alias form of chief.* (see
  # __chief_alias_apply). __chief_load_library sets __CHIEF_ALIAS_DEFER and makes the alias
  # form once, after everything is loaded.
  #
  # Arguments:
  #   source_file - Path to the file to be sourced
  source "${1}"
  [[ -n ${__CHIEF_ALIAS_DEFER:-} ]] || __chief_alias_apply
}

# CHIEF_CFG_ALIAS (e.g. cf): define <alias>.* for every chief.* function and alias, calling the
# same code. Copies what is loaded in one pass instead of reading every file a second time.
function __chief_alias_apply() {
  [[ -n ${CHIEF_CFG_ALIAS:-} ]] || return 0
  local alias fns
  alias="$(__chief_lower "${CHIEF_CFG_ALIAS}")"
  if [[ ! "$alias" =~ ^[a-z][a-z0-9_-]*$ ]] || [[ "$alias" == chief ]]; then
    [[ "$alias" == chief ]] && return 0
    echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} CHIEF_CFG_ALIAS='${CHIEF_CFG_ALIAS}' isn't a valid name (a letter, then letters, digits, _ or -). No alias set." >&2
    return 1
  fi
  fns="$(compgen -A function chief.)"
  # declare -f prints each function's first line as "chief.name () " at column 0.
  [[ -n "$fns" ]] && eval "$(declare -f ${fns} | sed "s/^chief\.\([^ ]*\) () \$/${alias}.\1 () /")"
  eval "$(alias -p | sed -n "s/^alias chief\./alias ${alias}./p")"
}

function __chief_load_library() {
  # Usage: __chief_load_library [--verbose]
  # 
  # Developer usage: Loads Chief configuration and library files
  # - Sources configuration file first, then the library file
  # - Loads all available plugins from configured plugin directories
  # - Prints verbose output if --verbose flag is provided
  # - Used internally during Chief initialization
  #
  # Options:
  #   --verbose - Display detailed loading information
  
  # Optional keys: unset before re-sourcing config so removed/commented assignments do not stick.
  # An interactive shell has job control on. Pipelines while loading (sorting plugin
  # names, aliasing a file) make macOS bash print "child setpgid: Operation not
  # permitted". Turn it off for this reload only, then put it back.
  local __chief_monitor=false
  [[ $- == *m* ]] && __chief_monitor=true && set +m
  # chief.sh sets this. A caller that sourced the library directly did not, and
  # reloading then tried to source an empty path.
  [[ -n ${CHIEF_LIBRARY:-} ]] || CHIEF_LIBRARY="${CHIEF_PATH}/libs/core/chief_library.sh"
  # The alias form of chief.* is made once, at the end, not after each file.
  __CHIEF_ALIAS_DEFER=1
  # At start-up chief.sh has just sourced the config and this library: don't read them again.
  if [[ -z ${__CHIEF_STARTUP:-} ]]; then
    unset CHIEF_CFG_ALIAS
    if [[ -f ${CHIEF_CONFIG} ]] && __chief_source_if_valid "${CHIEF_CONFIG}" "this host's config ($(__chief_tilde "${CHIEF_CONFIG}"))"; then
      [[ -n ${__CHIEF_ALIAS_DEFER:-} ]] || __chief_alias_apply
    fi
    __chief_load_file ${CHIEF_LIBRARY}
  fi

  # Shared and personal settings from the shared repo, on top of this host's config.
  __chief_apply_layered_config
  # Old names still count until chief.config update rewrites the file.
  __chief_apply_config_renames
  # Anything still unset gets the template's default, as on a fresh install.
  __chief_apply_template_defaults
  # Shared and personal profile: once per shell, before any plugin loads.
  __chief_run_shared_profile

  # Set a default alias if none defined.
  if [[ -n ${CHIEF_CFG_ALIAS} ]]; then
    __chief_framework_print "aliased as ${CHIEF_CFG_ALIAS}." "$1"
  fi

  __chief_load_plugins 'core' "$1"
  __chief_load_plugins 'contrib' "$1"
  __chief_load_dev_tools "$1"

  if [[ -z ${CHIEF_CFG_PLUGINS_TYPE} ]]; then
    # If not set, default to local plugins.
    CHIEF_CFG_PLUGINS_TYPE=${CHIEF_DEFAULT_PLUGINS_TYPE}
  fi

  if [[ ${CHIEF_CFG_PLUGINS_TYPE} == "remote" ]]; then
    __chief_load_remote_plugins "$1"
  elif [[ ${CHIEF_CFG_PLUGINS_TYPE} == "local" ]]; then
    __chief_discover_shared_secrets_file
    __chief_load_plugins 'user' "$1"
  fi

  __chief_print_shared_secrets_summary "$1"
  unset __CHIEF_ALIAS_DEFER
  __chief_alias_apply
  # Tab completion for chief.* (and the alias form), after every command is defined.
  __chief_complete_register
  __chief_framework_print "library reloaded." "$1"
  # Job control was already off in a non-interactive shell. Restoring it only
  # when this reload turned it off keeps a successful reload from returning failure.
  # During first start-up (__CHIEF_STARTUP), leave monitor off: chief.sh still runs the
  # SSH spinner, update checks, hostname, and chief.on_startup (e.g. curl/wttr). Putting
  # job control back here makes macOS bash print "child setpgid: Operation not permitted"
  # for those. chief.sh restores it after __chief_run_on_startup.
  if $__chief_monitor && [[ -z ${__CHIEF_STARTUP:-} ]]; then
    set -m
  elif $__chief_monitor; then
    __CHIEF_STARTUP_RESTORE_MONITOR=1
  fi
}

# Is CHIEF_CFG_UPDATE_BRANCH in auto mode? Empty or "auto" = follow the checkout.
function __chief_update_branch_auto() {
  [[ -z "${CHIEF_CFG_UPDATE_BRANCH:-}" || "${CHIEF_CFG_UPDATE_BRANCH}" == auto ]]
}

# The branch Chief updates from. Auto mode (the default): whatever branch Chief's own checkout
# is on, so switching between dev and main is just "git -C ~/.chief switch dev" (or main) with
# no config change. On a tag or detached HEAD there's no branch to follow, so: main.
# A branch name in CHIEF_CFG_UPDATE_BRANCH pins it instead (and chief.update offers to switch).
function __chief_update_branch() {
  if __chief_update_branch_auto; then
    local branch
    branch="$(git -C "${CHIEF_PATH}" symbolic-ref --short -q HEAD 2>/dev/null)"
    echo "${branch:-main}"
  else
    echo "${CHIEF_CFG_UPDATE_BRANCH}"
  fi
}

function __chief_dev_tools_state() {
  # Usage: __chief_dev_tools_state
  #
  # Developer usage: Prints whether maintainer dev tools (libs/dev/plugins) may load:
  #   active  - Chief's checkout is on the dev branch and CHIEF_CFG_DEV_TOOLS=true
  #   off     - CHIEF_CFG_DEV_TOOLS is not true (the default)
  #   branch  - the switch is on, but the checkout is not on the dev branch (main, a tag, ...)
  #   missing - this checkout has no libs/dev/plugins (e.g. a release archive)
  [[ "${CHIEF_CFG_DEV_TOOLS:-false}" == true ]] || { echo off; return 0; }
  [[ -d "${CHIEF_PLUGINS_DEV}" ]] || { echo missing; return 0; }
  local branch
  branch="$(git -C "${CHIEF_PATH}" symbolic-ref --short -q HEAD 2>/dev/null)"
  if [[ "$branch" == dev ]]; then echo active; else echo branch; fi
}

function __chief_load_dev_tools() {
  # Usage: __chief_load_dev_tools [--verbose]
  #
  # Developer usage: Sources libs/dev/plugins/*_chief-plugin.sh only when __chief_dev_tools_state
  # is "active". Users (main branch, release archives, switch off) never get these functions.
  [[ "$(__chief_dev_tools_state)" == active ]] || return 0
  local plugin names="" base
  while IFS= read -r plugin; do
    [[ -n "$plugin" && -f "$plugin" ]] || continue
    __chief_load_file "$plugin"
    base="${plugin##*/}"
    names+="${names:+, }${CHIEF_COLOR_MAGENTA}${base%%_*}${CHIEF_NO_COLOR}"
  done < <(__chief_plugin_files "${CHIEF_PLUGINS_DEV}")
  [[ -n "$names" ]] && __chief_framework_print "dev: ${names}" "$1"
  return 0
}

function __chief_require_bash4() {
  # Usage: __chief_require_bash4 <command name>
  #
  # Developer usage: For commands that need Bash 4 (associative arrays). Returns 0 on Bash 4+;
  # otherwise prints an error naming the command and returns 1, so the command stops before
  # it changes anything.
  # - Test hook: CHIEF_TEST_BASH_VERSINFO_MAJOR overrides the detected major version.
  local major="${CHIEF_TEST_BASH_VERSINFO_MAJOR:-${BASH_VERSINFO[0]:-0}}"
  (( major >= 4 )) && return 0
  echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${1:-This command} needs Bash 4 or newer (this is Bash ${BASH_VERSION}). Nothing was changed." >&2
  echo -e "${CHIEF_COLOR_BLUE}On macOS:${CHIEF_NO_COLOR} brew install bash, then run it from that shell." >&2
  return 1
}

function __chief_switch_bash() {
  # Usage: __chief_switch_bash
  #
  # Developer usage: On Bash older than 4.0, replaces this shell with Homebrew's Bash when that is
  # 4.0 or newer. macOS keeps 3.2 at /bin/bash, and a terminal whose PATH doesn't have Homebrew
  # first (a non-login zsh, some editors) starts that one when you type "bash".
  # - Only for a shell someone is typing in: never for a script, "bash -c", or without a terminal,
  #   where exec would drop the command being run.
  # - A login shell stays one. Otherwise the new shell is a login shell only when ~/.bashrc doesn't
  #   load Chief (an older install, with "source ~/.bash_profile" typed by hand).
  # - CHIEF_CFG_BASH_WARN=false (you chose the old Bash) turns this off too.
  # - Returns 0 when there is nothing to do. Doesn't return when it switches.
  # - Test hooks: CHIEF_TEST_BASH_VERSINFO_MAJOR, and CHIEF_TEST_NEWER_BASH (the Bash to switch to).
  (( ${CHIEF_TEST_BASH_VERSINFO_MAJOR:-${BASH_VERSINFO[0]:-0}} < 4 )) || return 0
  [[ $- == *i* && -t 0 && -z "${BASH_EXECUTION_STRING:-}" ]] || return 0
  # "bash -i script": $0 is the script.
  local shell_name="${0##*/}"
  [[ "${shell_name#-}" == bash ]] || return 0
  [[ "${CHIEF_CFG_BASH_WARN:-true}" == "false" ]] && return 0

  local cand
  for cand in ${CHIEF_TEST_NEWER_BASH:+"$CHIEF_TEST_NEWER_BASH"} /opt/homebrew/bin/bash /usr/local/bin/bash; do
    [[ -x "$cand" ]] && "$cand" -c '(( BASH_VERSINFO[0] >= 4 ))' 2>/dev/null || continue
    if shopt -q login_shell || ! grep -qE '^[^#]*chief\.sh' "$HOME/.bashrc" 2>/dev/null; then
      exec "$cand" -l
    else
      exec "$cand"
    fi
  done
  return 0
}

function __chief_check_bash_version() {
  # Usage: __chief_check_bash_version
  #
  # Developer usage: Warns (never blocks) when Chief is loaded by a Bash older than 4.0.
  # - macOS ships Bash 3.2, which lacks 'declare -A' / 'declare -g' used by Chief and many plugins.
  #   Without this warning the only symptom is cryptic "declare: -A: invalid option" errors.
  # - Prints to stderr. Disable with CHIEF_CFG_BASH_WARN=false.
  # - Test hook: CHIEF_TEST_BASH_VERSINFO_MAJOR overrides the detected major version.
  local major="${CHIEF_TEST_BASH_VERSINFO_MAJOR:-${BASH_VERSINFO[0]:-0}}"
  (( major >= 4 )) && return 0
  [[ "${CHIEF_CFG_BASH_WARN:-true}" == "false" ]] && return 0

  local brew_bash="" cand
  for cand in /opt/homebrew/bin/bash /usr/local/bin/bash; do
    [[ -x "$cand" ]] && { brew_bash="$cand"; break; }
  done

  echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} Chief needs Bash 4.0+, but this shell is Bash ${BASH_VERSION:-unknown} (${BASH:-bash})." >&2
  echo -e "Some Chief plugins and commands will fail (e.g. ${CHIEF_COLOR_RED}declare: -A: invalid option${CHIEF_NO_COLOR})." >&2
  if [[ "$(uname -s)" == "Darwin" ]]; then
    echo -e "macOS ships Bash 3.2. To fix:" >&2
    if [[ -z "$brew_bash" ]]; then
      echo -e "  1. Install a current Bash:  ${CHIEF_COLOR_CYAN}brew install bash${CHIEF_NO_COLOR}" >&2
      if ! command -v brew >/dev/null 2>&1 && [[ ! -x /opt/homebrew/bin/brew && ! -x /usr/local/bin/brew ]]; then
        echo -e "     (No Homebrew yet? Install it first: ${CHIEF_COLOR_CYAN}https://brew.sh${CHIEF_NO_COLOR})" >&2
      fi
      brew_bash="/opt/homebrew/bin/bash"
    else
      echo -e "  1. A newer Bash is already installed at ${CHIEF_COLOR_CYAN}${brew_bash}${CHIEF_NO_COLOR}." >&2
    fi
    echo -e "  2. Make your terminal use it. Either set the terminal's command / shell to" >&2
    echo -e "     ${CHIEF_COLOR_CYAN}${brew_bash} -l${CHIEF_NO_COLOR}, or put this at the top of ~/.bash_profile:" >&2
    echo -e "       ${CHIEF_COLOR_GREEN}if [[ \$- == *i* ]] && (( BASH_VERSINFO[0] < 4 )) && [[ -x ${brew_bash} ]]; then exec ${brew_bash} -l; fi${CHIEF_NO_COLOR}" >&2
  else
    echo -e "Upgrade Bash with your package manager (for example: apt-get install bash, dnf install bash)." >&2
  fi
  echo -e "Silence this warning with: ${CHIEF_COLOR_CYAN}chief.config set -y BASH_WARN=false${CHIEF_NO_COLOR}" >&2
  return 0
}

function __chief_print() {
  # Usage: __chief_print <string> [--verbose]
  # 
  # Developer usage: Conditionally prints messages based on verbose setting
  # - Only prints if CHIEF_CFG_VERBOSE is true or --verbose flag is passed
  # - Used internally for debug and status messages
  # - Prevents output clutter when verbose mode is disabled
  #
  # Arguments:
  #   string - Message to print
  # Options:
  #   --verbose - Force printing regardless of CHIEF_CFG_VERBOSE setting  
  if __chief_true "${CHIEF_CFG_VERBOSE}" || [[ "${2}" == '--verbose' ]]; then
    echo -e "${1}"
  fi
}

function __chief_lower() {
  # Usage: __chief_lower <string>
  # 
  # Developer usage: Converts string to lowercase
  # - Used internally for case-insensitive string operations
  # - Primarily used for alias processing and string normalization
  #
  # Arguments:
  #   string - Text to convert to lowercase
  
  local valStr=$1
  if (( BASH_VERSINFO[0] >= 4 )); then
    valStr="${valStr,,}"
  else
    valStr=$(echo $valStr | awk '{print tolower($0)}')
  fi
  echo $valStr
}

function __chief_get_command_prefix() {
  # Usage: __chief_get_command_prefix
  # 
  # Developer usage: Returns the appropriate command prefix for help text
  # - Returns alias prefix if CHIEF_CFG_ALIAS is set (e.g., "cf.")
  # - Returns "chief." if no alias is configured
  # - Used internally by help functions to display correct command names
  #
  # Returns:
  #   string - Command prefix with trailing dot (e.g., "chief." or "cf.")
  
  if [[ -n ${CHIEF_CFG_ALIAS} ]]; then
    local alias=$(__chief_lower ${CHIEF_CFG_ALIAS})
    echo "${alias}."
  else
    echo "chief."
  fi
}

function __chief_upper() {
  # Usage: __upper <string>
  # 
  # Developer usage: Converts string to uppercase
  # - Used internally for case-insensitive string operations and formatting
  # - Utility function for string manipulation
  #
  # Arguments:
  #   string - Text to convert to uppercase
  
  local valStr=$1
  if (( BASH_VERSINFO[0] >= 4 )); then
    valStr="${valStr^^}"
  else
    valStr=$(echo $valStr | awk '{print toupper($0)}')
  fi
  echo $valStr
}

function __chief_get_tmpfile() {
  # Usage: __chief_get_tmpfile
  # 
  # Developer usage: Generates a unique temporary file path
  # - Creates a private temp file in $TMPDIR (or /tmp) with mktemp, mode 600, with no pipeline: the old
  #   cat /dev/urandom | tr | fold | head printed "Broken pipe" errors on some Linux systems
  #   when head closed the pipe, e.g. at start-up of non-interactive shells
  # - Returns the absolute path to the file; the caller removes it
  # - Used internally by __chief_load_file for alias processing
  #
  # Returns:
  #   Absolute path to a unique temporary file
  # Creates the file (mode 600, via mktemp) rather than just naming it, so nobody else can
  # read it or plant a link at that name first. The caller removes it.
  local tmp_file
  tmp_file="$(umask 077; mktemp "${TMPDIR:-/tmp}/chief.XXXXXXXX" 2>/dev/null)" || return 1
  echo "${tmp_file}"
}

function __chief_this_file() {
  # This is used inside a script like a Chief plugin file.
  # Usage: __chief_edit_file ${BASH_SOURCE[0]}
  # Reference: https://stackoverflow.com/a/9107028
  # 
  # Developer usage: Returns absolute path to the specified file
  # - Resolves relative paths to absolute paths
  # - Used internally for file path resolution in plugins
  # - Particularly useful for determining plugin file locations
  #
  # Arguments:
  #   file - Path to file (can be relative or absolute)
  #
  # Returns:
  #   Absolute path to the specified file
  # Every plugin calls this while loading: string operations, and a cd only when needed.
  local f="$1" dir="." base="$1"
  if [[ "$f" == */* ]]; then
    dir="${f%/*}" base="${f##*/}"
    [[ -n "$dir" ]] || dir="/"
  fi
  if [[ "$dir" == /* && "/${dir}/" != *"/./"* && "/${dir}/" != *"/../"* && "$dir" != *//* ]]; then
    echo "${dir%/}/${base}"
  else
    echo "$(cd "$dir" && pwd)/${base}"
  fi
}

# Edit a file and reload into memory if changed.
function __chief_has_vscode() {
  # Usage: __chief_has_vscode
  #
  # Check if VSCode CLI 'code' binary is available
  # Returns: 0 if available, 1 if not available
  command -v code >/dev/null 2>&1
}

# Resolve GUI editor command for --code/--vscode flag.
# Priority: CHIEF_CFG_EDITOR_GUI_CMD → cursor --wait → code --wait
# Returns: command string (e.g. "cursor --wait") or empty if none available
function __chief_get_gui_editor() {
  if [[ -n "${CHIEF_CFG_EDITOR_GUI_CMD}" ]]; then
    echo "${CHIEF_CFG_EDITOR_GUI_CMD}"
    return
  fi
  if command -v cursor >/dev/null 2>&1; then
    echo "cursor --wait"
    return
  fi
  if command -v code >/dev/null 2>&1; then
    echo "code --wait"
    return
  fi
  echo ""
}

function __chief_get_default_editor() {
  # Usage: __chief_get_default_editor
  # 
  # Determines the default editor to use with smart fallback logic
  # Priority: CHIEF_CFG_DEFAULT_EDITOR_PATH → $EDITOR → vim (if available) → vi
  # Returns: Editor command to use
  local editor_cmd="vi"  # ultimate fallback
  
  # Check Chief-specific editor configuration first
  if [[ -n "${CHIEF_CFG_DEFAULT_EDITOR_PATH}" ]]; then
    echo "${CHIEF_CFG_DEFAULT_EDITOR_PATH}"
    return
  fi
  
  # Check system $EDITOR environment variable
  if [[ -n "${EDITOR}" ]]; then
    echo "${EDITOR}"
    return
  fi
  
  # Check if vim is available, prefer it over vi
  if command -v vim >/dev/null 2>&1; then
    echo "vim"
    return
  fi
  
  # Final fallback to vi
  echo "vi"
}

# 0 on WSL. uname says Linux; the terminal that draws the prompt is the Windows client.
function __chief_is_wsl() {
  [[ -n ${WSL_DISTRO_NAME:-} || -n ${WSL_INTEROP:-} ]] && return 0
  [[ -r /proc/version ]] && grep -qi microsoft /proc/version 2>/dev/null
}

# Run an editor on a file. A missing command is an error, not a hang. On WSL,
# cursor/code --wait talks to the Windows client and often never returns, so the
# terminal editor is used instead. Usage: __chief_editor_run <command> <file>
function __chief_editor_run() {
  local editor="$1" file="$2" bin fallback
  bin="${editor%% *}"
  if [[ -z "$bin" ]] || ! command -v "$bin" >/dev/null 2>&1; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} editor not found: ${bin:-"(none)"}. Set CHIEF_CFG_DEFAULT_EDITOR_PATH or \$EDITOR." >&2
    return 1
  fi
  if __chief_is_wsl && [[ "$editor" == *"--wait"* && ( "$bin" == cursor || "$bin" == code ) ]]; then
    fallback="$(EDITOR= VISUAL= CHIEF_CFG_DEFAULT_EDITOR_PATH= __chief_get_default_editor)"
    echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} ${bin} --wait does not return on WSL (the Windows client never signals that the tab closed). Using ${fallback} instead." >&2
    editor="$fallback"
    bin="${editor%% *}"
    if ! command -v "$bin" >/dev/null 2>&1; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} editor not found: ${bin}." >&2
      return 1
    fi
  fi
  ${editor} "$file"
}

function chief.edit-file() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <file> [options]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Edit any file in your configured editor. When you save a change to a Chief file, it is
loaded again: your Chief config reloads Chief, and a plugin file (*_chief-plugin.sh) is
sourced. Any other file is only edited, never sourced.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  file           Path to the file to edit (required)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --vscode, -v   Use GUI editor (Cursor if available, else VSCode 'code'; config: CHIEF_CFG_EDITOR_GUI_CMD)
  -?, --help     Show this help message

${CHIEF_COLOR_GREEN}Features:${CHIEF_NO_COLOR}
- Detects file changes using timestamps
- Reloads Chief after a change to your config; sources a changed plugin file
- Other files (scripts, /etc/hosts, JSON, ...) are only edited, not sourced
- Respects CHIEF_CFG_DEFAULT_EDITOR_PATH, \$EDITOR, then falls back to vim/vi
- Works with any text file type
- Cross-platform compatible (Linux/macOS)

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME ~/.bashrc                    # Edit bashrc with configured editor
  $FUNCNAME ~/.bashrc --vscode           # Edit bashrc with Cursor/VSCode
  $FUNCNAME /path/to/script.sh           # Edit any shell script
  $FUNCNAME /etc/hosts                   # Edit system files (with sudo)

${CHIEF_COLOR_BLUE}Note:${CHIEF_NO_COLOR}
chief.bash_profile, chief.bashrc and chief.profile always source their file after a change.
"

  if [[ $1 == "-?" || $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  if [[ -z "$1" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} File path is required"
    __chief_help_print "${USAGE}"
    return 1
  fi

  local file="$1"
  local editor_option=""
  
  # Parse options
  case "$2" in
    --vscode|-v)
      editor_option="vscode"
      ;;
    "")
      # No option specified, use default
      ;;
    *)
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $2"
      __chief_help_print "${USAGE}"
      return 1
      ;;
  esac

  # Only Chief's own files are loaded after a change: the config (full reload) and plugin files
  # (sourced). Any other file is just edited: sourcing /etc/hosts or a JSON file would run it.
  local reload_option="none"
  if [[ -n "${CHIEF_CONFIG}" && "$file" -ef "${CHIEF_CONFIG}" ]] \
    || [[ "${file##*/}" == ".chief_shared-config.sh" ]]; then
    reload_option="reload"
  elif [[ "${file##*/}" == *"${CHIEF_PLUGIN_SUFFIX}" ]]; then
    reload_option="source"
  fi

  __chief_edit_file "$file" "$editor_option" "$reload_option"
}

# Internal function for file editing (used by public chief.edit-file and other functions)
function __chief_edit_file() {
  # Usage: __chief_edit_file <file> [editor_option] [reload_option]
  # Arguments:
  #   file - Path to the file to edit
  #   editor_option - Optional: 'vscode' to use VSCode, otherwise uses default editor
  #   reload_option - Optional: 'reload' reloads the entire Chief library; 'none' only edits;
  #                   empty or 'source' sources the file after a change
  local file=${1}
  local editor_option=${2}
  local date1
  local date2
  
  # Choose editor based on option and availability
  local editor_cmd
  if [[ "$editor_option" == "vscode" ]]; then
    editor_cmd="$(__chief_get_gui_editor)"
    if [[ -z "$editor_cmd" ]]; then
      echo -e "${CHIEF_COLOR_YELLOW}Warning: No GUI editor found (tried CHIEF_CFG_EDITOR_GUI_CMD, cursor, code). Falling back to default editor.${CHIEF_NO_COLOR}"
      editor_cmd="$(__chief_get_default_editor)"
    fi
  else
    editor_cmd="$(__chief_get_default_editor)"
  fi
  
  if [[ ${PLATFORM} == "MacOS" ]]; then
    date1=$(stat -L -f "%Sm" -t "%Y%m%dT%H%M%S" "$file")
    __chief_editor_run "$editor_cmd" "$file" || return 1
    date2=$(stat -L -f "%Sm" -t "%Y%m%dT%H%M%S" "$file")
  else
    date1=$(stat -L -c %y "$file")
    __chief_editor_run "$editor_cmd" "$file" || return 1
    date2=$(stat -L -c %y "$file")
  fi

  # Check if the file was actually modified before reloading
  if [[ ${date2} != ${date1} ]]; then
    # $2 is a display name for callers that pass one (not the editor option "vscode").
    local shown="${file##*/} file"
    [[ -n "${2}" && "${2}" != "vscode" ]] && shown="${2}"
    case "$3" in
      none)
        echo "${shown} was modified (not a Chief file, so not sourced)."
        return 0
        ;;
      reload)
        # Don't load a file that doesn't parse. Caller puts the previous copy back (return 2).
        __chief_shell_syntax "$file" || return 2
        __chief_load_library --verbose
        ;;
      *)
        __chief_shell_syntax "$file" || return 2
        __chief_load_file "${file}"
        ;;
    esac
    echo "${shown} was modified, therefore, reloaded."
    return 0 # Changes were made to the file.
  else
    return 1 # No changes made to the file.
  fi
}

# Helper function to check for local changes in plugins directory
__chief_check_plugins_local_changes() {
  # Check if plugins directory is a git repository and has local changes
  if [[ -d ${CHIEF_CFG_PLUGINS_PATH}/.git ]]; then
    cd "${CHIEF_CFG_PLUGINS_PATH}"
    local has_changes=$(git status -s)
    cd - > /dev/null 2>&1
    if [[ -n "$has_changes" ]]; then
      return 0  # Has local changes
    fi
  fi
  return 1  # No local changes or not a git repo
}

# 0 when the plugins clone exists and HEAD is the remote branch tip or ahead of it.
# 1 when the remote tip is different. 2 when the check could not be made
# (no clone, offline, bad URL). Start-up stays quiet on 0 and 2.
__chief_plugins_remote_current() {
  local branch repo remote_hash local_hash
  [[ -d "${CHIEF_CFG_PLUGINS_PATH}/.git" ]] || return 2
  branch="${CHIEF_CFG_PLUGINS_GIT_BRANCH:-${CHIEF_DEFAULT_PLUGINS_GIT_BRANCH}}"
  repo="${CHIEF_CFG_PLUGINS_GIT_REPO:-}"
  [[ -n "$repo" && -n "$branch" ]] || return 2
  remote_hash="$(git ls-remote --heads "$repo" "refs/heads/${branch}" 2>/dev/null | awk 'NR==1 { print $1 }')"
  [[ -n "$remote_hash" ]] || return 2
  local_hash="$(git -C "${CHIEF_CFG_PLUGINS_PATH}" rev-parse HEAD 2>/dev/null)"
  [[ -n "$local_hash" ]] || return 2
  [[ "$local_hash" == "$remote_hash" ]] && return 0
  # Ahead of the remote (its tip is already in HEAD, e.g. unpushed plugin commits): not an update.
  git -C "${CHIEF_CFG_PLUGINS_PATH}" merge-base --is-ancestor "$remote_hash" HEAD 2>/dev/null && return 0
  return 1
}

# Helper function to validate git repository access without cloning
__chief_validate_git_access() {
  # Usage: __chief_validate_git_access <repo_url> [branch]
  # Returns: 0 if access is valid, 1 if access fails
  local repo_url="$1"
  local branch="${2:-main}"
  
  if [[ -z "$repo_url" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error: Repository URL is required for git access validation.${CHIEF_NO_COLOR}"
    return 1
  fi
  
  # Test git access by doing a lightweight ls-remote operation
  echo "Testing git access to repository..."
  if git ls-remote --heads "$repo_url" "$branch" >/dev/null 2>&1; then
    echo -e "${CHIEF_COLOR_GREEN}✓ Git repository access validated successfully.${CHIEF_NO_COLOR}"
    return 0
  else
    echo -e "${CHIEF_COLOR_RED}✗ Failed to access git repository: $repo_url${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_YELLOW}This could be due to:${CHIEF_NO_COLOR}"
    echo -e "  - Invalid repository URL"
    echo -e "  - Network connectivity issues"
    echo -e "  - Authentication/permission problems"
    echo -e "  - Repository does not exist or branch '$branch' not found"
    return 1
  fi
}

# Helper function to backup existing local plugins directory
__chief_backup_local_plugins() {
  # Usage: __chief_backup_local_plugins <plugins_path>
  local plugins_path="$1"
  
  if [[ -z "$plugins_path" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error: Plugins path is required for backup.${CHIEF_NO_COLOR}"
    return 1
  fi
  
  if [[ ! -d "$plugins_path" ]]; then
    # Directory doesn't exist, nothing to backup
    return 0
  fi
  
  # Check if it's a git repository
  if [[ -d "$plugins_path/.git" ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Existing git repository detected at: $plugins_path${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_YELLOW}This directory will be replaced with the remote repository.${CHIEF_NO_COLOR}"
    return 0
  fi
  
  # Check if directory has any files
  if [[ -n "$(ls -A "$plugins_path" 2>/dev/null)" ]]; then
    local timestamp=$(date +"%Y%m%d_%H%M%S")
    local backup_path="${plugins_path}_backup_${timestamp}"
    
    echo -e "${CHIEF_COLOR_YELLOW}Local plugins directory exists and contains files.${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_BLUE}Creating backup: $backup_path${CHIEF_NO_COLOR}"
    
    if mv "$plugins_path" "$backup_path"; then
      echo -e "${CHIEF_COLOR_GREEN}✓ Local plugins backed up successfully to: $backup_path${CHIEF_NO_COLOR}"
      return 0
    else
      echo -e "${CHIEF_COLOR_RED}✗ Failed to backup local plugins directory.${CHIEF_NO_COLOR}"
      return 1
    fi
  fi
  
  # Directory exists but is empty, safe to remove
  rmdir "$plugins_path" 2>/dev/null || true
  return 0
}

# Discover portable shared secrets under the configured plugins directory (sets CHIEF_SECRETS_FILE; no output).
function __chief_discover_shared_secrets_file() {
  local dir_base secrets_path
  dir_base="$(__chief_shared_dir)"
  secrets_path=""
  if [[ -n "$dir_base" && -f "${dir_base}/.chief_shared-secrets" ]]; then
    secrets_path="${dir_base}/.chief_shared-secrets"
  elif [[ -n "$dir_base" && -f "${dir_base}/.chief_shared-vault" ]]; then
    secrets_path="${dir_base}/.chief_shared-vault"
  fi
  if [[ -n "$secrets_path" ]]; then
    export CHIEF_SECRETS_FILE="$secrets_path"
  else
    unset CHIEF_SECRETS_FILE
  fi
}

########################################################################
# Shared repo (solo or team): the repo folder, your identity, layered settings and profile
########################################################################
# A shared plugins repo can hold, next to the plugins (in CHIEF_CFG_PLUGINS_GIT_PATH, which may
# be deep inside the repo):
#   .chief_shared-config.sh    shared settings        users/<user>/config.sh   yours (team repo)
#   .chief_shared-profile.sh   shared start-up code   users/<user>/profile.sh  yours (team repo)
#   .chief_shared-secrets      shared secrets         users/<user>/secrets     yours (team repo)
# The shared files apply on every host using the repo: yours alone in a solo repo, everyone's
# in a team repo.
# <user> is CHIEF_CFG_USER: your Chief identity, the same on every host even when your login name
# differs. It's required once the repo is a team repo, i.e. its plugins folder has a users/
# folder (per-user files); a repo only you use, without users/, doesn't need it.

# The folder that holds plugins and shared files. Prints nothing when none is configured.
function __chief_shared_dir() {
  local d
  if [[ ${CHIEF_CFG_PLUGINS_TYPE} == "remote" && -n ${CHIEF_CFG_PLUGINS_GIT_PATH:-} ]]; then
    d="${CHIEF_CFG_PLUGINS_PATH}/${CHIEF_CFG_PLUGINS_GIT_PATH}"
  else
    d="${CHIEF_CFG_PLUGINS_PATH:-}"
  fi
  [[ -n "$d" ]] && printf '%s' "${d%/}"
}

# True for a team repo: the plugins folder has a users/ folder (per-user files). CHIEF_CFG_USER
# is required then. A repo without users/ (say, one person syncing their own hosts) is not a
# team repo, so Chief never asks for a user there.
function __chief_team_mode() {
  local dir
  dir="$(__chief_shared_dir)"
  [[ -n "$dir" && -d "$dir/users" ]]
}

# A usable user name: letters, digits, dot, underscore, dash.
function __chief_user_valid() {
  [[ "$1" =~ ^[A-Za-z0-9._-]+$ ]]
}

# Your personal folder in the shared repo (users/<CHIEF_CFG_USER>). Prints nothing when the user
# is unset or invalid, or there's no shared folder.
function __chief_user_dir() {
  local dir
  __chief_user_valid "${CHIEF_CFG_USER:-}" || return 1
  dir="$(__chief_shared_dir)"
  [[ -n "$dir" ]] || return 1
  printf '%s' "${dir}/users/${CHIEF_CFG_USER}"
}

# Settings that always come from this host's own config: where the repo is and who you are.
# Shared or personal settings can't change them (the repo can't redirect itself).
CHIEF_LOCAL_ONLY_SETTINGS="CHIEF_CFG_PLUGINS_TYPE CHIEF_CFG_PLUGINS_PATH CHIEF_CFG_PLUGINS_EXTRA_PATHS CHIEF_CFG_PLUGINS_GIT_REPO CHIEF_CFG_PLUGINS_GIT_BRANCH CHIEF_CFG_PLUGINS_GIT_PATH CHIEF_CFG_USER"

# A renamed setting keeps its value until chief.config update rewrites the file.
# A later layer that already sets the new name wins.
function __chief_apply_config_renames() {
  local line old new
  while IFS= read -r line; do
    [[ "$line" == *:* ]] || continue
    old="${line%%:*}"
    new="${line#*:}"
    [[ -n "$old" && -n "$new" ]] || continue
    [[ -n "${!new+x}" ]] && continue
    [[ -n "${!old+x}" ]] || continue
    printf -v "$new" '%s' "${!old}"
  done < <(__chief_get_config_renames)
  # Plugin id rename (openshift → k8s): until chief.config migrate rewrites the file, treat the
  # old name in disabled/enabled lists as the new one so the plugin stays off (or on) as before.
  local _v
  for _v in CHIEF_CFG_PLUGINS_DISABLED_CORE CHIEF_CFG_PLUGINS_DISABLED_USER CHIEF_CFG_PLUGINS_ENABLED_CONTRIB; do
    [[ -n "${!_v+x}" && "${!_v}" == *openshift* ]] || continue
    printf -v "$_v" '%s' "${!_v//openshift/k8s}"
  done
}

# Settings no layer set (not this host's config, the shared settings or yours) get the template's
# default, so a missing line behaves like a fresh install instead of an empty value: Chief tests
# its on/off settings with __chief_true, and an empty one counts as off. A host config can
# then leave out what the shared settings set and still get the default while the shared file
# isn't there yet. Not filled in: the local-only settings (where the repo is and CHIEF_CFG_USER
# describe this host, and the template's values are placeholders) and CHIEF_CFG_SSH_LOAD_KEYS
# (unset, it keeps the older rule: a set CHIEF_CFG_SSH_KEYS_PATH means load the keys).
function __chief_apply_template_defaults() {
  local tpl="${CHIEF_PATH}/templates/chief_config_template.sh" line var
  [[ -f "$tpl" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" =~ ^(CHIEF_CFG_[A-Z0-9_]+)= ]] || continue
    var="${BASH_REMATCH[1]}"
    [[ -n "${!var+x}" ]] && continue
    [[ " ${CHIEF_LOCAL_ONLY_SETTINGS} CHIEF_CFG_SSH_LOAD_KEYS " == *" ${var} "* ]] && continue
    eval "$line"
  done < "$tpl"
}

# 0 when <file> is valid Bash. On failure, prints bash's message and returns 1.
# <label> is the name in the error (the file's path when omitted).
# Usage: __chief_shell_syntax <file> [label]
function __chief_shell_syntax() {
  local file="$1" label="${2:-}" err
  [[ -f "$file" ]] || return 0
  err="$(bash -n "$file" 2>&1)" && return 0
  [[ -n "$label" ]] || label="$(__chief_tilde "$file")"
  echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${label} has a shell syntax error:" >&2
  printf '%s\n' "$err" >&2
  return 1
}

# Source <file> only when it parses. A syntax error is reported and the file is skipped,
# so one broken config or profile does not run and does not stop the rest of start-up.
# Usage: __chief_source_if_valid <file> <what>
function __chief_source_if_valid() {
  local file="$1" what="$2"
  [[ -f "$file" ]] || return 0
  if ! __chief_shell_syntax "$file" "$what"; then
    echo -e "  Not loaded. Fix the syntax, then open a new terminal." >&2
    return 1
  fi
  source "$file"
}

# Layer settings on top of this host's config: shared (.chief_shared-config.sh), then yours
# (users/<user>/config.sh). Later layers win; host exceptions go inside them with chief.host_is.
# Records the layers used in CHIEF_CONFIG_LAYERS (e.g. "local shared personal").
function __chief_apply_layered_config() {
  local dir user_dir var layers="local"
  local -A keep=()
  # Both folders come from this host's settings, before any layer can change them.
  dir="$(__chief_shared_dir)"
  user_dir="$(__chief_user_dir)"
  if [[ -z "$dir" ]]; then
    CHIEF_CONFIG_LAYERS="$layers"
    return 0
  fi
  for var in $CHIEF_LOCAL_ONLY_SETTINGS; do
    keep[$var]="${!var-__chief_unset__}"
  done
  if [[ -f "$dir/.chief_shared-config.sh" ]]; then
    if __chief_source_if_valid "$dir/.chief_shared-config.sh" "shared settings ($(__chief_tilde "$dir/.chief_shared-config.sh"))"; then
      __chief_restore_local_only keep
      layers+=" shared"
    fi
  fi
  if [[ -n "$user_dir" && -f "$user_dir/config.sh" ]]; then
    if __chief_source_if_valid "$user_dir/config.sh" "your settings ($(__chief_tilde "$user_dir/config.sh"))"; then
      __chief_restore_local_only keep
      layers+=" personal"
    fi
  fi
  CHIEF_CONFIG_LAYERS="$layers"
}

# Put back the local-only settings saved in the associative array named by $1.
function __chief_restore_local_only() {
  local -n __saved="$1"
  local var
  for var in $CHIEF_LOCAL_ONLY_SETTINGS; do
    if [[ "${__saved[$var]}" == "__chief_unset__" ]]; then
      unset "$var"
    else
      printf -v "$var" '%s' "${__saved[$var]}"
    fi
  done
}

# Run the shared and personal profiles: once per shell, before plugins load (so their exports are
# there when plugins load), and not again on chief.reload, like ~/.bash_profile.
# Records what ran in CHIEF_PROFILE_LAYERS (e.g. "shared personal").
function __chief_run_shared_profile() {
  [[ -n "${__CHIEF_PROFILE_RAN:-}" ]] && return 0
  __CHIEF_PROFILE_RAN=1
  local dir user_dir ran=""
  dir="$(__chief_shared_dir)"
  [[ -n "$dir" ]] || return 0
  if [[ -f "$dir/.chief_shared-profile.sh" ]]; then
    if __chief_source_if_valid "$dir/.chief_shared-profile.sh" "shared profile ($(__chief_tilde "$dir/.chief_shared-profile.sh"))"; then
      ran+=" shared"
    fi
  fi
  user_dir="$(__chief_user_dir)"
  if [[ -n "$user_dir" && -f "$user_dir/profile.sh" ]]; then
    if __chief_source_if_valid "$user_dir/profile.sh" "your profile ($(__chief_tilde "$user_dir/profile.sh"))"; then
      ran+=" personal"
    fi
  fi
  CHIEF_PROFILE_LAYERS="${ran# }"
}

function chief.host_is() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <pattern> [pattern...]
       if $FUNCNAME <pattern>; then ...; fi      (in a file)

${CHIEF_COLOR_RED}Not for the prompt:${CHIEF_NO_COLOR} a helper for the shared profile and shared config. Use it in
.chief_shared-profile.sh (chief.config profile) or .chief_shared-config.sh (chief.config shared),
or your own users/<you>/profile.sh and config.sh (--personal). At the prompt it prints nothing;
it only sets the exit status.

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
True (exit 0) when this host or login matches any pattern, so one shared file can hold
host- or login-specific blocks. Put ! in front for \"not this host\".

${CHIEF_COLOR_BLUE}Patterns:${CHIEF_NO_COLOR} (no @ = a host; with @ = login@host)
  build-01          the host build-01, any login
  'build-*'         any host whose name starts with build-
  'deploy@*'        the login deploy, on any host
  'deploy@build-01' the login deploy, only on build-01
  'root@*'          root shells, on any host
  '*@build-01'      any login on build-01 (same as build-01)
The host name is \$CHIEF_HOST if set, else the short hostname. The login is \$USER.
Wildcards * and ? work on both sides; quote patterns that have them. Several patterns
match if any one does. For the OS, test \$PLATFORM (MacOS / Linux) instead.

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  if $FUNCNAME my-laptop; then export BACKUP_DIR=~/backups; fi      # a machine
  if $FUNCNAME 'build-*' build-db; then alias ll='ls -alF'; fi       # a group of machines
  if $FUNCNAME 'deploy@*'; then export PATH=\"/opt/deploy/bin:\$PATH\"; fi  # an account
  if ! $FUNCNAME build-01; then alias deploy='echo not here'; fi    # NOT on build-01 (! negates)
  if ! $FUNCNAME 'build-*' 'root@*'; then ...; fi                     # on none of these

This host: $(__chief_host_name)  (as $(__chief_host_login)@$(__chief_host_name))
"
  if [[ $# -eq 0 || $1 == "-?" || $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    [[ $# -eq 0 ]] && return 2
    return 0
  fi
  local host who p
  host="$(__chief_host_name)"
  who="$(__chief_host_login)@${host}"
  for p in "$@"; do
    if [[ "$p" == *@* ]]; then
      # shellcheck disable=SC2053
      [[ "$who" == $p ]] && return 0
    else
      # shellcheck disable=SC2053
      [[ "$host" == $p ]] && return 0
    fi
  done
  return 1
}

# The host name chief.host_is matches: $CHIEF_HOST, else the short hostname.
function __chief_host_name() {
  if [[ -n "${CHIEF_HOST:-}" ]]; then
    printf '%s' "$CHIEF_HOST"
  elif [[ -n "${HOSTNAME:-}" ]]; then
    printf '%s' "${HOSTNAME%%.*}"
  else
    hostname -s 2>/dev/null || hostname
  fi
}

function __chief_host_login() {
  printf '%s' "${USER:-$(id -un 2>/dev/null)}"
}

# Commands queued by chief.on_startup; run once at the end of start-up.
# A plain assignment: global even when this file is sourced inside a function (chief.reload),
# and Bash-3.2-safe (declare -g is Bash 4.2+ and printed an error under macOS /bin/bash).
if ! declare -p CHIEF_ON_STARTUP >/dev/null 2>&1; then
  CHIEF_ON_STARTUP=()
fi

function chief.on_startup() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <command> [args...]

${CHIEF_COLOR_RED}Not for the prompt:${CHIEF_NO_COLOR} a helper for the shared profile. Use it in .chief_shared-profile.sh
(chief.config profile), your own users/<you>/profile.sh (chief.config profile --personal), or a
plugin file. At the prompt, start-up is over, so it just runs the command: the same as typing it.

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Run a command once, at the end of Chief's start-up (after plugins load), not on chief.reload.
Use it in .chief_shared-profile.sh or users/<you>/profile.sh for actions that need plugin
commands: those profiles run before plugins load, so the commands don't exist yet there.
(For secrets, use the CHIEF_CFG_SECRETS_LOAD setting instead: chief.secrets load -?)

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  One argument is run as shell code; several are run as one command with those arguments.

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME my_plugin.connect --quiet
  $FUNCNAME \"[[ \\\$- == *i* ]] && curl -s 'wttr.in/?0uq'\"
"
  if [[ $# -eq 0 || $1 == "-?" || $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    [[ $# -eq 0 ]] && return 2
    return 0
  fi
  local cmd
  if [[ $# -eq 1 ]]; then
    cmd="$1"
  else
    cmd="$(printf '%q ' "$@")"
  fi
  if [[ -n "${__CHIEF_STARTUP_DONE:-}" ]]; then
    eval "$cmd"
    return
  fi
  CHIEF_ON_STARTUP+=("$cmd")
}

# Run (and clear) the commands queued with chief.on_startup. Called at the end of chief.sh.
function __chief_run_on_startup() {
  local cmd
  for cmd in "${CHIEF_ON_STARTUP[@]}"; do
    eval "$cmd"
  done
  CHIEF_ON_STARTUP=()
  __CHIEF_STARTUP_DONE=1
}

# Warn (interactive shells) when a shared repo is in use but CHIEF_CFG_USER isn't usable, or
# your personal folder doesn't exist in the repo.
function __chief_user_check() {
  __chief_team_mode || return 0
  [[ $- == *i* ]] || return 0
  if [[ -z "${CHIEF_CFG_USER:-}" ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} CHIEF_CFG_USER isn't set, so your personal profile, secrets and settings aren't loaded. Set it with: ${CHIEF_COLOR_CYAN}chief.config set user <name>${CHIEF_NO_COLOR}" >&2
  elif ! __chief_user_valid "${CHIEF_CFG_USER}"; then
    echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} CHIEF_CFG_USER='${CHIEF_CFG_USER}' isn't a valid name (letters, digits, . _ -). Personal layers are off. Fix it with: ${CHIEF_COLOR_CYAN}chief.config set user <name>${CHIEF_NO_COLOR}" >&2
  else
    local user_dir
    user_dir="$(__chief_user_dir)"
    if [[ -n "$user_dir" && -d "$(__chief_shared_dir)" && ! -d "$user_dir" ]]; then
      echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} No personal folder for '${CHIEF_CFG_USER}' in the shared repo yet ($(__chief_tilde "$user_dir")). A typo? To start one: ${CHIEF_COLOR_CYAN}chief.config profile --personal${CHIEF_NO_COLOR}" >&2
    fi
  fi
}

# A path with $HOME shown as ~.
function __chief_tilde() {
  if [[ "$1" == "$HOME"/* ]]; then
    printf '~%s' "${1#"$HOME"}"
  else
    printf '%s' "$1"
  fi
}

# Print a yes/no question the one way Chief asks it: the question in yellow, then
# ([y]es or [N]o), y green and N red; the capital letter is the answer Enter gives.
# Only prints (no newline): the caller reads the answer.
# Usage: __chief_yn_prompt <question> [n|y]   (default answer, n when left out)
function __chief_yn_prompt() {
  if [[ "${2:-n}" == y ]]; then
    echo -ne "${CHIEF_COLOR_YELLOW}$1${CHIEF_NO_COLOR} ([${CHIEF_COLOR_GREEN}Y${CHIEF_NO_COLOR}]es or [${CHIEF_COLOR_RED}n${CHIEF_NO_COLOR}]o): "
  else
    echo -ne "${CHIEF_COLOR_YELLOW}$1${CHIEF_NO_COLOR} ([${CHIEF_COLOR_GREEN}y${CHIEF_NO_COLOR}]es or [${CHIEF_COLOR_RED}N${CHIEF_NO_COLOR}]o): "
  fi
}

# Ask a yes/no question on the terminal. Returns 1 for no, or when there's no terminal.
function __chief_confirm() {
  local reply
  { : </dev/tty; } 2>/dev/null || return 1
  __chief_yn_prompt "$1" >&2
  read -r reply </dev/tty
  [[ "$reply" =~ ^[Yy]([Ee][Ss])?$ ]]
}

# After editing a file in the shared repo, offer to commit and push it so other hosts get it.
# Usage: __chief_repo_offer_commit <file> <commit message> [edited:true|false]
# With edited=false (the editor closed without changes) it doesn't ask; if the file still has
# uncommitted changes from before, it only says how to share them.
function __chief_repo_offer_commit() {
  local file="$1" msg="$2" edited="${3:-true}" top rel share
  top="$(git -C "$(dirname "$file")" rev-parse --show-toplevel 2>/dev/null)" || return 0
  # A syntax error must not be committed: the next start-up on every host would skip the file.
  if ! __chief_shell_syntax "$file"; then
    echo -e "${CHIEF_COLOR_BLUE}Not committed.${CHIEF_NO_COLOR} Fix the syntax, then save again." >&2
    return 1
  fi
  if [[ -z "$(git -C "$top" status --porcelain -- "$file" 2>/dev/null)" ]]; then
    echo -e "${CHIEF_COLOR_BLUE}No changes to share.${CHIEF_NO_COLOR}"
    return 0
  fi
  rel="${file#"$top"/}"
  share="git -C $(__chief_tilde "$top") add '${rel}' && git -C $(__chief_tilde "$top") commit -m '${msg}' && git -C $(__chief_tilde "$top") push"
  if [[ "$edited" != "true" ]]; then
    echo -e "${CHIEF_COLOR_BLUE}No changes this time.${CHIEF_NO_COLOR} ${rel} still has earlier changes that aren't pushed. To share them: ${CHIEF_COLOR_CYAN}${share}${CHIEF_NO_COLOR}"
    return 0
  fi
  if __chief_confirm "Commit and push ${rel} to the shared repo now?"; then
    if git -C "$top" add -- "$file" && git -C "$top" commit -q -m "$msg" -- "$file" && git -C "$top" push -q; then
      echo -e "${CHIEF_COLOR_GREEN}Pushed${CHIEF_NO_COLOR} ${rel}. Other hosts get it with chief.plugin update."
    else
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Commit or push failed (see git's message above). The change is saved locally in ${top}." >&2
      return 1
    fi
  else
    echo -e "${CHIEF_COLOR_BLUE}Not pushed.${CHIEF_NO_COLOR} To share it later: ${CHIEF_COLOR_CYAN}${share}${CHIEF_NO_COLOR}"
  fi
}

# Set VAR=value in a config file without reloading (replaces an existing or commented-out line,
# else appends). The value is written double-quoted. Usage: __chief_config_write <file> <VAR> <value>
# Writes via a temp file + cp -f so it works when the shell has noclobber on (macOS/Linux/WSL;
# noclobber only blocks shell > redirects, not cp).
function __chief_config_write() {
  local file="$1" var="$2" value="$3" line out="" done=false q tmp
  q="${value//\\/\\\\}"; q="${q//\"/\\\"}"; q="${q//\$/\\\$}"; q="${q//\`/\\\`}"
  if [[ -f "$file" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      if ! $done && [[ "$line" =~ ^#?${var}= ]]; then
        out+="${var}=\"${q}\""$'\n'
        done=true
      else
        out+="${line}"$'\n'
      fi
    done < "$file"
  fi
  $done || out+="${var}=\"${q}\""$'\n'
  tmp="$(mktemp "${TMPDIR:-/tmp}/chief-config.XXXXXX")" || return 1
  # mktemp already created $tmp; >| overwrites it even when noclobber is on
  # (bash on macOS, Linux, WSL). Final install uses cp -f, which noclobber does not block.
  if ! printf '%s' "$out" >| "$tmp"; then
    rm -f "$tmp"
    return 1
  fi
  if ! command cp -f "$tmp" "$file"; then
    rm -f "$tmp"
    return 1
  fi
  rm -f "$tmp"
  return 0
}

# Open a file in the user's editor (GUI editor when $2 is "true"). Returns 0 if it changed.
function __chief_open_in_editor() {
  local file="$1" editor before after
  if [[ "$2" == "true" ]]; then
    editor="$(__chief_get_gui_editor)"
    [[ -z "$editor" ]] && editor="$(__chief_get_default_editor)"
  else
    editor="$(__chief_get_default_editor)"
  fi
  before="$(cksum < "$file" 2>/dev/null)"
  __chief_editor_run "$editor" "$file" || return 1
  after="$(cksum < "$file" 2>/dev/null)"
  [[ "$before" != "$after" ]]
}

# Resolve the shared or personal copy of a shared file and create it from a starter if missing.
# Usage: __chief_shared_file <shared-name> <personal-name> <personal:true|false> <starter-kind>
# starter-kind: profile | config. Prints two lines: the path, then (only if it created the file)
# the top folder it had to create, or the file itself when no folder was needed; empty otherwise.
# __chief_shared_edit uses that to undo an untouched starter.
function __chief_shared_file() {
  local shared_name="$1" personal_name="$2" personal="$3" kind="$4" dir user_dir file who made="" d
  dir="$(__chief_shared_dir)"
  if [[ -z "$dir" || ! -d "$dir" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} No shared plugins folder here. Point Chief at your repo first: chief.plugin repo <git-url>" >&2
    return 1
  fi
  if [[ "$personal" == "true" ]]; then
    if ! user_dir="$(__chief_user_dir)" || [[ -z "$user_dir" ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} CHIEF_CFG_USER isn't set (or isn't a valid name). Set it first: chief.config set user <name>" >&2
      return 1
    fi
    file="${user_dir}/${personal_name}"
    who="yours (users/${CHIEF_CFG_USER})"
  else
    file="${dir}/${shared_name}"
    who="shared (every host using this repo; in a team repo, everyone)"
  fi
  if [[ ! -f "$file" ]]; then
    # Remember the highest folder that doesn't exist yet, so an untouched starter can be undone.
    d="$(dirname "$file")"
    while [[ ! -d "$d" ]]; do made="$d"; d="$(dirname "$d")"; done
    [[ -z "$made" ]] && made="$file"
    mkdir -p "$(dirname "$file")" || return 1
    if [[ "$kind" == "profile" ]]; then
      cat > "$file" <<EOF
# Chief shared profile: ${who}.
# Runs once at the start of every shell on every host that uses this repo, before plugins load,
# like a shared ~/.bash_profile. chief.reload doesn't re-run it; open a new terminal instead.
# Order: shared profile, then personal (users/<you>/profile.sh, team repos), then each host's ~/.bash_profile.
#
#   Exports, PATH, aliases, functions:   put them here.
#   Only on some hosts:                  if chief.host_is my-laptop 'build-*'; then ...; fi
#   Only for one login (any host):       if chief.host_is 'deploy@*'; then ...; fi
#   Everywhere EXCEPT some hosts:        if ! chief.host_is my-laptop; then ...; fi   (! negates)
#   (No @ = a host name; with @ = login@host. Wildcards * ?. See chief.host_is -?)
#   After the banner:                    chief.on_startup "<shell code>"
#     This file runs before the banner. chief.on_startup queues the command and Chief
#     runs it once, after the banner, SSH keys, and the update checks. Not on chief.reload.
#     An if around the call decides whether to queue it. One argument is shell code.
#
# This is code that runs as you on every host. Anyone who can push to the repo can change it.

EOF
    else
      cat > "$file" <<EOF
# Chief shared settings: ${who}.
# Applied on every host that uses this repo, on top of that host's ~/.chief_config.sh.
# Order: host config, then shared (.chief_shared-config.sh), then personal (users/<you>/config.sh, team repos).
# Every setting is below, in the order of ~/.chief_config.sh (what each does is explained there).
# Remove the # to set one here; a commented one comes from each host's own config. Chief keeps
# the order (chief.config update). Put if-blocks and other code at the end.
#
# Host exceptions:  if chief.host_is my-laptop; then CHIEF_CFG_PROMPT=false; fi
# All hosts except:  if ! chief.host_is my-laptop; then CHIEF_CFG_PROMPT=true; fi   (! negates)
# Always from each host's own config (can't be set here): where the repo is (CHIEF_CFG_PLUGINS_TYPE,
# _PATH, _GIT_REPO, _GIT_BRANCH, _GIT_PATH) and CHIEF_CFG_USER. CHIEF_CFG_BASH_WARN is read before
# this file, so set it in each host's config too.

EOF
    fi
    echo -e "${CHIEF_COLOR_GREEN}Created${CHIEF_NO_COLOR} $(__chief_tilde "$file")" >&2
    if [[ "$made" == "${dir}/users" ]]; then
      echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} This adds the repo's first users/ folder, which makes it a team repo: once pushed, every host using it needs CHIEF_CFG_USER. For a repo only you use, run this without --personal; close the editor without changes and nothing is kept." >&2
    fi
  fi
  printf '%s\n%s\n' "$file" "$made"
}

# The valid values of a setting that isn't simply true/false, for the shared settings files and tab completion.
# Usage: __chief_setting_values <CHIEF_CFG_NAME>
function __chief_setting_values() {
  local names f where
  case "$1" in
    CHIEF_CFG_BANNER_STYLE) echo "full | compact" ;;
    CHIEF_CFG_BANNER_ICONS) echo "true | nerd | false" ;;
    CHIEF_CFG_BANNER_INDICATORS) echo "any of: alias plugins tracking secrets (in order); \"\" for none" ;;
    CHIEF_CFG_UPDATE_BRANCH) echo "auto | main | dev | <branch>" ;;
    CHIEF_CFG_PLUGIN_TEMPLATE) echo "<path to a plugin template file>" ;;
    CHIEF_CFG_PLUGINS_DISABLED_CORE|CHIEF_CFG_PLUGINS_ENABLED_CONTRIB)
      where=core; [[ $1 == *CONTRIB ]] && where=contrib
      names=""
      for f in "${CHIEF_PATH}/libs/${where}/plugins/"*_chief-plugin.sh; do
        [[ -f "$f" ]] && f="${f##*/}" && names+="${names:+ }${f%_chief-plugin.sh}"
      done
      echo "any of: ${names}" ;;
    CHIEF_CFG_PLUGINS_DISABLED_USER) echo "names of your plugins (chief.plugin status)" ;;
    CHIEF_CFG_PROMPT_STYLE) echo "chief | legacy" ;;
    CHIEF_CFG_BLESH_TAB_STYLE) echo "bash | menu" ;;
    CHIEF_CFG_PROMPT_HOST|CHIEF_CFG_PROMPT_USER) echo "always | never | auto (only over SSH or as root)" ;;
    CHIEF_CFG_PROMPT_CLOCK) echo "24 | 12" ;;
    CHIEF_CFG_DEFAULT_EDITOR_PATH) echo "an editor command, e.g. vim or nano" ;;
    CHIEF_CFG_EDITOR_GUI_CMD) echo "a GUI editor command that waits, e.g. \"code --wait\"" ;;
    CHIEF_CFG_SSH_KEYS_PATH) echo "<folder with your *.key files>" ;;
    CHIEF_CFG_SECRETS_LOAD) echo "false | true | saved" ;;
    CHIEF_CFG_ALIAS) echo "<a short name for chief.*, e.g. cf>" ;;
  esac
}

# The settings a shared or personal settings file can hold, in the template's order and under
# its section names: one "S<TAB>section" or "V<TAB>VAR<TAB>default line<TAB>options" line each.
# options is empty for a true/false setting. Local-only settings (where the repo is,
# CHIEF_CFG_USER) and CHIEF_CFG_BASH_WARN (read before these files) are left out.
function __chief_shared_settings_skeleton() {
  awk -v skip=" ${CHIEF_LOCAL_ONLY_SETTINGS} CHIEF_CFG_BASH_WARN " '
    /^#+$/ { next }
    /^# [A-Z][A-Z0-9 &\/()-]+$/ { hdr = substr($0, 3); next }
    /^#?[[:space:]]*(export[[:space:]]+)?CHIEF_CFG_[A-Za-z0-9_]+=/ {
      line = $0; sub(/^#?[[:space:]]*(export[[:space:]]+)?/, "", line)
      name = line; sub(/=.*/, "", name)
      if (index(skip, " " name " ") || seen[name]++) next
      if (hdr != "") { printf "S\t%s\n", hdr; hdr = "" }
      printf "V\t%s\t%s\n", name, line
    }
  ' "${CHIEF_PATH}/templates/chief_config_template.sh" | while IFS=$'\t' read -r kind a b; do
    if [[ $kind == V ]]; then
      printf 'V\t%s\t%s\t%s\n' "$a" "$b" "$(__chief_setting_values "$a")"
    else
      printf 'S\t%s\n' "$a"
    fi
  done
}

# Rewrite a shared or personal settings file to match the template, like chief.config update
# does for ~/.chief_config.sh, but short: the file's own header, then every setting in the
# template's order under its section name. A setting the file sets keeps its line; the rest
# are commented out with the template's default. A setting that isn't true/false has its
# options in a comment above it. Anything else (if-blocks, exports, your comments) is kept, in
# its order, at the end, so it still runs after the plain settings. Old setting names are
# renamed. Returns 0 when it changed the file. Usage: __chief_shared_settings_refresh <file>
function __chief_shared_settings_refresh() {
  local file="$1" tmp skel rc=1
  [[ -f "$file" && -w "$file" ]] || return 1
  skel="$(umask 077; mktemp "${TMPDIR:-/tmp}/chief-settings.XXXXXX")" || return 1
  tmp="$(umask 077; mktemp "${TMPDIR:-/tmp}/chief-settings.XXXXXX")" || { rm -f "$skel"; return 1; }
  # mktemp already created these files. >| overwrites them when noclobber is on
  # (oh-my-bash, and many WSL shells). A plain > stops here with
  # "cannot overwrite existing file".
  if __chief_shared_settings_skeleton >| "$skel" && [[ -s "$skel" ]] &&
     RENAMES="$(__chief_get_config_renames | tr '\n' ' ')" RETIRED="$(__chief_get_config_retired | tr '\n' ' ')" awk -F'\t' '
      # Shell blocks are counted on the code only: a comment ("" for none) is not a loop.
      function code(s) { if (s ~ /^[ \t]*#/) return ""; sub(/[ \t]#.*$/, "", s); return s }
      function opens(s,   n, t) { n = 0; s = code(s); t = " " s " "
        n += gsub(/[;&|( \t](if|case|for|while|until)[ \t]/, "&", t)
        if (s ~ /\{[ \t]*$/) n++
        return n }
      function closes(s,   n, t) { n = 0; s = code(s); t = " " s " "
        n += gsub(/[;& \t](fi|esac|done)[; \t)]/, "&", t)
        if (s ~ /^[ \t]*\}/) n++
        return n }
      function flush(   i) { for (i = 1; i <= np; i++) other[++no] = pend[i]; np = 0 }
      FNR == NR {   # the skeleton
        if ($1 == "V") { known[$2] = 1 }
        sk[++nsk] = $0; next
      }
      FNR == 1 {
        n = split(ENVIRON["RENAMES"], rr, " ")
        for (i = 1; i <= n; i++) { split(rr[i], p, ":"); ren[p[1]] = p[2] }
        n = split(ENVIRON["RETIRED"], rr, " ")
        for (i = 1; i <= n; i++) retired[rr[i]] = 1
        inhdr = 1
      }
      {
        line = $0
        # The header: the comments at the top, up to the first setting or section name.
        if (inhdr) {
          if (line ~ /^[ \t]*$/ || (line ~ /^#/ && line !~ /^#[ \t]*(export[ \t]+)?CHIEF_CFG_[A-Za-z0-9_]+=/ && line !~ /^# [A-Z][A-Z0-9 &\/()-]+$/ && line !~ /^# ---- /)) {
            hdr[++nh] = line; next
          }
          inhdr = 0
        }
        if (depth > 0 || opens(line) > 0) {
          flush()
          other[++no] = line
          depth += opens(line) - closes(line); if (depth < 0) depth = 0
          next
        }
        if (line ~ /^(export[ \t]+)?CHIEF_CFG_[A-Za-z0-9_]+=/) {
          v = line; sub(/^export[ \t]+/, "", v); name = v; sub(/=.*/, "", name)
          if (name in ren) { sub("^" name, ren[name], v); name = ren[name] }
          if (name in known) { set[name] = v; np = 0; next }
          if (name in retired) { np = 0; next }
          flush(); other[++no] = line; next
        }
        # What Chief writes itself is written again: commented settings, section names,
        # option notes, separators, and the old settings list.
        if (line ~ /^#[ \t]*(export[ \t]+)?CHIEF_CFG_[A-Za-z0-9_]+=/) { np = 0; next }
        if (line ~ /^# [A-Z][A-Z0-9 &\/()-]+$/ ||
            line ~ /^#+$/ || line ~ /^# Options: / || line ~ /^# ---- / || line ~ /^# Defaults shown\. / ||
            line ~ /^[ \t]*$/) next
        # A comment goes with what comes next: dropped above a setting (its Options line
        # says enough), kept above your own code.
        if (line ~ /^[ \t]*#/) { pend[++np] = line; next }
        flush(); other[++no] = line
      }
      END {
        while (nh > 0 && hdr[nh] ~ /^[ \t]*$/) nh--
        for (i = 1; i <= nh; i++) print hdr[i]
        for (i = 1; i <= nsk; i++) {
          split(sk[i], f, "\t")
          if (f[1] == "S") { print ""; print "# " f[2]; continue }
          if (f[4] != "") print "# Options: " f[4]
          print ((f[2] in set) ? set[f[2]] : "#" f[3])
        }
        if (no > 0) {
          print ""; print "# ---- Your own code (kept as written; it runs after the settings above) ----"
          for (i = 1; i <= no; i++) print other[i]
        }
      }
    ' "$skel" "$file" >| "$tmp" && bash -n "$tmp" 2>/dev/null; then
    cmp -s "$tmp" "$file" || { cat "$tmp" >| "$file" && rc=0; }
  fi
  rm -f "$tmp" "$skel"
  return $rc
}

# Open a shared file (from __chief_shared_file) in the editor. Returns 0 if it changed.
# If Chief just created it and the editor closed without changes, remove the starter (and any
# folder made for it, such as users/<you>/), so a quick look leaves the repo as it was. Without
# that, an untouched users/<you>/ would turn a solo repo into a team repo.
# Usage: __chief_shared_edit <file> <made> <gui:true|false>
function __chief_shared_edit() {
  local file="$1" made="$2" gui="$3"
  __chief_open_in_editor "$file" "$gui" && return 0
  if [[ -n "$made" ]]; then
    if [[ "$made" == "$file" ]]; then
      rm -f -- "$file"
    else
      rm -rf -- "$made"
    fi
    echo -e "${CHIEF_COLOR_BLUE}No changes,${CHIEF_NO_COLOR} so $(__chief_tilde "$file") wasn't kept."
  fi
  return 1
}

# Help is a literal -? or --help. Checked with [[ ]] so a ? in a case pattern
# cannot fall through into the editor. Returns 0 when one of the arguments is help.
function __chief_shared_wants_help() {
  local arg
  for arg in "$@"; do
    [[ "$arg" == "-?" || "$arg" == "--help" ]] && return 0
  done
  return 1
}

# Edit the shared profile, or the personal one with --personal.
function __chief_shared_profile_edit() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.config profile [--personal] [--code]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Edit .chief_shared-profile.sh in the plugins repo: start-up code for every host
that uses the repo. Closing the editor with no changes asks nothing. A save
offers to commit and push. A syntax error (an empty if, a missing fi) is reported,
the previous copy is put back, and nothing is committed or run at start-up.
--personal edits users/\$CHIEF_CFG_USER/profile.sh instead: your start-up code on every host.

${CHIEF_COLOR_GREEN}Files:${CHIEF_NO_COLOR}
  (default)   .chief_shared-profile.sh
  --personal  users/\$CHIEF_CFG_USER/profile.sh

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --personal      Edit your profile instead of the shared one
  --code          Use the GUI editor (Cursor or VS Code)
  -?, --help      Show this help

${CHIEF_COLOR_CYAN}Config/profile helpers:${CHIEF_NO_COLOR} (for these files, not the prompt; each has -?)
  if chief.host_is build-01; then ...; fi        only on build-01
  if ! chief.host_is 'build-*'; then ...; fi     everywhere but the build hosts
  chief.on_startup my_plugin.connect --quiet     after plugins load

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.config profile
  chief.config profile --personal
"
  if __chief_shared_wants_help "$@"; then
    __chief_help_print "${USAGE}"
    return 0
  fi
  local personal=false gui=false arg file
  for arg in "$@"; do
    case "$arg" in
      --personal) personal=true ;;
      --code|--vscode) gui=true ;;
      *) echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $arg" >&2; __chief_help_print "${USAGE}"; return 1 ;;
    esac
  done
  local out made edited=true before=""
  out="$(__chief_shared_file .chief_shared-profile.sh profile.sh "$personal" profile)" || return 1
  { IFS= read -r file; IFS= read -r made; } <<< "$out"
  # command cp -f: mktemp already created the copy. A cp -i alias would ask to overwrite it.
  [[ -f "$file" ]] && before="$(umask 077; mktemp "${TMPDIR:-/tmp}/chief-config.XXXXXX")" && command cp -f "$file" "$before" 2>/dev/null
  if ! __chief_shared_edit "$file" "$made" "$gui"; then
    [[ -n "$made" ]] && { rm -f "$before"; return 0; }
    edited=false
  fi
  if ! __chief_shell_syntax "$file"; then
    if [[ "$edited" == true && -n "$made" ]]; then
      if [[ "$made" == "$file" ]]; then rm -f -- "$file"; else rm -rf -- "$made"; fi
      echo -e "${CHIEF_COLOR_BLUE}Not kept.${CHIEF_NO_COLOR} Nothing was committed, and it will not run at start-up." >&2
    elif [[ "$edited" == true && -n "$before" && -f "$before" ]]; then
      command cp -f "$before" "$file"
      echo -e "${CHIEF_COLOR_BLUE}Put back${CHIEF_NO_COLOR} the copy from before this edit. Nothing was committed, and it will not run at start-up." >&2
    else
      echo -e "${CHIEF_COLOR_BLUE}Not committed or loaded.${CHIEF_NO_COLOR} Fix the syntax, then save again." >&2
    fi
    rm -f "$before"
    return 1
  fi
  rm -f "$before"
  __chief_repo_offer_commit "$file" "profile: update $($personal && echo "${CHIEF_CFG_USER}'s" || echo shared) profile" "$edited"
  $edited && echo -e "${CHIEF_COLOR_BLUE}Applies at start-up:${CHIEF_NO_COLOR} open a new terminal to use it (chief.reload doesn't re-run profiles)."
}

# Edit the shared settings, or the personal ones with --personal.
function __chief_shared_config_command() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.config shared [--personal] [--code]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Edit .chief_shared-config.sh in the plugins repo: Chief settings for every host
that uses the repo. Closing the editor with no changes asks nothing. A save
offers to commit and push. A syntax error is reported, the previous copy is put
back, and nothing is committed or loaded. --personal edits users/\$CHIEF_CFG_USER/config.sh
instead: your settings on every host. This host's own config stays chief.config.

${CHIEF_COLOR_GREEN}Files:${CHIEF_NO_COLOR}
  (default)   .chief_shared-config.sh
  --personal  users/\$CHIEF_CFG_USER/config.sh

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --personal      Edit your settings instead of the shared ones
  --code          Use the GUI editor (Cursor or VS Code)
  -?, --help      Show this help

${CHIEF_COLOR_CYAN}Config/profile helpers:${CHIEF_NO_COLOR} (for these files, not the prompt; see chief.host_is -?)
  if chief.host_is build-01; then CHIEF_CFG_PROMPT_RIGHT=true; fi  only on build-01
  if ! chief.host_is 'root@*'; then CHIEF_CFG_PROMPT_RIGHT=true; fi  not in root shells

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.config shared
  chief.config shared --personal
"
  if __chief_shared_wants_help "$@"; then
    __chief_help_print "${USAGE}"
    return 0
  fi
  local personal=false gui=false arg
  for arg in "$@"; do
    case "$arg" in
      --personal) personal=true ;;
      --code|--vscode) gui=true ;;
      *) echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $arg" >&2; __chief_help_print "${USAGE}"; return 1 ;;
    esac
  done
  __chief_shared_config_edit "$personal" "$gui"
}

# Edit the shared (or, with personal=true, your own) settings file in the shared repo, reload,
# and offer to commit and push. Used by chief.config shared.
# Usage: __chief_shared_config_edit <personal:true|false> <gui:true|false>
function __chief_shared_config_edit() {
  local personal="$1" gui="$2" out file made edited=true
  out="$(__chief_shared_file .chief_shared-config.sh config.sh "$personal" config)" || return 1
  { IFS= read -r file; IFS= read -r made; } <<< "$out"
  # Settings in the template's order, unset ones commented (a new file gets them now too).
  local listed=false
  __chief_shared_settings_refresh "$file" && [[ -z "$made" ]] && listed=true
  local before=""
  # command cp -f: mktemp already created $before. A cp -i alias (oh-my-bash's
  # cp -iv) then asks to overwrite it, and 2>/dev/null hides the question, so
  # chief.config shared waits forever.
  [[ -f "$file" ]] && before="$(umask 077; mktemp "${TMPDIR:-/tmp}/chief-config.XXXXXX")" && command cp -f "$file" "$before" 2>/dev/null
  if __chief_shared_edit "$file" "$made" "$gui"; then
    if ! __chief_shell_syntax "$file"; then
      if [[ -n "$made" ]]; then
        if [[ "$made" == "$file" ]]; then rm -f -- "$file"; else rm -rf -- "$made"; fi
        echo -e "${CHIEF_COLOR_BLUE}Not kept.${CHIEF_NO_COLOR} Nothing was committed, and it will not be loaded." >&2
      elif [[ -n "$before" && -f "$before" ]]; then
        command cp -f "$before" "$file"
        echo -e "${CHIEF_COLOR_BLUE}Put back${CHIEF_NO_COLOR} the copy from before this edit. Nothing was committed, and it will not be loaded." >&2
      fi
      rm -f "$before"
      return 1
    fi
    __chief_load_library >/dev/null 2>&1 && echo -e "${CHIEF_COLOR_GREEN}Settings reloaded.${CHIEF_NO_COLOR} (Prompt, ls-color and banner start-up settings need a new terminal.)"
    ! $personal && [[ -n "$before" ]] && __chief_config_override_warn shared "$file" "$before"
  else
    [[ -n "$made" ]] && { rm -f "$before"; return 0; }
    edited=false
    if ! __chief_shell_syntax "$file"; then
      echo -e "${CHIEF_COLOR_BLUE}Not committed or loaded.${CHIEF_NO_COLOR} Fix the syntax, then save again." >&2
      rm -f "$before"
      return 1
    fi
    # No edits, but Chief put the settings in the template's order: that's a change to share.
    if $listed; then
      echo -e "${CHIEF_COLOR_BLUE}Chief updated${CHIEF_NO_COLOR} $(__chief_tilde "$file"): settings in the template's order."
      edited=true
    fi
  fi
  rm -f "$before"
  __chief_repo_offer_commit "$file" "config: update $($personal && echo "${CHIEF_CFG_USER}'s" || echo shared) settings" "$edited"
}

# Terminal width for wrapping help. A stale $COLUMNS that is wider than the
# terminal would soft-wrap too late, and the terminal would hard-wrap on top.
# Use the narrower of the two when both are known.
__chief_term_cols() {
  local cols="" envc="" ttyc=""
  if [[ "${COLUMNS:-}" =~ ^[0-9]+$ && "${COLUMNS}" -ge 40 ]]; then
    envc="${COLUMNS}"
  fi
  ttyc="$(tput cols 2>/dev/null || true)"
  [[ "$ttyc" =~ ^[0-9]+$ && "$ttyc" -ge 40 ]] || ttyc=""
  if [[ -n "$envc" && -n "$ttyc" ]]; then
    if (( envc < ttyc )); then cols="$envc"; else cols="$ttyc"; fi
  else
    cols="${envc:-${ttyc:-80}}"
  fi
  printf '%s\n' "$cols"
}

__chief_strip_ansi() {
  printf '%s' "$1" | sed $'s/\033\\[[0-9;]*m//g'
}

# Break one plain line on whitespace. A word is never cut. A bracketed option
# and its argument ([--branch <branch>]) stay one unit when they contain spaces.
# Continuation lines of "Usage:" line up under the text after the label.
# An option row continues under the description: the first run of two or more
# spaces, not the last (a greedy match jumps too far when the description
# itself has a wide gap). No printed line is longer than cols, except a single
# word that is already longer than the terminal.
__chief_wrap_plain() {
  local text="$1" cols="$2"
  local cont=0 start_pad="" rest="$text" word joined line="" pad=""
  local -a tokens=()

  if [[ "$text" =~ ^([[:space:]]*)Usage:[[:space:]] ]]; then
    cont=${#BASH_REMATCH[0]}
  elif [[ "$text" =~ ^([[:space:]]*)(([^[:space:]]+[[:space:]])*)([^[:space:]]+)([[:space:]]{2,}) ]]; then
    # First wide gap only. The repeated group allows a single space, so it
    # cannot jump to a later gap inside the description.
    cont=$(( ${#BASH_REMATCH[1]} + ${#BASH_REMATCH[2]} + ${#BASH_REMATCH[4]} + ${#BASH_REMATCH[5]} ))
  elif [[ "$text" =~ ^([[:space:]]*)(-[^[:space:]]+|<[^[:space:]]+>)([[:space:]]+<[^[:space:]]+>)?[[:space:]] ]]; then
    cont=${#BASH_REMATCH[0]}
  elif [[ "$text" =~ ^([[:space:]]+) ]]; then
    cont=${#BASH_REMATCH[1]}
  fi
  if (( cont > cols - 16 )); then
    cont=0
  fi

  if [[ "$rest" =~ ^([[:space:]]+) ]]; then
    start_pad="${BASH_REMATCH[1]}"
    rest="${rest:${#start_pad}}"
  fi
  while [[ -n "$rest" ]]; do
    if [[ "$rest" =~ ^[[:space:]]+ ]]; then
      rest="${rest:${#BASH_REMATCH[0]}}"
      continue
    fi
    if [[ "$rest" == \[* && "$rest" =~ ^(\[[^]]*\]) ]]; then
      tokens+=("${BASH_REMATCH[1]}")
      rest="${rest:${#BASH_REMATCH[1]}}"
      continue
    fi
    if [[ "$rest" =~ ^([^[:space:]]+) ]]; then
      tokens+=("${BASH_REMATCH[1]}")
      rest="${rest:${#BASH_REMATCH[1]}}"
      continue
    fi
    break
  done

  pad="$start_pad"
  for word in "${tokens[@]}"; do
    if [[ -z "$line" ]]; then
      joined="${pad}${word}"
    else
      joined="${line} ${word}"
    fi
    if (( ${#joined} <= cols )); then
      line="$joined"
      continue
    fi
    [[ -n "$line" ]] && printf '%s\n' "$line"
    pad="$(printf '%*s' "$cont" '')"
    if (( ${#word} <= cols && ${#pad} + ${#word} > cols )); then
      pad=""
    fi
    line="${pad}${word}"
  done
  [[ -n "$line" ]] && printf '%s\n' "$line"
}

# Print help so long lines wrap on a word, not in the middle of one.
__chief_print_wrapped() {
  local cols line plain
  cols="$(__chief_term_cols)"
  while IFS= read -r line || [[ -n "$line" ]]; do
    plain="$(__chief_strip_ansi "$line")"
    if ((${#plain} <= cols)); then
      printf '%s\n' "$line"
    elif [[ "$plain" == Usage:* ]]; then
      local wrapped first=1 piece
      first=1
      while IFS= read -r piece; do
        if [[ "$first" -eq 1 ]]; then
          printf '%b%s\n' "${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR}" "${piece#Usage:}"
          first=0
        else
          printf '%s\n' "$piece"
        fi
      done < <(__chief_wrap_plain "$plain" "$cols")
    else
      __chief_wrap_plain "$plain" "$cols"
    fi
  done < <(echo -e "$1")
}

function __chief_plugin_repo() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.plugin repo <git-url> [--path <folder>] [--user <name>] [--branch <branch>] [--dir <clone-dir>]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Adopt a shared plugins repo on this host in one step: clone it, point Chief at it, set your Chief identity, and pick up the shared plugins, settings, profile and secrets it holds.
Safe to re-run. If this host already uses that repo, folder, and user, it reports that and changes nothing. On a new machine, tools/install.sh --repo does the same as part of installing Chief. --path is optional. The default is the repo root. Leave it out for a dedicated Chief plugins repo. Pass it only when Chief's files are a subfolder of a repo that also holds other things.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  <git-url>       The repo, for example git@github.com:yourusername/my-plugins.git
  --path <folder> Optional. Default: the repo root. Pass it only for a subfolder of a repo that also holds other things, for example bash/plugins.
  --user <name>   Your Chief identity: the folder users/<name>/ in the repo, the same on every host even when your login name differs. Needed when the repo has a users/ folder (a team repo). Asked for when there is a terminal.
  --branch <b>    Branch to use (default: the repo's default branch)
  --dir <dir>     Where to clone it (default: \$CHIEF_CFG_PLUGINS_PATH or ~/chief_plugins). If that folder already has local plugins and is not a clone of this repo, it is moved aside to <dir>_backup_<timestamp> before cloning.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  Dedicated repo, files at the root:
  chief.plugin repo git@github.com:yourusername/my-plugins.git --user alice
  Subfolder of a repo that also holds other things:
  chief.plugin repo git@github.com:yourusername/dotfiles.git --path bash/plugins --user alice
"
  local url="" path="" user="" branch="" dir="" user_flag=false branch_flag=false
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -\?|--help) __chief_print_wrapped "${USAGE}"; return 0 ;;
      --path) path="$2"; shift 2 ;;
      --path=*) path="${1#--path=}"; shift ;;
      --user) user="$2"; user_flag=true; shift 2 ;;
      --user=*) user="${1#--user=}"; user_flag=true; shift ;;
      --branch) branch="$2"; branch_flag=true; shift 2 ;;
      --branch=*) branch="${1#--branch=}"; branch_flag=true; shift ;;
      --dir) dir="$2"; shift 2 ;;
      --dir=*) dir="${1#--dir=}"; shift ;;
      -*) echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $1" >&2; return 1 ;;
      *) [[ -z "$url" ]] && url="$1"; shift ;;
    esac
  done
  if [[ -z "$url" ]]; then
    __chief_print_wrapped "${USAGE}"
    return 1
  fi
  path="${path#/}"; path="${path%/}"
  dir="${dir:-${CHIEF_CFG_PLUGINS_PATH:-$HOME/chief_plugins}}"
  dir="${dir/#\~/$HOME}"
  dir="${dir%/}"

  # Identity: reuse CHIEF_CFG_USER when already set; only prompt when still missing and a TTY
  # is available. Without a TTY, carry on; after cloning, warn if this is a team repo.
  user="${user:-${CHIEF_CFG_USER:-}}"
  if [[ -z "$user" ]] && { : </dev/tty; } 2>/dev/null; then
    local default_user; default_user="$(__chief_host_login)"
    echo -ne "${CHIEF_COLOR_CYAN}Your Chief user name${CHIEF_NO_COLOR} (your folder users/<name>/ in a team repo; the same on every host) [${default_user}]: " >&2
    read -r user </dev/tty
    user="${user:-$default_user}"
  fi
  if [[ -n "$user" ]] && ! __chief_user_valid "$user"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} '$user' isn't a valid user name (letters, digits, . _ -)." >&2
    return 1
  fi

  # Clone, or reuse an existing clone of the same repo. A non-empty local
  # plugins folder (not that clone) is moved aside first — same as chief.plugin update.
  # A clone of a different URL (e.g. an old shared repo) can be moved aside too, after ask.
  local cloned_now=false
  if [[ -d "$dir/.git" ]]; then
    local origin
    origin="$(git -C "$dir" remote get-url origin 2>/dev/null)"
    if [[ -n "$origin" && "$origin" != "$url" ]]; then
      echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} $(__chief_tilde "$dir") is a clone of ${CHIEF_COLOR_CYAN}${origin}${CHIEF_NO_COLOR}, not ${CHIEF_COLOR_CYAN}${url}${CHIEF_NO_COLOR}."
      if { : </dev/tty; } 2>/dev/null && chief.etc_ask-yes-or-no "Move it aside and clone the new repo into $(__chief_tilde "$dir")?"; then
        if ! __chief_backup_local_plugins "$dir"; then
          echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Could not back up $(__chief_tilde "$dir"). Nothing was changed." >&2
          return 1
        fi
        echo -e "${CHIEF_COLOR_BLUE}Cloning${CHIEF_NO_COLOR} ${url} into $(__chief_tilde "$dir")..."
        if ! git clone -q ${branch:+--branch "$branch"} "$url" "$dir"; then
          echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git clone failed (see git's message above). The previous clone is in the backup path above." >&2
          return 1
        fi
        cloned_now=true
      else
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Refusing to reuse a clone of another repo. Re-run and confirm, or pick another place with --dir." >&2
        return 1
      fi
    fi
  fi
  if [[ "$cloned_now" == false && ! -d "$dir/.git" ]]; then
    if [[ -e "$dir" ]]; then
      if ! __chief_backup_local_plugins "$dir"; then
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Could not back up $(__chief_tilde "$dir"). Nothing was changed." >&2
        return 1
      fi
    fi
    echo -e "${CHIEF_COLOR_BLUE}Cloning${CHIEF_NO_COLOR} ${url} into $(__chief_tilde "$dir")..."
    if ! git clone -q ${branch:+--branch "$branch"} "$url" "$dir"; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git clone failed (see git's message above). Nothing was changed." >&2
      return 1
    fi
    cloned_now=true
  fi
  branch="${branch:-$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null)}"
  branch="${branch:-main}"
  local folder="${dir}${path:+/$path}"
  local folder_created=false
  if [[ ! -d "$folder" ]]; then
    mkdir -p "$folder"
    folder_created=true
    echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} '${path}' didn't exist in the repo yet; created it locally (commit it when you add files)."
  fi

  # Idempotent: same remote type, URL, path, clone dir, branch and user → no config write / reload.
  local cfg_dir="${CHIEF_CFG_PLUGINS_PATH:-}"
  cfg_dir="${cfg_dir/#\~/$HOME}"
  cfg_dir="${cfg_dir%/}"
  local user_ok=true
  if $user_flag || [[ -n "$user" ]]; then
    [[ "${CHIEF_CFG_USER:-}" == "$user" ]] || user_ok=false
  fi
  local branch_ok=true
  if $branch_flag; then
    [[ "${CHIEF_CFG_PLUGINS_GIT_BRANCH:-}" == "$branch" ]] || branch_ok=false
  else
    # No --branch: accept whatever branch the config already has when the rest matches.
    branch_ok=true
  fi
  if [[ "${CHIEF_CFG_PLUGINS_TYPE:-}" == "remote" \
     && "${CHIEF_CFG_PLUGINS_GIT_REPO:-}" == "$url" \
     && "${CHIEF_CFG_PLUGINS_GIT_PATH:-}" == "$path" \
     && "$cfg_dir" == "$dir" \
     && "$user_ok" == true \
     && "$branch_ok" == true \
     && -d "$dir/.git" \
     && -d "$folder" \
     && "$cloned_now" == false \
     && "$folder_created" == false ]]; then
    echo -e "${CHIEF_COLOR_GREEN}✓${CHIEF_NO_COLOR} Already using ${url}${path:+ (folder ${path})}${user:+ as ${user}} in $(__chief_tilde "$dir")."
    local found=() user_dir="$folder/users/${user:-${CHIEF_CFG_USER:-__none__}}"
    [[ -f "$folder/.chief_shared-config.sh" ]] && found+=("shared settings")
    [[ -f "$folder/.chief_shared-profile.sh" ]] && found+=("shared profile")
    [[ -f "$folder/.chief_shared-secrets" || -f "$folder/.chief_shared-vault" ]] && found+=("shared secrets")
    [[ -f "$user_dir/config.sh" ]] && found+=("your settings")
    [[ -f "$user_dir/profile.sh" ]] && found+=("your profile")
    [[ -f "$user_dir/secrets" ]] && found+=("your secrets")
    if (( ${#found[@]} > 0 )); then
      echo -e "${CHIEF_COLOR_GREEN}✓${CHIEF_NO_COLOR} Found: $(IFS=,; echo "${found[*]}" | sed 's/,/, /g')."
    fi
    return 0
  fi

  if [[ -d "$dir/.git" ]] && [[ "$cloned_now" == false ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Using the existing clone${CHIEF_NO_COLOR} in $(__chief_tilde "$dir")."
  fi

  # Point this host's config at it (written directly: one reload at the end, not one per setting).
  if ! __chief_config_write "$CHIEF_CONFIG" CHIEF_CFG_PLUGINS_TYPE remote \
    || ! __chief_config_write "$CHIEF_CONFIG" CHIEF_CFG_PLUGINS_GIT_REPO "$url" \
    || ! __chief_config_write "$CHIEF_CONFIG" CHIEF_CFG_PLUGINS_GIT_BRANCH "$branch" \
    || ! __chief_config_write "$CHIEF_CONFIG" CHIEF_CFG_PLUGINS_GIT_PATH "$path" \
    || ! __chief_config_write "$CHIEF_CONFIG" CHIEF_CFG_PLUGINS_PATH "$dir"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Could not update $(__chief_tilde "$CHIEF_CONFIG") (is the file writable?). The clone is in $(__chief_tilde "$dir"); fix the config and re-run, or set the CHIEF_CFG_PLUGINS_* values by hand." >&2
    return 1
  fi
  if [[ -n "$user" ]] && ! __chief_config_write "$CHIEF_CONFIG" CHIEF_CFG_USER "$user"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Could not set CHIEF_CFG_USER in $(__chief_tilde "$CHIEF_CONFIG")." >&2
    return 1
  fi
  echo -e "${CHIEF_COLOR_GREEN}✓${CHIEF_NO_COLOR} $(__chief_tilde "$CHIEF_CONFIG") now uses ${url}${path:+ (folder ${path})}${user:+ as ${user}}."
  __chief_load_library >/dev/null 2>&1

  # What the repo holds.
  local found=() user_dir="$folder/users/${user:-__none__}"
  [[ -f "$folder/.chief_shared-config.sh" ]] && found+=("shared settings")
  [[ -f "$folder/.chief_shared-profile.sh" ]] && found+=("shared profile")
  [[ -f "$folder/.chief_shared-secrets" || -f "$folder/.chief_shared-vault" ]] && found+=("shared secrets")
  [[ -f "$user_dir/config.sh" ]] && found+=("your settings")
  [[ -f "$user_dir/profile.sh" ]] && found+=("your profile")
  [[ -f "$user_dir/secrets" ]] && found+=("your secrets")
  if (( ${#found[@]} > 0 )); then
    echo -e "${CHIEF_COLOR_GREEN}✓${CHIEF_NO_COLOR} Found: $(IFS=,; echo "${found[*]}" | sed 's/,/, /g')."
  fi
  if [[ -z "$user" ]]; then
    if [[ -d "$folder/users" ]]; then
      echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} This is a team repo (it has a users/ folder), so set your Chief user to load your own settings, profile and secrets: ${CHIEF_COLOR_CYAN}chief.config set user <name>${CHIEF_NO_COLOR}"
    fi
  elif [[ ! -d "$user_dir" ]]; then
    echo -e "${CHIEF_COLOR_BLUE}No folder for ${user} in the repo yet.${CHIEF_NO_COLOR} Start one with: chief.config profile --personal (or chief.secrets edit --personal)"
  fi
  echo -e "${CHIEF_COLOR_BLUE}Next:${CHIEF_NO_COLOR} open a new terminal so the shared profiles run. Save secrets passwords on this host with chief.secrets save."
}

# End of load: one-line hint if a portable secrets file exists (still requires secrets load).
function __chief_print_shared_secrets_summary() {
  local verbose_flag="$1"
  [[ -n "${CHIEF_SECRETS_FILE:-}" && -f "${CHIEF_SECRETS_FILE}" ]] || return 0
  local prefix base_msg legacy_note=""
  prefix="$(__chief_get_command_prefix)"
  local loaded=""
  if declare -F __chief_secrets_loaded_desc >/dev/null; then
    loaded="$(__chief_secrets_loaded_desc "${CHIEF_SECRETS_FILE}")"
  fi
  if [[ -n "$loaded" ]]; then
    base_msg="The core ${CHIEF_COLOR_CYAN}secrets${CHIEF_NO_COLOR} plugin found a shared secrets file under your plugins tree: ${loaded}."
  else
    base_msg="The core ${CHIEF_COLOR_CYAN}secrets${CHIEF_NO_COLOR} plugin auto-detected a shared vault file under your plugins tree (not applied to this shell yet). Run ${CHIEF_COLOR_CYAN}${prefix}secrets load${CHIEF_NO_COLOR} to load; see ${CHIEF_COLOR_CYAN}${prefix}help${CHIEF_NO_COLOR} for details."
  fi
  if [[ "${CHIEF_SECRETS_FILE##*/}" == ".chief_shared-vault" ]] && [[ -z "${CHIEF_SECRETS_WARNED_LEGACY_DISCOVERY:-}" ]]; then
    export CHIEF_SECRETS_WARNED_LEGACY_DISCOVERY=1
    legacy_note="${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} rename .chief_shared-vault → .chief_shared-secrets when you can. "
  fi
  __chief_framework_print "${legacy_note}${base_msg}" "$verbose_flag"
}

__chief_load_remote_plugins() {
  # Usage: __chief_load_remote_plugins [--verbose] [--force] [--explicit]
  # 
  # Developer usage: Loads remote plugins from a git repository
  # - Checks if autoupdate is enabled or --force flag is provided
  # - Checks for local changes and warns user if autoupdate is enabled
  # - Prompts user to update if plugins directory is empty/doesn't exist
  # - Clones/updates git repository if necessary
  # - Loads plugins from the git repository
  #
  # Options:
  #   --verbose - Display detailed loading information
  #   --force - Force update of plugins
  #   --explicit - Explicit user request (always update regardless of CHIEF_CFG_PLUGINS_CHECK_UPDATES)
  
  local good_to_load=false
  local explicit_request=false
  
  # Check for explicit request flag
  for arg in "$@"; do
    if [[ "$arg" == "--explicit" ]]; then
      explicit_request=true
      break
    fi
  done

  # chief.plugin update (--explicit) and --force always update.
  # The start-up check runs later, after the banner (__chief_plugins_startup_check).
  if $explicit_request || [[ "$2" == "--force" ]]; then
    good_to_load=true
  elif ! __chief_true "${CHIEF_CFG_PLUGINS_CHECK_UPDATES:-false}" && { [[ -z ${CHIEF_CFG_PLUGINS_PATH} ]] || [[ ! -d ${CHIEF_CFG_PLUGINS_PATH} ]] || [[ -z "$(ls -A ${CHIEF_CFG_PLUGINS_PATH} 2>/dev/null)" ]]; }; then
    if chief.etc_ask-yes-or-no "Your shared plugins directory (${CHIEF_CFG_PLUGINS_PATH:-not set}) is empty or missing. Download the plugins repo now?
You can run 'chief.plugin update' anytime or set CHIEF_CFG_PLUGINS_CHECK_UPDATES=true"; then
      good_to_load=true
    fi
  fi

  if ${good_to_load}; then
    echo "Configured values:
CHIEF_CFG_PLUGINS_GIT_REPO=${CHIEF_CFG_PLUGINS_GIT_REPO}
CHIEF_CFG_PLUGINS_GIT_BRANCH=${CHIEF_CFG_PLUGINS_GIT_BRANCH}
CHIEF_CFG_PLUGINS_PATH=${CHIEF_CFG_PLUGINS_PATH}
CHIEF_CFG_PLUGINS_GIT_PATH=${CHIEF_CFG_PLUGINS_GIT_PATH}"

    # Check if git is installed.
    if ! command -v git &> /dev/null; then
      echo -e "${CHIEF_COLOR_RED}Error: git is not installed. Please install git to use remote plugins.${CHIEF_NO_COLOR}"
      return 1
    fi

    # Check if a git branch is defined, if not, set to default.
    if [[ -z ${CHIEF_CFG_PLUGINS_GIT_BRANCH} ]]; then
      CHIEF_CFG_PLUGINS_GIT_BRANCH=${CHIEF_DEFAULT_PLUGINS_GIT_BRANCH}
    fi

    # Validate git repository access BEFORE creating any directories or modifying filesystem
    if ! __chief_validate_git_access "${CHIEF_CFG_PLUGINS_GIT_REPO}" "${CHIEF_CFG_PLUGINS_GIT_BRANCH}"; then
      echo -e "${CHIEF_COLOR_RED}Aborting plugins update due to git access failure.${CHIEF_NO_COLOR}"
      echo -e "${CHIEF_COLOR_CYAN}Please check your repository URL, network connection, and authentication.${CHIEF_NO_COLOR}"
      return 1
    fi

    # Check if the git repository exists, if not, clone it.
    if [[ ! -d ${CHIEF_CFG_PLUGINS_PATH}/.git ]]; then
      # Handle existing local plugins directory by backing it up
      if ! __chief_backup_local_plugins "${CHIEF_CFG_PLUGINS_PATH}"; then
        echo -e "${CHIEF_COLOR_RED}Failed to backup existing plugins directory. Aborting.${CHIEF_NO_COLOR}"
        return 1
      fi
      
      # Now create the directory (only after validation and backup)
      if [[ ! -d ${CHIEF_CFG_PLUGINS_PATH} ]]; then
        mkdir -p ${CHIEF_CFG_PLUGINS_PATH} || {
          echo -e "${CHIEF_COLOR_RED}Error: Unable to create directory '${CHIEF_CFG_PLUGINS_PATH}'.${CHIEF_NO_COLOR}"
          return 1
        }
      fi
      
      echo "Cloning remote plugins repository..."
      git clone --branch ${CHIEF_CFG_PLUGINS_GIT_BRANCH} ${CHIEF_CFG_PLUGINS_GIT_REPO} ${CHIEF_CFG_PLUGINS_PATH}
    else
      echo "Updating remote plugins repository..."
      cd "${CHIEF_CFG_PLUGINS_PATH}"
      
      # If force update was chosen, reset local changes first
      if [[ "$2" == "--force" ]] || [[ "$good_to_load" == "true" ]] && __chief_check_plugins_local_changes; then
        echo -e "${CHIEF_COLOR_YELLOW}Resetting local changes...${CHIEF_NO_COLOR}"
        git reset --hard HEAD
        git clean -fd
      fi
      
      # Check if local branch is different from $CHIEF_CFG_PLUGINS_GIT_BRANCH
      local current_branch=$(git rev-parse --abbrev-ref HEAD)
      if [[ ${current_branch} != ${CHIEF_CFG_PLUGINS_GIT_BRANCH} ]]; then
        echo "Switching to branch: ${CHIEF_CFG_PLUGINS_GIT_BRANCH}"
        git checkout ${CHIEF_CFG_PLUGINS_GIT_BRANCH}
      fi
      git pull origin ${CHIEF_CFG_PLUGINS_GIT_BRANCH}
      cd - > /dev/null 2>&1
    fi
  else
    # Check if plugins directory is empty.
    # Only show warning when verbose is enabled and hints are disabled
    if ! __chief_true "${CHIEF_CFG_HINTS}" && __chief_true "${CHIEF_CFG_VERBOSE}" && [[ $(__chief_get_plugins) == "" ]]; then
      echo -e "${CHIEF_COLOR_YELLOW}Warning: Remote plugins are not set to check for updates (CHIEF_CFG_PLUGINS_CHECK_UPDATES=false). Run ${CHIEF_COLOR_CYAN}chief.plugin update${CHIEF_COLOR_YELLOW} to update.${CHIEF_NO_COLOR}"
    fi
  fi
  __chief_discover_shared_secrets_file

  # Load plugins from the remote repository.
  __chief_load_plugins 'user' "$1"
}

# Start-up plugin check. Runs after the banner, next to Chief's own update check.
# A current clone stays quiet. A difference asks before it pulls, then reloads plugins.
__chief_plugins_startup_check() {
  [[ ${CHIEF_CFG_PLUGINS_TYPE:-} == "remote" ]] || return 0
  __chief_true "${CHIEF_CFG_PLUGINS_CHECK_UPDATES:-false}" || return 0
  local remote_rc=0
  if [[ -z ${CHIEF_CFG_PLUGINS_PATH} ]] || [[ ! -d ${CHIEF_CFG_PLUGINS_PATH} ]] || [[ -z "$(ls -A ${CHIEF_CFG_PLUGINS_PATH} 2>/dev/null)" ]]; then
    if chief.etc_ask-yes-or-no "Your shared plugins directory (${CHIEF_CFG_PLUGINS_PATH:-not set}) is empty or missing. Download the plugins repo now?
You can run 'chief.plugin update' anytime."; then
      __chief_load_remote_plugins "--verbose" "" "--explicit"
    fi
    return 0
  fi
  __chief_spin "Checking for shared plugin updates (${CHIEF_CFG_PLUGINS_GIT_BRANCH:-${CHIEF_DEFAULT_PLUGINS_GIT_BRANCH}})..." "__chief_plugins_remote_current"
  remote_rc=$?
  if [[ $remote_rc -ne 1 ]]; then
    return 0
  fi
  # A clone you can't write (a shared one that IaC or another user keeps up to date): a pull
  # would fail, so say so once instead of offering an update that can't happen.
  if [[ ! -w "${CHIEF_CFG_PLUGINS_PATH}/.git" ]] || [[ ! -w "${CHIEF_CFG_PLUGINS_PATH}" ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Shared plugin updates found, but you can't write ${CHIEF_CFG_PLUGINS_PATH}; it's updated by its owner.${CHIEF_NO_COLOR}"
    return 0
  fi
  if __chief_check_plugins_local_changes; then
    echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} Shared plugin updates are available, but ${CHIEF_CFG_PLUGINS_PATH} has local changes; updating would discard them."
    if chief.etc_ask-yes-or-no "Update anyway? This will ${CHIEF_COLOR_RED}DISCARD ALL LOCAL CHANGES${CHIEF_NO_COLOR}!"; then
      __chief_load_remote_plugins "--verbose" "--force" "--explicit"
    else
      echo -e "${CHIEF_COLOR_GREEN}Left the local changes in place.${CHIEF_NO_COLOR}"
    fi
  elif chief.etc_ask-yes-or-no "${CHIEF_COLOR_GREEN}Shared plugin updates found${CHIEF_NO_COLOR}. Update plugins now?"; then
    __chief_load_remote_plugins "--verbose" "" "--explicit"
  fi
}

# Returns 0 if the given plugin is disabled (should not load), 1 if enabled.
# Usage: __chief_plugin_disabled <module> <plugin_name>
#   module: 'core' or 'user'
#   plugin_name: e.g. 'git', 'mytools'
# Normalize disabled list: accept comma- or space-separated; output space-separated.
# Runs for every plugin at start-up: no pipelines or command substitution (each one starts a
# process, which costs seconds on a small machine such as a Raspberry Pi).
function __chief_plugin_normalize_disabled_list() {
  local -a words
  read -r -d '' -a words <<<"${1//,/ }"
  echo "${words[*]}"
}

# Format plugin list for display: pipe- or space-separated -> comma-space separated (consistent everywhere).
function __chief_format_plugin_list() {
  local -a words
  local out
  read -r -d '' -a words <<<"${1//|/ }"
  out="${words[*]}"
  echo "${out// /, }"
}

# Returns 0 if <name> is in <list> (comma- or space-separated, case-insensitive).
# Usage: __chief_plugin_in_list <name> <list>
function __chief_plugin_in_list() {
  local n="$1" list
  local -a words
  [[ -n "$n" ]] || return 1
  read -r -d '' -a words <<<"${2//,/ }"
  list=" ${words[*]} "
  if (( BASH_VERSINFO[0] >= 4 )); then
    n="${n,,}" list="${list,,}"
  else
    n=$(printf '%s' "$n" | tr '[:upper:]' '[:lower:]')
    list=$(printf '%s' "$list" | tr '[:upper:]' '[:lower:]')
  fi
  [[ "$list" == *" $n "* ]]
}

function __chief_plugin_disabled() {
  local module="$1"
  local name="$2"
  local list=""
  [[ -z "$name" ]] && return 1
  if [[ "$module" == 'contrib' ]]; then
    # Contrib plugins are all opt-in: off unless listed in CHIEF_CFG_PLUGINS_ENABLED_CONTRIB.
    __chief_plugin_in_list "$name" "${CHIEF_CFG_PLUGINS_ENABLED_CONTRIB:-}" && return 1
    return 0
  fi
  if [[ "$module" == 'core' ]]; then
    list="${CHIEF_CFG_PLUGINS_DISABLED_CORE:-}"
  elif [[ "$module" == 'user' ]]; then
    list="${CHIEF_CFG_PLUGINS_DISABLED_USER:-}"
  else
    return 1
  fi
  __chief_plugin_in_list "$name" "$list"
}

# Update disabled-plugins list in config: add or remove a name. Persists and reloads.
# Usage: __chief_plugin_enable_disable <module> <plugin_name> <enable|disable>
function __chief_plugin_enable_disable() {
  local module="$1"
  local name="$2"
  local action="$3"
  local config_key list current new_value
  name=$(echo "$name" | tr '[:upper:]' '[:lower:]')

  # Contrib plugins are tracked in an ENABLED list (they're all off by default).
  if [[ "$module" == 'contrib' ]]; then
    if ! __chief_plugin_resolve "${CHIEF_PLUGINS_CONTRIB}" "$name" >/dev/null; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} no contrib plugin named ${CHIEF_COLOR_CYAN}${name}${CHIEF_NO_COLOR} (available: $(__chief_format_plugin_list "$(__chief_get_contrib_plugins all)"))" >&2
      return 1
    fi
    current="$(__chief_plugin_normalize_disabled_list "${CHIEF_CFG_PLUGINS_ENABLED_CONTRIB:-}")"
    if [[ "$action" == "enable" ]]; then
      if ! __chief_plugin_disabled contrib "$name"; then
        echo -e "${CHIEF_COLOR_YELLOW}Plugin ${CHIEF_COLOR_CYAN}${name}${CHIEF_NO_COLOR} is already enabled."
        return 0
      fi
      new_value="$(echo "$current $name" | tr ' ' '\n' | sort -u | grep -v '^$' | tr '\n' ' ' | xargs)"
    else
      if __chief_plugin_disabled contrib "$name"; then
        echo -e "${CHIEF_COLOR_YELLOW}Plugin ${CHIEF_COLOR_CYAN}${name}${CHIEF_NO_COLOR} is already disabled."
        return 0
      fi
      new_value=$(echo "$current" | tr ' ' '\n' | grep -v "^$" | grep -v "^${name}$" | tr '\n' ' ')
      new_value="$(echo "$new_value" | xargs)"
    fi
    chief.config set --yes plugins_enabled_contrib "$new_value"
    return
  fi

  if [[ "$module" == 'core' ]]; then
    config_key="plugins_disabled_core"
    current="${CHIEF_CFG_PLUGINS_DISABLED_CORE:-}"
  elif [[ "$module" == 'user' ]]; then
    config_key="plugins_disabled_user"
    current="${CHIEF_CFG_PLUGINS_DISABLED_USER:-}"
  else
    echo -e "${CHIEF_COLOR_RED}Error: module must be 'core', 'contrib' or 'user'${CHIEF_NO_COLOR}" >&2
    return 1
  fi
  current="$(__chief_plugin_normalize_disabled_list "$current")"
  if [[ "$action" == "disable" ]]; then
    if __chief_plugin_disabled "$module" "$name"; then
      echo -e "${CHIEF_COLOR_YELLOW}Plugin ${CHIEF_COLOR_CYAN}${name}${CHIEF_NO_COLOR} is already disabled."
      return 0
    fi
    new_value="$(echo "$current $name" | tr ' ' '\n' | sort -u | grep -v '^$' | tr '\n' ' ' | xargs)"
  else
    if ! __chief_plugin_disabled "$module" "$name"; then
      echo -e "${CHIEF_COLOR_YELLOW}Plugin ${CHIEF_COLOR_CYAN}${name}${CHIEF_NO_COLOR} is already enabled."
      return 0
    fi
    new_value=$(echo "$current" | tr ' ' '\n' | grep -v "^$" | grep -v "^${name}$" | tr '\n' ' ')
    new_value="$(echo "$new_value" | xargs)"
  fi
  chief.config set --yes "$config_key" "$new_value"
}

# Print plugin files in $1, one path per line.
# Flat files at the directory root still load. A package is exactly
# $1/<name>/<name>_chief-plugin.sh. files/, scripts/, and templates/ are not
# walked, and a directory with one of those names is not a package.
# When the same plugin id exists as both a package and a flat file, the package wins.
function __chief_plugin_files() {
  local dir="$1" d base f id pkg_ids=" "
  [[ -n "$dir" && -d "$dir" ]] || return 0
  for d in "$dir"/*/; do
    [[ -d "$d" ]] || continue
    base="${d%/}"
    base="${base##*/}"
    [[ "$base" == .* ]] && continue
    case "$base" in
      files|scripts|templates) continue ;;
    esac
    f="${dir}/${base}/${base}${CHIEF_PLUGIN_SUFFIX}"
    if [[ -e "$f" || -L "$f" ]]; then
      printf '%s\n' "$f"
      id="${base%%_*}"
      pkg_ids+="${id} "
    fi
  done
  for f in "$dir"/*"${CHIEF_PLUGIN_SUFFIX}"; do
    [[ -e "$f" || -L "$f" ]] || continue
    base="${f##*/}"
    id="${base%%_*}"
    [[ " ${pkg_ids} " == *" ${id} "* ]] && continue
    printf '%s\n' "$f"
  done
}

# Print the plugin file for <name> in <dir>. A package wins over a flat file.
# A dangling symlink counts. Returns 1 when neither layout is present.
function __chief_plugin_resolve() {
  local dir="$1" name="$2" f
  [[ -n "$dir" && -n "$name" ]] || return 1
  f="${dir}/${name}/${name}${CHIEF_PLUGIN_SUFFIX}"
  if [[ -e "$f" || -L "$f" ]]; then
    printf '%s\n' "$f"
    return 0
  fi
  f="${dir}/${name}${CHIEF_PLUGIN_SUFFIX}"
  if [[ -e "$f" || -L "$f" ]]; then
    printf '%s\n' "$f"
    return 0
  fi
  return 1
}

# Source the library/plugin module passed.
function __chief_load_plugins() {
  # Usage: __chief_load_plugins <plug-in module> (user/core)
  #
  # Developer usage: Loads plugins from the user or core directory
  # - Checks if the plugin module is valid
  # - Sets the directory path based on the module
  # - Loads plugins from the directory (respects CHIEF_CFG_PLUGINS_DISABLED_*)
  #
  # Arguments:
  #   module - The plugin module to load (user/core)
  #
  # Options:
  #   --verbose - Display detailed loading information
  local plugin_file
  local plugin
  local plugin_name
  local dir_path
  local load_flag
  local loaded_list=""
  local disabled_list=""
  local missing_list=""

  load_flag=false # Default to false, unless plugin switch is defined.
  if [[ $1 == 'core' ]]; then
    dir_path=${CHIEF_PLUGINS_CORE}
    load_flag=true
  elif [[ $1 == 'contrib' ]]; then
    # Always scanned; each contrib plugin is off unless enabled (see __chief_plugin_disabled).
    dir_path=${CHIEF_PLUGINS_CONTRIB}
    load_flag=true
  elif [[ $1 == 'user' ]]; then
    __chief_load_user_plugins "$2"
    return $?
  else
    __chief_framework_print "plugins: ${1} is not a valid plug-in module." "$2"
    return 1
  fi

  local plugins=() # Array to hold plugin names
  local sorted_plugins=() # Array to hold sorted plugin names
  if ! ${load_flag}; then
    __chief_framework_print "plugins: ${1} not enabled." "$2"
  else
    # Check for existence of plugin folder requested
    if [[ -d ${dir_path} ]]; then
      while IFS= read -r plugin; do
        [[ -n "$plugin" ]] && plugins+=("${plugin}")
      done < <(__chief_plugin_files "${dir_path}")

      # Sort the plugins alphabetically
      if (( ${#plugins[@]} > 0 )); then
        sorted_plugins=($(printf '%s\n' "${plugins[@]}"|sort))
      fi

      for plugin in "${sorted_plugins[@]}"; do
        plugin_file=${plugin##*/}
        plugin_name=${plugin_file%%_*}

        if __chief_plugin_disabled "$1" "$plugin_name"; then
          [[ -n ${disabled_list} ]] && disabled_list+=", "
          disabled_list+="${CHIEF_COLOR_YELLOW}${plugin_name}${CHIEF_NO_COLOR}"
          continue
        fi
        # A plugin that is a symlink to a file that isn't there (e.g. a link into a
        # checkout that only exists on some machines). Skip it without failing the
        # load, and warn in interactive shells; disabling the plugin marks it as
        # intended and silences the warning (the disabled check above runs first).
        if [[ -L ${plugin} && ! -e ${plugin} ]]; then
          [[ -n ${missing_list} ]] && missing_list+=", "
          missing_list+="${CHIEF_COLOR_YELLOW}${plugin_name}${CHIEF_NO_COLOR}"
          if [[ $- == *i* ]]; then
            local disable_name="${plugin_name}"
            [[ $1 != 'user' ]] && disable_name="${1}.${plugin_name}"
            echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} plugin '${plugin_name}' is a link to a file that isn't here ($(readlink "${plugin}")); skipped. If that's intended, silence this with: ${CHIEF_COLOR_CYAN}chief.plugin disable ${disable_name}${CHIEF_NO_COLOR}" >&2
          fi
          continue
        fi
        if [[ -f ${plugin} ]]; then
          [[ -n ${loaded_list} ]] && loaded_list+=", "
          loaded_list+="${CHIEF_COLOR_GREEN}${plugin_name}${CHIEF_NO_COLOR}"
          __chief_load_file "${plugin}" # Apply alias and source the plugin
        fi
      done

      # One summary line: loaded names + disabled (plugin stdout may appear above this line)
      local summary_line=""
      if [[ -n ${loaded_list} ]]; then
        summary_line+="${loaded_list}"
      fi
      if [[ -n ${disabled_list} ]]; then
        [[ -n ${summary_line} ]] && summary_line+=" · "
        summary_line+="off: ${disabled_list}"
      fi
      if [[ -n ${missing_list} ]]; then
        [[ -n ${summary_line} ]] && summary_line+=" · "
        summary_line+="missing: ${missing_list}"
      fi
      if [[ -z ${summary_line} ]]; then
        summary_line="${CHIEF_COLOR_YELLOW}(no plugins)${CHIEF_NO_COLOR}"
      fi
      __chief_framework_print "${1}: ${summary_line}" "$2"
    else
      __chief_framework_print "$1 plugins directory does not exist." "$2"
    fi
  fi
}

# Returns user plugins that load (plugins dir and extra paths). '|' separated.
# Disabled plugins and skipped links are left out. See __chief_get_core_plugins for built-in.
__chief_get_plugins() {
  local name state plugin_list_str=""
  while IFS=$'\037' read -r name state _origin _where _note _file _clash; do
    [[ -n "$name" ]] || continue
    [[ "$state" == "enabled" ]] || continue
    plugin_list_str="${plugin_list_str}|${name}"
  done < <(__chief_user_plugin_inventory)
  printf '%s\n' "${plugin_list_str#|}"
}

# Returns core (built-in) plugin names from Chief's libs/core/plugins. Only enabled (not disabled) plugins.
__chief_get_core_plugins() {
  # Usage: __chief_get_core_plugins
  #
  # Returns: A string of core plugin names separated by '|'
  local plugin_file
  local plugin_name
  local plugin_list_str
  local dir_path="${CHIEF_PLUGINS_CORE}"

  local plugins=()
  local plugin
  local sorted_plugins=()

  if [[ -d ${dir_path} ]]; then
    while IFS= read -r plugin; do
      [[ -n "$plugin" && -f ${plugin} ]] && plugins+=("${plugin}")
    done < <(__chief_plugin_files "${dir_path}")
    if (( ${#plugins[@]} > 0 )); then
      sorted_plugins=($(printf '%s\n' "${plugins[@]}"|sort))
    fi
    for plugin in "${sorted_plugins[@]}"; do
      plugin_file=${plugin##*/}
      plugin_name=${plugin_file%%_*}
      __chief_plugin_disabled 'core' "$plugin_name" && continue
      plugin_list_str="$plugin_list_str|$plugin_name"
    done
    plugin_list_str=$(echo ${plugin_list_str#?})
  fi
  echo "${plugin_list_str}"
}

# Returns contrib plugin names from libs/contrib/plugins, '|'-separated.
# Usage: __chief_get_contrib_plugins [enabled|disabled|all]   (default: enabled)
__chief_get_contrib_plugins() {
  local want="${1:-enabled}" plugin plugin_file plugin_name out=""
  [[ -d ${CHIEF_PLUGINS_CONTRIB} ]] || return 0
  while IFS= read -r plugin; do
    [[ -n "$plugin" && -f ${plugin} ]] || continue
    plugin_file=${plugin##*/}
    plugin_name=${plugin_file%%_*}
    if [[ $want == all ]]; then
      out+="|${plugin_name}"
    elif __chief_plugin_disabled 'contrib' "$plugin_name"; then
      [[ $want == disabled ]] && out+="|${plugin_name}"
    else
      [[ $want == enabled ]] && out+="|${plugin_name}"
    fi
  done < <(__chief_plugin_files "${CHIEF_PLUGINS_CONTRIB}")
  echo "${out#|}"
}

# Returns core plugin names that are OFF (in CHIEF_CFG_PLUGINS_DISABLED_CORE). Space-separated.
__chief_get_core_plugins_disabled() {
  local plugin plugin_file plugin_name out=""
  [[ -d ${CHIEF_PLUGINS_CORE} ]] || return 0
  while IFS= read -r plugin; do
    [[ -n "$plugin" && -f ${plugin} ]] || continue
    plugin_file=${plugin##*/}
    plugin_name=${plugin_file%%_*}
    __chief_plugin_disabled 'core' "$plugin_name" || continue
    out+=" ${plugin_name}"
  done < <(__chief_plugin_files "${CHIEF_PLUGINS_CORE}")
  echo "${out# }"
}

# Edit a plugin file and reload into memory if changed.
#   Note, will only succeed if plug-in is enabled in settings.
# Usage: __chief_edit_plugin <plug-in name> [editor_option] [existing_file_path]
function __chief_edit_plugin() {
  # Usage: __chief_edit_plugin <plugin_name> [editor_option] [existing_file_path]
  # Arguments:
  #   plugin_name - Name of the plugin to edit
  #   editor_option - Optional: 'vscode' to use VSCode, otherwise uses default editor
  #   existing_file_path - Optional: refused with a pointer to chief.plugin link (symlinks in the
  #     plugins directory are not loaded).
  local plugin_name
  local plugin_file
  local editor_option=${2}
  local existing_file="${3}"

  # Normal case: plugin name is first argument
  plugin_name=$(__chief_lower "${1}")

  # If first arg looks like an absolute path and no third arg, treat as existing file and derive plugin name (handles old parsing)
  if [[ -z "$existing_file" && "$1" == /* ]]; then
    if [[ -f "$1" ]]; then
      existing_file="$1"
      plugin_name=$(__chief_lower "$(basename "$1" .sh)")
      plugin_name=${plugin_name%_chief-plugin}
    fi
  fi

  # Check if plugins are enabled.
  local plugins_dir
  plugins_dir="$(__chief_user_plugins_dir)"
  if [[ -z ${plugins_dir} ]]; then
    echo "Chief plugins are not enabled."
    return 1
  fi
  # Editing an existing plugin follows a package when one is present, then a flat file.
  # A plugin linked with chief.plugin link is edited where it lives, not recreated here.
  local linked_file=""
  if ! __chief_plugin_resolve "$plugins_dir" "$plugin_name" >/dev/null; then
    linked_file="$(__chief_plugin_linked_file "$plugin_name" || true)"
  fi
  if [[ -n "$existing_file" ]]; then
    plugin_file="${plugins_dir}/${plugin_name}${CHIEF_PLUGIN_SUFFIX}"
    if [[ -e "${plugins_dir}/${plugin_name}/${plugin_name}${CHIEF_PLUGIN_SUFFIX}" || -L "${plugins_dir}/${plugin_name}/${plugin_name}${CHIEF_PLUGIN_SUFFIX}" ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${plugin_name} is already a package at ${plugins_dir}/${plugin_name}/."
      return 1
    fi
    if [[ -n "$linked_file" ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${plugin_name} is already linked from ${linked_file}." >&2
      return 1
    fi
  else
    plugin_file="$(__chief_plugin_resolve "$plugins_dir" "$plugin_name" || true)"
    [[ -n "$plugin_file" ]] || plugin_file="$linked_file"
  fi

  # chief.plugin <name> <script> used to put a symlink in the plugins directory. Symlinks there
  # are no longer loaded (v3.3.1): load the script where it is with chief.plugin link instead.
  if [[ -n "$existing_file" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} chief.plugin <name> <script> no longer creates a symlink: symlinks in the plugins directory are not loaded." >&2
    if [[ "$(basename "$existing_file")" == "${plugin_name}${CHIEF_PLUGIN_SUFFIX}" ]]; then
      echo -e "Load it where it is: ${CHIEF_COLOR_GREEN}chief.plugin link ${existing_file}${CHIEF_NO_COLOR}" >&2
    else
      echo -e "Name it ${plugin_name}${CHIEF_PLUGIN_SUFFIX}, then load it where it is: ${CHIEF_COLOR_GREEN}chief.plugin link <path to that file>${CHIEF_NO_COLOR}" >&2
    fi
    return 1
  fi

  # Check if the plugin file exists, if not, prompt to create a package.
  if [[ -n ${plugin_file} && -f ${plugin_file} ]]; then
    __chief_edit_file ${plugin_file} ${editor_option}
  elif [[ -n ${plugin_file} && -L ${plugin_file} && ! -e ${plugin_file} ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${plugin_file} is a link to a file that isn't here."
    return 1
  else
    echo "Chief plugin: ${plugin_name} plugin file does not exist."
    if ! chief.etc_ask-yes-or-no "Create it?"; then
      echo -e "${CHIEF_COLOR_YELLOW}Plugin file not created.${CHIEF_NO_COLOR}"
      return 1
    fi
    if ! __chief_plugin_write_skeleton "$plugin_name"; then
      return 1
    fi
    plugin_file="$(__chief_plugin_resolve "$plugins_dir" "$plugin_name")"
    __chief_edit_file ${plugin_file} ${editor_option}
  fi
}

# Display Chief banner
# Banner indicators: short "label: value" texts shown to the right of the logo, one per logo
# line, in the order of CHIEF_CFG_BANNER_INDICATORS. Each prints nothing when it has nothing
# to say (e.g. alias with no alias set), so it takes no line.
function __chief_banner_indicator() {
  case "$1" in
    alias)
      [[ -n ${CHIEF_CFG_ALIAS:-} ]] && printf '%s' "alias: ${CHIEF_COLOR_CYAN}$(__chief_lower "${CHIEF_CFG_ALIAS}").*${CHIEF_NO_COLOR} = chief.*"
      ;;
    plugins)
      # What's loaded (core + contrib + user) and what's turned off, then where user
      # plugins come from. Leaving the check off is a normal choice, so it is not shown in red.
      local on=0 off=0 source
      on=$(( $(__chief_list_count "$(__chief_get_core_plugins)") \
           + $(__chief_list_count "$(__chief_get_contrib_plugins enabled)") \
           + $(__chief_list_count "$(__chief_get_plugins)") ))
      off=$(( $(__chief_list_count "$(__chief_get_core_plugins_disabled)") \
            + $(__chief_list_count "$(__chief_plugin_normalize_disabled_list "${CHIEF_CFG_PLUGINS_DISABLED_USER:-}")") ))
      if [[ ${CHIEF_CFG_PLUGINS_TYPE} == "remote" ]]; then
        if __chief_true "${CHIEF_CFG_PLUGINS_CHECK_UPDATES:-false}"; then
          source="git, ${CHIEF_COLOR_GREEN}check${CHIEF_NO_COLOR}"
        else
          source="git, manual update"
        fi
      else
        source="local"
      fi
      local counts="${CHIEF_COLOR_CYAN}${on} on${CHIEF_NO_COLOR}"
      (( off > 0 )) && counts+=", ${off} off"
      printf '%s' "plugins: ${counts} · ${source}"
      ;;
    tracking)
      if __chief_is_disconnected_mode; then
        printf '%s' "mode: ${CHIEF_COLOR_RED}disconnected ${CHIEF_COLOR_YELLOW}(no git)${CHIEF_NO_COLOR}"
      else
        local update_branch auto_tag=""
        update_branch="$(__chief_update_branch)"
        __chief_update_branch_auto && auto_tag=", auto"
        if [[ "${update_branch}" == "dev" ]]; then
          printf '%s' "tracking: ${CHIEF_COLOR_YELLOW}${update_branch}${auto_tag:+ ${CHIEF_COLOR_CYAN}(${auto_tag#, })}${CHIEF_NO_COLOR}"
        elif [[ "${update_branch}" == "main" ]]; then
          printf '%s' "tracking: ${CHIEF_COLOR_GREEN}${update_branch} ${CHIEF_COLOR_CYAN}(stable${auto_tag})${CHIEF_NO_COLOR}"
        else
          printf '%s' "tracking: ${CHIEF_COLOR_CYAN}${update_branch} ${CHIEF_COLOR_YELLOW}(custom${auto_tag})${CHIEF_NO_COLOR}"
        fi
      fi
      ;;
    secrets)
      __chief_banner_secrets
      ;;
  esac
}

# Count the items in a list separated by "|", "," or spaces. Prints 0 for an empty list.
function __chief_list_count() {
  local items
  read -r -a items <<<"${1//[|,]/ }"
  echo "${#items[@]}"
}

# The banner's version line color: a mid gray (256-color 244) that reads on light and dark
# backgrounds alike. Nothing when colors are off.
function __chief_banner_muted() {
  [[ -n "${CHIEF_NO_COLOR:-}" ]] && printf '\033[38;5;244m'
  return 0
}

# The platform after the banner's version: the Apple logo on macOS, a penguin on Linux (with
# the distribution's name when it's known). With Nerd Font symbols (Ghostty has them built in,
# or CHIEF_CFG_BANNER_ICONS=nerd) it uses the Nerd Font glyphs, drawn at full text height like
# a Nerd Font prompt's. Otherwise symbols any Mac font and emoji font draw. "[MacOS]" /
# "[Ubuntu 22.04]" text wherever an icon may not draw (see below), on other systems, or with
# CHIEF_CFG_BANNER_ICONS=false.
function __chief_banner_platform() {
  local loc="${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" icons="${CHIEF_CFG_BANNER_ICONS:-true}" nerd=false
  # macOS terminals are UTF-8 even when they set no locale (Claude's terminal sets none); only
  # an explicit non-UTF-8 locale such as C means plain text there.
  [[ -z "$loc" && "${uname_out:-$(uname -s)}" == Darwin* ]] && loc="UTF-8"
  local apple=$'\uf8ff' tux=$'\U1F427'
  [[ "$icons" == "nerd" || "${TERM_PROGRAM:-}" == "ghostty" || "${TERM:-}" == "xterm-ghostty" ]] && nerd=true
  # Icons only where the screen can draw them: a UTF-8 locale, not a dumb terminal or the Linux
  # text console, and not over SSH with plain symbols (the client's fonts are unknown there: the
  # Apple logo only draws on Apple devices). Anything else falls back to the [text].
  if [[ "$icons" != "false" && "${TERM:-}" != "dumb" && "${TERM:-}" != "linux" \
        && ( "$loc" == *[Uu][Tt][Ff]-8* || "$loc" == *[Uu][Tt][Ff]8* ) ]] \
     && { $nerd || [[ -z "${SSH_CONNECTION:-}${SSH_TTY:-}" ]]; }; then
    $nerd && apple=$'\uf179' && tux=$'\uf17c'
    case "${uname_out:-$(uname -s)}" in
      Darwin*) printf '%s' "$apple"; return 0 ;;
      Linux*)
        if [[ "${PLATFORM}" == "Linux" ]]; then printf '%s' "$tux"
        else printf '%s %s' "$tux" "${PLATFORM}"; fi
        return 0 ;;
    esac
  fi
  printf '[%s]' "${PLATFORM}"
}

# The "secrets" indicator: loaded / loaded (N) / loaded, silent / not loaded. At start-up it
# says "found" instead: the banner prints before ~/.bash_profile gets a chance to load them.
# Hidden when the secrets plugin is off, or there's no secrets file and nothing is loaded.
function __chief_banner_secrets() {
  declare -F __chief_secrets_loaded_desc >/dev/null || return 0
  local n=${#CHIEF_SECRETS_LOADED[@]} silent=false f
  if (( n > 0 )); then
    # "silent" only for a load you made quiet; Chief's own start-up load is always quiet.
    local e o
    for f in "${!CHIEF_SECRETS_LOADED[@]}"; do
      e="${CHIEF_SECRETS_LOADED[$f]}"
      IFS='|' read -r _ _ o _ _ <<<"$e"
      [[ "${e##*|}" == "yes" && "$o" != "at start-up"* ]] && silent=true
    done
    local text="secrets: ${CHIEF_COLOR_GREEN}loaded"
    (( n > 1 )) && text+=" (${n})"
    $silent && text+="${CHIEF_NO_COLOR}, ${CHIEF_COLOR_YELLOW}silent"
    printf '%s' "${text}${CHIEF_NO_COLOR}"
    return 0
  fi
  local file="${CHIEF_SECRETS_FILE:-}"
  if [[ -z "$file" || ! -f "$file" ]]; then
    if [[ -f "$HOME/.chief_user-secrets" ]]; then
      file="$HOME/.chief_user-secrets"
    elif [[ -f "$HOME/.chief_user-vault" ]]; then
      file="$HOME/.chief_user-vault"
    else
      return 0
    fi
  fi
  if [[ "${__chief_starting:-}" == "1" ]]; then
    printf '%s' "secrets: ${CHIEF_COLOR_CYAN}found${CHIEF_NO_COLOR}"
  else
    printf '%s' "secrets: ${CHIEF_COLOR_CYAN}not loaded${CHIEF_NO_COLOR}"
  fi
}

function __chief.banner {
  # Which indicators, in order. Unset: the default list. Set but empty: logo and version only.
  local list="${CHIEF_CFG_BANNER_INDICATORS-alias plugins tracking secrets}"
  list="${list//,/ }"
  # Older configs: an explicit false on the per-line switches still hides that indicator.
  [[ "${CHIEF_CFG_BANNER_SHOW_PLUGINS:-true}" == "false" ]] && list=" ${list} " && list="${list// plugins / }"
  [[ "${CHIEF_CFG_BANNER_SHOW_TRACKING:-true}" == "false" ]] && list=" ${list} " && list="${list// tracking / }"

  # Up to 4 indicators, one per logo line; any beyond that share the last line, joined by " · ".
  local slots=() name text
  for name in $list; do
    text="$(__chief_banner_indicator "$name")"
    [[ -z "$text" ]] && continue
    if (( ${#slots[@]} < 4 )); then
      slots+=("$text")
    else
      slots[3]+=" · ${text}"
    fi
  done

  # CHIEF_CFG_BANNER_STYLE=compact: a 13-column logo (box-drawing characters) that leaves
  # about 12 more columns for the indicators on narrow screens. Indicators sit beside the
  # 3 logo lines (bottom-aligned, extras sharing the last line) and the version goes under
  # the logo, using the space below it. Anything else: the full logo (default).
  if [[ "${CHIEF_CFG_BANNER_STYLE:-full}" == "compact" ]]; then
    # Pre-padded to the same visual width (printf pads by bytes, not characters).
    local small=(
      '┌─┐┬ ┬┬┌─┐┌─┐  '
      '│  ├─┤│├┤ ├┤   '
      '└─┘┴ ┴┴└─┘└    '
    )
    if (( ${#slots[@]} > 3 )); then
      slots[2]+=" · ${slots[3]}"
      unset 'slots[3]'
    fi
    local j cfirst=$(( 3 - ${#slots[@]} ))
    for j in 0 1 2; do
      local cslot=""
      (( j >= cfirst )) && cslot="${slots[$((j - cfirst))]:-}"
      echo -e "${CHIEF_COLOR_YELLOW}${small[$j]}${CHIEF_NO_COLOR}${cslot}${CHIEF_NO_COLOR}"
    done
    echo -e "$(__chief_banner_muted)${CHIEF_VERSION} $(__chief_banner_platform)${CHIEF_NO_COLOR}"
    __chief_stale_hint
    return 0
  fi

  # Full logo, lines padded to one width so the indicators line up in a single column.
  local art=(
    '        __    _      ____'
    '  _____/ /_  (_)__  / __/'
    ' / ___/ __ \/ / _ \/ /_'
    '/ /__/ / / / /  __/ __/'
  )
  # Bottom-align: with fewer than 4 indicators they sit next to the logo's body, ending
  # just above the version line (the long-standing look), not at its top edge.
  local i pad first=$(( 4 - ${#slots[@]} ))
  for i in 0 1 2 3; do
    pad="$(printf '%-26s' "${art[$i]}")"
    local slot=""
    (( i >= first )) && slot="${slots[$((i - first))]:-}"
    echo -e "${CHIEF_COLOR_YELLOW}${pad}${CHIEF_NO_COLOR}${slot}${CHIEF_NO_COLOR}"
  done
  echo -e "${CHIEF_COLOR_YELLOW}\___/_/ /_/_/\___/_/ ${CHIEF_NO_COLOR}$(__chief_banner_muted)${CHIEF_VERSION} $(__chief_banner_platform)${CHIEF_NO_COLOR}"
  __chief_stale_hint
}

# Print a command's help (its USAGE text) to fit the terminal. Consecutive prose lines are one
# paragraph: they're joined and wrapped at word boundaries to the terminal's width. Formatting
# is kept as written: indented lines (options, examples, columns), Usage: lines, list items
# (- * 1.), headers ("Options:"), and blank lines. A line ending in ":" ends its paragraph. A "Name: text" line starts a new
# paragraph. Not a terminal (a pipe, a file, tests): each paragraph stays on one line.
function __chief_help_print() {
  local width="${CHIEF_HELP_WIDTH:-0}"   # CHIEF_HELP_WIDTH: a fixed width (tests)
  if [[ "$width" == 0 && -t 1 ]]; then
    width="${COLUMNS:-}"
    [[ "$width" =~ ^[0-9]+$ ]] || width="$(tput cols 2>/dev/null)"
    [[ "$width" =~ ^[0-9]+$ && "$width" -gt 20 ]] || width=80
  fi
  printf '%b\n' "$*" | awk -v w="$width" '
    function vis(s) { gsub(/\033\[[0-9;]*m/, "", s); return s }
    function wrap(t,   n, i, words, line, ll, wl) {
      n = split(t, words, " "); line = ""; ll = 0
      for (i = 1; i <= n; i++) {
        wl = length(vis(words[i]))
        if (ll > 0 && ll + 1 + wl > w) { print line; line = words[i]; ll = wl }
        else if (ll > 0) { line = line " " words[i]; ll += 1 + wl }
        else { line = words[i]; ll = wl }
      }
      if (line != "") print line
    }
    function flush() { if (p != "") { if (w > 0) wrap(p); else print p }; p = "" }
    {
      v = vis($0)
      if (v ~ /^[ \t]*$/ || v ~ /^[ \t]/ || (v ~ /^[A-Z][A-Za-z ]*:[ \t]*$/ && length(v) <= 34) || v ~ /^Usage:/ || v ~ /^[-*] / || v ~ /^[0-9]+[.)] /) {
        flush(); print; next
      }
      if (v ~ /^[A-Z][A-Za-z ]*: /) flush()
      p = (p == "" ? $0 : p " " $0)
      if (v ~ /:[ \t]*$/) flush()   # a sentence that introduces a list ends its paragraph
    }
    END { flush() }'
}

# Did Chief's files change since this shell loaded them (a manual branch switch, git pull,
# or an update from another terminal)? Compare the loaded version with the VERSION file on
# disk and, if they differ, say how to catch up. Shown under the banner (chief.help,
# chief.status, start-up); silent when they match.
# The version in Chief's VERSION file on disk (may differ from $CHIEF_VERSION, the loaded one).
function __chief_version_on_disk() {
  grep -o 'CHIEF_VERSION="[^"]*"' "${CHIEF_PATH}/VERSION" 2>/dev/null | head -1 | cut -d'"' -f2
}

function __chief_stale_hint() {
  local on_disk
  on_disk="$(__chief_version_on_disk)"
  [[ -n "$on_disk" && -n "${CHIEF_VERSION:-}" && "$on_disk" != "$CHIEF_VERSION" ]] || return 0
  echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} ${CHIEF_PATH} is now ${on_disk}, but this shell loaded ${CHIEF_VERSION}. Run: ${CHIEF_COLOR_GREEN}chief.reload${CHIEF_NO_COLOR}"
}

# Display "hints" text and dynamically display alias if necessary.
function __chief.hints_text() {
  # Usage: __chief.hints_text [--verbose] [--no-tracking]
  local show_tracking=true
  local show_hints=false
  local arg
  
  # Parse arguments
  for arg in "$@"; do
    case "$arg" in
      --verbose)
        show_hints=true
        ;;
      --no-tracking)
        show_tracking=false
        ;;
    esac
  done
  
  if __chief_true "${CHIEF_CFG_HINTS}" || $show_hints; then
    local cmd_prefix=$(__chief_get_command_prefix)
    # The [tab] line sells completion: with it on, Tab also fills in options, settings,
    # values and plugin names; with it off (the default), say how to turn it on.
    local tab_hint="${CHIEF_COLOR_GREEN}${cmd_prefix}[tab]${CHIEF_NO_COLOR} for available commands."
    if __chief_true "${CHIEF_CFG_COMPLETION:-false}"; then
      tab_hint="${CHIEF_COLOR_GREEN}${cmd_prefix}[tab]${CHIEF_NO_COLOR} for commands; Tab also completes options, settings, values and plugin names."
    elif (( ${BASH_VERSINFO[0]:-0} >= 4 )); then
      tab_hint="${CHIEF_COLOR_GREEN}${cmd_prefix}[tab]${CHIEF_NO_COLOR} for commands. Want Tab to fill in options, settings and plugin names too? ${CHIEF_COLOR_GREEN}${cmd_prefix}config set completion true${CHIEF_NO_COLOR}"
    fi
    # If plugins are not set to auto-update, display a message.
    if [[ ${CHIEF_CFG_PLUGINS_TYPE} == "remote" ]] && ! __chief_true "${CHIEF_CFG_PLUGINS_CHECK_UPDATES}"; then   
      echo -e "${tab_hint}"
      echo -e "${CHIEF_COLOR_GREEN}${cmd_prefix}plugin update${CHIEF_NO_COLOR} to update/load plugins. | ${CHIEF_COLOR_GREEN}${cmd_prefix}update${CHIEF_NO_COLOR} to update Chief."
    else
      echo -e "${tab_hint}"
      echo -e "${CHIEF_COLOR_GREEN}${cmd_prefix}update${CHIEF_NO_COLOR} to update Chief."
    fi
    local user_plugin_list=$(__chief_get_plugins)
    if [[ ${user_plugin_list} != "" ]]; then
      echo -e "${CHIEF_COLOR_GREEN}User plugins: ${CHIEF_COLOR_CYAN}${user_plugin_list}${CHIEF_NO_COLOR}"
    fi
    # Show branch tracking status (only if not already shown in banner)
    if $show_tracking; then
      local update_branch
      update_branch="$(__chief_update_branch)"
      if __chief_update_branch_auto; then
        # Auto mode: switching is a checkout away; no config change needed.
        local other=main
        [[ "${update_branch}" == "main" ]] && other=dev
        echo -e "${CHIEF_COLOR_CYAN}Tracking: ${CHIEF_COLOR_GREEN}${update_branch}${CHIEF_COLOR_CYAN} (auto: follows ${CHIEF_PATH}) | switch: ${CHIEF_COLOR_GREEN}git -C ${CHIEF_PATH} switch ${other}${CHIEF_NO_COLOR}"
      elif [[ "${update_branch}" == "dev" ]]; then
        echo -e "${CHIEF_COLOR_CYAN}Tracking: ${CHIEF_COLOR_YELLOW}${update_branch}${CHIEF_COLOR_RED} (bleeding-edge)${CHIEF_COLOR_CYAN} branch | ${CHIEF_COLOR_GREEN}${cmd_prefix}config set update_branch main${CHIEF_COLOR_CYAN} for stable${CHIEF_NO_COLOR}"
      elif [[ "${update_branch}" == "main" ]]; then
        echo -e "${CHIEF_COLOR_CYAN}Tracking: ${CHIEF_COLOR_GREEN}${update_branch}${CHIEF_COLOR_CYAN} (stable) branch | ${CHIEF_COLOR_GREEN}${cmd_prefix}config set update_branch dev${CHIEF_COLOR_CYAN} for latest features${CHIEF_NO_COLOR}"
      else
        echo -e "${CHIEF_COLOR_CYAN}Tracking: ${CHIEF_COLOR_CYAN}${update_branch}${CHIEF_COLOR_YELLOW} (custom)${CHIEF_COLOR_CYAN} branch | ${CHIEF_COLOR_GREEN}${cmd_prefix}config set update_branch main${CHIEF_COLOR_CYAN} for stable${CHIEF_NO_COLOR}"
      fi
    fi
    echo ""
    echo -e "${CHIEF_COLOR_YELLOW}Essential Commands:${CHIEF_NO_COLOR}"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}config${CHIEF_NO_COLOR} to edit configuration file | ${CHIEF_COLOR_GREEN}${cmd_prefix}config set <option> <value>${CHIEF_NO_COLOR} to set config directly
    - ${CHIEF_COLOR_GREEN}${cmd_prefix}config update${CHIEF_NO_COLOR} to update config with new template options"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}help${CHIEF_NO_COLOR} for comprehensive help | ${CHIEF_COLOR_GREEN}${cmd_prefix}help --compact${CHIEF_NO_COLOR} for quick reference"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}whereis <name>${CHIEF_NO_COLOR} to find any function/alias location"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}secrets${CHIEF_NO_COLOR} edit|load|save|status|forget for encrypted secrets files (Ansible Vault or GPG) | ${CHIEF_COLOR_GREEN}${cmd_prefix}vault_*${CHIEF_NO_COLOR} for HashiCorp Vault read/write"
    echo ""
    echo -e "${CHIEF_COLOR_YELLOW}Quick Customization:${CHIEF_NO_COLOR}"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}config set prompt true${CHIEF_NO_COLOR} for git-aware prompt | ${CHIEF_COLOR_GREEN}${cmd_prefix}git_legend${CHIEF_NO_COLOR} for colors"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}config set multiline_prompt true${CHIEF_NO_COLOR} for multi-line prompt"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}config set short_path true${CHIEF_NO_COLOR} for compact directory paths"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}config set prompt_right true${CHIEF_NO_COLOR} for status, time taken and clock (${CHIEF_COLOR_GREEN}prompt_clock 12${CHIEF_NO_COLOR} for 3:07p)"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}config set prompt_style legacy${CHIEF_NO_COLOR} for Chief's original prompt (${CHIEF_COLOR_GREEN}chief${CHIEF_NO_COLOR} is the default)"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}config set prompt_host auto${CHIEF_NO_COLOR} / ${CHIEF_COLOR_GREEN}prompt_user auto${CHIEF_NO_COLOR} to show them only over SSH or as root"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}config set completion true${CHIEF_NO_COLOR} for Tab completion of chief.* commands (Bash 4+)"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}config set blesh true${CHIEF_NO_COLOR} for type-ahead suggestions as you type, like zsh (ble.sh)"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}config list${CHIEF_NO_COLOR} to see every setting, its value in effect and where it comes from"
    echo ""
    echo -e "${CHIEF_COLOR_YELLOW}Plugin Management:${CHIEF_NO_COLOR}"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}plugin [name]${CHIEF_NO_COLOR} to create/edit plugins | ${CHIEF_COLOR_GREEN}${cmd_prefix}plugin -?${CHIEF_NO_COLOR} to list"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}plugin status${CHIEF_NO_COLOR} to see enabled/disabled plugins"
    echo -e "- ${CHIEF_COLOR_GREEN}${cmd_prefix}plugin root${CHIEF_NO_COLOR} to navigate to plugins directory"
    local _core_dis _user_dis _c_fmt _u_fmt
    _core_dis="$(__chief_plugin_normalize_disabled_list "${CHIEF_CFG_PLUGINS_DISABLED_CORE:-}")"
    _user_dis="$(__chief_plugin_normalize_disabled_list "${CHIEF_CFG_PLUGINS_DISABLED_USER:-}")"
    if [[ -n "$_core_dis" ]] || [[ -n "$_user_dis" ]]; then
      _c_fmt="$(__chief_format_plugin_list "${_core_dis:-}")"
      _u_fmt="$(__chief_format_plugin_list "${_user_dis:-}")"
      echo -e "- ${CHIEF_COLOR_YELLOW}Disabled:${CHIEF_NO_COLOR} ${CHIEF_COLOR_CYAN}core:${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}${_c_fmt:-<none>}${CHIEF_NO_COLOR}; ${CHIEF_COLOR_CYAN}user:${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}${_u_fmt:-<none>}${CHIEF_NO_COLOR}"
    fi
    echo ""
    if [[ ${1} != '--verbose' ]]; then
      echo -e "${CHIEF_COLOR_CYAN}** Run ${CHIEF_COLOR_GREEN}${cmd_prefix}config set hints=false${CHIEF_COLOR_CYAN} to disable these hints. **${CHIEF_NO_COLOR}"
      echo ""
    fi
  else
    echo ""
  fi
}

# Display compact Chief hints and tips
function chief.hints() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [--no-banner]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Display compact Chief tips, hints, and quick command reference.
Shows banner by default unless --no-banner is specified.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --no-banner    Skip showing Chief banner

${CHIEF_COLOR_GREEN}Features:${CHIEF_NO_COLOR}
- Quick command overview
- Plugin status and suggestions
- Configuration tips
- Essential workflow commands

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME                    # Show banner with hints
  $FUNCNAME --no-banner       # Show hints without banner
"

  if [[ $1 == "-?" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  # Show banner by default unless --no-banner is specified
  if [[ $1 != "--no-banner" ]]; then
    __chief.banner
    echo
    __chief.hints_text --verbose --no-tracking
  else
    __chief.hints_text --verbose
  fi
}

# Comprehensive Chief help system
function chief.help() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [category] [options]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Display Chief help information, commands, and usage examples.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  category    Help category: commands, plugins, plugin-dev, config, search (optional)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --compact, -c   Show compact command reference
  --search <term> Search for specific commands or topics
  -?, --help      Show this help

${CHIEF_COLOR_GREEN}Categories:${CHIEF_NO_COLOR}
  commands    Core Chief commands and usage
  plugins     Plugin management and available plugins
  plugin-dev  Writing a plugin: conventions, help, Tab completion, helpers
  config      Configuration options and setup
  search      Search through available functions

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME                    # Show full help with banner
  $FUNCNAME commands          # Show only core commands
  $FUNCNAME plugins           # Show plugin information
  $FUNCNAME plugin-dev        # How to write a plugin
  $FUNCNAME config            # Show configuration help
  $FUNCNAME --compact         # Compact command reference
  $FUNCNAME --search git      # Search for git-related commands
"

  if [[ $1 == "-?" ]] || [[ $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  case "${1:-full}" in
    commands|cmd)
      __chief_show_core_commands
      ;;
    plugins|plug)
      __chief_show_plugin_help
      ;;
    plugin-dev|dev)
      __chief_plugin_dev_help
      ;;
    config|cfg)
      __chief_show_configuration_help
      ;;
    search)
      __chief_search_help "$2"
      ;;
    --compact|-c)
      __chief_show_compact_reference
      ;;
    --search)
      __chief_search_help "$2"
      ;;
    full|*)
      local cmd_prefix=$(__chief_get_command_prefix)
      __chief.banner
      echo
      __chief_show_chief_stats
      echo
      echo -e "${CHIEF_COLOR_YELLOW}Available help categories:${CHIEF_NO_COLOR}"
      echo -e "• ${CHIEF_COLOR_GREEN}${cmd_prefix}help commands${CHIEF_NO_COLOR}  - Core commands and usage"
      echo -e "• ${CHIEF_COLOR_GREEN}${cmd_prefix}help plugins${CHIEF_NO_COLOR}   - Plugin management"
      echo -e "• ${CHIEF_COLOR_GREEN}${cmd_prefix}help config${CHIEF_NO_COLOR}    - Configuration options"
      echo -e "• ${CHIEF_COLOR_GREEN}${cmd_prefix}help --compact${CHIEF_NO_COLOR} - Quick reference"
      echo -e "• ${CHIEF_COLOR_GREEN}${cmd_prefix}hints${CHIEF_NO_COLOR}          - Quick tips and workflow"
      echo -e "• ${CHIEF_COLOR_GREEN}${cmd_prefix}status${CHIEF_NO_COLOR}         - Banner + stats (incl. disabled plugins)"
      echo
      echo -e "${CHIEF_COLOR_CYAN}Quick start: ${CHIEF_COLOR_GREEN}${cmd_prefix}[tab][tab]${CHIEF_NO_COLOR} to see all commands"
      echo
      echo -e "${CHIEF_COLOR_YELLOW}🐛 Bug Reports & Issues:${CHIEF_NO_COLOR}"
      echo -e "Found a bug or need help? Please create an issue on GitHub:"
      echo -e "• ${CHIEF_COLOR_CYAN}${CHIEF_REPO}/issues${CHIEF_NO_COLOR}"
      echo -e "• Include your OS version: ${CHIEF_COLOR_GREEN}$(uname -s) $(uname -r)${CHIEF_NO_COLOR}"
      echo -e "• Provide steps to reproduce the issue"
      echo -e "• Include relevant error messages and Chief version: ${CHIEF_COLOR_GREEN}${CHIEF_VERSION}${CHIEF_NO_COLOR}"
      ;;
  esac
}

# Display Chief version info.
function __chief.info() {
  # Usage: __chief.info
  __chief.banner
  echo -e "${CHIEF_COLOR_CYAN}${CHIEF_REPO}${CHIEF_NO_COLOR}"
}

# The release notes for the running version: the GitHub release for a release (v3.3.1), the
# notes file on dev for a dev version (v3.3.1-dev).
function __chief_notes_url() {
  local ver="${1:-$CHIEF_VERSION}"
  [[ -n "$ver" && -n "${CHIEF_REPO:-}" ]] || return 1
  if [[ "$ver" == *-dev ]]; then
    printf '%s\n' "${CHIEF_REPO}/blob/dev/release-notes/${ver}.md"
  else
    printf '%s\n' "${CHIEF_REPO}/releases/tag/${ver}"
  fi
}

# chief.ver: the banner, the repository, a link to this version's release notes, and where
# to report a bug.
function __chief.ver() {
  local url
  __chief.info
  url="$(__chief_notes_url)" && echo -e "Release notes: ${CHIEF_COLOR_CYAN}${url}${CHIEF_NO_COLOR}"
  [[ -n "${CHIEF_REPO:-}" ]] && echo -e "Report a bug: ${CHIEF_COLOR_CYAN}${CHIEF_REPO}/issues${CHIEF_NO_COLOR} (include this version and your OS)"
}

# Show Chief status (banner + stats including enabled/disabled plugins)
function chief.status() {
  __chief.banner
  echo
  __chief_show_chief_stats
  # Alias: on or off, always shown (the banner's alias indicator only shows when it's on).
  if [[ -n ${CHIEF_CFG_ALIAS:-} ]]; then
    local alias_name
    alias_name="$(__chief_lower "${CHIEF_CFG_ALIAS}")"
    if declare -F "${alias_name}.help" >/dev/null; then
      echo -e "${CHIEF_COLOR_MAGENTA}Alias:${CHIEF_NO_COLOR} ${CHIEF_COLOR_GREEN}on${CHIEF_NO_COLOR}: ${CHIEF_COLOR_CYAN}${alias_name}.*${CHIEF_NO_COLOR} = chief.* (CHIEF_CFG_ALIAS=${CHIEF_CFG_ALIAS})"
    else
      echo -e "${CHIEF_COLOR_MAGENTA}Alias:${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}set but not active${CHIEF_NO_COLOR}: CHIEF_CFG_ALIAS=${CHIEF_CFG_ALIAS} (open a new terminal, or chief.reload)"
    fi
  else
    echo -e "${CHIEF_COLOR_MAGENTA}Alias:${CHIEF_NO_COLOR} off (only chief.*). Turn on with: chief.config set alias <name>"
  fi
  # Shared repo: which settings/profile layers are in use, plus the user in a team repo.
  if __chief_team_mode; then
    local who="${CHIEF_CFG_USER:-}"
    if [[ -z "$who" ]]; then
      who="${CHIEF_COLOR_YELLOW}not set${CHIEF_NO_COLOR} (personal layers off: chief.config set user <name>)"
    elif ! __chief_user_valid "$who"; then
      who="${CHIEF_COLOR_YELLOW}${who} (invalid name)${CHIEF_NO_COLOR}"
    fi
    echo -e "${CHIEF_COLOR_MAGENTA}Team repo:${CHIEF_NO_COLOR} user ${who} · settings: ${CHIEF_CONFIG_LAYERS:-local} · profile: ${CHIEF_PROFILE_LAYERS:-none}"
  elif [[ -n "$(__chief_shared_dir)" && -d "$(__chief_shared_dir)" ]]; then
    echo -e "${CHIEF_COLOR_MAGENTA}Shared repo:${CHIEF_NO_COLOR} settings: ${CHIEF_CONFIG_LAYERS:-local} · profile: ${CHIEF_PROFILE_LAYERS:-none}"
  fi
  # Secrets loaded into this shell, and how (manually, by a start-up file, silently...).
  if declare -F __chief_secrets_loaded_report >/dev/null; then
    __chief_secrets_loaded_report
  else
    echo -e "${CHIEF_COLOR_MAGENTA}Secrets:${CHIEF_NO_COLOR} secrets plugin is off (chief.plugin enable core.secrets)"
  fi
  case "$(__chief_dev_tools_state)" in
    active)  echo -e "${CHIEF_COLOR_MAGENTA}Dev tools:${CHIEF_NO_COLOR} active (chief.release status, chief.release prepare, chief.release publish, chief.release retarget, chief.release notes)" ;;
    branch)  echo -e "${CHIEF_COLOR_MAGENTA}Dev tools:${CHIEF_NO_COLOR} on, but inactive: ${CHIEF_PATH} is not on the dev branch (they only load on dev)" ;;
    missing) echo -e "${CHIEF_COLOR_MAGENTA}Dev tools:${CHIEF_NO_COLOR} on, but this checkout has no libs/dev (release archive?)" ;;
  esac
}

# Directory Chief loads keys from: CHIEF_CFG_SSH_KEYS_PATH if set, otherwise ~/.ssh.
function __chief_ssh_keys_path() {
  echo "${CHIEF_CFG_SSH_KEYS_PATH:-$HOME/.ssh}"
}

# Should Chief load SSH keys at start-up / reload? CHIEF_CFG_SSH_LOAD_KEYS=true|false.
# Configs from before that switch existed don't have it: there, a set CHIEF_CFG_SSH_KEYS_PATH
# meant "auto-load", so keep honoring that.
function __chief_ssh_autoload_on() {
  if [[ -n "${CHIEF_CFG_SSH_LOAD_KEYS:-}" ]]; then
    [[ "${CHIEF_CFG_SSH_LOAD_KEYS}" == true ]]
    return
  fi
  [[ -n "${CHIEF_CFG_SSH_KEYS_PATH:-}" ]]
}

# Linux: make sure this shell has a reachable ssh-agent, starting one if needed. Must run in
# the shell itself (not in $(...) or the spinner's background subshell), or SSH_AUTH_SOCK and
# SSH_AGENT_PID stay in the subshell. "ssh-add -l" exits 2 only when no agent can be reached
# (1 means a running agent with no keys yet). macOS has a launchd agent, so nothing to do there.
function __chief_ssh_ensure_agent() {
  [[ ${PLATFORM} == "MacOS" ]] && return 0
  command -v ssh-agent >/dev/null 2>&1 || return 1
  local rc=2
  if [[ -n "$SSH_AUTH_SOCK" ]]; then
    ssh-add -l >/dev/null 2>&1
    rc=$?
  fi
  if [[ $rc -ne 2 ]]; then
    __chief_print "Using existing SSH agent (PID: ${SSH_AGENT_PID:-unknown})" "$1"
    return 0
  fi
  __chief_print "Starting SSH agent..." "$1"
  local agent_env
  agent_env="$(ssh-agent -s)" || { __chief_print "Could not start ssh-agent." "$1"; return 1; }
  eval "$agent_env" >/dev/null
  __chief_print "SSH agent started (PID: ${SSH_AGENT_PID})" "$1"
}

function __chief_ssh_key_fingerprint() {
  # Public key fingerprint for <private-key>, or empty when it can't be read without a prompt.
  local key="$1" pub="${1}.pub" out
  if [[ -f "$pub" ]]; then
    out="$(ssh-keygen -lf "$pub" 2>/dev/null)" && { echo "${out%% *}"; return 0; }
  fi
  # Empty passphrase only: a key that needs one would prompt.
  out="$(ssh-keygen -lf -P "" "$key" 2>/dev/null)" && { echo "${out%% *}"; return 0; }
  return 1
}

function __chief_ssh_agent_fingerprints() {
  ssh-add -l 2>/dev/null | awk 'NF>=2 {print $2}'
}

# True when this key is already in the agent (fingerprint match).
function __chief_ssh_key_in_agent() {
  local fp agents
  fp="$(__chief_ssh_key_fingerprint "$1")" || return 1
  [[ -n "$fp" ]] || return 1
  agents="$(__chief_ssh_agent_fingerprints)"
  [[ " $agents " == *" $fp "* ]]
}

# 0 when the key has no passphrase (can be added without prompting).
function __chief_ssh_key_no_passphrase() {
  ssh-keygen -y -P "" -f "$1" >/dev/null 2>&1
}

function __chief_load_ssh_keys() {
  local keys_path verbose_mode=false summary_mode=false
  local added=0 already=0 needs_pass=0 failed=0 legacy=0
  local -a added_names=() already_names=() pass_names=() fail_names=() legacy_names=()
  keys_path="$(__chief_ssh_keys_path)"
  __CHIEF_SSH_LOAD_SUMMARY=""
  for arg in "$@"; do
    case "$arg" in
      --verbose) verbose_mode=true ;;
      --summary) summary_mode=true ;;
    esac
  done
  if __chief_true "${CHIEF_CFG_VERBOSE}"; then verbose_mode=true; fi

  local load="/usr/bin/ssh-add"
  if [[ ${PLATFORM} == "MacOS" ]]; then
    load="/usr/bin/ssh-add --apple-use-keychain"
  elif [[ $(uname) == "Linux" ]]; then
    __chief_ssh_ensure_agent "$1"
  fi

  if [[ ! -d "${keys_path}" ]]; then
    __CHIEF_SSH_LOAD_SUMMARY="keys directory missing: ${keys_path}"
    $summary_mode || __chief_print "SSH keys directory does not exist: ${keys_path}" "$1"
    return 1
  fi

  $summary_mode || __chief_print "Loading SSH keys from: ${keys_path}..." "$1"

  # macOS: keys already in the keychain, without prompting.
  if [[ ${PLATFORM} == "MacOS" ]]; then
    /usr/bin/ssh-add --apple-load-keychain >/dev/null 2>&1 || true
  fi

  local ssh_key key_name show tilde_key have_tty=false
  [[ -t 0 && -t 2 ]] && have_tty=true
  show="$keys_path"
  [[ "$show" == "$HOME"/* ]] && show="~${show#"$HOME"}"

  for ssh_key in "${keys_path}"/*.key "${keys_path}"/*.private; do
    [[ -f "${ssh_key}" ]] || continue
    key_name="${ssh_key##*/}"
    tilde_key="$ssh_key"
    [[ "$tilde_key" == "$HOME"/* ]] && tilde_key="~${tilde_key#"$HOME"}"
    if [[ "$key_name" == *.private ]]; then
      legacy=$((legacy + 1))
      legacy_names+=("$key_name")
    fi
    if __chief_ssh_key_in_agent "$ssh_key"; then
      already=$((already + 1))
      already_names+=("$key_name")
      $verbose_mode && ! $summary_mode && __chief_print "Already in agent: ${tilde_key}" --verbose
      continue
    fi
    if ! __chief_ssh_key_no_passphrase "$ssh_key"; then
      if ! $have_tty; then
        needs_pass=$((needs_pass + 1))
        pass_names+=("$key_name")
        $verbose_mode && ! $summary_mode && __chief_print "Needs a passphrase (no terminal): ${tilde_key}" --verbose
        continue
      fi
      # Terminal: ask once. Don't run ssh-add a second time on failure (that would prompt again).
      $summary_mode && __chief_steps_clear_running 2>/dev/null
      $verbose_mode || $summary_mode || __chief_print "Loading key: ${tilde_key}" "$1"
      if $verbose_mode && ! $summary_mode; then __chief_print "Loading key: ${tilde_key}" --verbose; fi
      if ${load} "${ssh_key}" </dev/tty 2>/dev/tty; then
        added=$((added + 1))
        added_names+=("$key_name")
      else
        failed=$((failed + 1))
        fail_names+=("$key_name")
        $verbose_mode && ! $summary_mode && __chief_print "Failed (wrong passphrase?): ${tilde_key}" --verbose
      fi
      continue
    fi
    $verbose_mode && ! $summary_mode && __chief_print "Loading key: ${tilde_key}" --verbose
    if ${load} "${ssh_key}" 2>/dev/null; then
      added=$((added + 1))
      added_names+=("$key_name")
    else
      failed=$((failed + 1))
      fail_names+=("$key_name")
      $verbose_mode && ! $summary_mode && __chief_print "Failed to load key: ${tilde_key}" --verbose
    fi
  done

  # Name the keys in the summary (reload/start-up only showed counts before).
  local agent_n parts=() names
  __chief_ssh_join_names() { local IFS=', '; echo "$*"; }
  agent_n="$(__chief_ssh_agent_key_count)"
  if (( added > 0 )); then
    names="$(__chief_ssh_join_names "${added_names[@]}")"
    parts+=("${added} added (${names})")
  fi
  if (( already > 0 )); then
    names="$(__chief_ssh_join_names "${already_names[@]}")"
    parts+=("${already} already loaded (${names})")
  fi
  if (( needs_pass > 0 )); then
    names="$(__chief_ssh_join_names "${pass_names[@]}")"
    parts+=("${needs_pass} needs a passphrase (${names})")
  fi
  if (( failed > 0 )); then
    names="$(__chief_ssh_join_names "${fail_names[@]}")"
    parts+=("${failed} failed (${names})")
  fi
  (( ${#parts[@]} == 0 )) && parts+=("no *.key/*.private in ${show}")
  parts+=("${agent_n} in the agent")
  __CHIEF_SSH_LOAD_SUMMARY=""
  local p
  for p in "${parts[@]}"; do
    __CHIEF_SSH_LOAD_SUMMARY+="${__CHIEF_SSH_LOAD_SUMMARY:+ · }${p}"
  done
  unset -f __chief_ssh_join_names

  if $verbose_mode && ! $summary_mode; then
    ((${#added_names[@]})) && __chief_print "Added: ${added_names[*]}" --verbose
    ((${#already_names[@]})) && __chief_print "Already loaded: ${already_names[*]}" --verbose
    ((${#pass_names[@]})) && __chief_print "Needs a passphrase: ${pass_names[*]} (run chief.ssh_load-keys)" --verbose
    ((${#fail_names[@]})) && __chief_print "Failed: ${fail_names[*]}" --verbose
  fi
  if (( legacy > 0 )); then
    local tip="Legacy *.private name(s): ${legacy_names[*]}. Rename to *.key (e.g. mv key.private key.key)."
    if $summary_mode; then
      __chief_steps_note "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} ${tip}" 2>/dev/null || __chief_print "$tip" --verbose
    else
      __chief_print "$tip" "$1"
    fi
  fi

  if [[ "${1}" == '--verbose' ]] || $verbose_mode; then
    __chief_ssh_key_limit_hint "$(__chief_ssh_offered_key_count)" --always
  else
    __chief_ssh_key_limit_hint "$(__chief_ssh_offered_key_count)"
  fi
  (( failed == 0 ))
}


# Build Git / VirtualEnv prompt
# 0 when a prompt part set to auto|always|never should show. auto: over SSH, or as root.
# Usage: __chief_prompt_show <CHIEF_CFG_PROMPT_HOST|CHIEF_CFG_PROMPT_USER value>
function __chief_prompt_show() {
  case "${1:-always}" in
    never) return 1 ;;
    auto) [[ -n "${SSH_CONNECTION:-}${SSH_CLIENT:-}${SSH_TTY:-}" || ${EUID:-1} -eq 0 ]] ;;
    *) return 0 ;;
  esac
}

# 0 on Bash 4.4+, which the right side and the command timer need (PS0, bind -x with
# READLINE_LINE). The left side works on any Bash.
function __chief_prompt_right_ok() {
  (( BASH_VERSINFO[0] > 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] >= 4) ))
}

# One PROMPT_COMMAND string without one command (a whole word), and without the empty commands
# and separators that leaves behind. Usage: __chief_prompt_strip_cmd <string> <command>
function __chief_prompt_strip_cmd() {
  local pc="$1" cmd="$2" nl=$'\n' prev="" re
  re="(^|[[:space:];])${cmd}([[:space:];]|$)"
  while [[ "$pc" =~ $re ]]; do
    pc="${pc/"${BASH_REMATCH[0]}"/"${BASH_REMATCH[1]}${BASH_REMATCH[2]}"}"
  done
  while [[ "$pc" != "$prev" ]]; do
    prev="$pc"
    pc="${pc//"${nl}${nl}"/$nl}"
    pc="${pc//"; ;"/;}"; pc="${pc//";;"/;}"
    pc="${pc//";${nl}"/$nl}"; pc="${pc//"${nl};"/$nl}"; pc="${pc//"; ${nl}"/$nl}"
    pc="${pc#[[:space:];]}"; pc="${pc%[[:space:];]}"
  done
  printf '%s' "$pc"
}

# With CHIEF_CFG_PROMPT=true Chief draws the prompt, so its builder must run last in
# PROMPT_COMMAND: a prompt tool started after Chief (a plugin, chief.on_startup, ~/.bashrc)
# adds its own hook after Chief's, or wraps all of PROMPT_COMMAND, and would set PS1 over
# Chief's. Move the builder back to the end; every other hook stays, in its order. Nothing
# changes when the builder is already last, or isn't in PROMPT_COMMAND by name (your own
# function that calls it is left as you wrote it). Runs after start-up and before each prompt.
function __chief_prompt_keep_last() {
  __chief_true "${CHIEF_CFG_PROMPT:-false}" || return 0
  local b=__chief_build_git_prompt re="(^|[[:space:];])__chief_build_git_prompt([[:space:];]|$)"
  [[ "${PROMPT_COMMAND[*]:-}" =~ $re ]] || return 0
  if [[ "$(declare -p PROMPT_COMMAND 2>/dev/null)" == "declare -a"* ]]; then
    local last="${PROMPT_COMMAND[${#PROMPT_COMMAND[@]}-1]}" kept=() e
    last="${last%"${last##*[![:space:];]}"}"
    [[ "$last" == "$b" || "$last" == *[[:space:]\;]"$b" ]] && return 0
    for e in "${PROMPT_COMMAND[@]}"; do
      e="$(__chief_prompt_strip_cmd "$e" "$b")"
      [[ -n "$e" ]] && kept+=("$e")
    done
    PROMPT_COMMAND=("${kept[@]}" "$b")
  else
    local pc="${PROMPT_COMMAND:-}"
    pc="${pc%"${pc##*[![:space:];]}"}"
    [[ "$pc" == "$b" || "$pc" == *[[:space:]\;]"$b" ]] && return 0
    pc="$(__chief_prompt_strip_cmd "$pc" "$b")"
    PROMPT_COMMAND="${pc:+${pc}; }${b}"
  fi
  __chief_print "Chief's prompt is on (CHIEF_CFG_PROMPT=true): it now runs after the other prompt hooks."
  return 0
}

# CHIEF_CFG_TERM_FALLBACK (default true): when this host doesn't know the terminal type in $TERM
# (a newer terminal over SSH, e.g. Ghostty's xterm-ghostty on an older Linux), bash can't move the
# cursor to redraw the line, so the up arrow and Tab print a new prompt line each time. Use
# xterm-256color (or xterm) instead, and say how to keep the real type. Interactive shells only;
# nothing changes when tput is missing or the type is known.
function __chief_term_check() {
  __chief_true "${CHIEF_CFG_TERM_FALLBACK:-true}" || return 0
  [[ $- == *i* && -n "${TERM:-}" && "$TERM" != dumb ]] || return 0
  command -v tput >/dev/null 2>&1 || return 0
  tput -T "$TERM" longname >/dev/null 2>&1 && return 0
  local was="$TERM" t
  for t in xterm-256color xterm; do
    if tput -T "$t" longname >/dev/null 2>&1; then
      export TERM="$t"
      echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} this host doesn't know TERM=${was}, so Chief uses ${t}." >&2
      if [[ -n "${SSH_CONNECTION:-}" ]]; then
        echo -e "  To keep ${was}, copy it here once from your computer: ${CHIEF_COLOR_GREEN}chief.ssh_terminfo $(hostname -s 2>/dev/null || hostname)${CHIEF_NO_COLOR}" >&2
      fi
      return 0
    fi
  done
  return 0
}

# PROMPT_COMMAND hook for CHIEF_CFG_HISTORY: append the commands run since the last prompt to the
# history file, so a crash, a force-quit or a closed tab loses nothing. Gives $? back untouched, so
# the other hooks and the prompt still see your last command's exit status.
function __chief_history_save() {
  local rc=$?
  history -a 2>/dev/null
  return $rc
}

# CHIEF_CFG_HISTORY (default true): keep command history across tabs, crashes and restarts. Bash writes
# the history file only when a shell exits, and without histappend the last shell to exit replaces it.
# Adds histappend, a per-prompt `history -a`, bigger HISTSIZE/HISTFILESIZE, ignoredups and erasedups in
# HISTCONTROL, and HISTTIMEFORMAT when it is unset. Never lowers a size you set higher, never removes
# anything you set, and does nothing in a non-interactive shell. Safe to run twice (chief.reload).
function __chief_history_apply() {
  __chief_true "${CHIEF_CFG_HISTORY:-true}" || return 0
  [[ $- == *i* ]] || return 0
  shopt -s histappend
  local pair name want
  for pair in HISTSIZE:100000 HISTFILESIZE:200000; do
    name="${pair%%:*}" want="${pair#*:}"
    # Unset, or a smaller number: raise it. A bigger number, or anything else (negative = unlimited): keep.
    if [[ -z "${!name+x}" ]] || { [[ "${!name}" =~ ^[0-9]+$ ]] && (( ${!name} < want )); }; then
      printf -v "$name" '%s' "$want"
    fi
  done
  local ctl
  for ctl in ignoredups erasedups; do
    [[ ":${HISTCONTROL:-}:" == *":${ctl}:"* || ":${HISTCONTROL:-}:" == *":ignoreboth:"* && $ctl == ignoredups ]] ||
      HISTCONTROL="${HISTCONTROL:+${HISTCONTROL}:}${ctl}"
  done
  [[ -n "${HISTTIMEFORMAT+x}" ]] || HISTTIMEFORMAT='%F %T  '
  # The save hook goes first in PROMPT_COMMAND, once (chief.reload doesn't add it again).
  if [[ "${PROMPT_COMMAND[*]:-}" != *__chief_history_save* ]]; then
    if [[ "$(declare -p PROMPT_COMMAND 2>/dev/null)" == "declare -a"* ]]; then
      PROMPT_COMMAND=("__chief_history_save" "${PROMPT_COMMAND[@]}")
    else
      PROMPT_COMMAND="__chief_history_save${PROMPT_COMMAND:+; ${PROMPT_COMMAND}}"
    fi
  fi
  return 0
}

# ble.sh (Bash Line Editor, https://github.com/akinomyoga/ble.sh): type-ahead suggestions as you
# type, like zsh-autosuggestions (CHIEF_CFG_BLESH, off by default). chief.sh sources ble.sh at start-up
# and attaches it last; these helpers find, install and set it up. ble.sh has to be sourced at the
# top level of a start-up file, not inside a function, so the source itself is in chief.sh.

# Where Chief installs ble.sh: ${XDG_DATA_HOME:-~/.local/share}/blesh (ble.sh's own default).
function __chief_blesh_dir() {
  echo "${XDG_DATA_HOME:-$HOME/.local/share}/blesh"
}

# The ble.sh to load: Chief's install, or one a package manager put in a standard place.
# Prints nothing (and returns 1) when there is none.
function __chief_blesh_file() {
  local f
  for f in "$(__chief_blesh_dir)/ble.sh" /opt/homebrew/share/blesh/ble.sh /usr/local/share/blesh/ble.sh \
           /usr/share/blesh/ble.sh; do
    [[ -f "$f" ]] && { echo "$f"; return 0; }
  done
  return 1
}

# 0 when this shell should load ble.sh: the setting is on, the shell is interactive with a real
# terminal (not TERM=dumb, not a pipe), and Bash is 4 or newer (ble.sh's suggestions need it).
function __chief_blesh_wanted() {
  __chief_true "${CHIEF_CFG_BLESH:-false}" || return 1
  [[ $- == *i* && -t 0 && -t 1 ]] || return 1
  [[ -n "${TERM:-}" && "${TERM}" != dumb ]] || return 1
  (( BASH_VERSINFO[0] >= 4 ))
}

# 0 when ble.sh is loaded in this shell (sourced; it may not be attached yet).
function __chief_blesh_active() {
  [[ -n "${BLE_VERSION:-}" ]] && declare -F bleopt >/dev/null
}

# A command Chief can run to install a missing tool, for this machine's package manager.
# Usage: __chief_blesh_pkg_cmd <package for brew> <package for apt> <package for dnf/yum>
function __chief_blesh_pkg_cmd() {
  if command -v brew >/dev/null 2>&1; then echo "brew install $1"
  elif command -v apt-get >/dev/null 2>&1; then echo "sudo apt-get install -y $2"
  elif command -v dnf >/dev/null 2>&1; then echo "sudo dnf install -y $3"
  elif command -v yum >/dev/null 2>&1; then echo "sudo yum install -y $3"
  fi
}

# Download ble.sh's nightly release and install it into __chief_blesh_dir (no build tools needed).
# Uses __CHIEF_BLESH_FETCH (curl or wget). Quiet; the caller shows the progress.
function __chief_blesh_download() {
  local url="https://github.com/akinomyoga/ble.sh/releases/download/nightly/ble-nightly.tar.xz"
  local tmp rc=1 dest
  dest="$(__chief_blesh_dir)"
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/chief-blesh.XXXXXX")" || return 1
  if [[ "${__CHIEF_BLESH_FETCH:-curl}" == curl ]]; then
    curl -fsSL -o "$tmp/ble.tar.xz" "$url"
  else
    wget -q -O "$tmp/ble.tar.xz" "$url"
  fi &&
    tar -xJf "$tmp/ble.tar.xz" -C "$tmp" &&
    [[ -f "$tmp/ble-nightly/ble.sh" ]] &&
    bash "$tmp/ble-nightly/ble.sh" --install "${dest%/blesh}" &&
    [[ -f "$dest/ble.sh" ]] && rc=0
  [[ "$tmp" == */chief-blesh.* ]] && rm -rf -- "$tmp"
  return $rc
}

# Install ble.sh. It needs curl or wget, and a tar that reads .xz (macOS's does; on Linux, the xz
# package). A missing tool is installed with the package manager: after asking in a terminal, or
# right away with --yes. Without a package manager it says what to install. Then the download runs
# behind a spinner. Usage: __chief_blesh_install [--yes]
function __chief_blesh_install() {
  local yes=false; [[ "${1:-}" == --yes ]] && yes=true
  local need="" cmd="" answer=""
  __CHIEF_BLESH_FETCH=""
  if command -v curl >/dev/null 2>&1; then __CHIEF_BLESH_FETCH=curl
  elif command -v wget >/dev/null 2>&1; then __CHIEF_BLESH_FETCH=wget
  else need="curl"; cmd="$(__chief_blesh_pkg_cmd curl curl curl)"
  fi
  if [[ -z "$need" ]] && ! command -v xz >/dev/null 2>&1 && ! tar --version 2>/dev/null | grep -qi bsdtar; then
    need="xz"; cmd="$(__chief_blesh_pkg_cmd xz xz-utils xz)"
  fi
  if [[ -n "$need" ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}ble.sh:${CHIEF_NO_COLOR} installing it needs ${need}, which isn't installed." >&2
    if [[ -z "$cmd" ]]; then
      echo "  Install ${need} with your package manager, then open a new terminal." >&2
      return 1
    fi
    if $yes; then answer=y
    elif [[ -t 0 ]]; then read -r -p "Install it now (${cmd})? [y/N] " answer
    fi
    if [[ ! "$answer" =~ ^[Yy] ]] || ! $cmd; then
      echo "  To install it: ${cmd}  (then open a new terminal)" >&2
      return 1
    fi
    [[ "$need" == curl ]] && __CHIEF_BLESH_FETCH=curl
  fi
  if ! __chief_spin "Installing ble.sh (type-ahead suggestions)..." "__chief_blesh_download"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} could not install ble.sh into $(__chief_tilde "$(__chief_blesh_dir)"). Check the network, or install it yourself: https://github.com/akinomyoga/ble.sh#installation" >&2
    return 1
  fi
  echo -e "${CHIEF_COLOR_GREEN}Installed${CHIEF_NO_COLOR} ble.sh in $(__chief_tilde "$(__chief_blesh_dir)"). Update it later with: ble-update" >&2
  return 0
}

# The ble.sh to source at start-up, installing it first when it's missing. Prints the file, or
# nothing (returns 1) when it's still missing. Messages go to stderr.
function __chief_blesh_ensure() {
  __chief_blesh_file && return 0
  __chief_blesh_install >&2 || return 1
  __chief_blesh_file
}

# After ble.sh is sourced, before it attaches: Chief's defaults, unless ~/.blerc sets its own.
# Suggestions in plain dim gray like zsh-autosuggestions (ble.sh's own default is dark text on a
# light gray background, which stands out on a dark terminal).
function __chief_blesh_setup() {
  local blerc="${HOME}/.blerc"
  [[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/blesh/init.sh" ]] && blerc="${XDG_CONFIG_HOME:-$HOME/.config}/blesh/init.sh"
  if ! grep -q 'auto_complete' "$blerc" 2>/dev/null; then
    ble-face -s auto_complete fg=244 2>/dev/null
  fi
  # Tab as in plain bash, unless the setting asks for ble.sh's menu or ~/.blerc binds Tab itself.
  if [[ "${CHIEF_CFG_BLESH_TAB_STYLE:-bash}" != menu ]] && ! grep -Eq '(C-i|TAB)' "$blerc" 2>/dev/null; then
    __chief_blesh_tab_style_apply
  fi
  return 0
}

# Tab as in plain bash (CHIEF_CFG_BLESH_TAB_STYLE=bash): the first Tab completes as far as the
# matches agree and shows no list; a second Tab in a row lists them. ble.sh's own Tab shows the
# list at once, under the line, until you go on typing. A ble.sh widget, bound by
# __chief_blesh_tab_style_apply.
function ble/widget/chief/complete-bash {
  if [[ "${LASTWIDGET:-}" == "${WIDGET:-}" ]]; then
    ble/widget/complete show_menu
    return
  fi
  # Keep the list hidden: ble.sh would draw it (scrolling the screen to make room) and the clear
  # after would leave the prompt mid-screen. Then clear it, so the second Tab builds it anew.
  local bleopt_complete_menu_complete_opts="${bleopt_complete_menu_complete_opts:-}:hidden"
  ble/widget/complete insert_common
  local rc=$?
  ble/complete/menu/clear 2>/dev/null
  return $rc
}

# Bind Tab (outside a suggestion) for CHIEF_CFG_BLESH_TAB_STYLE: bash, bash's Tab (above); menu,
# ble.sh's own (complete). Waits for ble.sh's editing keys to load, or runs now if they have.
function __chief_blesh_tab_style_apply() {
  __chief_blesh_active && declare -F blehook/eval-after-load >/dev/null || return 1
  local widget=chief/complete-bash
  [[ "${CHIEF_CFG_BLESH_TAB_STYLE:-bash}" == menu ]] && widget=complete
  blehook/eval-after-load keymap_emacs "ble-bind -m emacs -f C-i $widget; ble-bind -m emacs -f TAB $widget"
}

# Key names as this computer's keyboard prints them. Sets mod_ctrl and mod_alt.
function __chief_blesh_key_names() {
  if [[ "${PLATFORM:-}" == MacOS ]]; then mod_ctrl="Control" mod_alt="Option"
  else mod_ctrl="Ctrl" mod_alt="Alt"
  fi
}

function chief.blesh() {
  local mod_ctrl mod_alt
  __chief_blesh_key_names
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.blesh [--keys | --update | --install]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Type-ahead suggestions as you type, like zsh-autosuggestions, from ble.sh (CHIEF_CFG_BLESH).
With no option: the keys to use and how it's set up on this computer.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --keys      Every key bound while a suggestion shows, from ble.sh (yours included)
  --update    Update ble.sh to its latest nightly (ble-update)
  --install   Install ble.sh now (a new terminal with the setting on does this too)
  -?, --help  Show this help

${CHIEF_COLOR_BLUE}Settings:${CHIEF_NO_COLOR}
  chief.config set blesh true              Turn it on (new terminals)
  chief.config set blesh_tab_style menu    Tab lists matches at once (default bash: Tab Tab lists)

${CHIEF_COLOR_BLUE}More:${CHIEF_NO_COLOR}
  Your own ble.sh settings go in ~/.blerc. ble.sh's manual: https://github.com/akinomyoga/ble.sh/wiki"

  case "${1:-}" in
    -\?|--help) __chief_help_print "${USAGE}"; return 0 ;;
    --keys)
      if ! __chief_blesh_active; then
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ble.sh isn't loaded in this terminal. Run chief.blesh to see why." >&2
        return 1
      fi
      ble-import lib/core-complete 2>/dev/null
      ble-bind -m auto_complete -P
      return ;;
    --update)
      local f
      if __chief_blesh_active && declare -F ble-update >/dev/null; then ble-update; return; fi
      f="$(__chief_blesh_file)" || { echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ble.sh isn't installed. Install it with: chief.blesh --install" >&2; return 1; }
      bash "$f" --update
      return ;;
    --install)
      if __chief_blesh_file >/dev/null; then
        echo "ble.sh is already installed: $(__chief_tilde "$(__chief_blesh_file)"). Update it with: chief.blesh --update"
        return 0
      fi
      __chief_blesh_install
      return ;;
    "") ;;
    *) echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unknown option: $1" >&2; __chief_help_print "${USAGE}"; return 1 ;;
  esac

  local on=false file="" blerc=""
  __chief_true "${CHIEF_CFG_BLESH:-false}" && on=true
  file="$(__chief_blesh_file)"
  [[ -f "${HOME}/.blerc" ]] && blerc="${HOME}/.blerc"
  [[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/blesh/init.sh" ]] && blerc="${XDG_CONFIG_HOME:-$HOME/.config}/blesh/init.sh"
  local g="${CHIEF_COLOR_GREEN}" c="${CHIEF_COLOR_CYAN}" y="${CHIEF_COLOR_YELLOW}" n="${CHIEF_NO_COLOR}"

  echo -e "${y}Type-ahead suggestions (ble.sh)${n}"
  echo
  echo -e "${c}Keys while a gray suggestion shows:${n}"
  local -a rows=("→  ${mod_ctrl}+F  ${mod_ctrl}+E|Take all of it")
  rows+=("${mod_alt}+→  ${mod_alt}+F|Take one word" "${mod_ctrl}+J|Take it and run it"
         "${mod_ctrl}+G|Dismiss it (or just keep typing)")
  rows+=("Tab|Completes as usual (blesh_tab_style)")
  # Padded by characters, not with printf (which counts bytes, and → is three).
  local row key pad
  for row in "${rows[@]}"; do
    key="${row%%|*}"
    printf -v pad '%*s' $(( 26 - ${#key} > 1 ? 26 - ${#key} : 1 )) ''
    echo -e "  ${g}${key}${n}${pad}${row#*|}"
  done
  if [[ "${PLATFORM:-}" == MacOS ]]; then
    echo -e "  ${mod_alt}+F needs \"Use Option as Meta key\" (Terminal: Settings > Profiles > Keyboard;"
    echo -e "  iTerm2: Profiles > Keys, Left Option key: Esc+). Esc then F works either way."
  else
    echo -e "  Esc then F also takes one word, if ${mod_alt}+F doesn't reach the shell."
  fi
  echo
  echo -e "${c}Settings:${n} ${CHIEF_COLOR_BLUE}(chief.config set <name> <value>)${n}"
  local name val desc shown
  for row in "blesh|CHIEF_CFG_BLESH|Type-ahead suggestions, in new terminals (true/false)" \
             "blesh_tab_style|CHIEF_CFG_BLESH_TAB_STYLE|bash: Tab completes, Tab Tab lists; menu: Tab lists at once"; do
    IFS='|' read -r name val desc <<<"$row"
    if [[ $val == CHIEF_CFG_BLESH_TAB_STYLE ]]; then
      shown="${!val:-bash}"
    elif __chief_true "${!val:-false}"; then shown="true"
    else shown="false"
    fi
    printf -v pad '%*s' $(( 18 - ${#name} )) ''
    printf -v val '%-6s' "$shown"
    echo -e "  ${name}${pad}${g}${val}${n} ${desc}"
  done
  echo
  echo -e "${c}On this computer:${n}"
  if __chief_blesh_active; then
    echo -e "  This terminal:    ${g}loaded${n} (ble.sh ${BLE_VERSION})"
  elif $on; then
    echo -e "  This terminal:    not loaded. Open a new terminal (it needs Bash 4+ and a real terminal)."
  else
    echo -e "  This terminal:    not loaded"
  fi
  if [[ -n "$file" ]]; then
    echo -e "  Installed:        $(__chief_tilde "$file")"
  else
    echo -e "  Installed:        no. A new terminal with the setting on installs it, or: ${g}chief.blesh --install${n}"
  fi
  if [[ -n "$blerc" ]]; then
    echo -e "  Your ble.sh file: $(__chief_tilde "$blerc")"
  else
    echo -e "  Your ble.sh file: none yet (~/.blerc, read when ble.sh starts)"
  fi
  echo
  echo -e "More: ${g}chief.blesh --keys${n} (every key), ${g}--update${n}, ${g}--help${n}"
  echo -e "ble.sh's manual: https://github.com/akinomyoga/ble.sh/wiki"
}

# Runs before every prompt (PROMPT_COMMAND) and sets PS1.
function __chief_build_git_prompt() {
  # First: keep the exit status of your last command, and give it back at the end, so other
  # PROMPT_COMMAND hooks (before or after this one) and $? in the prompt still see it.
  local __chief_prompt_rc=$?
  # A prompt tool started after Chief (a plugin, ~/.bashrc) put its hook after this one: run
  # last again from the next prompt on.
  __chief_prompt_keep_last
  # How long the last command ran: PS0 (Bash 4.4+) records when it started.
  __CHIEF_PROMPT_SECS=""
  if [[ -n "${__CHIEF_CMD_T0:-}" ]]; then
    __CHIEF_PROMPT_SECS=$(( SECONDS - __CHIEF_CMD_T0 ))
    unset __CHIEF_CMD_T0
  fi
  case "$(__chief_prompt_style)" in
    legacy) __chief_prompt_legacy ;;
    *) __chief_prompt_draw "$__chief_prompt_rc" ;;
  esac
  return $__chief_prompt_rc
}

# The prompt style in use: legacy, or chief (the default, and for a name Chief doesn't know;
# chief.sh warns about that once, at start-up).
function __chief_prompt_style() {
  case "${CHIEF_CFG_PROMPT_STYLE:-chief}" in
    legacy) echo legacy ;;
    *) echo chief ;;
  esac
}

# A warning when CHIEF_CFG_PROMPT_STYLE names a style Chief doesn't have (the blocks, classic
# and lean styles were removed); nothing otherwise. Usage: __chief_prompt_style_note
function __chief_prompt_style_note() {
  case "${CHIEF_CFG_PROMPT_STYLE:-chief}" in
    chief|legacy) return 0 ;;
  esac
  echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} CHIEF_CFG_PROMPT_STYLE=${CHIEF_CFG_PROMPT_STYLE} isn't a prompt style (chief or legacy); using chief. Set it with: chief.config set prompt_style chief"
}

# The legacy style: Chief's original prompt.
function __chief_prompt_legacy() {
  # Needed because PROMPT_COMMAND doesn't 'echo -e' and this also fixes the nasty
  # wrapping bug when the prompt is colorized and a VE is activated.
  # Note: Using \[ \] sequences for non-printing characters in prompts;
  # colors follow the same TTY / TERM / NO_COLOR rules as CHIEF_COLOR_*.
  local P_BLUE P_CYAN P_GREEN P_MAGENTA P_YELLOW P_NO_COLOR
  if __chief_true "${CHIEF_CFG_COLORED_PROMPT}"; then
    P_BLUE="\[${CHIEF_COLOR_BLUE}\]"
    P_CYAN="\[${CHIEF_COLOR_CYAN}\]"
    P_GREEN="\[${CHIEF_COLOR_GREEN}\]"
    P_MAGENTA="\[${CHIEF_COLOR_MAGENTA}\]"
    P_YELLOW="\[${CHIEF_COLOR_YELLOW}\]"
    P_NO_COLOR="\[${CHIEF_NO_COLOR}\]"
  else
    P_BLUE='' P_CYAN='' P_GREEN='' P_MAGENTA='' P_YELLOW='' P_NO_COLOR=''
  fi
  local git=false
  __chief_true "${CHIEF_CFG_GIT_PROMPT}" && declare -F __git_ps1 >/dev/null && git=true

  local ve_name=''
  if [[ -n ${VIRTUAL_ENV} ]]; then
    ve_name="(${P_BLUE}${VIRTUAL_ENV##*/}${P_NO_COLOR}) "
  fi

  local host
  # If CHIEF_HOST is set, use it in the prompt
  if [[ -n ${CHIEF_HOST} ]]; then
    host="${CHIEF_HOST}"
  else
    host=$(hostname -s)  # Short hostname
  fi

  # user@host, either part left out per CHIEF_CFG_PROMPT_USER / CHIEF_CFG_PROMPT_HOST.
  # Without the git prompt the user is cyan (Chief's original static prompt).
  local user_color="$P_MAGENTA" user_host="" path_part
  $git || user_color="$P_CYAN"
  __chief_prompt_show "${CHIEF_CFG_PROMPT_USER:-always}" && user_host="${user_color}\u${P_NO_COLOR}"
  if __chief_prompt_show "${CHIEF_CFG_PROMPT_HOST:-always}"; then
    user_host+="${user_host:+@}${P_GREEN}${host}${P_NO_COLOR}"
  fi
  path_part="${P_YELLOW}${__CHIEF_PROMPT_TAG:-\w}${P_NO_COLOR}"
  local info="${ve_name}${user_host}${user_host:+:}${path_part}"

  local end="\\\$ "
  __chief_true "${CHIEF_CFG_MULTILINE_PROMPT:-false}" && end="\n\\\$ "
  if $git; then
    __git_ps1 "$info" "$end"
  else
    PS1="${info}${end}"
  fi
  # No right side here: put back readline's own settings (or ble.sh's right prompt) if the chief
  # style had set one.
  __CHIEF_RP_RAW="" __CHIEF_RP_PS1=""
  __chief_prompt_right_apply
}


# The chief style (the default): plain colored text in [ ] brackets, no background blocks and no special
# font (in the spirit of oh-my-bash's Brainy). Without color it is the same text:
#   [user@host][~/path][main *] ❯        or, two lines:  ┌─[user@host][~/path][main *]
#                                                         └─❯
# Every text that comes from outside (path, branch, venv name) goes in __CHIEF_PS and PS1
# refers to it, so a folder or branch name is shown as-is, never run.
# Usage: __chief_prompt_draw <last exit status>
function __chief_prompt_draw() {
  local rc="$1" e=$'\e'
  local color=false utf8=false
  __chief_true "${CHIEF_CFG_COLORED_PROMPT}" && [[ -n "${CHIEF_NO_COLOR}" ]] && color=true
  [[ "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" == *[Uu][Tt][Ff]-8* || "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" == *[Uu][Tt][Ff]8* ]] && utf8=true
  local right=false multi=false
  __chief_true "${CHIEF_CFG_PROMPT_RIGHT:-false}" && __chief_prompt_right_ok && right=true
  __chief_true "${CHIEF_CFG_MULTILINE_PROMPT:-false}" && multi=true

  # The parts: user@host, path, git, then the right side.
  local who="" host path git="" branch flags dirty=false
  __chief_prompt_show "${CHIEF_CFG_PROMPT_USER:-always}" && who="${USER:-$(id -un)}"
  if __chief_prompt_show "${CHIEF_CFG_PROMPT_HOST:-always}"; then
    host="${CHIEF_HOST:-$(hostname -s)}"
    who+="${who:+@}${host}"
  fi
  # Home is ~/, like / for the root, so both read as folders. Only $HOME itself or a folder
  # under it becomes ~ (not /Users/randyx when home is /Users/randy).
  if __chief_true "${CHIEF_CFG_SHORT_PATH}"; then
    path="${PWD##*/}"; [[ "$PWD" == "$HOME" ]] && path="~/"; [[ -z "$path" ]] && path="/"
  elif [[ "$PWD" == "$HOME" ]]; then
    path="~/"
  elif [[ -n "$HOME" && "$HOME" != / && "$PWD" == "$HOME"/* ]]; then
    path="~${PWD#"$HOME"}"
  else
    path="$PWD"
  fi
  if __chief_true "${CHIEF_CFG_GIT_PROMPT}" && declare -F __git_ps1 >/dev/null; then
    # Without git's color hints: the prompt colors the block itself, and the hints' escape
    # codes would count as text (the right side then lands short or is dropped).
    git="$(GIT_PS1_SHOWCOLORHINTS= __git_ps1 '%s' 2>/dev/null)"
    branch="${git%%[| ]*}"
    flags="${git#"$branch"}"; flags="${flags#[| ]}"
    # States (MERGING, REBASE 1/3, SPARSE) after a space too, as the first separator is.
    flags="${flags//|/ }"
    [[ "$flags" == *[*+%]* ]] && dirty=true
    git="$branch${flags:+ $flags}"
  fi
  # The marks fall back to ASCII without UTF-8.
  local ok="✓" bad="✘" char="❯" top="┌─" bottom="└─"
  if ! $utf8; then ok="ok"; bad="x"; char="\$"; top=""; bottom=""; fi
  local status="" venv="${VIRTUAL_ENV:+${VIRTUAL_ENV##*/}}" took=""
  ((rc != 0)) && status="${bad} ${rc}"
  if [[ -n "$__CHIEF_PROMPT_SECS" ]] && ((__CHIEF_PROMPT_SECS > 2)); then
    local t=$__CHIEF_PROMPT_SECS
    if ((t < 60)); then took="${t}s"
    elif ((t < 3600)); then took="$((t / 60))m$((t % 60))s"
    else took="$((t / 3600))h$((t % 3600 / 60))m"; fi
  fi

  # Parts: "color text" (256 colors). Left, then right. Without the right side, the status
  # and venv lead the left side instead.
  local L=() R=()
  local gitc=76
  $dirty && gitc=214
  # The clock: 24-hour (\A, Bash's own) or 12-hour with a or p ("3:07p").
  local clock="\\A"
  if $right && [[ "${CHIEF_CFG_PROMPT_CLOCK:-24}" == 12 ]]; then
    local _h _m _ap=a
    printf -v _h '%(%H)T' -1; printf -v _m '%(%M)T' -1
    _h=$((10#$_h)); ((_h >= 12)) && _ap=p
    _h=$((_h % 12)); ((_h == 0)) && _h=12
    clock="${_h}:${_m}${_ap}"
  fi
  $right || { [[ -n "$status" ]] && L+=("160 $status"); }
  $right || { [[ -n "$venv" ]] && L+=("140 $venv"); }
  [[ -n "$who" ]] && L+=("75 $who")
  L+=("220 $path")
  [[ -n "$git" ]] && L+=("$gitc $git")
  if $right; then
    if [[ -n "$status" ]]; then R+=("160 $status"); else R+=("76 $ok"); fi
    [[ -n "$venv" ]] && R+=("140 $venv")
    [[ -n "$took" ]] && R+=("178 $took")
    R+=("141 $clock")
  fi

  # Draw: each part as [text], the brackets dim. Colors are empty without color; widths
  # count only what is shown.
  __CHIEF_PS=()
  local rst="" i n txt c ref w w_l=0 w_r=0 left="" rside="" lb="[" rb="]"
  _cp_fg() { $color && printf '\\[%s[38;5;%sm\\]' "$e" "$1"; }
  $color && { rst="\\[${e}[0m\\]"; lb="$(_cp_fg 244)[${rst}"; rb="$(_cp_fg 244)]${rst}"; }
  # A text: \A (the clock) stays as is; anything else is referenced through __CHIEF_PS.
  _cp_txt() {
    if [[ "$1" == "\\A" ]]; then ref="\\A"; w=5
    else __CHIEF_PS+=("$1"); ref="\${__CHIEF_PS[$(( ${#__CHIEF_PS[@]} - 1 ))]}"; w=${#1}; fi
  }
  for ((i = 0; i < ${#L[@]}; i++)); do
    read -r c txt <<< "${L[i]}"
    _cp_txt "$txt"
    left+="${lb}$(_cp_fg "$c")${ref}${rst}${rb}"; ((w_l += w + 2))
  done
  n=${#R[@]}
  for ((i = 0; i < n; i++)); do
    read -r c txt <<< "${R[i]}"
    _cp_txt "$txt"
    rside+="${lb}$(_cp_fg "$c")${ref}${rst}${rb}"; ((w_r += w + 2))
  done
  unset -f _cp_fg _cp_txt

  local charc="" cols="${COLUMNS:-80}"
  if $color; then
    if ((rc == 0)); then charc="\\[${e}[38;5;76m\\]"; else charc="\\[${e}[38;5;160m\\]"; fi
  fi
  local prompt_char="${charc}${char}${rst} "
  __CHIEF_RP_RAW="" __CHIEF_RP_W=0 __CHIEF_RP_LW=0 __CHIEF_RP_PS1=""
  if $multi; then
    local tc="" bc=""
    [[ -n "$top" ]] && { tc="$(printf '\\[%s[38;5;244m\\]' "$e")${top}${rst}"; bc="$(printf '\\[%s[38;5;244m\\]' "$e")${bottom}${rst}"; }
    $color || { tc="$top"; bc="$bottom"; }
    ((w_l += ${#top}))
    if ((n > 0)) && ((w_l + w_r + 1 <= cols)); then
      PS1="${tc}${left}$(printf '%*s' $((cols - w_l - w_r)) '')${rside}\n${bc}${prompt_char}"
    else
      PS1="${tc}${left}\n${bc}${prompt_char}"
    fi
  else
    # The right side is not part of PS1. Readline never reprints PS1 when it swaps in a
    # history line, and clears to the end of the line when the new one is shorter, so a right
    # side inside PS1 vanished (or left pieces) on up-arrow. It goes in readline's mode string
    # instead (show-mode-in-prompt), which readline prints in front of the prompt on every full
    # redraw (completion lists, C-l) and which a key binding can change: after each history
    # key it is set again for the recalled line, and left empty when that line would reach it
    # (__chief_prompt_right_keys). Typing over it hides it until the next prompt or history key.
    # With ble.sh loaded, it draws the right side itself (bleopt prompt_rps1, the same PS1 text),
    # and readline's mode strings and key bindings aren't used.
    __CHIEF_RP_LW=$((w_l + 1 + ${#char} + 1))
    if ((n > 0)) && __chief_blesh_active; then
      __CHIEF_RP_PS1="$rside"
    elif ((n > 0)); then
      # Text only: the \[ \] markers are PS1's, and the mode string has its own.
      local lb='\[' rb='\]' raw ix; raw="${rside//"$lb"/}"; raw="${raw//"$rb"/}"
      for ((ix = ${#__CHIEF_PS[@]} - 1; ix >= 0; ix--)); do
        raw="${raw//"\${__CHIEF_PS[$ix]}"/"${__CHIEF_PS[ix]}"}"
      done
      if [[ "$raw" == *'\A'* ]]; then local now; printf -v now '%(%H:%M)T' -1; raw="${raw//'\A'/"$now"}"; fi
      __CHIEF_RP_RAW="$raw" __CHIEF_RP_W=$w_r
      [[ "${__CHIEF_RP_KEYS:-}" == 2 ]] || __chief_prompt_right_keys
    fi
    PS1="${left} ${prompt_char}"
  fi
  __chief_prompt_right_apply
}

# Shows the single-line prompt's right side: ble.sh's right prompt when ble.sh is loaded,
# else readline's mode strings (__chief_prompt_right_set).
function __chief_prompt_right_apply() {
  if __chief_blesh_active; then
    bleopt prompt_rps1="${__CHIEF_RP_PS1:-}" 2>/dev/null
    return 0
  fi
  __chief_prompt_right_set
}

# A value for "bind 'set <name> <value>'", in __CHIEF_RL_Q: quoted, with \ and " escaped.
function __chief_rl_quote() {
  local s="${1//\\/\\\\}"
  s="${s//\"/\\\"}"
  __CHIEF_RL_Q="\"${s//$'\n'/ }\""
}

# Sets readline's mode strings to the single-line prompt's right side: drawn at the right
# edge, then the cursor goes back. Only when it fits beside the prompt and READLINE_LINE (the
# line on screen, when a key binding calls this), with a space between. With no right side
# (another style, the two-line layout, or it is off) the user's own settings are put back.
function __chief_prompt_right_set() {
  [[ -n "${__CHIEF_RP_KEYS:-}" ]] || return 0
  local km show="${__CHIEF_RP_ORIG[show]}" block=""
  if [[ -n "${__CHIEF_RP_RAW:-}" ]]; then
    show=on
    local cols="${COLUMNS:-80}" line="${READLINE_LINE:-}"
    line="${line%%$'\n'*}"
    if ((__CHIEF_RP_LW + ${#line} + 1 + __CHIEF_RP_W < cols)); then
      block=$'\1\e7\e['"${cols}G"$'\e['"$((__CHIEF_RP_W - 1))D${__CHIEF_RP_RAW}"$'\e8\2'
    fi
  fi
  for km in emacs vi-ins vi-cmd; do
    if [[ -n "${__CHIEF_RP_RAW:-}" && "${__CHIEF_RP_ORIG[show]}" != on ]]; then
      __chief_rl_quote "${block:-$'\1\2'}"
    else
      __chief_rl_quote "${block}${__CHIEF_RP_ORIG[$km]}"
    fi
    bind "set ${km}-mode-string ${__CHIEF_RL_Q}"
  done
  bind "set show-mode-in-prompt ${show}"
}

# Runs after a history key (see __chief_prompt_right_keys): the right side for the new line.
function __chief_prompt_right_hook() {
  __chief_prompt_right_set
}

# Keeps the right side through keys that swap in a history line (up and down arrows, C-p,
# C-n, vi's j and k, history search, and whatever else is bound to a history command) and keys
# that shorten the line (Backspace, C-u, C-k): readline clears to the end of the line after
# those, which erased it. Word kills (C-w, M-Backspace) are left alone so that repeated ones
# still collect into one yank. Each such key becomes a macro: the same command, then __chief_prompt_right_hook (bind -x, which
# sees the new line), then a command that makes readline read the mode string again, then a
# redraw. Runs from the prompt the first time there is a right side (again after an upgrade); it
# first records the user's show-mode-in-prompt and mode strings, which __chief_prompt_right_set
# keeps (after the right side) or puts back.
function __chief_prompt_right_keys() {
  [[ $- == *i* ]] || return 0
  local km line seq fn priv reset name val hook='\e[9100~' redraw='\e[9109~'
  # The user's own settings, once per shell (on chief.reload these are already Chief's).
  if ! declare -p __CHIEF_RP_ORIG &>/dev/null; then
    declare -gA __CHIEF_RP_ORIG=([show]=off [emacs]='' [vi-ins]='' [vi-cmd]='')
    while read -r _ name val; do
      case "$name" in
        show-mode-in-prompt) __CHIEF_RP_ORIG[show]="$val" ;;
        emacs-mode-string|vi-ins-mode-string|vi-cmd-mode-string) __CHIEF_RP_ORIG[${name%-mode-string}]="$val" ;;
      esac
    done < <(bind -v 2>/dev/null)
  fi
  for km in emacs vi-insert vi-command; do
    case "$km" in
      emacs) reset='\e[9110~'; bind -m "$km" "\"${reset}\": emacs-editing-mode" ;;
      vi-insert) reset='\e[9111~'; bind -m "$km" "\"${reset}\": vi-insertion-mode" ;;
      vi-command) reset='\e[9112~'; bind -m "$km" "\"${reset}\": vi-movement-mode" ;;
    esac
    bind -m "$km" "\"${redraw}\": redraw-current-line"
    bind -m "$km" -x "\"${hook}\": __chief_prompt_right_hook"
    while IFS= read -r line; do
      [[ "$line" =~ ^\"(.+)\":\ ([a-z-]+)$ ]] || continue
      seq="${BASH_REMATCH[1]}" fn="${BASH_REMATCH[2]}"
      case "$fn" in
        previous-history) priv='\e[9101~' ;;
        next-history) priv='\e[9102~' ;;
        history-search-backward) priv='\e[9103~' ;;
        history-search-forward) priv='\e[9104~' ;;
        history-substring-search-backward) priv='\e[9105~' ;;
        history-substring-search-forward) priv='\e[9106~' ;;
        beginning-of-history) priv='\e[9107~' ;;
        end-of-history) priv='\e[9108~' ;;
        backward-delete-char) priv='\e[9120~' ;;
        unix-line-discard) priv='\e[9121~' ;;
        kill-whole-line) priv='\e[9122~' ;;
        kill-line) priv='\e[9123~' ;;
        backward-kill-line) priv='\e[9124~' ;;
        *) continue ;;
      esac
      [[ "$seq" == '\e[91'[0-9][0-9]'~' ]] && continue
      bind -m "$km" "\"${priv}\": ${fn}"
      bind -m "$km" "\"${seq}\": \"${priv}${hook}${reset}${redraw}\""
    done < <(bind -m "$km" -p 2>/dev/null)
    # A key wrapped by an earlier Chief (before chief.reload) gets the whole chain too.
    while IFS= read -r line; do
      [[ "$line" =~ ^\"(.+)\":\ \"(\\e\[91[0-9][0-9]~)\\e\[9100~\"$ ]] || continue
      bind -m "$km" "\"${BASH_REMATCH[1]}\": \"${BASH_REMATCH[2]}${hook}${reset}${redraw}\""
    done < <(bind -m "$km" -s 2>/dev/null)
  done
  __CHIEF_RP_KEYS=2
}

function __chief_check_for_updates (){
  # Skip update checks in disconnected mode
  if __chief_is_disconnected_mode; then
    echo -e "${CHIEF_COLOR_YELLOW}Chief update checks are off (disconnected install).${CHIEF_NO_COLOR}"
    return 0
  fi
  
  cd ${CHIEF_PATH}
  local CHANGE_MSG="Chief updates available"

  # Branch to update from: the configured pin, or (auto) the checkout's own branch
  local TARGET_BRANCH
  TARGET_BRANCH="$(__chief_update_branch)"
  
  # Get local branch name
  local LOCAL_BRANCH=$(git rev-parse --abbrev-ref HEAD)

  # Get change hash local and remote for later comparison
  local LOCAL_HASH=$(git rev-parse HEAD)
  local REMOTE_HASH=$(git ls-remote --tags --heads 2> /dev/null | grep heads/${TARGET_BRANCH} | awk '{ print $1 }')

  # Only compare local/remote changes if no local changes exist.
  if [[ -n $(git status -s) ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} Chief has local changes in ${CHIEF_PATH}; skipped the Chief update check."
  elif [[ -z ${REMOTE_HASH} ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} couldn't reach the Chief repo for branch ${TARGET_BRANCH}; skipped the Chief update check."
  elif [[ ${LOCAL_HASH} != ${REMOTE_HASH} ]]; then
    # Ahead of the remote (its commit is already in HEAD) is not an update.
    if [[ ${LOCAL_BRANCH} == ${TARGET_BRANCH} ]] && git merge-base --is-ancestor "${REMOTE_HASH}" HEAD 2>/dev/null; then
      cd - > /dev/null 2>&1
      return 0
    fi
    if [[ ${LOCAL_BRANCH} != ${TARGET_BRANCH} ]]; then
      echo -e "${CHANGE_MSG} (switch to ${TARGET_BRANCH} branch)"
    else
      echo -e "${CHANGE_MSG}"
    fi
  fi
  cd - > /dev/null 2>&1
}

# TEXT COLOR VARIABLES
########################################################################

# ANSI SGR colors (no tput): emit only when stdout is a color-capable TTY.
# Honors NO_COLOR (https://no-color.org/). Set CHIEF_FORCE_COLOR to a non-empty
# value to enable sequences when stdout is not a TTY (e.g. scripted demos).

# Color guide from Stack Overflow
# https://stackoverflow.com/questions/5947742/how-to-change-the-output-color-of-echo-in-linux

# Note: Use echo -e to support backslash escape
# echo -e "I ${CHIEF_COLOR_RED}love${CHIEF_NO_COLOR} Stack Overflow"

#Black        0;30     Dark Gray     1;30
#Red          0;31     Light Red     1;31
#Green        0;32     Light Green   1;32
#Brown/Orange 0;33     Yellow        1;33
#Blue         0;34     Light Blue    1;34
#Purple       0;35     Light Purple  1;35
#Cyan         0;36     Light Cyan    1;36
#Light Gray   0;37     White         1;37

__chief_stdout_color_ok() {
  [[ -z "${NO_COLOR:-}" ]] || return 1
  [[ -n "${CHIEF_FORCE_COLOR:-}" ]] && return 0
  [[ -t 1 && -n "${TERM:-}" && "${TERM}" != dumb ]]
}

# True for a reload with its output silenced (e.g. __chief_load_library >/dev/null, as
# chief.config shared and chief.plugin repo do) in an interactive shell that already has
# colors: stdout isn't a terminal just for that call, so keep the colors instead of switching
# the prompt and every later message to plain text until a new terminal. NO_COLOR still wins.
__chief_keep_colors_on_silent_reload() {
  [[ -z "${NO_COLOR:-}" && $- == *i* && -n "${CHIEF_NO_COLOR:-}" ]]
}

if __chief_stdout_color_ok || __chief_keep_colors_on_silent_reload; then
  export CHIEF_COLOR_RED='\033[0;31m'
  export CHIEF_COLOR_BLUE='\033[0;34m'
  export CHIEF_COLOR_CYAN='\033[0;36m'
  export CHIEF_COLOR_GREEN='\033[0;32m'
  export CHIEF_COLOR_MAGENTA='\033[0;35m'
  export CHIEF_COLOR_ORANGE='\033[0;33m'
  export CHIEF_COLOR_YELLOW='\033[1;33m'
  export CHIEF_TEXT_BLINK='\033[5m'
  export CHIEF_NO_COLOR='\033[0m'
else
  export CHIEF_COLOR_RED=''
  export CHIEF_COLOR_BLUE=''
  export CHIEF_COLOR_CYAN=''
  export CHIEF_COLOR_GREEN=''
  export CHIEF_COLOR_MAGENTA=''
  export CHIEF_COLOR_ORANGE=''
  export CHIEF_COLOR_YELLOW=''
  export CHIEF_TEXT_BLINK=''
  export CHIEF_NO_COLOR=''
fi

# Gutter for framework status during load (lines without this prefix may be plugin output). Word "Chief" is reserved for rare bookends (e.g. chief.reload).
export CHIEF_FRAMEWORK_MSG_PREFIX="${CHIEF_COLOR_CYAN}│${CHIEF_NO_COLOR} "

function __chief_framework_print() {
  # chief.reload collects these into step details instead of the │ frame.
  if [[ -n ${__CHIEF_LOAD_COLLECT:-} ]]; then
    local msg="$1"
    case "$msg" in
      core:*) __CHIEF_LOAD_CORE="${msg#core: }" ;;
      contrib:*) __CHIEF_LOAD_CONTRIB="${msg#contrib: }" ;;
      user:*) __CHIEF_LOAD_USER="${msg#user: }" ;;
      dev:*) __CHIEF_LOAD_DEV="${msg#dev: }" ;;
      *"secrets"*|*"vault"*) __CHIEF_LOAD_SECRETS="$msg" ;;
      library*|aliased*) ;;
      *) __CHIEF_LOAD_NOTES+=("$msg") ;;
    esac
    return 0
  fi
  if __chief_true "${CHIEF_CFG_VERBOSE}" || [[ "${2}" == '--verbose' ]]; then
    echo -e "${CHIEF_FRAMEWORK_MSG_PREFIX}${1}"
  fi
}

# PLATFORM-SPECIFIC SYMBOLS
########################################################################
# macOS gets fancy emoji icons, Linux gets simple colored text symbols
if [[ ${PLATFORM} == "MacOS" ]]; then
  export CHIEF_SYMBOL_SUCCESS='✅'
  export CHIEF_SYMBOL_ERROR='❌'
  export CHIEF_SYMBOL_WARNING='⚠️'
  export CHIEF_SYMBOL_INFO='ℹ️'
  export CHIEF_SYMBOL_CHECK='✓'
  export CHIEF_SYMBOL_CROSS='✗'
  export CHIEF_SYMBOL_DANGER='🚨'
  export CHIEF_SYMBOL_ROCKET='🚀'
  export CHIEF_SYMBOL_GEAR='⚙️'
else
  # Linux: Simple colored symbols for better compatibility
  export CHIEF_SYMBOL_SUCCESS="${CHIEF_COLOR_GREEN}✓${CHIEF_NO_COLOR}"
  export CHIEF_SYMBOL_ERROR="${CHIEF_COLOR_RED}✗${CHIEF_NO_COLOR}"
  export CHIEF_SYMBOL_WARNING="${CHIEF_COLOR_YELLOW}!${CHIEF_NO_COLOR}"
  export CHIEF_SYMBOL_INFO="${CHIEF_COLOR_CYAN}i${CHIEF_NO_COLOR}"
  export CHIEF_SYMBOL_CHECK="${CHIEF_COLOR_GREEN}✓${CHIEF_NO_COLOR}"
  export CHIEF_SYMBOL_CROSS="${CHIEF_COLOR_RED}✗${CHIEF_NO_COLOR}"
  export CHIEF_SYMBOL_DANGER="${CHIEF_COLOR_RED}!!${CHIEF_NO_COLOR}"
  export CHIEF_SYMBOL_ROCKET="${CHIEF_COLOR_BLUE}>>${CHIEF_NO_COLOR}"
  export CHIEF_SYMBOL_GEAR="${CHIEF_COLOR_CYAN}*${CHIEF_NO_COLOR}"
fi

# From: https://www.linuxquestions.org/questions/linux-newbie-8/bash-echo-the-arrow-keys-825773/
export CHIEF_KEYS_ESC=$'\e'
export CHIEF_KEYS_F1=$'\e'[[A
export CHIEF_KEYS_F2=$'\e'[[B
export CHIEF_KEYS_F3=$'\e'[[C
export CHIEF_KEYS_F4=$'\e'[[D
export CHIEF_KEYS_F5=$'\e'[[E
export CHIEF_KEYS_F6=$'\e'[17~
export CHIEF_KEYS_F7=$'\e'[18~
export CHIEF_KEYS_F8=$'\e'[19~
export CHIEF_KEYS_F9=$'\e'[20~
export CHIEF_KEYS_F10=$'\e'[21~
export CHIEF_KEYS_F11=$'\e'[22~
export CHIEF_KEYS_F12=$'\e'[23~
export CHIEF_KEYS_HOME=$'\e'[1~
export CHIEF_KEYS_HOME2=$'\e'[H
export CHIEF_KEYS_INSERT=$'\e'[2~
export CHIEF_KEYS_DELETE=$'\e'[3~
export CHIEF_KEYS_END=$'\e'[4~
export CHIEF_KEYS_END2=$'\e'[F
export CHIEF_KEYS_PAGEUP=$'\e'[5~
export CHIEF_KEYS_PAGEDOWN=$'\e'[6~
export CHIEF_KEYS_UP=$'\e'[A
export CHIEF_KEYS_DOWN=$'\e'[B
export CHIEF_KEYS_RIGHT=$'\e'[C
export CHIEF_KEYS_LEFT=$'\e'[D
export CHIEF_KEYS_NUMPADUNKNOWN=$'\e'[G


function __chief_print_error(){
  echo -e "${CHIEF_COLOR_RED}Error: $1${CHIEF_NO_COLOR}"
}

function __chief_print_warn(){
  echo -e "${CHIEF_COLOR_YELLOW}Warning: $1${CHIEF_NO_COLOR}"
}

function __chief_print_success(){
  echo -e "${CHIEF_COLOR_GREEN}$1${CHIEF_NO_COLOR}"
}

function __chief_print_info(){
  echo -e "${CHIEF_COLOR_CYAN}$1${CHIEF_NO_COLOR}"
}

# STEP PROGRESS (live task list)
########################################################################
# Shared progress UI for multi-step Chief commands. Steps are shown as they happen:
#   ✓ done   ⠋ running   · pending (status views)   ↷ skipped   ✗ failed   ○ would (dry run)
# Output is append-only: a finished step is printed once and never redrawn. In a terminal,
# only the line of the step that is running updates in place (spinner + detail), so nothing
# can be duplicated whatever the terminal size, locale, or other output. When stdout is not
# a terminal (pipe, file, CI), NO_COLOR is set, or CHIEF_STEPS_PLAIN=1, there is no spinner.
#
# Usage (internal, for Chief commands):
#   __chief_steps_begin "Title" "Step one" "Step two" ...
#   __chief_steps_start [detail]            mark the next step as running
#   __chief_steps_tick [detail]             advance the spinner (polling loops)
#   __chief_steps_done [detail]             ✓ the current step
#   __chief_steps_skip [reason]             ↷ the current step (already done / not needed)
#   __chief_steps_would [detail]            ○ the current step (dry run)
#   __chief_steps_fail "reason" [hint...]   ✗ the current step, print reason and hints; returns 1
#   __chief_steps_exec <command> [args...]  run a step's command with a spinner; output goes to
#                                           $__CHIEF_STEPS_LOG and is shown if it fails
#   __chief_steps_ask "Question?" [preview] pause on the current step for y/N; 0 = yes.
#                                           CHIEF_STEPS_ASSUME_YES=1 answers yes without asking.
#   __chief_steps_note "text"               print a line that stays (e.g. problems found)
#   __chief_steps_end ["Summary title" [line...]]  finish and print a summary
# Steps are taken in order; each start/done/skip/would/fail call applies to the current step.

__CHIEF_STEPS_NAMES=()
__CHIEF_STEPS_STATE=()
__CHIEF_STEPS_DETAIL=()
__CHIEF_STEPS_CUR=-1
__CHIEF_STEPS_LIVE=false
__CHIEF_STEPS_FRAME=0
__CHIEF_STEPS_COLS=80
__CHIEF_STEPS_SHOWING=false   # a running line is on screen (no newline yet)
__CHIEF_STEPS_LOG=""

function __chief_steps_cur_state() {
  ((__CHIEF_STEPS_CUR >= 0)) && echo "${__CHIEF_STEPS_STATE[__CHIEF_STEPS_CUR]}"
}

# Current terminal width (the real one, not a possibly stale $COLUMNS) into __CHIEF_STEPS_COLS.
# stty and tput are external. With monitor mode on, macOS bash calls setpgid(child, child)
# for them and prints "child setpgid (N to N): Operation not permitted". Those two run
# with monitor mode off.
function __chief_steps_width() {
  local size cols="" __chief_steps_monitor=false
  [[ $- == *m* ]] && __chief_steps_monitor=true && set +m
  size="$(stty size </dev/tty 2>/dev/null)" && cols="${size##* }"
  [[ "$cols" =~ ^[0-9]+$ && "$cols" -gt 0 ]] || cols="${COLUMNS:-}"
  [[ "$cols" =~ ^[0-9]+$ && "$cols" -gt 0 ]] || cols="$(tput cols 2>/dev/null)"
  [[ "$cols" =~ ^[0-9]+$ && "$cols" -gt 0 ]] || cols=80
  __CHIEF_STEPS_COLS="$cols"
  if $__chief_steps_monitor; then set -m || true; fi
  return 0
}

# Cut text to at most <max> characters. Used for the line that updates in place (it must
# not wrap, or "\r" would only clear its last row) and for question lines.
function __chief_steps_fit() { # <text> <max>
  local text="$1" max="$2"
  ((max < 4)) && max=4
  if ((${#text} > max)); then echo "${text:0:max-3}..."; else echo "$text"; fi
}

function __chief_steps_live_ok() {
  [[ -z "${CHIEF_STEPS_PLAIN:-}" && -z "${NO_COLOR:-}" ]] || return 1
  [[ -t 1 && -n "${TERM:-}" && "${TERM}" != dumb ]]
}

# A step run keeps its log when it stops early (so __chief_steps_show_log can show why), and
# the log is named after the shell. Remove logs left by shells that have since exited.
function __chief_steps_prune_logs() {
  local f pid
  for f in "${TMPDIR:-/tmp}"/chief-steps.*.log; do
    [[ -e "$f" ]] || continue
    pid="${f##*/chief-steps.}"
    pid="${pid%%.*}"
    [[ "$pid" =~ ^[0-9]+$ && "$pid" != "$$" ]] || continue
    kill -0 "$pid" 2>/dev/null || rm -f "$f" "${f}.rc" 2>/dev/null
  done
  return 0
}

# Remove this run's log. __chief_steps_end does it; a command that stops early (after
# __chief_steps_fail and __chief_steps_show_log) can call it before returning.
function __chief_steps_cleanup() {
  [[ -n "$__CHIEF_STEPS_LOG" ]] && rm -f "$__CHIEF_STEPS_LOG" "${__CHIEF_STEPS_LOG}.rc" "${__CHIEF_STEPS_LOG}.pgid" 2>/dev/null
  __chief_steps_trap_off
  return 0
}

# Ctrl+C during a step run. From __chief_steps_begin until the run ends (end, fail or cleanup)
# Ctrl+C stops the step's command (which runs detached from the terminal, so the keypress
# alone would not reach it), clears the spinner line, removes the log, puts back whatever
# Ctrl+C handling the shell had before, and then interrupts the command as usual.
__CHIEF_STEPS_TRAPPED=false
__CHIEF_STEPS_OLDTRAP=""
__CHIEF_STEPS_PID=""
__CHIEF_STEPS_INTR=false
__CHIEF_STEPS_MONITOR_WAS=false

function __chief_steps_trap_on() {
  $__CHIEF_STEPS_TRAPPED && return 0
  __CHIEF_STEPS_INTR=false
  __CHIEF_STEPS_OLDTRAP="$(trap -p INT)"
  trap '__chief_steps_interrupted' INT
  __CHIEF_STEPS_TRAPPED=true
}

function __chief_steps_trap_off() {
  $__CHIEF_STEPS_TRAPPED || return 0
  if [[ -n "$__CHIEF_STEPS_OLDTRAP" ]]; then eval "$__CHIEF_STEPS_OLDTRAP"; else trap - INT; fi
  __CHIEF_STEPS_TRAPPED=false
  __CHIEF_STEPS_OLDTRAP=""
  return 0
}

# Stop the step command in progress, if any: its own process group when it was started
# detached (the .pgid file), and the background subshell with its children otherwise.
function __chief_steps_stop_running() {
  local g
  g="$(cat "${__CHIEF_STEPS_LOG}.pgid" 2>/dev/null)"
  [[ "$g" =~ ^[0-9]+$ ]] && kill -TERM -- "-$g" 2>/dev/null
  if [[ "$__CHIEF_STEPS_PID" =~ ^[0-9]+$ ]]; then
    command -v pkill >/dev/null 2>&1 && pkill -TERM -P "$__CHIEF_STEPS_PID" 2>/dev/null
    kill -TERM "$__CHIEF_STEPS_PID" 2>/dev/null
  fi
  __CHIEF_STEPS_PID=""
  return 0
}

function __chief_steps_interrupted() {
  local was_running=false
  __CHIEF_STEPS_INTR=true
  [[ "$(__chief_steps_cur_state)" == running ]] && was_running=true
  __chief_steps_stop_running
  __chief_steps_clear_running
  if $was_running; then
    __chief_steps_line "$__CHIEF_STEPS_CUR"
    echo -e "  ${CHIEF_COLOR_RED}✗${CHIEF_NO_COLOR} ${__CHIEF_STEPS_NAMES[__CHIEF_STEPS_CUR]}: interrupted"
  fi
  __chief_steps_cleanup
  if $__CHIEF_STEPS_MONITOR_WAS; then set -m 2>/dev/null || true; fi
  __CHIEF_STEPS_MONITOR_WAS=false
  # Now let Ctrl+C do what it normally does (stop the command), with the old handling back.
  kill -INT $$
}

function __chief_steps_begin() {
  local title="$1"; shift
  __CHIEF_STEPS_NAMES=("$@")
  __CHIEF_STEPS_STATE=()
  __CHIEF_STEPS_DETAIL=()
  local i
  for ((i = 0; i < ${#__CHIEF_STEPS_NAMES[@]}; i++)); do
    __CHIEF_STEPS_STATE[i]="pending"
    __CHIEF_STEPS_DETAIL[i]=""
  done
  __CHIEF_STEPS_CUR=-1
  __CHIEF_STEPS_FRAME=0
  __CHIEF_STEPS_SHOWING=false
  __chief_steps_prune_logs
  __chief_steps_trap_on
  __CHIEF_STEPS_LOG="${TMPDIR:-/tmp}/chief-steps.$$.log"
  : >| "$__CHIEF_STEPS_LOG" 2>/dev/null
  __CHIEF_STEPS_LIVE=false
  if __chief_steps_live_ok; then
    __CHIEF_STEPS_LIVE=true
    __chief_steps_width
  fi
  [[ -n "$title" ]] && echo -e "${CHIEF_COLOR_CYAN}${title}${CHIEF_NO_COLOR}\n"
  return 0
}

# Build step i's line into __CHIEF_STEPS_LINE (colored) and __CHIEF_STEPS_PLAIN (no color).
function __chief_steps_line() {
  local i="$1" sym color text
  local frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
  local name="${__CHIEF_STEPS_NAMES[i]}" detail="${__CHIEF_STEPS_DETAIL[i]}"
  case "${__CHIEF_STEPS_STATE[i]}" in
    done)    sym="✓"; color="$CHIEF_COLOR_GREEN" ;;
    running) sym="${frames[__CHIEF_STEPS_FRAME % 10]}"; color="$CHIEF_COLOR_CYAN" ;;
    skip)    sym="↷"; color="$CHIEF_COLOR_YELLOW" ;;
    fail)    sym="✗"; color="$CHIEF_COLOR_RED" ;;
    would)   sym="○"; color="$CHIEF_COLOR_BLUE" ;;
    ask)     sym="?"; color="$CHIEF_COLOR_YELLOW" ;;
    *)       sym="·"; color="" ;;
  esac
  text="$name"
  case "${__CHIEF_STEPS_STATE[i]}" in
    fail)    [[ -n "$detail" ]] && text+=": $detail" ;;
    would)   text="Would: $name"; [[ -n "$detail" ]] && text+=" ($detail)" ;;
    running) [[ -n "$detail" ]] && text+=" ($detail)"; text+="..." ;;
    *)       [[ -n "$detail" ]] && text+=" ($detail)" ;;
  esac
  # Only the in-place (running) line must fit on one row; finished lines may wrap freely.
  if $__CHIEF_STEPS_LIVE && [[ "${__CHIEF_STEPS_STATE[i]}" == running ]]; then
    text="$(__chief_steps_fit "$text" $((__CHIEF_STEPS_COLS - 5)))"
  fi
  __CHIEF_STEPS_PLAIN="  $sym $text"
  __CHIEF_STEPS_LINE="  ${color}${sym}${CHIEF_NO_COLOR} $text"
}

# Clear the running line (if one is on screen) so permanent output can be printed.
function __chief_steps_clear_running() {
  if $__CHIEF_STEPS_SHOWING; then
    printf '\r\033[K'
    __CHIEF_STEPS_SHOWING=false
  fi
}

# Show the running step's line in place (terminal mode only).
function __chief_steps_show_running() {
  $__CHIEF_STEPS_LIVE || return 0
  ((__CHIEF_STEPS_CUR >= 0)) || return 0
  [[ "${__CHIEF_STEPS_STATE[__CHIEF_STEPS_CUR]}" == running ]] || return 0
  __chief_steps_line "$__CHIEF_STEPS_CUR"
  printf '\r\033[K%b' "$__CHIEF_STEPS_LINE"
  __CHIEF_STEPS_SHOWING=true
}

# Set the current step's state. Running: shown in place. Anything else: printed once.
function __chief_steps_set() {
  local state="$1" detail="$2"
  ((__CHIEF_STEPS_CUR >= 0)) || return 0
  __CHIEF_STEPS_STATE[__CHIEF_STEPS_CUR]="$state"
  __CHIEF_STEPS_DETAIL[__CHIEF_STEPS_CUR]="$detail"
  if [[ "$state" == running ]]; then
    $__CHIEF_STEPS_LIVE && __chief_steps_width && __chief_steps_show_running
  elif [[ "$state" != ask ]]; then
    __chief_steps_clear_running
    __chief_steps_line "$__CHIEF_STEPS_CUR"
    printf '%b\n' "$__CHIEF_STEPS_LINE"
  fi
  return 0
}

function __chief_steps_start() {
  ((__CHIEF_STEPS_CUR < ${#__CHIEF_STEPS_NAMES[@]} - 1)) && __CHIEF_STEPS_CUR=$((__CHIEF_STEPS_CUR + 1))
  __chief_steps_set running "$1"
}

function __chief_steps_tick() {
  __CHIEF_STEPS_FRAME=$((__CHIEF_STEPS_FRAME + 1))
  [[ $# -gt 0 && $__CHIEF_STEPS_CUR -ge 0 ]] && __CHIEF_STEPS_DETAIL[__CHIEF_STEPS_CUR]="$1"
  __chief_steps_show_running
}

function __chief_steps_done()  { __chief_steps_set done "$1"; }
function __chief_steps_skip()  { __chief_steps_set skip "$1"; }

function __chief_steps_note() {
  __chief_steps_clear_running
  echo -e "$1"
  __chief_steps_show_running
}

function __chief_steps_would() {
  # A dry-run step may be marked without being started first.
  [[ "$(__chief_steps_cur_state)" == running ]] || __CHIEF_STEPS_CUR=$((__CHIEF_STEPS_CUR + 1))
  __chief_steps_set would "$1"
}

function __chief_steps_fail() {
  local reason="$1"; shift
  __chief_steps_set fail "$reason"
  # The run is over: Ctrl+C goes back to normal (the log stays for __chief_steps_show_log).
  __chief_steps_trap_off
  local hint
  for hint in "$@"; do
    echo -e "    $hint"
  done
  return 1
}

function __chief_steps_exec() {
  local rc pid __chief_steps_monitor=false
  : >| "$__CHIEF_STEPS_LOG" 2>/dev/null
  # This is the interactive shell, so monitor mode is on. Turn it off before the step is
  # backgrounded and before this wait loop's sleep. Otherwise macOS bash prints
  # "child setpgid (N to N): Operation not permitted" on the step. Restore it after.
  # The step is not started with bash -m.
  [[ $- == *m* ]] && __chief_steps_monitor=true && set +m
  __CHIEF_STEPS_MONITOR_WAS=$__chief_steps_monitor
  [[ "$(__chief_steps_cur_state)" == running ]] || __chief_steps_start
  if $__CHIEF_STEPS_LIVE; then
    # Run external commands in their own session, without the terminal, so nothing they
    # write straight to /dev/tty lands on the spinner line. Shell functions (e.g. git push
    # wrappers) keep the terminal so auth prompts still work.
    local -a runner=()
    # It records its process group (= its pid after setsid) so Ctrl+C can stop it.
    if [[ "$(type -t "$1")" == file ]] && command -v perl >/dev/null 2>&1; then
      runner=(env "CHIEF_STEPS_PGID_FILE=${__CHIEF_STEPS_LOG}.pgid" perl -MPOSIX -e '
        POSIX::setsid();
        if (open(my $f, ">", $ENV{CHIEF_STEPS_PGID_FILE})) { print $f $$; close $f; }
        exec @ARGV or die "cannot run $ARGV[0]: $!\n"' --)
    fi
    # Start it from a short-lived subshell: a background job of the interactive shell itself
    # makes bash print "[1] 12345" (even with job control off), which breaks the spinner line.
    local rcfile="${__CHIEF_STEPS_LOG}.rc"
    rm -f "$rcfile" "${__CHIEF_STEPS_LOG}.pgid"
    pid="$(
      # The subshell can inherit monitor mode. Keep it off so the background command
      # is not placed in its own process group.
      set +m
      { ${runner[@]+"${runner[@]}"} "$@" >>"$__CHIEF_STEPS_LOG" 2>&1 </dev/null; echo $? > "$rcfile"; } >/dev/null 2>&1 &
      echo $!
    )"
    __CHIEF_STEPS_PID="$pid"
    while ! $__CHIEF_STEPS_INTR && kill -0 "$pid" 2>/dev/null; do
      __chief_steps_tick
      __chief_nap 0.1
    done
    __CHIEF_STEPS_PID=""
    if $__CHIEF_STEPS_INTR; then
      # Ctrl+C (and your own INT trap, if any) was handled by __chief_steps_interrupted.
      __CHIEF_STEPS_INTR=false
      rm -f "$rcfile" "${__CHIEF_STEPS_LOG}.pgid"
      return 130
    fi
    rc="$(cat "$rcfile" 2>/dev/null)"
    rm -f "$rcfile" "${__CHIEF_STEPS_LOG}.pgid"
    [[ "$rc" =~ ^[0-9]+$ ]] || rc=1
  else
    "$@" >>"$__CHIEF_STEPS_LOG" 2>&1 </dev/null; rc=$?
    if $__CHIEF_STEPS_INTR; then __CHIEF_STEPS_INTR=false; rc=130; fi
  fi
  if $__chief_steps_monitor; then set -m || true; fi
  __CHIEF_STEPS_MONITOR_WAS=false
  return $rc
}

# One-command spinner: run <command>, show a spinner with <message> while it runs, then clear
# the line and put everything the command printed into the variable named <output_variable>.
# Returns the command's exit code. Same calling convention as chief.etc_spinner (which wraps
# this), but in core, so Chief's own start-up and SSH key loading don't depend on a plugin.
# Like the step helper: started from a short-lived subshell (no "[1] 12345" job notices),
# the line is fit to the terminal width, and there's no animation when not on a terminal.
# --legacy: the original Chief look, "message [|]" turning through | / - \ at the original pace.
# Usage: __chief_spin [--legacy] <message> <command> [output_variable]
# Wait a moment without a child process. A "sleep" child that exits just as Ctrl+C arrives
# makes bash drop the keypress (it assumes the child handled it), so the spinner and step
# loops would miss about one Ctrl+C in six. Bash 4+: a timed read on a private FIFO (opened
# once per shell; the file is removed right away). Bash 3.2 or no FIFO: sleep.
__CHIEF_NAP_FD=""
function __chief_nap() {
  if (( BASH_VERSINFO[0] >= 4 )); then
    if [[ -z "$__CHIEF_NAP_FD" ]] || ! { : >&"$__CHIEF_NAP_FD"; } 2>/dev/null; then
      __CHIEF_NAP_FD=""
      local __cn_dir
      __cn_dir="$(mktemp -d "${TMPDIR:-/tmp}/chief-nap.XXXXXX" 2>/dev/null)" \
        && mkfifo "$__cn_dir/f" 2>/dev/null && exec {__CHIEF_NAP_FD}<>"$__cn_dir/f"
      [[ -n "$__cn_dir" ]] && rm -rf "$__cn_dir"
    fi
    if [[ -n "$__CHIEF_NAP_FD" ]]; then
      local __cn_x
      read -r -t "$1" -u "$__CHIEF_NAP_FD" __cn_x
      return 0
    fi
  fi
  sleep "$1"
}

function __chief_spin() {
  local __cs_legacy=false
  [[ "$1" == --legacy ]] && __cs_legacy=true && shift
  local __cs_msg="$1" __cs_cmd="$2" __cs_var="${3:-}" __cs_out __cs_rc __cs_pid __cs_f=0 __cs_monitor=false
  local -a __cs_frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
  local -a __cs_classic=('|' '/' '-' '\')
  # Monitor off before any external command (mktemp, stty, backgrounded work). Doing
  # mktemp first with job control on is enough for macOS bash to print setpgid.
  [[ $- == *m* ]] && __cs_monitor=true && set +m
  __CHIEF_SPIN_MONITOR=$__cs_monitor
  # Name-only temp: shell > creates it (noclobber-safe on macOS/Linux/WSL). mktemp alone
  # creates an empty file first, and > into that fails when noclobber is on.
  __cs_out="$(mktemp -u "${TMPDIR:-/tmp}/chief-spin.XXXXXX" 2>/dev/null)" \
    || __cs_out="${TMPDIR:-/tmp}/chief-spin.${RANDOM}${RANDOM}$$"
  while [[ -e "$__cs_out" ]]; do
    __cs_out="${TMPDIR:-/tmp}/chief-spin.${RANDOM}${RANDOM}$$"
  done
  # Ctrl+C while spinning: stop the command, remove the temp files, put the old Ctrl+C
  # handling back, then interrupt as usual (see __chief_spin_interrupted).
  __CHIEF_SPIN_OUT="$__cs_out"
  __CHIEF_SPIN_OLDTRAP="$(trap -p INT)"
  __CHIEF_SPIN_INTR=false
  trap '__chief_spin_interrupted' INT
  if __chief_steps_live_ok; then
    __chief_steps_width
    __cs_msg="$(__chief_steps_fit "$__cs_msg" $((__CHIEF_STEPS_COLS - 6)))"
    __cs_pid="$(
      set +m
      { eval "$__cs_cmd" >"$__cs_out" 2>&1; echo $? > "${__cs_out}.rc"; } >/dev/null 2>&1 &
      echo $!
    )"
    __CHIEF_SPIN_PID="$__cs_pid"
    while ! $__CHIEF_SPIN_INTR && kill -0 "$__cs_pid" 2>/dev/null; do
      if $__cs_legacy; then
        # Original look and pace: a new character about every 0.75s, checked every 0.25s.
        printf '\r\033[K%s [%s]' "$__cs_msg" "${__cs_classic[(__cs_f / 3) % 4]}"
        __chief_nap 0.25
      else
        printf '\r\033[K%b%s%b %s' "$CHIEF_COLOR_CYAN" "${__cs_frames[__cs_f % 10]}" "$CHIEF_NO_COLOR" "$__cs_msg"
        __chief_nap 0.1
      fi
      __cs_f=$((__cs_f + 1))
    done
    printf '\r\033[K'
    __cs_rc="$(cat "${__cs_out}.rc" 2>/dev/null)"
    rm -f "${__cs_out}.rc"
    [[ "$__cs_rc" =~ ^[0-9]+$ ]] || __cs_rc=1
  else
    # A subshell, as in terminal mode: an "exit" in the command must not end the caller.
    ( set +m; eval "$__cs_cmd" ) >"$__cs_out" 2>&1
    __cs_rc=$?
  fi
  # Do not put job control back mid start-up (chief.sh owns that). chief.reload and
  # other callers that had monitor on get it back here.
  if $__cs_monitor && [[ -z ${__CHIEF_STARTUP_RESTORE_MONITOR:-} ]]; then
    set -m || true
  fi
  # Interrupted: the handler already stopped the command, removed the temp files and put the
  # old Ctrl+C handling back (once). Don't touch the trap again; stop here with 130.
  if $__CHIEF_SPIN_INTR; then
    __CHIEF_SPIN_INTR=false
    [[ -n "$__cs_var" ]] && printf -v "$__cs_var" '%s' ""
    return 130
  fi
  if [[ -n "$__cs_var" ]]; then
    printf -v "$__cs_var" '%s' "$(cat "$__cs_out")"
  fi
  rm -f "$__cs_out"
  if [[ -n "$__CHIEF_SPIN_OLDTRAP" ]]; then eval "$__CHIEF_SPIN_OLDTRAP"; else trap - INT; fi
  __CHIEF_SPIN_PID=""; __CHIEF_SPIN_OUT=""; __CHIEF_SPIN_OLDTRAP=""; __CHIEF_SPIN_MONITOR=false
  return "$__cs_rc"
}

__CHIEF_SPIN_PID=""
__CHIEF_SPIN_OUT=""
__CHIEF_SPIN_OLDTRAP=""
__CHIEF_SPIN_MONITOR=false
__CHIEF_SPIN_INTR=false

# Ctrl+C during __chief_spin: the command runs in the background (it would not get the
# keypress), so stop it and its children, clear the spinner line, remove the temp files,
# restore the shell's previous Ctrl+C handling and monitor mode, then interrupt as usual: with
# no trap of your own that stops the caller; with one, your trap runs once and __chief_spin
# returns 130 (it does not resume the command or reset your trap).
function __chief_spin_interrupted() {
  __CHIEF_SPIN_INTR=true
  if [[ "$__CHIEF_SPIN_PID" =~ ^[0-9]+$ ]]; then
    command -v pkill >/dev/null 2>&1 && pkill -TERM -P "$__CHIEF_SPIN_PID" 2>/dev/null
    kill -TERM "$__CHIEF_SPIN_PID" 2>/dev/null
  fi
  printf '\r\033[K'
  [[ -n "$__CHIEF_SPIN_OUT" ]] && rm -f "$__CHIEF_SPIN_OUT" "${__CHIEF_SPIN_OUT}.rc" 2>/dev/null
  if [[ -n "$__CHIEF_SPIN_OLDTRAP" ]]; then eval "$__CHIEF_SPIN_OLDTRAP"; else trap - INT; fi
  if $__CHIEF_SPIN_MONITOR; then set -m 2>/dev/null || true; fi
  __CHIEF_SPIN_PID=""; __CHIEF_SPIN_OUT=""; __CHIEF_SPIN_OLDTRAP=""; __CHIEF_SPIN_MONITOR=false
  kill -INT $$
}

# Show the tail of the step log, indented (used after a failed step).
function __chief_steps_show_log() {
  [[ -s "$__CHIEF_STEPS_LOG" ]] || return 0
  tail -n "${1:-15}" "$__CHIEF_STEPS_LOG" | sed 's/^/      /'
}

function __chief_steps_ask() {
  local question="$1" preview="${2:-}" answer
  if [[ "${CHIEF_STEPS_ASSUME_YES:-}" == 1 ]]; then
    return 0
  fi
  if [[ ! -t 0 ]]; then
    __chief_steps_fail "needs confirmation" "No terminal to ask \"$question\"; re-run with --yes to confirm."
    return 1
  fi
  __chief_steps_clear_running
  if $__CHIEF_STEPS_LIVE; then
    # Print the preview and question with lines that never wrap, so after the answer
    # exactly those rows can be cleared again.
    __chief_steps_width
    local rows=0 line max=$((__CHIEF_STEPS_COLS - 1))
    if [[ -n "$preview" ]]; then
      while IFS= read -r line; do
        printf '%s\n' "$(__chief_steps_fit "$line" "$max")"
        rows=$((rows + 1))
      done < <(printf '%b\n' "$preview")
    fi
    printf '  ? '; __chief_yn_prompt "$(__chief_steps_fit "$question" $((__CHIEF_STEPS_COLS - 23)))"
    read -r answer
    rows=$((rows + 1))
    printf '\033[%dA\r\033[J' "$rows"
  else
    [[ -n "$preview" ]] && printf '%b\n' "$preview"
    printf '  ? '; __chief_yn_prompt "$question"
    read -r answer
  fi
  __chief_steps_show_running
  [[ "$answer" =~ ^[Yy]([Ee][Ss])?$ ]]
}

function __chief_steps_end() {
  local title="${1:-}"; shift
  __chief_steps_clear_running
  __chief_steps_cleanup
  [[ -z "$title" ]] && return 0
  echo
  echo -e "${CHIEF_COLOR_GREEN}${title}${CHIEF_NO_COLOR}"
  local line
  for line in "$@"; do
    echo -e "  $line"
  done
}

# MAIN FUNCTIONS
########################################################################

alias chief.ver='__chief.ver'
alias chief.banner='__chief.info'

function chief.root() {
  local USAGE="Usage: $FUNCNAME

Change directory (cd) into the Chief utility root installation directory."

  if [[ $1 == "-?" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  cd ${CHIEF_PATH}
  echo -e "${CHIEF_COLOR_GREEN}Changed directory to CHIEF_PATH=${CHIEF_PATH}.${CHIEF_NO_COLOR}"
}

function chief.ssh_load-keys() {
  local USAGE="Usage: $FUNCNAME

Load SSH keys from ~/.ssh (or CHIEF_CFG_SSH_KEYS_PATH if set) into ssh-agent.
To load them automatically at start-up: chief.config set ssh_load_keys true
Supported key file patterns:
- *.key (Chief preferred naming)
- *.private (legacy support)
This supports RSA, ed25519, and other key types. Symlinks are allowed for selective loading.
Note: Standard SSH keys (id_rsa, id_ed25519, etc.) are automatically used by SSH clients and don't need to be loaded.

Many keys: SSH servers count every key offered (ssh-agent keys plus ~/.ssh/id_*) and may disconnect
after their own limit (MaxAuthTries, often 3-6), so with ${CHIEF_SSH_KEYS_WARN_AT}+ keys the right one may never be
tried (\"Too many authentication failures\"). The warning is quiet when \"Host *\" sets IdentitiesOnly yes,
and off with: chief.config set ssh_key_limit_warn false
Pin a key to each host so ssh offers only that key: chief.ssh_host-key <host> <key>
Check which hosts are pinned: chief.ssh_status
"

  if [[ $1 == "-?" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  local tmp_out
  __chief_ssh_ensure_agent >/dev/null
  __chief_spin "Loading SSH keys..." "__chief_load_ssh_keys --verbose" tmp_out
  echo -e "${tmp_out}"
}

function chief.ssh_status() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Show SSH agent status and list loaded keys.

${CHIEF_COLOR_GREEN}Features:${CHIEF_NO_COLOR}
- Check if SSH agent is running
- List loaded SSH keys (same as ssh-add -l)
- Show SSH agent environment variables
- Diagnose SSH agent connection issues

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME                    # Show SSH agent status
  ssh-add -l                   # Direct command (equivalent)
"

  if [[ $1 == "-?" ]] || [[ $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  echo -e "${CHIEF_COLOR_BLUE}SSH Agent Status:${CHIEF_NO_COLOR}"
  
  # Check environment variables
  if [[ -n "$SSH_AUTH_SOCK" ]]; then
    echo -e "• SSH_AUTH_SOCK: ${CHIEF_COLOR_GREEN}$SSH_AUTH_SOCK${CHIEF_NO_COLOR}"
  else
    echo -e "• SSH_AUTH_SOCK: ${CHIEF_COLOR_RED}Not set${CHIEF_NO_COLOR}"
  fi
  
  if [[ -n "$SSH_AGENT_PID" ]]; then
    echo -e "• SSH_AGENT_PID: ${CHIEF_COLOR_GREEN}$SSH_AGENT_PID${CHIEF_NO_COLOR}"
    
    # Check if process is still running
    if kill -0 "$SSH_AGENT_PID" 2>/dev/null; then
      echo -e "• Agent Process: ${CHIEF_COLOR_GREEN}Running${CHIEF_NO_COLOR}"
    else
      echo -e "• Agent Process: ${CHIEF_COLOR_RED}Not running (stale PID)${CHIEF_NO_COLOR}"
    fi
  else
    echo -e "• SSH_AGENT_PID: ${CHIEF_COLOR_RED}Not set${CHIEF_NO_COLOR}"
  fi
  
  echo
  echo -e "${CHIEF_COLOR_BLUE}Loaded Keys:${CHIEF_NO_COLOR}"
  
  # Try to list keys
  local ssh_result
  if ssh_result=$(ssh-add -l 2>&1); then
    if [[ "$ssh_result" == "The agent has no identities." ]]; then
      echo -e "${CHIEF_COLOR_YELLOW}No keys loaded in SSH agent${CHIEF_NO_COLOR}"
    else
      echo -e "${CHIEF_COLOR_GREEN}$ssh_result${CHIEF_NO_COLOR}"
    fi
  else
    echo -e "${CHIEF_COLOR_RED}Error: $ssh_result${CHIEF_NO_COLOR}"
    echo
    echo -e "${CHIEF_COLOR_YELLOW}Troubleshooting:${CHIEF_NO_COLOR}"
    echo "• Try: eval \$(ssh-agent) && ssh-add"
    echo "• Or reload Chief: chief.reload"
    echo "• Or load Chief keys: chief.ssh_load-keys"
  fi

  # Key-limit check: many agent keys + hosts that don't pin a key
  local agent_keys cfg missing
  agent_keys=$(__chief_ssh_offered_key_count)
  cfg="${CHIEF_SSH_CONFIG:-$HOME/.ssh/config}"
  echo
  echo -e "${CHIEF_COLOR_BLUE}Key pinning (${cfg}):${CHIEF_NO_COLOR}"
  # Only matters when ssh would offer many keys (agent plus ~/.ssh/id_*); quiet otherwise.
  if [[ "$agent_keys" -lt "${CHIEF_SSH_KEYS_WARN_AT}" ]]; then
    echo -e "${CHIEF_COLOR_GREEN}ssh offers ${agent_keys} key(s) (ssh-agent plus ~/.ssh/id_*): few enough, nothing to pin.${CHIEF_NO_COLOR}"
    return 0
  fi
  if [[ ! -f "$cfg" ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}No ssh config file.${CHIEF_NO_COLOR} Pin a key to a host with: chief.ssh_host-key <host> <key>"
  else
    missing=$(__chief_ssh_hosts_without_identitiesonly "$cfg")
    if [[ "$missing" == "__ALL__" ]]; then
      echo -e "${CHIEF_COLOR_GREEN}All hosts use IdentitiesOnly (set under Host *).${CHIEF_NO_COLOR}"
    elif [[ -z "$missing" ]]; then
      echo -e "${CHIEF_COLOR_GREEN}Every named host pins its key (IdentitiesOnly yes).${CHIEF_NO_COLOR}"
    else
      echo -e "Hosts without ${CHIEF_COLOR_CYAN}IdentitiesOnly yes${CHIEF_NO_COLOR} (ssh may offer them every key):"
      echo "$missing" | sed 's/^/  • /'
      echo -e "Fix one with: ${CHIEF_COLOR_GREEN}chief.ssh_host-key <host> <key>${CHIEF_NO_COLOR}   (preview with --dry-run)"
      __chief_ssh_key_names_line
    fi
  fi
}

# SSH servers count every key the client offers as one authentication attempt and disconnect
# after MaxAuthTries (OpenSSH default 6; many servers use fewer). With this many keys in the
# agent, the right key may never be offered ("Too many authentication failures").
CHIEF_SSH_KEYS_WARN_AT=3

# Number of identities currently in ssh-agent (0 if none or no agent).
function __chief_ssh_agent_key_count() {
  local out
  out=$(ssh-add -l 2>/dev/null) || { echo 0; return; }
  [[ -z "$out" || "$out" == "The agent has no identities."* ]] && { echo 0; return; }
  echo "$out" | grep -c .
}

# How many keys ssh offers a host that doesn't pin one: every key in ssh-agent, plus each
# default identity file (~/.ssh/id_rsa, id_ed25519, ...) whose key isn't already in the agent
# (ssh tries those too). A default file without a .pub next to it counts as one more.
function __chief_ssh_offered_key_count() {
  local count fps="" f fp
  count=$(__chief_ssh_agent_key_count)
  if (( count > 0 )); then
    fps=" $(ssh-add -l 2>/dev/null | awk '{print $2}' | tr '\n' ' ')"
  fi
  for f in "$HOME"/.ssh/id_rsa "$HOME"/.ssh/id_ecdsa "$HOME"/.ssh/id_ecdsa_sk "$HOME"/.ssh/id_ed25519 \
           "$HOME"/.ssh/id_ed25519_sk "$HOME"/.ssh/id_xmss "$HOME"/.ssh/id_dsa; do
    [[ -f "$f" ]] || continue
    if [[ -f "$f.pub" ]]; then
      fp=$(ssh-keygen -lf "$f.pub" 2>/dev/null | awk '{print $2}')
      [[ -n "$fp" && "$fps" == *" $fp "* ]] && continue
    fi
    count=$((count + 1))
  done
  echo "$count"
}

# Explain the key-limit problem and the fix when ssh would offer many keys.
# Usage: __chief_ssh_key_limit_hint <key_count> [--always]
#   Without --always the hint is shown once per machine (marker under XDG state dir), and not
#   at all with CHIEF_CFG_SSH_KEY_LIMIT_WARN=false. Quiet when "Host *" sets IdentitiesOnly yes:
#   then ssh offers each host only the keys named for it.
function __chief_ssh_key_limit_hint() {
  local count="${1:-0}"
  [[ "$count" -ge "${CHIEF_SSH_KEYS_WARN_AT}" ]] || return 0
  [[ "$(__chief_ssh_hosts_without_identitiesonly 2>/dev/null)" == "__ALL__" ]] && return 0
  local marker="${XDG_STATE_HOME:-$HOME/.local/state}/chief/ssh-key-limit-hint-shown"
  if [[ "$2" != "--always" ]]; then
    __chief_true "${CHIEF_CFG_SSH_KEY_LIMIT_WARN:-true}" || return 0
    [[ -f "$marker" ]] && return 0
    mkdir -p "$(dirname "$marker")" 2>/dev/null && touch "$marker" 2>/dev/null
  fi
  echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} ssh may offer ${count} keys (ssh-agent plus ~/.ssh/id_*) to a host that doesn't pin one."
  echo -e "Each counts as a try, and the server decides how many it allows (often 3 to 6), so it may"
  echo -e "disconnect before the right one (\"Too many authentication failures\"). Pin one key per host:"
  echo -e "  ${CHIEF_COLOR_GREEN}chief.ssh_status${CHIEF_NO_COLOR}                  list hosts that don't pin a key"
  echo -e "  ${CHIEF_COLOR_GREEN}chief.ssh_host-key <host> <key>${CHIEF_NO_COLOR}   pin one (add --dry-run to preview)"
  __chief_ssh_key_names_line
  echo -e "  Once they're pinned: ${CHIEF_COLOR_GREEN}chief.config set ssh_key_limit_warn false${CHIEF_NO_COLOR}"
}

# Print the key names chief.ssh_host-key accepts (from the keys directory), if any.
function __chief_ssh_key_names_line() {
  local dir f names=""
  dir="$(__chief_ssh_keys_path)"
  [[ -n "$dir" && -d "$dir" ]] || return 0
  for f in "$dir"/*.key; do
    [[ -e "$f" ]] || continue
    f="${f##*/}"; names="${names:+$names, }${f%.key}"
  done
  [[ -n "$names" ]] && echo -e "  Your keys: ${CHIEF_COLOR_CYAN}${names}${CHIEF_NO_COLOR}"
  return 0
}

# Print hosts from an ssh config that don't set "IdentitiesOnly yes" (one per line).
# Wildcard patterns are skipped. Prints "__ALL__" if "Host *" sets IdentitiesOnly yes.
# Usage: __chief_ssh_hosts_without_identitiesonly [config_file]
function __chief_ssh_hosts_without_identitiesonly() {
  local cfg="${1:-${CHIEF_SSH_CONFIG:-$HOME/.ssh/config}}"
  [[ -f "$cfg" ]] || return 0
  awk '
    function flush() {
      if (in_host) {
        if (star && only) { global = 1 }
        else if (!star && !only) { for (i = 1; i <= nh; i++) missing[++nm] = hosts[i] }
      }
      in_host = 0; nh = 0; only = 0; star = 0
    }
    {
      line = $0; sub(/#.*/, "", line)
      if (line ~ /^[ \t]*$/) next
      kw = tolower(line); sub(/^[ \t]*/, "", kw); split(kw, parts, /[ \t=]+/)
      if (parts[1] == "host" || parts[1] == "match") {
        flush()
        if (parts[1] == "host") {
          in_host = 1
          n = split(line, toks, /[ \t=]+/)
          for (i = 1; i <= n; i++) {
            t = toks[i]; if (t == "" || tolower(t) == "host") continue
            if (t == "*") star = 1
            else if (t !~ /[*?!]/) hosts[++nh] = t
          }
        }
        next
      }
      if (parts[1] == "identitiesonly" && tolower(parts[2]) == "yes") only = 1
    }
    END {
      flush()
      if (global) { print "__ALL__"; exit }
      for (i = 1; i <= nm; i++) print missing[i]
    }' "$cfg"
}

# Pin a key to a host in ~/.ssh/config (IdentityFile + IdentitiesOnly yes).
function chief.ssh_host-key() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <host> <key> [--dry-run] [--yes]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Tell ssh which key to use for a host, so it only offers that key. Adds (or updates) the host's
block in ~/.ssh/config with:
    IdentityFile <key>
    IdentitiesOnly yes

${CHIEF_COLOR_BLUE}Why:${CHIEF_NO_COLOR}
SSH servers count every key the client offers and disconnect after MaxAuthTries (often 3-6).
With several keys in ssh-agent, the right key may never be tried (\"Too many authentication
failures\"). With IdentitiesOnly, ssh offers only the pinned key; the agent still unlocks it.

${CHIEF_COLOR_GREEN}Arguments:${CHIEF_NO_COLOR}
  host   Host name as you type it in ssh/git (e.g. github.com, my-server)
  key    Path to a private key, or a key name in ~/.ssh or CHIEF_CFG_SSH_KEYS_PATH (github, github.key)

${CHIEF_COLOR_GREEN}Options:${CHIEF_NO_COLOR}
  --dry-run   Show the block that would be written; change nothing
  --yes, -y   Don't ask for confirmation
  -?, --help  Show this help

${CHIEF_COLOR_MAGENTA}Notes:${CHIEF_NO_COLOR}
- Existing IdentityFile/IdentitiesOnly lines in that host's block are replaced; other lines are kept.
- A new block goes before the first Host/Match line, where ssh reads specific hosts first.
- Refuses Host lines that list several hosts (edit those by hand).
- Backs up the config first (<config>.chief-backup.<timestamp>).

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME github.com github --dry-run
  $FUNCNAME github.com ~/.ssh/keys/github.key
  $FUNCNAME my-server work -y
"
  local host="" key="" dry_run=false assume_yes=false
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -\?|--help) __chief_help_print "${USAGE}"; return 0 ;;
      --dry-run) dry_run=true ;;
      --yes|-y) assume_yes=true ;;
      -*) echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unknown option: $1" >&2; return 1 ;;
      *) if [[ -z "$host" ]]; then host="$1"; elif [[ -z "$key" ]]; then key="$1"; else
           echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} too many arguments" >&2; return 1; fi ;;
    esac
    shift
  done
  if [[ -z "$host" || -z "$key" ]]; then
    __chief_help_print "${USAGE}"; return 1
  fi
  if [[ "$host" =~ [[:space:],] ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} host must be a single name: $host" >&2; return 1
  fi

  # Resolve the key: a path, or a name in the keys directory (with or without .key)
  local key_path=""
  local candidate
  for candidate in "${key/#\~/$HOME}" \
                   "$(__chief_ssh_keys_path)/$key" \
                   "$(__chief_ssh_keys_path)/$key.key"; do
    if [[ -n "$candidate" && -f "$candidate" ]]; then key_path="$candidate"; break; fi
  done
  if [[ -z "$key_path" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} key not found: $key" >&2
    echo "Looked for it as a path and in $(__chief_ssh_keys_path)" >&2
    return 1
  fi
  [[ "$key_path" != /* ]] && key_path="$(cd "$(dirname "$key_path")" && pwd)/$(basename "$key_path")"
  local id_path="$key_path"
  [[ "$id_path" == "$HOME"/* ]] && id_path="~${id_path#$HOME}"

  local cfg="${CHIEF_SSH_CONFIG:-$HOME/.ssh/config}"
  local lines=() l
  if [[ -f "$cfg" ]]; then
    while IFS= read -r l || [[ -n "$l" ]]; do lines+=("$l"); done < "$cfg"
  fi

  # Find the host's block and the first Host/Match line
  local n=${#lines[@]} i host_idx=-1 first_block=-1 kw rest tok
  for ((i = 0; i < n; i++)); do
    l="${lines[i]%%#*}"
    read -r kw rest <<< "${l//=/ }"
    kw=$(echo "$kw" | tr '[:upper:]' '[:lower:]')
    [[ "$kw" == "host" || "$kw" == "match" ]] || continue
    [[ $first_block -lt 0 ]] && first_block=$i
    [[ "$kw" == "host" ]] || continue
    local toks=()
    read -r -a toks <<< "$rest"
    for tok in "${toks[@]}"; do
      if [[ "$tok" == "$host" ]]; then
        if [[ ${#toks[@]} -gt 1 ]]; then
          echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} line $((i + 1)) of $cfg covers several hosts: ${lines[i]}" >&2
          echo "Edit it by hand, or give $host its own Host block." >&2
          return 1
        fi
        host_idx=$i
      fi
    done
  done

  local new=() replaced=0 in_block=false action
  local pinned=("    IdentityFile ${id_path}" "    IdentitiesOnly yes")
  if [[ $host_idx -ge 0 ]]; then
    action="Update the existing 'Host ${host}' block (line $((host_idx + 1)))"
    for ((i = 0; i < n; i++)); do
      l="${lines[i]}"
      if [[ $i -eq $host_idx ]]; then
        new+=("$l" "${pinned[@]}"); in_block=true; continue
      fi
      if $in_block; then
        read -r kw rest <<< "${l%%#*}"
        kw=$(echo "${kw%%=*}" | tr '[:upper:]' '[:lower:]')
        if [[ "$kw" == "host" || "$kw" == "match" ]]; then
          in_block=false
        elif [[ "$kw" == "identityfile" || "$kw" == "identitiesonly" ]]; then
          ((replaced++)); continue
        fi
      fi
      new+=("$l")
    done
  else
    local block=("Host ${host}" "${pinned[@]}" "")
    if [[ $first_block -ge 0 ]]; then
      action="Add a 'Host ${host}' block before line $((first_block + 1))"
      for ((i = 0; i < n; i++)); do
        [[ $i -eq $first_block ]] && new+=("${block[@]}")
        new+=("${lines[i]}")
      done
    else
      action="Add a 'Host ${host}' block at the end"
      new=("${lines[@]}")
      [[ $n -gt 0 && -n "${lines[n - 1]}" ]] && new+=("")
      new+=("${block[@]:0:3}")
    fi
  fi

  echo -e "${CHIEF_COLOR_BLUE}${action} in ${cfg}:${CHIEF_NO_COLOR}"
  printf '  %s\n' "Host ${host}" "${pinned[@]}"
  [[ $replaced -gt 0 ]] && echo -e "  ${CHIEF_COLOR_YELLOW}(replaces ${replaced} existing IdentityFile/IdentitiesOnly line(s))${CHIEF_NO_COLOR}"
  if $dry_run; then
    echo -e "${CHIEF_COLOR_CYAN}Dry run: nothing changed.${CHIEF_NO_COLOR}"
    return 0
  fi
  if ! $assume_yes; then
    local confirm
    __chief_yn_prompt "Write this to ${cfg}?"
    read -r confirm
    [[ "$confirm" =~ ^[Yy]([Ee][Ss])?$ ]] || { echo "Cancelled."; return 0; }
  fi

  mkdir -p "$(dirname "$cfg")" && chmod 700 "$(dirname "$cfg")" 2>/dev/null
  if [[ -f "$cfg" ]]; then
    local backup="${cfg}.chief-backup.$(date +%Y%m%d_%H%M%S)"
    cp -p "$cfg" "$backup" || { echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} could not back up $cfg" >&2; return 1; }
    echo -e "Backup: ${backup}"
  fi
  local tmp="${cfg}.chief-tmp.$$"
  printf '%s\n' "${new[@]}" > "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$cfg" || {
    rm -f "$tmp"; echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} could not write $cfg" >&2; return 1; }
  echo -e "${CHIEF_SYMBOL_CHECK:-✓} ${host} now uses only ${id_path}"
}

function __chief_plugin_update() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.plugin update [--force]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Update and reload remote Chief plugins when using remote plugin configuration.

${CHIEF_COLOR_GREEN}Requirements:${CHIEF_NO_COLOR}
- CHIEF_CFG_PLUGINS_TYPE must be set to 'remote'
- CHIEF_CFG_PLUGINS_GIT_REPO must be configured
- Git must be available and repository accessible

${CHIEF_COLOR_BLUE}Features:${CHIEF_NO_COLOR}
- Detects and protects local changes before updating
- Fetches latest plugin versions from Git repository
- Automatically reloads updated plugins
- Provides verbose feedback during update process
- Maintains local plugin configuration

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --force      Force update, discarding any local changes (${CHIEF_COLOR_RED}DANGEROUS${CHIEF_NO_COLOR})
  -?, --help   Show this help

${CHIEF_COLOR_MAGENTA}Plugin Types:${CHIEF_NO_COLOR}
- ${CHIEF_COLOR_GREEN}Remote:${CHIEF_NO_COLOR} Plugins managed via Git repository (team sharing)
- ${CHIEF_COLOR_BLUE}Local:${CHIEF_NO_COLOR} Plugins in ~/chief_plugins (personal use)

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.plugin update          # Safe update with local changes protection
  chief.plugin update --force  # Force update, discarding local changes
  chief.config                 # Configure plugin settings first

${CHIEF_COLOR_BLUE}Configuration:${CHIEF_NO_COLOR}
Set CHIEF_CFG_PLUGINS_TYPE='remote' and CHIEF_CFG_PLUGINS_GIT_REPO in chief.config
"

  if [[ ${1:-} == "-?" || ${1:-} == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return 0
  fi
  
  if [[ ${CHIEF_CFG_PLUGINS_TYPE} == "remote" ]]; then
    # Configured URL vs what this folder actually clones — catch an old shared repo still in place.
    local __cpu_origin="" __cpu_want="${CHIEF_CFG_PLUGINS_GIT_REPO:-}"
    if [[ -n "$__cpu_want" && -d "${CHIEF_CFG_PLUGINS_PATH:-}/.git" ]]; then
      __cpu_origin="$(git -C "$CHIEF_CFG_PLUGINS_PATH" remote get-url origin 2>/dev/null)"
      if [[ -n "$__cpu_origin" && "$__cpu_origin" != "$__cpu_want" ]]; then
        echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} plugins folder $(__chief_tilde "$CHIEF_CFG_PLUGINS_PATH") clones ${CHIEF_COLOR_CYAN}${__cpu_origin}${CHIEF_NO_COLOR},"
        echo -e "  but CHIEF_CFG_PLUGINS_GIT_REPO is ${CHIEF_COLOR_CYAN}${__cpu_want}${CHIEF_NO_COLOR}."
        echo -e "  Updating would pull the old remote. Point this host at the right repo:"
        echo -e "  ${CHIEF_COLOR_GREEN}chief.plugin repo ${__cpu_want}${CHIEF_NO_COLOR}"
        return 1
      fi
    fi
    # Check for local changes before updating (unless --force is used)
    if [[ "$1" != "--force" ]] && __chief_check_plugins_local_changes; then
      echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} Local changes detected in plugins directory: ${CHIEF_CFG_PLUGINS_PATH}"
      echo -e "${CHIEF_COLOR_CYAN}You have local modifications in your plugins directory.${CHIEF_NO_COLOR}"
      echo -e "${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}"
      echo -e "  ${CHIEF_COLOR_GREEN}1.${CHIEF_NO_COLOR} Commit and push your changes first: ${CHIEF_COLOR_CYAN}cd ${CHIEF_CFG_PLUGINS_PATH} && git add . && git commit -m 'your message' && git push${CHIEF_NO_COLOR}"
      echo -e "  ${CHIEF_COLOR_GREEN}2.${CHIEF_NO_COLOR} Force update anyway: ${CHIEF_COLOR_CYAN}chief.plugin update --force${CHIEF_NO_COLOR} (${CHIEF_COLOR_RED}WILL LOSE YOUR CHANGES${CHIEF_NO_COLOR})"
      echo -e "  ${CHIEF_COLOR_GREEN}3.${CHIEF_NO_COLOR} Cancel and handle changes manually"
      echo
      
      if chief.etc_ask-yes-or-no "Force update anyway? This will ${CHIEF_COLOR_RED}DISCARD ALL LOCAL CHANGES${CHIEF_NO_COLOR}!"; then
        echo -e "${CHIEF_COLOR_YELLOW}Force update: local changes will be lost.${CHIEF_NO_COLOR}"
        __chief_load_remote_plugins "--verbose" "--force" "--explicit" && {
          echo -e "${CHIEF_COLOR_GREEN}Updated all plugins to the latest version.${CHIEF_NO_COLOR}"
        } || {
          echo -e "${CHIEF_COLOR_RED}Error: Failed to update plugins.${CHIEF_NO_COLOR}"
        }
      else
        echo -e "${CHIEF_COLOR_GREEN}Update cancelled. Your local changes are preserved.${CHIEF_NO_COLOR}"
        echo -e "${CHIEF_COLOR_CYAN}Please handle your local changes manually and run chief.plugin update again when ready.${CHIEF_NO_COLOR}"
        return 1
      fi
    else
      # Safe update (no local changes detected or --force was used)
      local force_flag=""
      if [[ "$1" == "--force" ]]; then
        force_flag="--force"
        echo -e "${CHIEF_COLOR_YELLOW}Force update requested - local changes will be discarded.${CHIEF_NO_COLOR}"
      fi
      
      __chief_load_remote_plugins "--verbose" "$force_flag" "--explicit" && {
        echo -e "${CHIEF_COLOR_GREEN}Updated all plugins to the latest version.${CHIEF_NO_COLOR}"
      } || {
        echo -e "${CHIEF_COLOR_RED}Error: Failed to update plugins.${CHIEF_NO_COLOR}"
      }
    fi
  else
    echo -e "${CHIEF_COLOR_YELLOW}This function is used only when CHIEF_CFG_PLUGINS_TYPE='remote'.${CHIEF_NO_COLOR}"
  fi
}

# Runs the update in this shell (chief.reload must reach it) and always puts you back in the
# folder you ran it from, and restores $OLDPWD, whichever way the update ends.
function chief.update() {
  local __chief_update_pwd="$PWD" __chief_update_oldpwd="$OLDPWD" __chief_update_rc
  __chief_update_run "$@"
  __chief_update_rc=$?
  builtin cd -- "$__chief_update_pwd" 2>/dev/null
  OLDPWD="$__chief_update_oldpwd"
  return $__chief_update_rc
}

# Quiet probe for the chief.update follow-up. Prints one line: plugins=<yes|no|unknown|skip> config=<yes|no|unknown|asked>
# plugins: remote tip differs (yes), current or ahead (no), check failed (unknown), no remote repo (skip).
# config: host config differs from the template (yes/no), check failed (unknown), already asked this run (asked).
# Usage: __chief_update_followup_probe [config-asked:true|false]
function __chief_update_followup_probe() {
  local p=skip c=skip rc
  if [[ ${CHIEF_CFG_PLUGINS_TYPE:-} == remote && -n ${CHIEF_CFG_PLUGINS_GIT_REPO:-} ]]; then
    if [[ ! -d ${CHIEF_CFG_PLUGINS_PATH:-}/.git ]]; then
      p=yes
    else
      __chief_plugins_remote_current
      rc=$?
      case $rc in
        1) p=yes ;;
        0) p=no ;;
        *) p=unknown ;;
      esac
    fi
  fi
  if [[ "${1:-}" == true ]]; then
    c=asked
  else
    __chief_config_update_cmd --check >/dev/null 2>&1
    rc=$?
    case $rc in
      0) c=no ;;
      1) c=yes ;;
      *) c=unknown ;;
    esac
  fi
  echo "plugins=$p config=$c"
}

# After an explicit chief.update: check plugins and this host's config in the background.
# Offer to apply only what is pending. Say when nothing is, so those commands are not
# needed just to look. Skip config when this run already asked (the template changed).
# Not used for the silent start-up check. Usage: __chief_update_offer_followups [config-asked]
function __chief_update_offer_followups() {
  local config_asked="${1:-false}" line plugins="" config="" tmp=""
  [[ -t 0 ]] || return 0
  __chief_spin "Checking shared plugins and config..." "__chief_update_followup_probe ${config_asked}" tmp
  line="${tmp##*$'\n'}"
  [[ "$line" =~ plugins=([a-z]+) ]] && plugins="${BASH_REMATCH[1]}"
  [[ "$line" =~ config=([a-z]+) ]] && config="${BASH_REMATCH[1]}"
  echo ""
  case "$plugins" in
    yes) ;;
    no) echo -e "${CHIEF_COLOR_GREEN}Plugins:${CHIEF_NO_COLOR} no updates." ;;
    unknown) echo -e "${CHIEF_COLOR_YELLOW}Plugins:${CHIEF_NO_COLOR} could not check (offline, or the repo could not be read)." ;;
  esac
  case "$config" in
    yes) ;;
    no) echo -e "${CHIEF_COLOR_GREEN}Config:${CHIEF_NO_COLOR} matches the template." ;;
    unknown) echo -e "${CHIEF_COLOR_YELLOW}Config:${CHIEF_NO_COLOR} could not check." ;;
  esac
  if [[ "$plugins" == yes ]]; then
    if chief.etc_ask-yes-or-no "${CHIEF_COLOR_GREEN}Shared plugin updates found${CHIEF_NO_COLOR}. Apply them (chief.plugin update)?"; then
      chief.plugin update || true
    fi
  fi
  if [[ "$config" == yes ]]; then
    if chief.etc_ask-yes-or-no "${CHIEF_COLOR_GREEN}Config updates found${CHIEF_NO_COLOR}. Apply them (chief.config update)?"; then
      chief.config update || true
    fi
  fi
}

function __chief_update_run() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.update

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Update the Chief utility library to the latest version from the official repository.

${CHIEF_COLOR_GREEN}Features:${CHIEF_NO_COLOR}
- Checks for available updates with spinner indicator
- Interactive confirmation before updating
- Pulls latest changes from Chief repository
- Automatically reloads environment after update
- Preserves your personal configuration and plugins
- Follows the branch your Chief checkout is on (auto), or a pinned CHIEF_CFG_UPDATE_BRANCH

${CHIEF_COLOR_BLUE}Update Process:${CHIEF_NO_COLOR}
1. Check for available updates on the tracked branch
2. Prompt for user confirmation
3. Switch to target branch if needed (main/dev)
4. Pull latest Chief version from target branch
5. Reload Chief environment
6. Check shared plugins and this host's config in the background; offer to apply only when something is pending
7. Return to original directory

${CHIEF_COLOR_MAGENTA}Safety Features:${CHIEF_NO_COLOR}
- Only updates Chief core files
- Preserves user configurations and plugins
- Shows progress with visual feedback
- Requires explicit user confirmation

${CHIEF_COLOR_CYAN}Branch Configuration:${CHIEF_NO_COLOR}
- Default \"auto\": follow whatever branch \$CHIEF_PATH is checked out on. Switch with
  git -C \$CHIEF_PATH switch dev   (or main); no config change needed
- Pin instead: CHIEF_CFG_UPDATE_BRANCH=\"main\" (stable), \"dev\" (bleeding-edge),
  or \"custom-branch\"; chief.update then offers to switch the checkout to it
- WARNING: non-main branches may contain unstable features

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.update                    # Check and update Chief
  chief.reload                 # Reload after manual updates

${CHIEF_COLOR_BLUE}Alternative:${CHIEF_NO_COLOR}
You can also manually update by running git pull in the Chief directory.
"

  if [[ $1 == "-?" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  # Start-up already drew the banner. Stay silent when this checkout is current.
  local startup=false
  [[ "$1" == "--startup" ]] && startup=true
  if ! $startup; then
    __chief.banner
  fi
  
  # Check for disconnected mode
  if __chief_is_disconnected_mode; then
    echo ""
    echo -e "${CHIEF_COLOR_RED}DISCONNECTED MODE DETECTED${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_YELLOW}Chief was installed with --local flag for disconnected environments.${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_CYAN}Automatic updates are disabled for security in disconnected environments.${CHIEF_NO_COLOR}"
    echo ""
    echo -e "${CHIEF_COLOR_BLUE}To update Chief in disconnected mode:${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_CYAN}  1. Download the latest Chief version on a connected system${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_CYAN}  2. Transfer the files to this disconnected system${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_CYAN}  3. Run: ./tools/install.sh --local --path \"${CHIEF_PATH}\"${CHIEF_NO_COLOR}"
    echo ""
    echo -e "${CHIEF_COLOR_GREEN}Current version: ${CHIEF_VERSION}${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_YELLOW}Manual update required for disconnected installations.${CHIEF_NO_COLOR}"
    return 0
  fi
  
  # Check if we need to switch branches first (regardless of updates)
  cd "${CHIEF_PATH}"
  # Pinned: offer to switch when the checkout differs. Auto: the checkout's branch is the target.
  local TARGET_BRANCH
  TARGET_BRANCH="$(__chief_update_branch)"
  local LOCAL_BRANCH=$(git rev-parse --abbrev-ref HEAD)
  
  if [[ ${LOCAL_BRANCH} != ${TARGET_BRANCH} ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Notice: Currently on ${LOCAL_BRANCH} branch, but configured to track ${TARGET_BRANCH}${CHIEF_NO_COLOR}"
    if chief.etc_ask-yes-or-no "Switch to ${TARGET_BRANCH} branch now?"; then
      echo -e "${CHIEF_COLOR_CYAN}Switching from ${LOCAL_BRANCH} to ${TARGET_BRANCH} branch...${CHIEF_NO_COLOR}"
      
      # Fetch all branches to ensure target branch exists
      echo -e "${CHIEF_COLOR_BLUE}Fetching latest changes...${CHIEF_NO_COLOR}"
      
      # Check if this is a shallow clone and unshallow if needed for branch switching
      if git rev-parse --is-shallow-repository >/dev/null 2>&1 && [[ $(git rev-parse --is-shallow-repository) == "true" ]]; then
        echo -e "${CHIEF_COLOR_YELLOW}Detected shallow clone. Converting to full repository for branch switching...${CHIEF_NO_COLOR}"
        git fetch --unshallow origin || {
          echo -e "${CHIEF_COLOR_YELLOW}Warning: Failed to unshallow repository. Trying regular fetch...${CHIEF_NO_COLOR}"
          git fetch origin || {
            echo -e "${CHIEF_COLOR_RED}Error: Failed to fetch from remote repository${CHIEF_NO_COLOR}"
            return 1
          }
        }
      else
        git fetch origin || {
          echo -e "${CHIEF_COLOR_RED}Error: Failed to fetch from remote repository${CHIEF_NO_COLOR}"
          return 1
        }
      fi
      
      # Check if target branch exists remotely
      echo -e "${CHIEF_COLOR_BLUE}Verifying ${TARGET_BRANCH} branch exists remotely...${CHIEF_NO_COLOR}"
      if ! git ls-remote --heads origin "${TARGET_BRANCH}" | grep -q "refs/heads/${TARGET_BRANCH}$"; then
        echo -e "${CHIEF_COLOR_RED}Error: Branch '${TARGET_BRANCH}' does not exist in remote repository${CHIEF_NO_COLOR}"
        echo -e "${CHIEF_COLOR_CYAN}Available remote branches:${CHIEF_NO_COLOR}"
        git ls-remote --heads origin | sed 's|.*refs/heads/||' | sed 's/^/  /'
        echo -e "${CHIEF_COLOR_YELLOW}Try: chief.config set update_branch <valid_branch_name>${CHIEF_NO_COLOR}"
        return 1
      fi
      echo -e "${CHIEF_COLOR_GREEN}✓ Branch ${TARGET_BRANCH} found remotely${CHIEF_NO_COLOR}"
      
      # Switch to target branch (create local branch if needed)
      if git show-ref --verify --quiet "refs/heads/${TARGET_BRANCH}"; then
        # Local branch exists, switch to it
        git checkout "${TARGET_BRANCH}" || {
          echo -e "${CHIEF_COLOR_RED}Error: Failed to switch to ${TARGET_BRANCH} branch${CHIEF_NO_COLOR}"
          return 1
        }
      else
        # Local branch doesn't exist, create it from remote
        echo -e "${CHIEF_COLOR_BLUE}Creating local ${TARGET_BRANCH} branch from remote...${CHIEF_NO_COLOR}"
        
        # Method 1: Create and switch to new branch tracking remote
        if git checkout -b "${TARGET_BRANCH}" "origin/${TARGET_BRANCH}" 2>/dev/null; then
          echo -e "${CHIEF_COLOR_GREEN}✓ Successfully created and switched to ${TARGET_BRANCH} branch${CHIEF_NO_COLOR}"
        else
          # Method 2: Use remote tracking branch creation
          echo -e "${CHIEF_COLOR_YELLOW}Trying alternative branch creation...${CHIEF_NO_COLOR}"
          if git checkout --track "origin/${TARGET_BRANCH}" 2>/dev/null; then
            echo -e "${CHIEF_COLOR_GREEN}✓ Successfully created tracking branch ${TARGET_BRANCH}${CHIEF_NO_COLOR}"
          else
            # Method 3: Force reset to remote branch (more aggressive)
            echo -e "${CHIEF_COLOR_YELLOW}Using force checkout method...${CHIEF_NO_COLOR}"
            git checkout -B "${TARGET_BRANCH}" "origin/${TARGET_BRANCH}" 2>/dev/null || {
              echo -e "${CHIEF_COLOR_RED}Error: All branch creation methods failed${CHIEF_NO_COLOR}"
              echo -e "${CHIEF_COLOR_CYAN}Available remote branches:${CHIEF_NO_COLOR}"
              git branch -r | grep -v HEAD | sed 's/origin\///' | sed 's/^[[:space:]]*/  /'
              echo -e "${CHIEF_COLOR_YELLOW}You may need to run: git clean -fd && git reset --hard${CHIEF_NO_COLOR}"
              return 1
            }
          fi
        fi
      fi
      
      echo -e "${CHIEF_COLOR_GREEN}Successfully switched to ${TARGET_BRANCH} branch${CHIEF_NO_COLOR}"
      
      # Pull latest changes from the target branch
      echo -e "${CHIEF_COLOR_CYAN}Pulling latest changes from ${TARGET_BRANCH} branch...${CHIEF_NO_COLOR}"
      git pull origin "${TARGET_BRANCH}" || {
        echo -e "${CHIEF_COLOR_RED}Error: Failed to pull updates from ${TARGET_BRANCH} branch${CHIEF_NO_COLOR}"
        return 1
      }
      local template_changed=false
      git diff --name-only ORIG_HEAD HEAD 2>/dev/null | grep -q 'templates/chief_config_template.sh' && template_changed=true

      # Reload Chief to reflect the branch change and updates
      echo -e "${CHIEF_COLOR_BLUE}Reloading Chief to reflect branch change and updates...${CHIEF_NO_COLOR}"
      chief.reload
      echo -e "${CHIEF_COLOR_GREEN}Updated Chief to [${CHIEF_VERSION}] from ${TARGET_BRANCH} branch.${CHIEF_NO_COLOR}"
      # Template first (new and renamed settings), then the migrate suite (files, commands, …).
      if $template_changed; then
        echo ""
        echo -e "${CHIEF_COLOR_CYAN}Config template changed. Run ${CHIEF_COLOR_GREEN}chief.config update${CHIEF_COLOR_CYAN} to add new options to your config.${CHIEF_NO_COLOR}"
        if chief.etc_ask-yes-or-no "Run chief.config update now?"; then
          chief.config update
        fi
      fi
      __chief_migrations_run --quiet
      if ! $startup; then
        __chief_update_offer_followups "$template_changed"
      fi
      return 0
    else
      echo -e "${CHIEF_COLOR_YELLOW}Branch switch cancelled. Continuing with update check on current branch.${CHIEF_NO_COLOR}"
    fi
  fi
  
  local tmp_out
  # Now check for updates on the current/correct branch
  __chief_spin "Checking for Chief updates ($(__chief_update_branch))..." "__chief_check_for_updates" tmp_out
  [[ -n "${tmp_out}" && ${tmp_out} != "Chief updates available"* ]] && echo -e "${tmp_out}"
  if [[ ${tmp_out} == "Chief updates available"* ]]; then
    local switch_note="${tmp_out#Chief updates available}"
    # chief.etc_ask-yes-or-no prints "Proceeding..." itself on yes.
    if chief.etc_ask-yes-or-no "${CHIEF_COLOR_GREEN}Chief updates found on $(__chief_update_branch)${CHIEF_NO_COLOR}${switch_note}. Update Chief now?"; then

      # We're already in CHIEF_PATH and on the correct branch
      local TARGET_BRANCH
      TARGET_BRANCH="$(__chief_update_branch)"
      local LOCAL_BRANCH=$(git rev-parse --abbrev-ref HEAD)
      
      # Switch to target branch if different from current branch
      if [[ ${LOCAL_BRANCH} != ${TARGET_BRANCH} ]]; then
        echo -e "${CHIEF_COLOR_CYAN}Switching from ${LOCAL_BRANCH} to ${TARGET_BRANCH} branch...${CHIEF_NO_COLOR}"
        
        # Fetch all branches to ensure target branch exists
        echo -e "${CHIEF_COLOR_BLUE}Fetching latest changes...${CHIEF_NO_COLOR}"
        
        # Check if this is a shallow clone and unshallow if needed for branch switching
        if git rev-parse --is-shallow-repository >/dev/null 2>&1 && [[ $(git rev-parse --is-shallow-repository) == "true" ]]; then
          echo -e "${CHIEF_COLOR_YELLOW}Detected shallow clone. Converting to full repository for branch switching...${CHIEF_NO_COLOR}"
          git fetch --unshallow origin || {
            echo -e "${CHIEF_COLOR_YELLOW}Warning: Failed to unshallow repository. Trying regular fetch...${CHIEF_NO_COLOR}"
            git fetch origin || {
              echo -e "${CHIEF_COLOR_RED}Error: Failed to fetch from remote repository${CHIEF_NO_COLOR}"
              return 1
            }
          }
        else
          git fetch origin || {
            echo -e "${CHIEF_COLOR_RED}Error: Failed to fetch from remote repository${CHIEF_NO_COLOR}"
            return 1
          }
        fi
        
        # Check if target branch exists remotely
        echo -e "${CHIEF_COLOR_BLUE}Verifying ${TARGET_BRANCH} branch exists remotely...${CHIEF_NO_COLOR}"
        if ! git ls-remote --heads origin "${TARGET_BRANCH}" | grep -q "refs/heads/${TARGET_BRANCH}$"; then
          echo -e "${CHIEF_COLOR_RED}Error: Branch '${TARGET_BRANCH}' does not exist in remote repository${CHIEF_NO_COLOR}"
          echo -e "${CHIEF_COLOR_CYAN}Available remote branches:${CHIEF_NO_COLOR}"
          git ls-remote --heads origin | sed 's|.*refs/heads/||' | sed 's/^/  /'
          echo -e "${CHIEF_COLOR_YELLOW}Try: chief.config set update_branch <valid_branch_name>${CHIEF_NO_COLOR}"
          return 1
        fi
        echo -e "${CHIEF_COLOR_GREEN}✓ Branch ${TARGET_BRANCH} found remotely${CHIEF_NO_COLOR}"
        
        # Switch to target branch (create local branch if needed)
        if git show-ref --verify --quiet "refs/heads/${TARGET_BRANCH}"; then
          # Local branch exists, switch to it
          git checkout "${TARGET_BRANCH}" || {
            echo -e "${CHIEF_COLOR_RED}Error: Failed to switch to ${TARGET_BRANCH} branch${CHIEF_NO_COLOR}"
            return 1
          }
        else
          # Local branch doesn't exist, create it from remote
          echo -e "${CHIEF_COLOR_BLUE}Creating local ${TARGET_BRANCH} branch from remote...${CHIEF_NO_COLOR}"
          
          # Method 1: Create and switch to new branch tracking remote
          if git checkout -b "${TARGET_BRANCH}" "origin/${TARGET_BRANCH}" 2>/dev/null; then
            echo -e "${CHIEF_COLOR_GREEN}✓ Successfully created and switched to ${TARGET_BRANCH} branch${CHIEF_NO_COLOR}"
          else
            # Method 2: Use remote tracking branch creation
            echo -e "${CHIEF_COLOR_YELLOW}Trying alternative branch creation...${CHIEF_NO_COLOR}"
            if git checkout --track "origin/${TARGET_BRANCH}" 2>/dev/null; then
              echo -e "${CHIEF_COLOR_GREEN}✓ Successfully created tracking branch ${TARGET_BRANCH}${CHIEF_NO_COLOR}"
            else
              # Method 3: Force reset to remote branch (more aggressive)
              echo -e "${CHIEF_COLOR_YELLOW}Using force checkout method...${CHIEF_NO_COLOR}"
              git checkout -B "${TARGET_BRANCH}" "origin/${TARGET_BRANCH}" 2>/dev/null || {
                echo -e "${CHIEF_COLOR_RED}Error: All branch creation methods failed${CHIEF_NO_COLOR}"
                echo -e "${CHIEF_COLOR_CYAN}Available remote branches:${CHIEF_NO_COLOR}"
                git branch -r | grep -v HEAD | sed 's/origin\///' | sed 's/^[[:space:]]*/  /'
                echo -e "${CHIEF_COLOR_YELLOW}You may need to run: git clean -fd && git reset --hard${CHIEF_NO_COLOR}"
                return 1
              }
            fi
          fi
        fi
        
        echo -e "${CHIEF_COLOR_GREEN}Successfully switched to ${TARGET_BRANCH} branch${CHIEF_NO_COLOR}"
      fi
      
      # Pull updates from the target branch
      echo -e "${CHIEF_COLOR_CYAN}Updating from ${TARGET_BRANCH} branch...${CHIEF_NO_COLOR}"
      git pull origin "${TARGET_BRANCH}" || {
        echo -e "${CHIEF_COLOR_RED}Error: Failed to pull updates from ${TARGET_BRANCH} branch${CHIEF_NO_COLOR}"
        return 1
      }
      local template_changed=false
      git diff --name-only ORIG_HEAD HEAD 2>/dev/null | grep -q 'templates/chief_config_template.sh' && template_changed=true

      chief.reload
      echo -e "${CHIEF_COLOR_GREEN}Updated Chief to [${CHIEF_VERSION}] from ${TARGET_BRANCH} branch.${CHIEF_NO_COLOR}"
      # Template first (new and renamed settings), then the migrate suite (files, commands, …).
      if $template_changed; then
        echo ""
        echo -e "${CHIEF_COLOR_CYAN}Config template changed. Run ${CHIEF_COLOR_GREEN}chief.config update${CHIEF_COLOR_CYAN} to add new options to your config.${CHIEF_NO_COLOR}"
        if chief.etc_ask-yes-or-no "Run chief.config update now?"; then
          chief.config update
        fi
      fi
      __chief_migrations_run --quiet
      if ! $startup; then
        __chief_update_offer_followups "$template_changed"
      fi
    else
      echo -e "${CHIEF_COLOR_YELLOW}Update skipped.${CHIEF_NO_COLOR}"
      if ! $startup; then
        __chief_update_offer_followups
      fi
    fi
  else
    if ! $startup; then
      # Up to date on disk, but this shell may have loaded an older version (updated
      # from another terminal): name the installed version, not the loaded one.
      local on_disk
      on_disk="$(__chief_version_on_disk)"
      if [[ -n "$on_disk" && "$on_disk" != "${CHIEF_VERSION:-}" ]]; then
        echo -e "${CHIEF_COLOR_YELLOW}Chief is up to date [${on_disk}], but this shell still runs ${CHIEF_VERSION}. Run: ${CHIEF_COLOR_GREEN}chief.reload${CHIEF_NO_COLOR}"
      else
        echo -e "${CHIEF_COLOR_YELLOW}You're running the latest version [${CHIEF_VERSION}] of Chief.${CHIEF_NO_COLOR}"
      fi
      __chief_update_offer_followups
    fi
  fi
}

function chief.uninstall() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Completely uninstall the Chief utility from your system with safety precautions.

${CHIEF_COLOR_GREEN}Safety Features:${CHIEF_NO_COLOR}
- Interactive confirmation before proceeding
- Backs up configuration as ${CHIEF_CONFIG}.backup
- Preserves all plugin files and directories
- Removes Chief from shell configuration files

${CHIEF_COLOR_BLUE}What Gets Removed:${CHIEF_NO_COLOR}
- Chief installation directory
- Shell profile integration (.bash_profile entries)
- Chief environment variables and functions
- Symlinks and shortcuts

${CHIEF_COLOR_MAGENTA}What Gets Preserved:${CHIEF_NO_COLOR}
- Personal plugins in ~/chief_plugins
- Backed up configuration file
- Custom shell modifications (non-Chief)
- User data and settings

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME                    # Uninstall with prompts
  
${CHIEF_COLOR_RED}Warning:${CHIEF_NO_COLOR}
This operation removes Chief from your system. Your plugins and config backup will remain.

${CHIEF_COLOR_BLUE}Reinstallation:${CHIEF_NO_COLOR}
Run the install script again to reinstall Chief with your backed up configuration.
"

  if [[ $1 == "-?" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  echo -e "${CHIEF_COLOR_YELLOW}Starting Chief uninstall process...${CHIEF_NO_COLOR}"
  ${CHIEF_PATH}/tools/uninstall.sh
}

# Every setting with the value in effect in this shell and the layer it came from: host
# (~/.chief_config.sh), shared, personal, or default (the template's, when no layer sets it).
# When a higher layer overrides a lower one, the lower value is shown too. The layers are
# read in a subshell, the same way start-up applies them, so if-blocks count as they do on
# this host. Sorted A-Z; --file-order keeps the config template's order (grouped by topic).
# Used by chief.config list and chief.config set --list.
function __chief_config_list() {
  local file_order=false
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --file-order) file_order=true ;;
      -\?|--help)
        echo -e "${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.config list [--file-order]

Every setting, its value in effect and the layer it comes from (host, shared, personal or
default), sorted A-Z.
  --file-order   In config-file order instead (the template's, grouped by topic)"
        return 0 ;;
      *) echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unknown option '$1'. See: chief.config list -?" >&2; return 1 ;;
    esac
    shift
  done
  __chief_require_bash4 "chief.config list" || return 1
  local tpl="${CHIEF_PATH}/templates/chief_config_template.sh" dir user_dir var layer val sorter=cat
  local -a vars=()
  local -A seen=() host=() shared=() personal=()
  $file_order || sorter="env LC_ALL=C sort"
  while IFS= read -r var; do
    [[ -n "${seen[$var]:-}" ]] && continue
    seen[$var]=1; vars+=("$var")
  done < <($sorter < <(grep -oE '^#?[[:space:]]*CHIEF_CFG_[A-Z0-9_]+=' "$tpl" | sed -E 's/^#?[[:space:]]*//; s/=$//'))
  dir="$(__chief_shared_dir 2>/dev/null)"
  user_dir="$(__chief_user_dir 2>/dev/null)"
  # One line per layer and setting: layer<TAB>VAR<TAB>value (only the ones that are set).
  while IFS=$'\t' read -r layer var val; do
    case "$layer" in
      host) host[$var]="$val" ;;
      shared) shared[$var]="$val" ;;
      personal) personal[$var]="$val" ;;
    esac
  done < <(
    _dump() { local v; for v in "${vars[@]}"; do [[ -n "${!v+x}" ]] && printf '%s\t%s\t%s\n' "$1" "$v" "${!v}"; done; }
    local -A keep=()
    for var in "${vars[@]}"; do unset "$var"; done
    [[ -f "${CHIEF_CONFIG}" ]] && source "${CHIEF_CONFIG}" >/dev/null 2>&1
    __chief_apply_config_renames >/dev/null 2>&1
    _dump host
    for var in $CHIEF_LOCAL_ONLY_SETTINGS; do keep[$var]="${!var-__chief_unset__}"; done
    if [[ -n "$dir" && -f "$dir/.chief_shared-config.sh" ]]; then
      for var in "${vars[@]}"; do unset "$var"; done
      source "$dir/.chief_shared-config.sh" >/dev/null 2>&1
      __chief_apply_config_renames >/dev/null 2>&1
      _dump shared
    fi
    if [[ -n "$dir" && -n "$user_dir" && -f "$user_dir/config.sh" ]]; then
      for var in "${vars[@]}"; do unset "$var"; done
      source "$user_dir/config.sh" >/dev/null 2>&1
      __chief_apply_config_renames >/dev/null 2>&1
      _dump personal
    fi
  )
  local local_only=" ${CHIEF_LOCAL_ONLY_SETTINGS} " from under shown w=0
  _lq() { if [[ "$1" == true || "$1" == false ]]; then printf '%s' "$1"; else printf '"%s"' "$1"; fi; }
  for var in "${vars[@]}"; do (( ${#var} - 10 > w )) && w=$(( ${#var} - 10 )); done
  echo -e "${CHIEF_COLOR_CYAN}Chief settings in effect${CHIEF_NO_COLOR} (layers: $(echo "${CHIEF_CONFIG_LAYERS:-local}" | sed 's/local/host/'); later ones win)"
  echo -e "${CHIEF_COLOR_BLUE}host${CHIEF_NO_COLOR} $(__chief_tilde "${CHIEF_CONFIG}")"
  [[ -n "$dir" && -f "$dir/.chief_shared-config.sh" ]] && echo -e "${CHIEF_COLOR_BLUE}shared${CHIEF_NO_COLOR} $(__chief_tilde "$dir/.chief_shared-config.sh")"
  [[ -n "$dir" && -n "$user_dir" && -f "$user_dir/config.sh" ]] && echo -e "${CHIEF_COLOR_BLUE}personal${CHIEF_NO_COLOR} $(__chief_tilde "$user_dir/config.sh")"
  if $file_order; then
    echo -e "In config-file order. Sorted A-Z: ${CHIEF_COLOR_GREEN}chief.config list${CHIEF_NO_COLOR}"
  else
    echo -e "Sorted A-Z. In config-file order: ${CHIEF_COLOR_GREEN}chief.config list --file-order${CHIEF_NO_COLOR}"
  fi
  echo
  for var in "${vars[@]}"; do
    from=default under=""
    if [[ -n "${host[$var]+x}" ]]; then from=host; fi
    if [[ "$local_only" != *" $var "* ]]; then
      if [[ -n "${shared[$var]+x}" ]]; then
        [[ $from == host && "${host[$var]}" != "${shared[$var]}" ]] && under="host: $(_lq "${host[$var]}")"
        from=shared
      fi
      if [[ -n "${personal[$var]+x}" ]]; then
        if [[ $from == shared && "${shared[$var]}" != "${personal[$var]}" ]]; then under="shared: $(_lq "${shared[$var]}")"
        elif [[ $from == host && "${host[$var]}" != "${personal[$var]}" ]]; then under="host: $(_lq "${host[$var]}")"; fi
        from=personal
      fi
    fi
    # true/false as is; anything else in quotes, so an empty value or a space shows.
    if [[ -z "${!var+x}" ]]; then shown="(not set)"
    elif [[ "${!var}" == true || "${!var}" == false ]]; then shown="${!var}"
    else shown="\"${!var}\""; fi
    printf "  ${CHIEF_COLOR_GREEN}%-*s${CHIEF_NO_COLOR}  ${CHIEF_COLOR_CYAN}%-8s${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}%s${CHIEF_NO_COLOR}%s\n" \
      "$w" "${var#CHIEF_CFG_}" "$from" "$shown" "${under:+  (overrides ${under})}"
  done
}

function chief.config() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [--code]
       $FUNCNAME <set|update|migrate|list|shared|profile> [options]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
With no command, edit this host's config (\$CHIEF_CONFIG); Chief reloads after a
save. The commands change one setting, add new settings, list them all, or edit
the shared files in the plugins repo (a save there offers to commit and push).
Settings layer: this host < shared < personal. Each command has its own -? help.

${CHIEF_COLOR_GREEN}Commands:${CHIEF_NO_COLOR}
  (none)                 Edit this host's config
  set <name> <value>     Change one setting
  update                 Add new settings from the template
  migrate                Carry renamed settings, files and commands forward after an update
  list [--file-order]    Every setting, its value and the layer it comes from (A-Z;
                         --file-order: in config-file order)
  shared [--personal]    .chief_shared-config.sh: Chief settings for every host
  profile [--personal]   .chief_shared-profile.sh: start-up code for every host
                         (--personal: your copy under users/\$CHIEF_CFG_USER/)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --code         Use the GUI editor (Cursor or VS Code)
  -?, --help     Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME set banner_style compact
  $FUNCNAME list
  $FUNCNAME shared
  $FUNCNAME profile --personal
"

  local arg
  case "${1:-}" in
    set) shift; __chief_config_set_cmd "$@"; return ;;
    update) shift; __chief_config_update_cmd "$@"; return ;;
    migrate) shift; __chief_config_migrate_cmd "$@"; return ;;
    list) shift; __chief_config_list "$@"; return ;;
    shared) shift; __chief_shared_config_command "$@"; return ;;
    profile) shift; __chief_shared_profile_edit "$@"; return ;;
  esac
  if __chief_shared_wants_help "$@"; then
    __chief_help_print "${USAGE}"
    return 0
  fi
  for arg in "$@"; do
    case "$arg" in
      --shared)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} chief.config edits this host only. Shared settings: chief.config shared" >&2
        return 1
        ;;
      --personal)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} chief.config edits this host only. Your settings: chief.config shared --personal" >&2
        return 1
        ;;
      --code|--vscode) ;;
      *) echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $arg (see: $FUNCNAME -?)" >&2; return 1 ;;
    esac
  done

  # Keep a private copy to see which settings the edit changed.
  local before rc=0 edit_rc=0
  # command cp -f: see __chief_shared_config_edit. A cp -i alias hangs here the same way.
  before="$(umask 077; mktemp "${TMPDIR:-/tmp}/chief-config.XXXXXX")" && command cp -f "${CHIEF_CONFIG}" "$before" 2>/dev/null
  # Third parameter is to reload entire library if config is modified.
  # 2: the file changed but does not parse. Put the previous copy back; don't load it.
  __chief_edit_file ${CHIEF_CONFIG} "Chief Configuration" "reload"
  edit_rc=$?
  if [[ $edit_rc -eq 0 ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Terminal/session restart is required for some changes to take effect.${CHIEF_NO_COLOR}"
    [[ -n "$before" ]] && __chief_config_override_warn local "${CHIEF_CONFIG}" "$before"
  elif [[ $edit_rc -eq 2 && -n "$before" && -f "$before" ]]; then
    command cp -f "$before" "${CHIEF_CONFIG}"
    echo -e "${CHIEF_COLOR_BLUE}Put back${CHIEF_NO_COLOR} the copy from before this edit. It was not loaded." >&2
    rc=1
  else
    rc=1
  fi
  [[ -n "$before" ]] && rm -f "$before"
  return $rc
}

function __chief_config_set_cmd() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.config set [--list|-l] | <config_option>=<value> [--shared|--personal] [--yes|-y]
       chief.config set <config_option> <value> [--shared|--personal] [--yes|-y]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Set a Chief configuration variable and reload the configuration automatically.
Supports both key=value and separate argument formats for flexibility.
By default, prompts for confirmation before modifying config file. Use --yes to skip prompts.

${CHIEF_COLOR_GREEN}Options:${CHIEF_NO_COLOR}
  --list, -l     Every setting with the value in effect and the layer it came from
                 (host, shared, personal or default), sorted A-Z; same as chief.config list
                 (add --file-order for config-file order)
  --yes, -y      Skip confirmation prompt (non-interactive mode for scripting)
                 Can be placed anywhere in the argument list
  --shared       Set it in the shared settings (chief.config shared): every host using the
                 shared repo. Then offers to commit and push (--yes prints the commands instead)
  --personal     Set it in your settings in the shared repo (users/<CHIEF_CFG_USER>/config.sh)
                 Where the repo is, CHIEF_CFG_USER and BASH_WARN stay in each host's config

${CHIEF_COLOR_GREEN}Arguments:${CHIEF_NO_COLOR}
  config_option  Configuration option name (without CHIEF_CFG_ prefix, case insensitive)
  value          Boolean (true/false) or string value to set

${CHIEF_COLOR_GREEN}Input Formats:${CHIEF_NO_COLOR}
  key=value      Combined format: config_option=value
  key value      Separate format: config_option value

${CHIEF_COLOR_BLUE}Supported Configuration Variables:${CHIEF_NO_COLOR}
  BANNER                    Show/hide startup banner (true/false)
  BANNER_INDICATORS         Banner status items, in order (e.g. \"alias plugins tracking secrets\"; \"\" for none)
  BANNER_ICONS              Apple/penguin icon for the platform in the banner: true, nerd (Nerd Font glyphs) or false ([MacOS] text)
  BANNER_STYLE              Banner logo: full or compact (smaller, for narrow screens)
  BASH_WARN                 Warn at start-up if Bash is older than 4.0 (true/false)
  HINTS                     Show/hide startup hints (true/false)
  VERBOSE                   Enable verbose output (true/false)
  STARTUP_STEPS             Show secrets and SSH keys as step lines at start-up (true/false)
  CHECK_UPDATES         Check for Chief updates at start-up and ask before updating (true/false)
  UPDATE_BRANCH             Branch to track for updates (any valid Git branch) 
  CONFIG_SET_INTERACTIVE    Enable/disable confirmation prompts (true/false)
  CONFIG_UPDATE_BACKUP      Create backups during config updates (true/false)
  PLUGINS_TYPE              Plugin type (\"local\"/\"remote\")
  PLUGINS_GIT_REPO          Git repository URL for remote plugins
  PLUGINS_GIT_BRANCH        Git branch to use (default: main)
  PLUGINS_PATH              Local plugin directory (also remote repo clone location)
  PLUGINS_EXTRA_PATHS       Package folders or bare plugin files outside the plugins directory (this host only)
  PLUGINS_GIT_PATH          [Remote only] Relative path within repo (empty = repo root)
  PLUGINS_CHECK_UPDATES    Check remote plugins at start-up and ask before updating (true/false)
  PLUGINS_DISABLED_CORE     Space-separated list of core plugins to skip (e.g. \"ssl secrets vault\");
  PLUGINS_DISABLED_USER     Space-separated list of user plugins to skip (e.g. \"mytools team\");
  PLUGINS_ENABLED_CONTRIB   Space-separated list of contrib plugins to load (e.g. \"ddc\"); use chief.plugin enable contrib.<name>
  PROMPT                    Enable/disable Chief prompt (true/false)
  COLORED_PROMPT            Enable colored prompts (true/false)
  GIT_PROMPT                Show git status in prompt (true/false)
  MULTILINE_PROMPT          Use multi-line prompt layout (true/false)
  PROMPT_STYLE              Prompt style: chief (default) or legacy (Chief's original)
  PROMPT_RIGHT              Right side: status, venv, last command's time, clock (true/false, Bash 4.4+)
  PROMPT_CLOCK              The right side's clock: 24 (15:07) or 12 (3:07p)
  PROMPT_HOST               Show the host: always, never or auto (only over SSH or as root)
  PROMPT_USER               Show the user: always, never or auto (only over SSH or as root)
  SHORT_PATH                Show short paths in prompt (true/false)
  COLORED_LS                Enable colored ls output (true/false)
  COMPLETION                Tab completion for chief.* commands (true/false, Bash 4+)
  TERM_FALLBACK             Use xterm-256color when the host doesn't know $TERM (true/false)
  BLESH                     Type-ahead suggestions as you type, from ble.sh (true/false, Bash 4+)
  BLESH_TAB_STYLE           How Tab completes: bash (Tab Tab lists, default) or menu (lists at once)
  SSH_KEYS_PATH             Path to SSH keys directory (keys must end in .key)
  SSH_KEY_LIMIT_WARN        Warn when ssh would offer more keys than a server may accept (true/false)
  ALIAS                     Custom alias for chief commands

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.config set --list                      # List all configuration variables
  chief.config set banner true                 # Enable startup banner (with prompt)
  chief.config set banner=true                 # Same as above using key=value syntax
  chief.config set --yes banner false          # Disable startup banner (no prompt)
  chief.config set colored_ls=true --yes       # Enable colored ls (no prompt)
  chief.config set prompt -y true              # Enable custom prompt (no prompt)
  chief.config set ssh_keys_path \"\$HOME/.ssh\"  # Set SSH keys path (with prompt)
  chief.config set update_branch=dev           # Track dev branch for updates (with prompt)
  chief.config set --yes update_branch main    # Track stable main branch (no prompt)
  chief.config set update_branch=staging       # Track custom staging branch (with prompt)
  chief.config set config_set_interactive=false # Disable prompts globally
  chief.config set --shared prompt_right true  # Every host using the shared repo (then commit/push)
  chief.config set --personal prompt_host auto # Only you, on every host
  chief.config set config_update_backup=false  # Disable backups during config updates

${CHIEF_COLOR_MAGENTA}Notes:${CHIEF_NO_COLOR}
- Configuration options are case insensitive
- Supports BOTH syntaxes: config_name value OR config_name=value
- String values with spaces should be quoted
- Most changes take effect immediately (Chief reloads after the change)
- Applied only when a terminal starts, so they need a new terminal: PROMPT, COLORED_PROMPT,
  GIT_PROMPT, SHORT_PATH, COLORED_LS, plus the start-up-only BANNER, HINTS,
  CHECK_UPDATES, BASH_WARN. SSH_LOAD_KEYS/SSH_KEYS_PATH: run chief.ssh_load-keys.
  SECRETS_LOAD/SECRETS_LOAD_NONINTERACTIVE: run chief.secrets load.
  For these Chief skips the reload (it couldn't apply them) and prints a Note instead.
- Reports previous and new values for each change
"

  if [[ $1 == "-?" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  # Handle --list option (--file-order may follow)
  if [[ $1 == "--list" || $1 == "-l" ]]; then
    __chief_config_list "${@:2}"
    return
  fi

  # Handle --yes option (non-interactive mode) - can be anywhere in arguments
  local skip_confirmation=false layer="" target_cfg="${CHIEF_CONFIG}" made=""
  local args=()
  
  # Parse all arguments, extract --yes flag and build clean args array
  while [[ $# -gt 0 ]]; do
    case $1 in
      --yes|-y)
        skip_confirmation=true
        ;;
      --shared) layer=shared ;;
      --personal) layer=personal ;;
      *)
        args+=("$1")
        ;;
    esac
    shift
  done

  # Restore arguments without --yes flag
  set -- "${args[@]}"

  # Handle both syntaxes: "key value" or "key=value"
  local config_name config_value
  if [[ $# -eq 1 ]] && [[ "$1" =~ ^([^=]+)=(.*)$ ]]; then
    # Handle key=value syntax
    config_name=$(echo "${BASH_REMATCH[1]}" | tr '[:lower:]' '[:upper:]')
    config_value="${BASH_REMATCH[2]}"
  elif [[ $# -eq 2 ]]; then
    # Handle key value syntax
    config_name=$(echo "$1" | tr '[:lower:]' '[:upper:]')
    config_value="$2"
  else
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Missing required arguments"
    echo -e "Usage: config_name value OR config_name=value"
    __chief_help_print "${USAGE}"
    return 1
  fi
  # A setting name is letters, digits and _ only: it goes into grep patterns below.
  if [[ ! "${config_name}" =~ ^[A-Z0-9_]+$ ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Not a configuration option name: ${config_name}" >&2
    return 1
  fi
  local config_var="CHIEF_CFG_${config_name}" typed_value="${config_value}"
  
  # Validate config name exists in user config or template
  local config_template="${CHIEF_PATH}/templates/chief_config_template.sh"
  if ! grep -q "^[#]*${config_var}=" "${target_cfg}" 2>/dev/null && ! grep -q "^[#]*${config_var}=" "${config_template}" 2>/dev/null; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown configuration option: ${config_name}"
    echo -e "Run ${CHIEF_COLOR_GREEN}chief.config set --list${CHIEF_NO_COLOR} to see all available variables"
    return 1
  fi

  # --shared / --personal: the shared repo's settings file instead of this host's config.
  if [[ -n "$layer" ]]; then
    if [[ " ${CHIEF_LOCAL_ONLY_SETTINGS} CHIEF_CFG_BASH_WARN " == *" ${config_var} "* ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${config_var} always comes from each host's own config, so it can't go in the ${layer} settings. Set it without --${layer}." >&2
      return 1
    fi
    local out
    out="$(__chief_shared_file .chief_shared-config.sh config.sh "$([[ $layer == personal ]] && echo true || echo false)" config)" || return 1
    { IFS= read -r target_cfg; IFS= read -r made; } <<< "$out"
    __chief_shared_settings_refresh "${target_cfg}"
  fi

  # Get previous value
  local previous_value=""
  local was_commented=false
  if [[ -n "$layer" ]]; then
    # Only a line that's in effect counts; commented lines don't.
    previous_value="$(grep "^${config_var}=" "${target_cfg}" | tail -1 | cut -d'=' -f2-)"
    # Lines inside a block (if chief.host_is ...) aren't changed here; say so before going on.
    local block_lines
    block_lines="$(__chief_config_block_lines "${config_var}" "${target_cfg}")"
    if [[ -n "$block_lines" ]]; then
      [[ -n "$previous_value" ]] || previous_value="<not set outside a block>"
      __chief_config_block_note "${config_var}" "${target_cfg}" "$block_lines" "$layer"
    fi
    [[ -n "$previous_value" ]] || previous_value="<not set>"
  elif grep -q "^${config_var}=" "${target_cfg}"; then
    previous_value=$(grep "^${config_var}=" "${target_cfg}" | cut -d'=' -f2-)
  elif grep -q "^#${config_var}=" "${target_cfg}"; then
    previous_value=$(grep "^#${config_var}=" "${target_cfg}" | cut -d'=' -f2-)
    was_commented=true
  else
    previous_value="<not set>"
  fi

  # Validate boolean values and prepare new value
  case "${config_value}" in
    true|false)
      # Valid boolean values
      ;;
    *)
      # String value: wrap it in double quotes unless it is plain text the shell takes as is
      # (& ; | < > ( ) * and the like would run or split when the config is sourced). Inside
      # the quotes \ " and ` are escaped, so they stay literal; $ still expands (e.g. $HOME).
      if [[ "${config_value}" =~ [^A-Za-z0-9_./:,@%+=~-] ]]; then
        config_value="${config_value//\\/\\\\}"
        config_value="${config_value//\"/\\\"}"
        config_value="${config_value//\`/\\\`}"
        config_value="\"${config_value}\""
      fi
      ;;
  esac

  # Check if value is already set to the same value
  if [[ "${previous_value}" == "${config_value}" && "${was_commented}" == false ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Configuration ${CHIEF_COLOR_CYAN}${config_var}${CHIEF_NO_COLOR} is already set to ${CHIEF_COLOR_YELLOW}${config_value}${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_BLUE}No changes made.${CHIEF_NO_COLOR}"
    [[ -z "$layer" ]] && __chief_config_layer_note "${config_var}" "${typed_value}"
    return 0
  fi

  # Interactive confirmation prompt (unless --yes flag used or global setting disabled)
  if [[ "${skip_confirmation}" != true ]] && [[ "${CHIEF_CFG_CONFIG_SET_INTERACTIVE:-true}" != "false" ]]; then
    echo -e "${CHIEF_COLOR_BLUE}About to modify configuration:${CHIEF_NO_COLOR}"
    echo -e "  ${CHIEF_COLOR_CYAN}File:${CHIEF_NO_COLOR}     ${target_cfg}"
    echo -e "  ${CHIEF_COLOR_CYAN}Variable:${CHIEF_NO_COLOR} ${config_var}"
    echo -e "  ${CHIEF_COLOR_CYAN}Change:${CHIEF_NO_COLOR}   ${previous_value} → ${config_value}"
    echo
    if [[ ! -t 0 ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} no terminal to confirm the change. Run it again with --yes, or from a terminal." >&2
      [[ -n "$made" ]] && rm -rf -- "$made"
      return 1
    fi
    __chief_yn_prompt "Overwrite ${target_cfg}?"
    read -r confirm
    if [[ ! "${confirm}" =~ ^[Yy]([Ee][Ss])?$ ]]; then
      echo -e "${CHIEF_COLOR_BLUE}Configuration change cancelled.${CHIEF_NO_COLOR}"
      # A settings file made just now for this change isn't kept.
      [[ -n "$made" ]] && rm -rf -- "$made"
      return 0
    fi
    echo
  fi

  echo -e "${CHIEF_COLOR_BLUE}Setting configuration variable:${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_CYAN}Variable:${CHIEF_NO_COLOR} ${config_var}"
  
  local comment_note=""
  if [[ "${was_commented}" == true ]]; then
    comment_note=" (was commented)"
  fi
  
  echo -e "  ${CHIEF_COLOR_CYAN}Previous:${CHIEF_NO_COLOR} ${previous_value}${comment_note}"
  echo -e "  ${CHIEF_COLOR_CYAN}New:${CHIEF_NO_COLOR}      ${config_value}"


  # Update or add the configuration
  echo -e "${CHIEF_COLOR_BLUE}Updating configuration file...${CHIEF_NO_COLOR}"

  # Don't write into a file that already doesn't parse: the new line would be saved on top
  # of the error, and a shared file would be one commit away from breaking every host.
  if [[ -f "${target_cfg}" ]] && ! __chief_shell_syntax "${target_cfg}"; then
    echo -e "${CHIEF_COLOR_BLUE}Not changed.${CHIEF_NO_COLOR} Fix the syntax, then set it again." >&2
    [[ -n "$made" ]] && rm -rf -- "$made"
    return 1
  fi

  if [[ -n "$layer" ]]; then
    # Replace the line in effect, or add one; the refresh then puts it in the template's place.
    local tmp_l
    tmp_l="$(umask 077; mktemp "${TMPDIR:-/tmp}/chief_config.XXXXXX")" || return 1
    if __chief_cfg_line="${config_var}=${config_value}" __chief_cfg_var="${config_var}" \
        awk '
          $0 ~ ("^" ENVIRON["__chief_cfg_var"] "=") { if (!done) print ENVIRON["__chief_cfg_line"]; done = 1; next }
          { print }
          END { if (!done) print ENVIRON["__chief_cfg_line"] }
        ' "${target_cfg}" > "$tmp_l" && cat "$tmp_l" > "${target_cfg}"; then
      echo -e "${CHIEF_SYMBOL_CHECK} Updated ${config_var} in the ${layer} settings"
      rm -f "$tmp_l"
      __chief_shared_settings_refresh "${target_cfg}"
    else
      rm -f "$tmp_l"
      echo -e "${CHIEF_SYMBOL_CROSS} Failed to update ${config_var}"
      return 1
    fi
  elif grep -q "^[#]*${config_var}=" "${target_cfg}"; then
    # Configuration exists, update it (remove comment if present)
    local temp_file
    temp_file="$(mktemp "${TMPDIR:-/tmp}/chief_config.XXXXXX")" || return 1
    # Portable way to resolve symlinks (readlink -f doesn't exist on macOS)
    local target_file="${target_cfg}"
    if [[ -L "${target_cfg}" ]]; then
      # Handle symbolic links portably
      if command -v readlink >/dev/null 2>&1; then
        target_file=$(readlink "${target_cfg}" 2>/dev/null || echo "${target_cfg}")
        # If result is relative, make it absolute
        if [[ "${target_file}" != /* ]]; then
          target_file="$(dirname "${target_cfg}")/${target_file}"
        fi
      fi
    fi
    
    # Temporarily disable noclobber and clean up any existing temp file
    local old_noclobber=$(set +o | grep noclobber)
    set +o noclobber

    # awk with the new line from the environment: the value is copied as is, so & \ and | in it
    # are not taken as sed replacement syntax.
    if __chief_cfg_line="${config_var}=${config_value}" __chief_cfg_var="${config_var}" \
        awk '{ if ($0 ~ ("^#*" ENVIRON["__chief_cfg_var"] "=")) print ENVIRON["__chief_cfg_line"]; else print }' \
        "${target_cfg}" > "${temp_file}" && command cp -f "${temp_file}" "${target_file}"; then
      echo -e "${CHIEF_SYMBOL_CHECK} Updated ${config_var}"
      rm -f "${temp_file}"
    else
      echo -e "${CHIEF_SYMBOL_CROSS} Failed to update ${config_var}"
      rm -f "${temp_file}"
      eval "${old_noclobber}"
      return 1
    fi
    
    # Restore noclobber setting
    eval "${old_noclobber}"
  else
    # Configuration doesn't exist, add it
    if echo "${config_var}=${config_value}" >> "${target_cfg}"; then
      echo -e "${CHIEF_COLOR_GREEN}✓${CHIEF_NO_COLOR} Added ${config_var}"
    else
      echo -e "${CHIEF_COLOR_RED}✗${CHIEF_NO_COLOR} Failed to add ${config_var}"
      return 1
    fi
  fi

  # Reload configuration, unless a reload can't apply this setting (it would only add noise).
  if ! __chief_config_reload_cant_apply "${config_var}"; then
    echo -e "${CHIEF_COLOR_BLUE}Reloading Chief configuration...${CHIEF_NO_COLOR}"
    if __chief_load_library --verbose; then
      echo -e "${CHIEF_COLOR_GREEN}✓${CHIEF_NO_COLOR} Configuration reloaded successfully"
    else
      echo -e "${CHIEF_COLOR_YELLOW}⚠${CHIEF_NO_COLOR} Configuration file updated but reload had issues"
    fi
  fi

  # Verify the change
  local current_value
  if current_value=$(grep "^${config_var}=" "${target_cfg}" 2>/dev/null | cut -d'=' -f2-); then
    echo -e "${CHIEF_COLOR_GREEN}✓${CHIEF_NO_COLOR} Confirmed: ${config_var}=${current_value}"
  else
    echo -e "${CHIEF_COLOR_YELLOW}⚠${CHIEF_NO_COLOR} Could not verify the configuration change"
  fi

  __chief_config_restart_note "${config_var}" "${typed_value}"
  if [[ -z "$layer" ]]; then
    __chief_config_layer_note "${config_var}" "${typed_value}"
    return 0
  fi
  # Your personal settings win over the shared ones: say so if they set it too.
  local user_dir
  user_dir="$(__chief_user_dir 2>/dev/null)"
  if [[ $layer == shared && -n "$user_dir" ]] && grep -Eq "^[[:space:]]*(export[[:space:]]+)?${config_var}=" "$user_dir/config.sh" 2>/dev/null; then
    echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} your personal settings also set ${config_var}, and they win over the shared ones for you. Change it there: chief.config set --personal $(echo "${config_name}" | tr '[:upper:]' '[:lower:]') <value>"
  fi
  # Share it: other hosts get it after a commit, a push, and chief.plugin update.
  if [[ "${skip_confirmation}" == true ]]; then
    local top
    if top="$(git -C "$(dirname "${target_cfg}")" rev-parse --show-toplevel 2>/dev/null)"; then
      local rel="${target_cfg#"$top"/}" t; t="$(__chief_tilde "$top")"
      echo -e "${CHIEF_COLOR_BLUE}Not pushed (--yes doesn't push).${CHIEF_NO_COLOR} To share it: ${CHIEF_COLOR_CYAN}git -C ${t} add '${rel}' && git -C ${t} commit -m 'config: set ${config_var}' && git -C ${t} push${CHIEF_NO_COLOR}"
    fi
  else
    __chief_repo_offer_commit "${target_cfg}" "config: set ${config_var} ($([[ $layer == personal ]] && echo "${CHIEF_CFG_USER}'s" || echo shared) settings)" true
  fi
  return 0
}

# CHIEF_CFG_ settings whose assignment lines differ between two versions of a config file,
# one name per line. Usage: __chief_config_changed_vars <before-file> <after-file>
function __chief_config_changed_vars() {
  local re='^[[:space:]]*(export[[:space:]]+)?(CHIEF_CFG_[A-Za-z0-9_]+)='
  diff <(grep -E "$re" "$1" 2>/dev/null | sort) <(grep -E "$re" "$2" 2>/dev/null | sort) 2>/dev/null \
    | sed -nE 's/^[<>][[:space:]]*(export[[:space:]]+)?(CHIEF_CFG_[A-Za-z0-9_]+)=.*/\2/p' | sort -u
}

# After a config file is edited and reloaded: warn about each setting changed in it that
# doesn't take effect because a later layer sets it too (host config < shared < personal).
# Usage: __chief_config_override_warn <local|shared> <edited-file> <before-file>
function __chief_config_override_warn() {
  local layer="$1" file="$2" before="$3" dir user_dir var mine now f where cmd
  dir="$(__chief_shared_dir)"
  [[ -n "$dir" && -f "$file" ]] || return 0
  user_dir="$(__chief_user_dir 2>/dev/null)"
  local later=() lines=()
  [[ $layer == local ]] && later+=("$dir/.chief_shared-config.sh|the shared settings|chief.config shared")
  [[ -n "$user_dir" ]] && later+=("$user_dir/config.sh|your settings in the shared repo|chief.config shared --personal")
  while IFS= read -r var; do
    [[ -n "$var" ]] || continue
    [[ " ${CHIEF_LOCAL_ONLY_SETTINGS} " == *" ${var} "* ]] && continue
    # The value this file alone gives (a subshell, so nothing leaks), and the one in effect.
    mine="$( unset "$var"; source "$file" >/dev/null 2>&1; printf '%s' "${!var-__chief_unset__}" )"
    [[ $mine == __chief_unset__ ]] && continue
    now="${!var-}"
    [[ "$mine" == "$now" ]] && continue
    # The last layer that sets it is the one that wins.
    where=""; cmd=""
    for f in "${later[@]}"; do
      if grep -Eq "^[[:space:]]*(export[[:space:]]+)?${var}=" "${f%%|*}" 2>/dev/null; then
        f="${f#*|}"; where="${f%%|*}"; cmd="${f#*|}"
      fi
    done
    [[ -n "$where" ]] || continue
    lines+=("  ${var}=\"${mine}\" here, but ${where} set it to \"${now}\". Change it with: ${CHIEF_COLOR_GREEN}${cmd}${CHIEF_NO_COLOR}")
  done < <(__chief_config_changed_vars "$before" "$file")
  (( ${#lines[@]} > 0 )) || return 0
  # Set apart from the reload output above, so it isn't missed.
  local n=${#lines[@]} what="settings you changed have"
  (( n == 1 )) && what="setting you changed has"
  echo
  echo -e "${CHIEF_COLOR_YELLOW}⚠ Warning: ${n} ${what} no effect; a shared layer overrides it:${CHIEF_NO_COLOR}"
  printf '%b\n' "${lines[@]}"
  echo
}

# After chief.config set: if the shared or personal settings in the shared repo also set this
# variable, they take precedence over this host's config, so say where to change it instead,
# with the command that does it.
# Usage: __chief_config_layer_note <CHIEF_CFG_NAME> [value typed]
function __chief_config_layer_note() {
  local var="$1" value="${2:-<value>}" dir user_dir where=() cmds=() name
  [[ " ${CHIEF_LOCAL_ONLY_SETTINGS} " == *" ${var} "* ]] && return 0
  dir="$(__chief_shared_dir)"
  [[ -n "$dir" ]] || return 0
  user_dir="$(__chief_user_dir)"
  name="${var#CHIEF_CFG_}"; name="${name,,}"
  [[ "$value" == '<value>' ]] || printf -v value '%q' "$value"
  if grep -Eq "^[[:space:]]*(export[[:space:]]+)?${var}=" "$dir/.chief_shared-config.sh" 2>/dev/null; then
    where+=("shared settings (chief.config shared)")
    cmds+=("chief.config set --shared ${name} ${value}")
  fi
  if [[ -n "$user_dir" ]] && grep -Eq "^[[:space:]]*(export[[:space:]]+)?${var}=" "$user_dir/config.sh" 2>/dev/null; then
    where+=("your settings (chief.config shared --personal)")
    cmds+=("chief.config set --personal ${name} ${value}")
  fi
  (( ${#where[@]} > 0 )) || return 0
  echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} ${var} is also set in the shared repo's $(IFS=';'; echo "${where[*]}" | sed 's/;/ and /'), which take precedence over this host's config. Change it there to change it everywhere:"
  local c
  for c in "${cmds[@]}"; do echo -e "  ${CHIEF_COLOR_GREEN}${c}${CHIEF_NO_COLOR}"; done
}

# Lines that set <var> inside a block (an indented line, as in an if chief.host_is ... fi) in a
# settings file, as "<line number>: <text>". Usage: __chief_config_block_lines <var> <file>
function __chief_config_block_lines() {
  grep -nE "^[[:space:]]+(export[[:space:]]+)?${1}=" "$2" 2>/dev/null | sed -E 's/^([0-9]+):[[:space:]]+/\1: /'
}

# chief.config set --shared/--personal: the setting is also set inside a block, which this command
# doesn't change. The block is your own code, after the settings, so it wins on the hosts it
# matches. Usage: __chief_config_block_note <var> <file> <block lines> <layer>
function __chief_config_block_note() {
  local edit="chief.config shared" l
  [[ "$4" == personal ]] && edit="chief.config shared --personal"
  echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} ${1} is also set inside a block in $(__chief_tilde "$2"):"
  while IFS= read -r l; do
    echo -e "  line ${l}"
  done <<<"$3"
  echo "  This command sets the line outside the block. The block runs after it, so on the hosts it"
  echo -e "  matches, the block's value still wins. To change that one, edit the block: ${CHIEF_COLOR_GREEN}${edit}${CHIEF_NO_COLOR}"
  echo
}

# Settings the shared repo's settings files set (shared, and personal in a team repo), one name
# per line; lines inside chief.host_is blocks count too. Local-only settings are left out: the
# shared files can't set those. Used by chief.config update, so an option that's set there
# isn't reported as missing from this host's config.
function __chief_config_layer_vars() {
  local dir user_dir f
  dir="$(__chief_shared_dir)"
  [[ -n "$dir" && -d "$dir" ]] || return 0
  user_dir="$(__chief_user_dir 2>/dev/null)"
  for f in "$dir/.chief_shared-config.sh" ${user_dir:+"$user_dir/config.sh"}; do
    [[ -f "$f" ]] || continue
    sed -nE 's/^[[:space:]]*(export[[:space:]]+)?(CHIEF_CFG_[A-Za-z0-9_]+)=.*/\2/p' "$f"
  done | sort -u | while IFS= read -r f; do
    [[ " ${CHIEF_LOCAL_ONLY_SETTINGS} " == *" ${f} "* ]] || echo "$f"
  done
}

# Return 0 for settings that chief.config set's reload (__chief_load_library) can't apply:
# chief.sh applies them once, at shell start-up (the prompt, ls colors, the banner, hints,
# the update check), and SSH keys load only at start-up or via chief.reload. config-set skips
# the reload for these, since it would only print noise.
# Usage: __chief_config_reload_cant_apply <CHIEF_CFG_VAR>
function __chief_config_reload_cant_apply() {
  case "$1" in
    CHIEF_CFG_PROMPT|CHIEF_CFG_COLORED_PROMPT|CHIEF_CFG_GIT_PROMPT|CHIEF_CFG_SHORT_PATH|CHIEF_CFG_COLORED_LS) return 0 ;;
    CHIEF_CFG_BANNER|CHIEF_CFG_HINTS|CHIEF_CFG_CHECK_UPDATES|CHIEF_CFG_BASH_WARN|CHIEF_CFG_STARTUP_STEPS) return 0 ;;
    CHIEF_CFG_SSH_LOAD_KEYS|CHIEF_CFG_SSH_KEYS_PATH) return 0 ;;
    CHIEF_CFG_SECRETS_LOAD|CHIEF_CFG_SECRETS_LOAD_NONINTERACTIVE) return 0 ;;
    CHIEF_CFG_HISTORY) return 0 ;;
    CHIEF_CFG_TERM_FALLBACK) return 0 ;;
    CHIEF_CFG_BLESH|CHIEF_CFG_BLESH_TAB_STYLE) return 0 ;;
  esac
  return 1
}

# Tell the user when a setting doesn't take effect in the current shell, and what to do.
# Usage: __chief_config_restart_note <CHIEF_CFG_VAR> [<the value just set>]
# The value matters for settings that skip the reload: the shell still has the old one.
function __chief_config_restart_note() {
  local note="" value="${2-${!1:-}}"
  case "$1" in
    CHIEF_CFG_PROMPT|CHIEF_CFG_COLORED_PROMPT|CHIEF_CFG_GIT_PROMPT|CHIEF_CFG_SHORT_PATH|CHIEF_CFG_COLORED_LS)
      note="$1 is applied when a terminal starts, so Chief didn't reload (it can't change this terminal; neither can chief.reload). Open a new terminal to see the change." ;;
    CHIEF_CFG_ALIAS)
      note="The new alias works now, but commands from a previous alias stay in this terminal. Open a new terminal for a clean set." ;;
    CHIEF_CFG_BANNER|CHIEF_CFG_HINTS|CHIEF_CFG_CHECK_UPDATES|CHIEF_CFG_BASH_WARN|CHIEF_CFG_STARTUP_STEPS)
      note="$1 only matters when a terminal starts, so no reload was needed. You'll see the change in the next new terminal." ;;
    CHIEF_CFG_SSH_LOAD_KEYS|CHIEF_CFG_SSH_KEYS_PATH)
      note="$1 is used when a terminal starts and by chief.reload, so no reload was done now. To load keys now, run: chief.ssh_load-keys" ;;
    CHIEF_CFG_SECRETS_LOAD|CHIEF_CFG_SECRETS_LOAD_NONINTERACTIVE)
      note="$1 is used when a terminal starts, so no reload was done now. To load secrets in this terminal, run: chief.secrets load. If ~/.bash_profile also loads them, remove that line." ;;
    CHIEF_CFG_TERM_FALLBACK)
      note="$1 is checked when a terminal starts. Open a new terminal to see the change." ;;
    CHIEF_CFG_HISTORY)
      note="$1 is applied when a terminal starts. Open a new terminal to see the change (to turn it on in this one, run: chief.reload)." ;;
    CHIEF_CFG_BLESH)
      if __chief_true "${value:-false}"; then
        # Install now (when missing), so the next terminal starts without the download.
        if __chief_blesh_file >/dev/null || __chief_blesh_install; then
          note="Type-ahead suggestions (ble.sh) start in the next new terminal. Right arrow or Ctrl+F takes a suggestion, Alt+F one word of it."
        else
          note="ble.sh isn't installed yet. A new terminal tries again, or install it yourself: https://github.com/akinomyoga/ble.sh#installation"
        fi
      else
        note="ble.sh stays loaded in this terminal (ble-detach turns it off here). New terminals won't load it."
      fi ;;
    CHIEF_CFG_BLESH_TAB_STYLE)
      local what="completes; Tab Tab lists the matches, as in bash"
      [[ "${value:-bash}" == menu ]] && what="lists the matches at once (ble.sh's menu)"
      CHIEF_CFG_BLESH_TAB_STYLE="${value:-bash}"
      if __chief_blesh_tab_style_apply; then
        note="Tab now ${what}, in this terminal and new ones."
      else
        note="In new terminals with type-ahead on (chief.config set blesh true), Tab ${what}."
      fi ;;
  esac
  [[ -n "$note" ]] && echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} ${note}"
  return 0
}

# Settings Chief no longer uses, one per line. chief.config update leaves out every setting
# the template doesn't have; shared and personal settings files keep unknown CHIEF_CFG_ lines
# as your own code, so these are named to be dropped there too. None at the moment.
function __chief_get_config_retired() {
  :
}

function __chief_get_config_renames() {
  # Usage: __chief_get_config_renames
  # 
  # Return associative array of old->new config variable names
  # Used for migrating renamed configuration options
  
  # Define config renames (old_name:new_name)
  local -A renames=(
    ["CHIEF_CFG_RSA_KEYS_PATH"]="CHIEF_CFG_SSH_KEYS_PATH"
    ["CHIEF_CFG_AUTOCHECK_UPDATES"]="CHIEF_CFG_CHECK_UPDATES"
    ["CHIEF_CFG_PLUGINS_GIT_AUTOUPDATE"]="CHIEF_CFG_PLUGINS_CHECK_UPDATES"
  )
  
  # Output the mappings
  for old_key in "${!renames[@]}"; do
    echo "${old_key}:${renames[$old_key]}"
  done
}

# Upgrade migrations: breaking changes Chief carries forward after an update (renamed settings,
# renamed or moved files, renamed commands in start-up files). The list is append-only and runs
# in order; its length is the migration level, saved in CHIEF_MIGRATIONS_STATE when a run
# finishes, so a migration added later runs once on every host. Each id has
# __chief_migrate_<id>_check (prints one line per change, returns 0 when there is something to
# do) and __chief_migrate_<id>_apply.
CHIEF_MIGRATIONS=(settings banner secrets tmpbak commands symlinks k8s)
CHIEF_MIGRATIONS_STATE="${HOME}/.config/chief/migrations"
CHIEF_MIGRATIONS_BACKUPS="${HOME}/.config/chief/backups"

# Old command names (v3.1 to v3.3.1) and what replaced them, longest first.
CHIEF_MIGRATIONS_COMMANDS=(
  "chief.secrets_password-status|chief.secrets status"
  "chief.secrets_password-remove|chief.secrets forget"
  "chief.secrets_password-save|chief.secrets save"
  "chief.etc_shared-term_connect|chief.etc_shared-term-connect"
  "chief.etc_shared-term_create|chief.etc_shared-term-create"
  "chief.secrets_file-edit|chief.secrets edit"
  "chief.secrets_file-load|chief.secrets load"
  "chief.config-update|chief.config update"
  "chief.vault_file-edit|chief.secrets edit"
  "chief.vault_file-load|chief.secrets load"
  "chief.shared profile|chief.config profile"
  "chief.shared config|chief.config shared"
  "chief.plugins-update|chief.plugin update"
  "chief.plugins_update|chief.plugin update"
  "chief.config --list|chief.config list"
  "chief.plugins-repo|chief.plugin repo"
  "chief.plugins-root|chief.plugin root"
  "chief.ssh_load_keys|chief.ssh_load-keys"
  "chief.config-set|chief.config set"
  "chief.config_set|chief.config set"
)

# Settings files: this host's config, the shared settings and yours.
function __chief_migrate_settings_files() {
  local dir udir
  [[ -f "${CHIEF_CONFIG:-}" ]] && printf '%s\n' "$CHIEF_CONFIG"
  dir="$(__chief_shared_dir)"
  [[ -n "$dir" && -f "$dir/.chief_shared-config.sh" ]] && printf '%s\n' "$dir/.chief_shared-config.sh"
  udir="$(__chief_user_dir)" && [[ -f "$udir/config.sh" ]] && printf '%s\n' "$udir/config.sh"
  return 0
}

# Start-up files that may call Chief commands by name.
function __chief_migrate_startup_files() {
  local dir udir f
  for f in "$HOME/.bash_profile" "$HOME/.bashrc"; do
    [[ -f "$f" ]] && printf '%s\n' "$f"
  done
  dir="$(__chief_shared_dir)"
  [[ -n "$dir" && -f "$dir/.chief_shared-profile.sh" ]] && printf '%s\n' "$dir/.chief_shared-profile.sh"
  udir="$(__chief_user_dir)" && [[ -f "$udir/profile.sh" ]] && printf '%s\n' "$udir/profile.sh"
  return 0
}

# True when a path is in the shared repo, where git keeps the history (no backup copy) and the
# change is committed at the end of the run.
function __chief_migrate_in_repo() {
  local dir
  dir="$(__chief_shared_dir)"
  [[ -n "$dir" && "$1" == "$dir"/* ]] && git -C "$dir" rev-parse --git-dir >/dev/null 2>&1
}

function __chief_migrate_backup() {
  local name="${1##*/}"
  mkdir -p "$CHIEF_MIGRATIONS_BACKUPS" || return 1
  command cp -p "$1" "${CHIEF_MIGRATIONS_BACKUPS}/${name#.}.$(date +%Y%m%d-%H%M%S)" || return 1
}

# Replace a file's contents in place (a symlinked dotfile stays a symlink).
# Usage: __chief_migrate_write <file> <content>
function __chief_migrate_write() {
  local file="$1"
  if __chief_migrate_in_repo "$file"; then
    __CHIEF_MIG_REPO_PATHS+=("$file")
  else
    __chief_migrate_backup "$file" || return 1
  fi
  printf '%s' "$2" >| "$file"
}

# Per-file migrations share one shape: <plan> <file> sets __CHIEF_MIG_NOTES (one per change)
# and __CHIEF_MIG_OUT (the new contents).
function __chief_migrate_files_check() {
  local plan="$1" files="$2" f n found=1
  while IFS= read -r f; do
    "$plan" "$f"
    for n in "${__CHIEF_MIG_NOTES[@]}"; do
      printf '  %s: %s\n' "$(__chief_tilde "$f")" "$n"
      found=0
    done
  done < <("$files")
  return $found
}

function __chief_migrate_files_apply() {
  local plan="$1" files="$2" f
  while IFS= read -r f; do
    "$plan" "$f"
    (( ${#__CHIEF_MIG_NOTES[@]} )) || continue
    __chief_migrate_write "$f" "$__CHIEF_MIG_OUT" || return 1
    echo -e "  ${CHIEF_COLOR_GREEN}Updated${CHIEF_NO_COLOR} $(__chief_tilde "$f")"
  done < <("$files")
}

# Renamed settings. Only lines that set a value (indented ones inside an if too); a file that
# already sets the new name gets the old line commented out.
function __chief_migrate_settings_plan() {
  local file="$1" line out="" content pair old new nl=$'\n'
  local -a pairs
  __CHIEF_MIG_NOTES=()
  __CHIEF_MIG_OUT=""
  [[ -f "$file" ]] || return 0
  mapfile -t pairs < <(__chief_get_config_renames)
  content="$(<"$file")"
  local indent value
  while IFS= read -r line || [[ -n "$line" ]]; do
    for pair in "${pairs[@]}"; do
      old="${pair%%:*}"; new="${pair#*:}"
      [[ "$line" =~ ^([[:space:]]*)${old}=(.*)$ ]] || continue
      # Save the match before the next =~, which overwrites BASH_REMATCH.
      indent="${BASH_REMATCH[1]}" value="${BASH_REMATCH[2]}"
      if [[ "$content" =~ (^|${nl})[[:space:]]*${new}= ]]; then
        line="${indent}#${old}=${value}"
        __CHIEF_MIG_NOTES+=("${old} commented out (${new} is set in this file)")
      else
        line="${indent}${new}=${value}"
        __CHIEF_MIG_NOTES+=("${old} → ${new}")
      fi
      break
    done
    out+="${line}${nl}"
  done <"$file"
  __CHIEF_MIG_OUT="$out"
}
function __chief_migrate_settings_check() { __chief_migrate_files_check __chief_migrate_settings_plan __chief_migrate_settings_files; }
function __chief_migrate_settings_apply() { __chief_migrate_files_apply __chief_migrate_settings_plan __chief_migrate_settings_files; }

# CHIEF_CFG_BANNER_SHOW_<X>=false lines (dropped by chief.config update) become
# CHIEF_CFG_BANNER_INDICATORS without <x>. Only unindented lines: removing a line inside an if
# could leave an empty branch.
function __chief_migrate_banner_plan() {
  local file="$1" line out="" list="alias plugins tracking secrets" hidden=" " has_ind=false
  local show=false written=false nl=$'\n' x
  __CHIEF_MIG_NOTES=()
  __CHIEF_MIG_OUT=""
  [[ -f "$file" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" =~ ^CHIEF_CFG_BANNER_SHOW_([A-Z]+)=[\"\']?([a-z]*)[\"\']?[[:space:]]*(#.*)?$ ]]; then
      show=true
      [[ "${BASH_REMATCH[2]}" == false ]] && hidden+="$(__chief_lower "${BASH_REMATCH[1]}") "
    elif [[ "$line" =~ ^CHIEF_CFG_BANNER_INDICATORS= ]]; then
      [[ "$line" =~ ^CHIEF_CFG_BANNER_INDICATORS=[\"\']?([a-z ]*)[\"\']?[[:space:]]*(#.*)?$ ]] || return 0
      has_ind=true
      list="${BASH_REMATCH[1]}"
    fi
  done <"$file"
  $show || return 0
  local -a words
  read -r -a words <<<"$list"
  list=""
  for x in "${words[@]}"; do
    [[ "$hidden" == *" $x "* ]] || list+="${list:+ }$x"
  done
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" =~ ^CHIEF_CFG_BANNER_SHOW_ ]]; then
      if ! $has_ind && ! $written; then
        out+="CHIEF_CFG_BANNER_INDICATORS=\"${list}\"${nl}"
        written=true
      fi
      continue
    elif $has_ind && [[ "$line" =~ ^CHIEF_CFG_BANNER_INDICATORS= ]]; then
      line="CHIEF_CFG_BANNER_INDICATORS=\"${list}\""
    fi
    out+="${line}${nl}"
  done <"$file"
  __CHIEF_MIG_NOTES+=("CHIEF_CFG_BANNER_SHOW_* → CHIEF_CFG_BANNER_INDICATORS=\"${list}\"")
  __CHIEF_MIG_OUT="$out"
}
function __chief_migrate_banner_check() { __chief_migrate_files_check __chief_migrate_banner_plan __chief_migrate_settings_files; }
function __chief_migrate_banner_apply() { __chief_migrate_files_apply __chief_migrate_banner_plan __chief_migrate_settings_files; }

# Secrets files under their pre-v3.3 names, when the new name isn't taken. old|new per line.
function __chief_migrate_secrets_pairs() {
  local dir
  [[ -f "$HOME/.chief_user-vault" && ! -e "$HOME/.chief_user-secrets" ]] \
    && printf '%s|%s\n' "$HOME/.chief_user-vault" "$HOME/.chief_user-secrets"
  dir="$(__chief_shared_dir)"
  [[ -n "$dir" && -f "$dir/.chief_shared-vault" && ! -e "$dir/.chief_shared-secrets" ]] \
    && printf '%s|%s\n' "$dir/.chief_shared-vault" "$dir/.chief_shared-secrets"
  return 0
}
function __chief_migrate_secrets_check() {
  local p found=1
  while IFS= read -r p; do
    printf '  %s → %s\n' "$(__chief_tilde "${p%%|*}")" "${p##*/}"
    found=0
  done < <(__chief_migrate_secrets_pairs)
  return $found
}
function __chief_migrate_secrets_apply() {
  local p old new dir
  dir="$(__chief_shared_dir)"
  while IFS= read -r p; do
    old="${p%%|*}"; new="${p#*|}"
    if __chief_migrate_in_repo "$old" && git -C "$dir" ls-files --error-unmatch -- "$old" >/dev/null 2>&1; then
      git -C "$dir" mv -- "$old" "$new" || return 1
      __CHIEF_MIG_REPO_PATHS+=("$old" "$new")
    else
      command mv -- "$old" "$new" || return 1
    fi
    echo -e "  ${CHIEF_COLOR_GREEN}Renamed${CHIEF_NO_COLOR} $(__chief_tilde "$old") → ${new##*/}"
  done < <(__chief_migrate_secrets_pairs)
}

# Copies of Chief files that CHIEF_CFG_ALIAS left in /tmp before v3.3.1.
function __chief_migrate_tmpbak_files() {
  local f
  local -a mine=()
  for f in /tmp/._*.bak; do
    [[ -f "$f" && -O "$f" ]] && mine+=("$f")
  done
  (( ${#mine[@]} )) || return 0
  grep -l -s -m1 'CHIEF_' -- "${mine[@]}"
  return 0
}
function __chief_migrate_tmpbak_check() {
  local n
  n="$(__chief_migrate_tmpbak_files | grep -c .)"
  (( n > 0 )) || return 1
  printf '  /tmp: %s leftover copies of Chief files (._*.bak) to delete\n' "$n"
}
function __chief_migrate_tmpbak_apply() {
  local f n=0
  while IFS= read -r f; do
    rm -f -- "$f" && (( n++ ))
  done < <(__chief_migrate_tmpbak_files)
  echo -e "  ${CHIEF_COLOR_GREEN}Deleted${CHIEF_NO_COLOR} ${n} files from /tmp"
}

# Old command names (and the old secrets file names) in start-up files. Each note shows the
# line and its replacement.
function __chief_migrate_commands_plan() {
  local file="$1" line new_line out="" n=0 pair old new pat nl=$'\n'
  local -a pairs=()
  __CHIEF_MIG_NOTES=()
  __CHIEF_MIG_OUT=""
  [[ -f "$file" ]] || return 0
  for pair in "${CHIEF_MIGRATIONS_COMMANDS[@]}"; do
    new="${pair#*|}"
    declare -F "${new%% *}" >/dev/null && pairs+=("$pair")
  done
  [[ -e "$HOME/.chief_user-vault" && -e "$HOME/.chief_user-secrets" ]] || pairs+=(".chief_user-vault|.chief_user-secrets")
  [[ -e "$(__chief_shared_dir)/.chief_shared-vault" && -e "$(__chief_shared_dir)/.chief_shared-secrets" ]] \
    || pairs+=(".chief_shared-vault|.chief_shared-secrets")
  while IFS= read -r line || [[ -n "$line" ]]; do
    (( n++ ))
    new_line="$line"
    for pair in "${pairs[@]}"; do
      old="${pair%%|*}"; new="${pair#*|}"
      [[ "$new_line" == *"$old"* ]] || continue
      pat="${old//./\\.}"
      while [[ "$new_line" =~ (^|[^A-Za-z0-9_.])(${pat})([^A-Za-z0-9_-]|$) ]]; do
        new_line="${new_line/"${BASH_REMATCH[0]}"/"${BASH_REMATCH[1]}${new}${BASH_REMATCH[3]}"}"
      done
    done
    if [[ "$new_line" != "$line" ]]; then
      __CHIEF_MIG_NOTES+=("line ${n}${nl}      ${line#"${line%%[![:space:]]*}"}${nl}    → ${new_line#"${new_line%%[![:space:]]*}"}")
    fi
    out+="${new_line}${nl}"
  done <"$file"
  __CHIEF_MIG_OUT="$out"
}
function __chief_migrate_commands_check() { __chief_migrate_files_check __chief_migrate_commands_plan __chief_migrate_startup_files; }
function __chief_migrate_commands_apply() { __chief_migrate_files_apply __chief_migrate_commands_plan __chief_migrate_startup_files; }

# Symlinked plugins in the plugins directory (not loaded since v3.3.1) whose target is on this
# host: the target goes on CHIEF_CFG_PLUGINS_EXTRA_PATHS and the symlink is removed. A symlink
# whose target is missing is left alone. Prints link|target per line.
# openshift → k8s in CHIEF_CFG_PLUGINS_DISABLED_CORE / ENABLED lists, and chief.oc_* → chief.k8s_*
# in start-up files. The k8s plugin still defines chief.oc_* wrappers that warn once.
function __chief_migrate_k8s_plan() {
  local file="$1" line out="" n=0 nl=$'\n' new_line
  __CHIEF_MIG_NOTES=()
  __CHIEF_MIG_OUT=""
  [[ -f "$file" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    (( n++ ))
    new_line="$line"
    if [[ "$new_line" =~ ^(.*CHIEF_CFG_PLUGINS_(DISABLED_CORE|ENABLED_CONTRIB|DISABLED_USER)=)(.*) ]]; then
      local pre="${BASH_REMATCH[1]}" rest="${BASH_REMATCH[3]}"
      if [[ "$rest" == *openshift* ]]; then
        rest="${rest//openshift/k8s}"
        new_line="${pre}${rest}"
        __CHIEF_MIG_NOTES+=("line ${n}: openshift → k8s in the plugins list")
      fi
    fi
    if [[ "$new_line" == *chief.oc_* ]]; then
      new_line="${new_line//chief.oc_/chief.k8s_}"
      __CHIEF_MIG_NOTES+=("line ${n}: chief.oc_* → chief.k8s_*")
    fi
    out+="${new_line}${nl}"
  done <"$file"
  __CHIEF_MIG_OUT="$out"
}
function __chief_migrate_k8s_files() {
  __chief_migrate_settings_files
  __chief_migrate_startup_files
}
function __chief_migrate_k8s_check() { __chief_migrate_files_check __chief_migrate_k8s_plan __chief_migrate_k8s_files; }
function __chief_migrate_k8s_apply() { __chief_migrate_files_apply __chief_migrate_k8s_plan __chief_migrate_k8s_files; }

function __chief_migrate_symlinks_pairs() {
  local row name state origin where note file clash link
  while IFS=$'\037' read -r name state origin where note file clash; do
    [[ "$state" == symlink && -n "$note" && -n "$file" ]] || continue
    [[ "$note" == *[[:space:]:]* ]] && continue
    link="$file"
    [[ -L "$link" ]] || link="${file%/*}"
    [[ -L "$link" ]] && printf '%s|%s\n' "$link" "$note"
  done < <(__chief_user_plugin_inventory 2>/dev/null)
  return 0
}
function __chief_migrate_symlinks_check() {
  local p found=1
  while IFS= read -r p; do
    printf '  %s: symlink → chief.plugin link %s\n' "$(__chief_tilde "${p%%|*}")" "$(__chief_tilde "${p#*|}")"
    found=0
  done < <(__chief_migrate_symlinks_pairs)
  return $found
}
function __chief_migrate_symlinks_apply() {
  local p link target entry current="" dir
  local -a pairs
  mapfile -t pairs < <(__chief_migrate_symlinks_pairs)
  (( ${#pairs[@]} )) || return 0
  if [[ ! -f "${CHIEF_CONFIG:-}" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} No host config to add CHIEF_CFG_PLUGINS_EXTRA_PATHS to." >&2
    return 1
  fi
  while IFS= read -r entry; do
    [[ -n "$entry" ]] && current+="${current:+ }$(__chief_plugin_entry_abs "$entry")"
  done < <(__chief_plugin_extra_paths)
  for p in "${pairs[@]}"; do
    target="${p#*|}"
    [[ " ${current} " == *" ${target} "* ]] || current+="${current:+ }${target}"
  done
  __chief_migrate_backup "$CHIEF_CONFIG" || return 1
  __chief_config_write "$CHIEF_CONFIG" CHIEF_CFG_PLUGINS_EXTRA_PATHS "$current" || return 1
  CHIEF_CFG_PLUGINS_EXTRA_PATHS="$current"
  dir="$(__chief_shared_dir)"
  for p in "${pairs[@]}"; do
    link="${p%%|*}"
    if __chief_migrate_in_repo "$link" && git -C "$dir" ls-files --error-unmatch -- "$link" >/dev/null 2>&1; then
      git -C "$dir" rm -q -- "$link" || return 1
      __CHIEF_MIG_REPO_PATHS+=("$link")
    else
      command rm -f -- "$link" || return 1
    fi
    echo -e "  ${CHIEF_COLOR_GREEN}Linked${CHIEF_NO_COLOR} $(__chief_tilde "${p#*|}") and removed the symlink $(__chief_tilde "$link")"
  done
}

function __chief_migrations_mark() {
  mkdir -p "${CHIEF_MIGRATIONS_STATE%/*}" 2>/dev/null \
    && printf 'level=%s\n' "${#CHIEF_MIGRATIONS[@]}" >| "$CHIEF_MIGRATIONS_STATE" 2>/dev/null
  return 0
}

# Commit what the run changed in the shared repo, then ask before pushing.
function __chief_migrations_commit() {
  (( ${#__CHIEF_MIG_REPO_PATHS[@]} )) || return 0
  local dir top
  dir="$(__chief_shared_dir)"
  top="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)" || return 0
  git -C "$top" add -A -- "${__CHIEF_MIG_REPO_PATHS[@]}" 2>/dev/null
  if ! git -C "$top" commit -q -m "Migrate Chief settings and files for Chief ${CHIEF_VERSION}" -- "${__CHIEF_MIG_REPO_PATHS[@]}"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Commit failed in $(__chief_tilde "$top") (see git's message above). The changes are there, not committed." >&2
    return 1
  fi
  echo -e "${CHIEF_COLOR_GREEN}Committed${CHIEF_NO_COLOR} the shared repo changes in $(__chief_tilde "$top")."
  if __chief_confirm "Push the shared repo now so your other hosts get it?"; then
    if git -C "$top" push -q; then
      echo -e "${CHIEF_COLOR_GREEN}Pushed.${CHIEF_NO_COLOR} Other hosts get it with chief.plugin update."
    else
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Push failed (see git's message above). To retry: git -C $(__chief_tilde "$top") push" >&2
      return 1
    fi
  else
    echo -e "${CHIEF_COLOR_BLUE}Not pushed.${CHIEF_NO_COLOR} To share it: ${CHIEF_COLOR_CYAN}git -C $(__chief_tilde "$top") push${CHIEF_NO_COLOR}"
  fi
}

# Usage: __chief_migrations_run [--dry-run] [--yes] [--quiet] [--startup]
# --quiet says nothing when there is nothing to do. --startup is --quiet, and a shell without a
# terminal only prints a reminder.
function __chief_migrations_run() {
  local dry=false yes=false quiet=false startup=false id out list="" rc=0
  local -a pending=()
  while (( $# )); do
    case $1 in
      --dry-run) dry=true ;;
      --yes) yes=true ;;
      --quiet) quiet=true ;;
      --startup) startup=true; quiet=true ;;
    esac
    shift
  done
  for id in "${CHIEF_MIGRATIONS[@]}"; do
    if out="$(__chief_migrate_${id}_check 2>/dev/null)"; then
      pending+=("$id")
      list+="${out}"$'\n'
    fi
  done
  if (( ${#pending[@]} == 0 )); then
    $dry || __chief_migrations_mark
    $quiet || echo -e "${CHIEF_COLOR_GREEN}Nothing to migrate.${CHIEF_NO_COLOR} Your settings and files already use this version's names."
    return 0
  fi
  if $startup && ! $yes && { [[ $- != *i* ]] || ! { : </dev/tty; } 2>/dev/null; }; then
    echo -e "${CHIEF_COLOR_YELLOW}Chief:${CHIEF_NO_COLOR} settings or files from an older version need updating. Run chief.config migrate in a terminal." >&2
    return 0
  fi
  echo -e "${CHIEF_COLOR_YELLOW}Chief renamed some settings, files or commands that your setup still uses.${CHIEF_NO_COLOR} Migrating changes:"
  printf '%s' "$list"
  if $dry; then
    echo -e "${CHIEF_COLOR_BLUE}Dry run: nothing changed.${CHIEF_NO_COLOR}"
    return 0
  fi
  echo -e "Files outside the shared repo are copied to $(__chief_tilde "$CHIEF_MIGRATIONS_BACKUPS") first."
  if ! $yes && ! __chief_confirm "Apply these changes now?"; then
    echo -e "${CHIEF_COLOR_BLUE}Nothing changed.${CHIEF_NO_COLOR} Run ${CHIEF_COLOR_GREEN}chief.config migrate${CHIEF_NO_COLOR} when you're ready."
    return 0
  fi
  __CHIEF_MIG_REPO_PATHS=()
  for id in "${pending[@]}"; do
    if ! __chief_migrate_${id}_apply; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} The ${id} migration stopped part way (see above). Run chief.config migrate again after fixing it." >&2
      rc=1
    fi
  done
  __chief_migrations_commit || rc=1
  unset __CHIEF_MIG_REPO_PATHS __CHIEF_MIG_NOTES __CHIEF_MIG_OUT
  (( rc == 0 )) && __chief_migrations_mark
  chief.reload
  return $rc
}

# Start-up: one read of the level file; the checks run only when Chief has migrations this host
# hasn't run (a git pull or reinstall instead of chief.update, or a first start).
function __chief_migrations_startup() {
  (( BASH_VERSINFO[0] >= 4 )) || return 0
  local level=""
  [[ -r "$CHIEF_MIGRATIONS_STATE" ]] && read -r level <"$CHIEF_MIGRATIONS_STATE"
  level="${level#level=}"
  [[ "$level" =~ ^[0-9]+$ ]] && (( level >= ${#CHIEF_MIGRATIONS[@]} )) && return 0
  __chief_migrations_run --startup
}

function __chief_config_migrate_cmd() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.config migrate [--dry-run] [--yes]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Carry your setup forward after an update that renamed settings, files or commands. Chief checks this host's config, the shared settings and yours, the secrets files, the plugins directory and your start-up files (~/.bash_profile, ~/.bashrc, and the shared and personal profiles), lists every change (each start-up line with its replacement), and asks once.
Files outside the shared repo are copied to ~/.config/chief/backups first. Changes in the shared repo are committed there, and Chief asks before pushing.
Chief runs this after chief.update, and at the first start-up after Chief was updated another way (git pull, a reinstall). A shell without a terminal only prints a reminder.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --dry-run   List the changes and stop
  --yes       Don't ask before changing files (a push still asks)
  -?, --help  Show this help

${CHIEF_COLOR_GREEN}Migrations:${CHIEF_NO_COLOR}
  settings    Renamed settings, for example CHIEF_CFG_AUTOCHECK_UPDATES → CHIEF_CFG_CHECK_UPDATES
  banner      CHIEF_CFG_BANNER_SHOW_* lines → CHIEF_CFG_BANNER_INDICATORS
  secrets     ~/.chief_user-vault and .chief_shared-vault → the -secrets names
  tmpbak      Leftover copies of Chief files in /tmp (._*.bak) from before v3.3.1
  commands    Renamed commands in start-up files, for example chief.secrets_file-load → chief.secrets load
  symlinks    Symlinked plugins in the plugins directory → CHIEF_CFG_PLUGINS_EXTRA_PATHS
  k8s         openshift → k8s in plugin lists; chief.oc_* → chief.k8s_* in start-up files

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.config migrate --dry-run
  chief.config migrate"
  local -a args=()
  while (( $# )); do
    case $1 in
      -\?|--help) __chief_help_print "${USAGE}"; return 0 ;;
      --dry-run|--yes) args+=("$1") ;;
      *) echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $1 (see chief.config migrate -?)" >&2; return 1 ;;
    esac
    shift
  done
  if (( BASH_VERSINFO[0] < 4 )); then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} chief.config migrate needs Bash 4 or newer." >&2
    return 1
  fi
  __chief_migrations_run "${args[@]}"
}

function __chief_parse_config_template() {
  # Usage: __chief_parse_config_template <template_file>
  # 
  # Parse template config file and extract all configuration options with their comments
  # Returns format: VARIABLE_NAME|default_value|is_commented|comment_block
  
  local template_file="$1"
  local current_comments=""
  
  if [[ ! -f "$template_file" ]]; then
    echo "Error: Template file not found: $template_file" >&2
    return 1
  fi

  # Variables the template defines for real (an uncommented line). A commented line for one of
  # these is an example (e.g. "#   CHIEF_CFG_PLUGINS_GIT_PATH="tools/bash""), not an option:
  # it stays part of the comment text. Treating examples as options made chief.config update
  # write the user's value once per example, duplicating the setting on every run.
  local -A active_vars=() seen_vars=()
  while IFS= read -r line; do
    if [[ "$line" =~ ^[[:space:]]*CHIEF_CFG_([A-Z_]+)= ]]; then
      active_vars["CHIEF_CFG_${BASH_REMATCH[1]}"]=1
    fi
  done < "$template_file"
  
  while IFS= read -r line; do
    # Skip empty lines but preserve section breaks
    if [[ -z "$line" ]]; then
      if [[ -n "$current_comments" ]]; then
        current_comments="${current_comments}\n"
      fi
      continue
    fi
    
    # A commented example of a variable the template also defines for real: keep it as comment text.
    if [[ "$line" =~ ^[[:space:]]*#[[:space:]]*(CHIEF_CFG_[A-Z_]+)= ]] && [[ -n "${active_vars[${BASH_REMATCH[1]}]:-}" ]]; then
      if [[ -n "$current_comments" ]]; then
        current_comments="${current_comments}\n${line}"
      else
        current_comments="$line"
      fi
      continue
    fi

    # Collect comments and section headers
    if [[ "$line" =~ ^[[:space:]]*# ]] && [[ ! "$line" =~ ^[[:space:]]*#[[:space:]]*CHIEF_CFG_ ]]; then
      if [[ -n "$current_comments" ]]; then
        current_comments="${current_comments}\n${line}"
      else
        current_comments="$line"
      fi
      continue
    fi
    
    # Parse configuration variables (both commented and uncommented)
    if [[ "$line" =~ ^[[:space:]]*#?[[:space:]]*CHIEF_CFG_([A-Z_]+)=(.*)$ ]]; then
      local var_name="CHIEF_CFG_${BASH_REMATCH[1]}"
      local var_value="${BASH_REMATCH[2]}"
      local is_commented="active"
      # Each option once: a variable defined twice in the template counts once.
      if [[ -n "${seen_vars[$var_name]:-}" ]]; then
        current_comments=""
        continue
      fi
      seen_vars["$var_name"]=1
      
      # Check if the variable line is commented out
      if [[ "$line" =~ ^[[:space:]]*#[[:space:]]*CHIEF_CFG_ ]]; then
        is_commented="commented"
      fi
      
      # Output: variable|value|is_commented|comments
      echo "${var_name}|${var_value}|${is_commented}|${current_comments}"
      current_comments=""
    else
      # Reset comments if we hit a non-config line
      current_comments=""
    fi
  done < "$template_file"
}

function __chief_parse_user_config() {
  # Usage: __chief_parse_user_config <user_config_file>
  # 
  # Parse user config file and extract current values
  # Returns format: VARIABLE_NAME|current_value|is_commented
  
  local user_config="$1"
  
  if [[ ! -f "$user_config" ]]; then
    echo "Error: User config file not found: $user_config" >&2
    return 1
  fi
  
  while IFS= read -r line; do
    if [[ "$line" =~ ^[[:space:]]*#[[:space:]]*CHIEF_CFG_([A-Z_]+)=(.*)$ ]]; then
      # Commented config option
      local var_name="CHIEF_CFG_${BASH_REMATCH[1]}"
      local var_value="${BASH_REMATCH[2]}"
      echo "${var_name}|${var_value}|commented"
    elif [[ "$line" =~ ^[[:space:]]*CHIEF_CFG_([A-Z_]+)=(.*)$ ]]; then
      # Active config option
      local var_name="CHIEF_CFG_${BASH_REMATCH[1]}"
      local var_value="${BASH_REMATCH[2]}"
      echo "${var_name}|${var_value}|active"
    fi
  done < "$user_config"
}

CHIEF_CONFIG_OWN_LINES_HEADER="# Your own lines, kept from your previous config by chief.config update"

function __chief_config_chunks() {
  # Usage: __chief_config_chunks <config_file>
  #
  # Developer usage: Splits a config into whole shell statements ("chunks") so chief.config update
  # never cuts an if/fi, a function, a here-doc or a multi-line quoted value in half. Prints one
  # record per chunk, NUL-terminated: <type> US <var> US <first line> US <text> (US is \x1f).
  #   blank     an empty line
  #   comment   a comment line
  #   csetting  a commented setting line (#CHIEF_CFG_X=...), <var> is CHIEF_CFG_X
  #   setting   a one-line CHIEF_CFG_X=... assignment, <var> is CHIEF_CFG_X
  #   code      anything else, verbatim (may hold CHIEF_CFG_ assignments, e.g. inside an if)
  # A statement is complete when "bash -n" accepts it with no warning. Bash 4+.
  local file="$1" line buf="" first=0 n=0 trimmed us=$'\x1f' errs
  local safe_value='("[^"\\$`]*"|'"'"'[^'"'"']*'"'"'|[A-Za-z0-9_./:,@%+=~-]*)'
  while IFS= read -r line || [[ -n "$line" ]]; do
    n=$((n + 1))
    if [[ -z "$buf" ]]; then
      trimmed="${line#"${line%%[![:space:]]*}"}"
      if [[ -z "$trimmed" ]]; then
        printf '%s\0' "blank${us}${us}${n}${us}${line}"
        continue
      fi
      if [[ "$trimmed" == '#'* ]]; then
        if [[ "$trimmed" =~ ^#[[:space:]]*(CHIEF_CFG_[A-Z0-9_]+)= ]]; then
          printf '%s\0' "csetting${us}${BASH_REMATCH[1]}${us}${n}${us}${line}"
        else
          printf '%s\0' "comment${us}${us}${n}${us}${line}"
        fi
        continue
      fi
      # Fast path: a one-line setting with a plain or simply quoted value.
      if [[ "$trimmed" =~ ^(CHIEF_CFG_[A-Z0-9_]+)=${safe_value}[[:space:]]*(#.*)?$ ]]; then
        printf '%s\0' "setting${us}${BASH_REMATCH[1]}${us}${n}${us}${line}"
        continue
      fi
      first=$n
      buf="$line"
    else
      buf+=$'\n'"$line"
    fi
    # A line ending in a backslash continues on the next line.
    [[ "$buf" == *'\' ]] && continue
    errs="$("${BASH:-bash}" -n 2>&1 <<< "$buf")" || continue
    [[ -n "$errs" ]] && continue
    if [[ "$buf" != *$'\n'* && "$buf" =~ ^[[:space:]]*(CHIEF_CFG_[A-Z0-9_]+)= ]]; then
      printf '%s\0' "setting${us}${BASH_REMATCH[1]}${us}${first}${us}${buf}"
    else
      printf '%s\0' "code${us}${us}${first}${us}${buf}"
    fi
    buf=""
  done < "$file"
  # Never complete (the file itself has a syntax error): keep the rest as it is.
  [[ -n "$buf" ]] && printf '%s\0' "code${us}${us}${first}${us}${buf}"
  return 0
}

function __chief_config_known_lines() {
  # Usage: __chief_config_known_lines <template_file>
  #
  # Developer usage: Prints the comment lines and old CHIEF_ setting lines Chief itself has
  # written into configs, trimmed: the current template, and every earlier version of it in
  # Chief's git history (when Chief is a git checkout; a --local install has only the current
  # template, see chief.config update for how it copes). chief.config update drops these
  # instead of keeping them as your own lines.
  local template_file="$1"
  { cat "$template_file"
    if [[ -d "${CHIEF_PATH}/.git" ]]; then
      git -C "${CHIEF_PATH}" log --format= -p --follow -- templates/chief_config_template.sh 2>/dev/null \
        | grep -vE '^(\+\+\+|---) ' | sed -n 's/^[-+ ]//p'
    fi
  } | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' | grep -E '^(#|CHIEF_[A-Z0-9_]+=)'
}

function __chief_config_update_cmd() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.config update [OPTIONS]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Update your Chief configuration file with new options from the latest template.
This reconciles your existing config with new features while preserving your customizations.

${CHIEF_COLOR_GREEN}What This Does:${CHIEF_NO_COLOR}
- Creates a timestamped backup only when changes are made (if backup enabled)
- Adds any new configuration options from the template
- Preserves your values for settings the template still has
- Leaves out CHIEF_CFG_ settings the template no longer has (and lists them)
- Keeps your own lines (exports, if-blocks, comments) before the setting they came before;
  a block that sets Chief settings is kept as it is, at the end
- Handles renamed configuration options automatically
- Maintains all comments and documentation from template
- Writes settings in the template's order
- Reloads Chief with the updated configuration

Shared settings (.chief_shared-config.sh) are not rewritten here. Those live in the plugins
repo: update them with chief.config shared (that keeps template order and can commit/push),
or pull them with chief.plugin update. Rewriting them on every host's config update made
Chief ask to commit a file that host had only just pulled.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --dry-run         Show what would be changed without making changes
  --check           Say nothing; exit 1 when the config differs from the template, 0 when it matches
  --no-backup       Skip creating backup (not recommended)
  --force           Update even if no changes detected
  -?, --help        Show this help message

${CHIEF_COLOR_MAGENTA}Safety Features:${CHIEF_NO_COLOR}
- Creates backup only when changes are made (respects CHIEF_CFG_CONFIG_UPDATE_BACKUP)
- Preserves your existing values and customizations
- Shows exactly what changes will be made
- Validates config syntax before applying changes

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.config update                     # Update config with backup and reload
  chief.config update --dry-run           # Preview changes without applying
  chief.config update --force             # Force update even if up-to-date
"

  # Parse arguments
  local dry_run=false
  local check_only=false
  local no_backup=false  
  local force_update=false
  
  while [[ $# -gt 0 ]]; do
    case $1 in
      --dry-run)
        dry_run=true
        shift
        ;;
      --check)
        check_only=true
        shift
        ;;
      --no-backup)
        no_backup=true
        shift
        ;;
      --force)
        force_update=true
        shift
        ;;
      -\?|--help)
        __chief_help_print "${USAGE}"
        return 0
        ;;
      *)
        echo -e "${CHIEF_COLOR_RED}Error: Unknown option: $1${CHIEF_NO_COLOR}"
        __chief_help_print "${USAGE}"
        return 1
        ;;
    esac
  done

  # The merge below needs associative arrays: under Bash 3.2 they fail and the rewrite would drop
  # almost every setting from the config.
  __chief_require_bash4 "chief.config update" || return 1

  # Validate required files exist
  if [[ ! -f "$CHIEF_CONFIG" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error: User config file not found: $CHIEF_CONFIG${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_YELLOW}Run 'chief.config' to create your configuration file first.${CHIEF_NO_COLOR}"
    return 1
  fi
  
  local template_file="${CHIEF_PATH}/templates/chief_config_template.sh"
  if [[ ! -f "$template_file" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error: Config template not found: $template_file${CHIEF_NO_COLOR}"
    return 1
  fi

  if ! $check_only; then
    echo -e "${CHIEF_COLOR_CYAN}Chief Configuration Update${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_CYAN}=========================${CHIEF_NO_COLOR}"
    echo
    echo -e "${CHIEF_COLOR_BLUE}Current config:${CHIEF_NO_COLOR} $CHIEF_CONFIG"
    echo -e "${CHIEF_COLOR_BLUE}Template:${CHIEF_NO_COLOR} $template_file"
    echo
    echo -e "${CHIEF_COLOR_BLUE}Analyzing configuration files...${CHIEF_NO_COLOR}"
  fi
  
  local template_options user_options
  template_options=$(__chief_parse_config_template "$template_file") || {
    echo -e "${CHIEF_COLOR_RED}Error: Failed to parse template config${CHIEF_NO_COLOR}"
    return 1
  }
  
  # A config with a shell syntax error can't be split into whole statements safely: say where,
  # and change nothing.
  local syntax_errs
  if ! syntax_errs="$("${BASH:-bash}" -n "$CHIEF_CONFIG" 2>&1)"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${CHIEF_CONFIG} has a shell syntax error, so it was not changed:" >&2
    printf '%s\n' "$syntax_errs" | sed 's/^/  /' >&2
    echo -e "Fix it (${CHIEF_COLOR_GREEN}chief.config${CHIEF_NO_COLOR}), then run chief.config update again." >&2
    return 1
  fi

  # The config as whole statements (see __chief_config_chunks), in file order.
  local -a ck_type=() ck_var=() ck_line=() ck_text=()
  local c_type c_var c_line c_text
  while IFS=$'\x1f' read -r -d '' c_type c_var c_line c_text; do
    ck_type+=("$c_type"); ck_var+=("$c_var"); ck_line+=("$c_line"); ck_text+=("$c_text")
  done < <(__chief_config_chunks "$CHIEF_CONFIG")

  # Build associative arrays for easier lookup
  declare -A template_vars template_status user_vars user_status renames
  
  # Load rename mappings
  local rename_line
  while IFS= read -r rename_line; do
    if [[ "$rename_line" =~ ^([^:]+):([^:]+)$ ]]; then
      renames["${BASH_REMATCH[1]}"]="${BASH_REMATCH[2]}"
    fi
  done < <(__chief_get_config_renames)
  
  # Load template variables, in the template's order. The rewrite follows this list.
  local -a template_order=()
  while IFS='|' read -r var_name var_value is_commented comments; do
    template_vars["$var_name"]="$var_value"
    template_status["$var_name"]="$is_commented"
    template_order+=("$var_name")
  done <<< "$template_options"
  
  # Load user variables: one-line settings (active or commented), and a multi-line value
  # (CHIEF_CFG_X="a<newline>b"), which is written back as it was. A setting inside a block of
  # your own (an if, a function) is not read here: the block is kept as it is (below).
  declare -A user_text=() user_line=() block_vars=() block_line=()
  local ci cj m_rest
  for ci in "${!ck_type[@]}"; do
    case "${ck_type[ci]}" in
      setting|csetting)
        if [[ "${ck_text[ci]}" =~ ^[[:space:]]*#?[[:space:]]*CHIEF_CFG_[A-Z0-9_]+=(.*)$ ]]; then
          user_vars["${ck_var[ci]}"]="${BASH_REMATCH[1]}"
          if [[ ${ck_type[ci]} == setting ]]; then
            user_status["${ck_var[ci]}"]="active"
            user_line["${ck_var[ci]}"]="${ck_line[ci]}"
          else
            user_status["${ck_var[ci]}"]="commented"
          fi
          unset "user_text[${ck_var[ci]}]"
        fi
        ;;
      code)
        if [[ "${ck_text[ci]}" =~ ^(CHIEF_CFG_[A-Z0-9_]+)= ]]; then
          ck_type[ci]="msetting"
          ck_var[ci]="${BASH_REMATCH[1]}"
          user_vars["${ck_var[ci]}"]="${ck_text[ci]#*=}"
          user_status["${ck_var[ci]}"]="active"
          user_text["${ck_var[ci]}"]="${ck_text[ci]}"
          user_line["${ck_var[ci]}"]="${ck_line[ci]}"
        else
          m_rest="${ck_text[ci]}"
          while [[ "$m_rest" =~ (CHIEF_CFG_[A-Z0-9_]+)= ]]; do
            block_vars["${BASH_REMATCH[1]}"]=1
            block_line["${BASH_REMATCH[1]}"]="${ck_line[ci]}"
            m_rest="${m_rest#*"${BASH_REMATCH[0]}"}"
          done
        fi
        ;;
    esac
  done

  # Your own lines: every statement that isn't a Chief setting or text Chief wrote (template
  # comments, now or in an earlier version, and config-update's own notes). Each one is kept
  # just before the setting that followed it in your file, so a line a setting depends on
  # (MY_ROOT=... used by CHIEF_CFG_PLUGINS_PATH) still comes first. A block that sets Chief
  # settings (if ...; then CHIEF_CFG_X=...; fi) is kept as it is, at the end, where it wins as
  # it did before. Without Chief's git history (a --local install) older template comments
  # can't be recognised by their text, so a comment that only leads up to a setting (comments
  # and blank lines, then the setting) is taken as that setting's documentation and dropped.
  declare -A known=()
  local kline trimmed anchor av
  while IFS= read -r kline; do
    [[ -n "$kline" ]] && known["$kline"]=1
  done < <(__chief_config_known_lines "$template_file")
  local have_history=false
  [[ -d "${CHIEF_PATH}/.git" ]] && have_history=true
  local -a own_idx=() own_anchor=() old_chief_vars=()
  local ck_count=${#ck_type[@]}
  for ((ci = 0; ci < ck_count; ci++)); do
    trimmed="${ck_text[ci]#"${ck_text[ci]%%[![:space:]]*}"}"
    trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"
    # A one-line CHIEF_ variable (set or commented) that Chief's code no longer uses at all is a
    # setting from an old template (CHIEF_RSA_KEYS_PATH, CHIEF_CORE_PLUGINS): left out and
    # listed. One Chief still reads (CHIEF_HOST) is yours and is kept.
    if [[ ${ck_type[ci]} == comment || ${ck_type[ci]} == code ]] && [[ "$trimmed" != *$'\n'* ]] \
      && [[ "$trimmed" =~ ^#?[[:space:]]*(CHIEF_[A-Z0-9_]+)= ]] \
      && ! grep -rhw -- "${BASH_REMATCH[1]}" "${CHIEF_PATH}/chief.sh" "${CHIEF_PATH}/libs" 2>/dev/null \
        | grep -qv '^[[:space:]]*#'; then
      [[ ${ck_type[ci]} == code ]] && old_chief_vars+=("${BASH_REMATCH[1]}")
      continue
    fi
    case "${ck_type[ci]}" in
      comment)
        [[ "$trimmed" == '#!'* || "$trimmed" == "$CHIEF_CONFIG_OWN_LINES_HEADER" ]] && continue
        [[ "$trimmed" == "# Renamed from "* || "$trimmed" == "# Set on upgrade:"* \
          || "$trimmed" == "# Set in the shared settings (chief.config shared)"* \
          || "$trimmed" == "# Also set in your own lines"* ]] && continue
        [[ -n "${known[$trimmed]:-}" ]] && continue
        if ! $have_history; then
          # Skip comments and blank lines, but stop at a commented old setting (#CHIEF_X=).
          for ((cj = ci + 1; cj < ck_count; cj++)); do
            [[ ${ck_type[cj]} == comment && ! "${ck_text[cj]}" =~ ^[[:space:]]*#[[:space:]]*CHIEF_[A-Z0-9_]+= ]] \
              || [[ ${ck_type[cj]} == blank ]] || break
          done
          if ((cj < ck_count)) && { [[ ${ck_type[cj]} == setting || ${ck_type[cj]} == csetting || ${ck_type[cj]} == msetting ]] \
            || [[ "${ck_text[cj]}" != *$'\n'* && "${ck_text[cj]}" =~ ^[[:space:]]*#?[[:space:]]*CHIEF_[A-Z0-9_]+= ]]; }; then
            continue
          fi
        fi
        ;;
      code)
        [[ "$trimmed" != *$'\n'* && -n "${known[$trimmed]:-}" ]] && continue
        ;;
      *) continue ;;
    esac
    anchor=""
    if ! [[ ${ck_type[ci]} == code && "${ck_text[ci]}" =~ CHIEF_CFG_[A-Z0-9_]+= ]]; then
      for ((cj = ci + 1; cj < ck_count; cj++)); do
        case "${ck_type[cj]}" in
          setting|csetting|msetting)
            av="${ck_var[cj]}"
            [[ -n "${renames[$av]:-}" ]] && av="${renames[$av]}"
            if [[ -n "${template_vars[$av]+x}" ]]; then
              anchor="$av"
              break
            fi
            ;;
        esac
      done
    fi
    own_idx+=("$ci")
    own_anchor+=("$anchor")
  done

  # Options the shared settings set (chief.config shared) aren't missing here: those win over
  # this file anyway. They're reported, not added.
  declare -A layer_vars=()
  local layer_var
  while IFS= read -r layer_var; do
    [[ -n "$layer_var" ]] && layer_vars["$layer_var"]=1
  done < <(__chief_config_layer_vars)

  # Find changes needed
  local changes_needed=false
  local renamed_here=false
  local -a new_options=()
  local -a renamed_options=()
  local -a layer_options=()
  
  # Check for new options in template
  for template_var in "${!template_vars[@]}"; do
    if [[ -z "${user_vars[$template_var]:-}" ]]; then
      # Set in a block of your own, which is kept: not missing.
      [[ -n "${block_vars[$template_var]:-}" ]] && continue
      if [[ -n "${layer_vars[$template_var]:-}" ]]; then
        layer_options+=("$template_var")
        continue
      fi
      # The rename list supplies this value. Don't also call it new.
      renamed_here=false
      for old_var in "${!renames[@]}"; do
        if [[ "${renames[$old_var]}" == "$template_var" && -n "${user_vars[$old_var]:-}" ]]; then
          renamed_here=true
          break
        fi
      done
      $renamed_here && continue
      new_options+=("$template_var")
      changes_needed=true
    fi
  done
  
  # Check for renamed options
  for old_var in "${!renames[@]}"; do
    local new_var="${renames[$old_var]}"
    if [[ -n "${user_vars[$old_var]:-}" && -z "${user_vars[$new_var]:-}" ]]; then
      renamed_options+=("$old_var -> $new_var")
      changes_needed=true
    fi
  done

  # The template is the list of settings to keep. A CHIEF_CFG_ name it no longer
  # has is left out. A rename source is handled above, so it is not listed here.
  local -a retired_options=()
  local user_var is_rename
  for user_var in "${!user_vars[@]}"; do
    [[ -n "${template_vars[$user_var]:-}" ]] && continue
    is_rename=false
    for old_var in "${!renames[@]}"; do
      if [[ "$old_var" == "$user_var" ]]; then
        is_rename=true
        break
      fi
    done
    $is_rename && continue
    retired_options+=("$user_var")
    changes_needed=true
  done
  # Old CHIEF_ settings Chief no longer reads (see above).
  if [[ ${#old_chief_vars[@]} -gt 0 ]]; then
    retired_options+=("${old_chief_vars[@]}")
    changes_needed=true
  fi

  # chief.update probes with --check: no listing, no rewrite, no migrate prompt.
  if $check_only; then
    $changes_needed && return 1
    return 0
  fi

  # Display what will be changed
  if [[ ${#new_options[@]} -gt 0 ]]; then
    echo -e "\n${CHIEF_COLOR_GREEN}New options to be added:${CHIEF_NO_COLOR}"
    local ordered name
    for ordered in "${template_order[@]}"; do
      for name in "${new_options[@]}"; do
        [[ "$name" == "$ordered" ]] && printf '  • %s\n' "$name"
      done
    done
  fi
  
  if [[ ${#renamed_options[@]} -gt 0 ]]; then
    echo -e "\n${CHIEF_COLOR_YELLOW}Options to be renamed:${CHIEF_NO_COLOR}"
    printf '  • %s\n' "${renamed_options[@]}"
  fi

  if [[ ${#retired_options[@]} -gt 0 ]]; then
    echo -e "\n${CHIEF_COLOR_YELLOW}No longer in the template, so left out:${CHIEF_NO_COLOR}"
    printf '  • %s\n' $(printf '%s\n' "${retired_options[@]}" | sort)
  fi

  if ! $changes_needed && ! $force_update; then
    echo -e "\n${CHIEF_COLOR_GREEN}✓ Your configuration is already up-to-date!${CHIEF_NO_COLOR}"
    # Renamed files or commands from an older Chief may still need migrating.
    __chief_migrations_run --quiet
    return 0
  fi

  # Only while something else is changing. An up-to-date host whose copy of a
  # shared setting is empty would otherwise list that setting on every run.
  if [[ ${#layer_options[@]} -gt 0 ]]; then
    echo -e "\n${CHIEF_COLOR_BLUE}Set in the shared settings (chief.config shared), so not needed here:${CHIEF_NO_COLOR}"
    printf '  • %s\n' $(printf '%s\n' "${layer_options[@]}" | sort)
  fi

  # Your own lines (see above), listed with where they go.
  local k own_where prev_where="" own_in_place=0 own_at_end=0
  if [[ ${#own_idx[@]} -gt 0 ]]; then
    echo -e "\n${CHIEF_COLOR_BLUE}Your own lines, kept:${CHIEF_NO_COLOR}"
    for k in "${!own_idx[@]}"; do
      if [[ -n "${own_anchor[k]}" ]]; then
        own_where="before ${own_anchor[k]}"
        own_in_place=$((own_in_place + 1))
      else
        own_where="at the end of the file"
        own_at_end=$((own_at_end + 1))
      fi
      if [[ "$own_where" != "$prev_where" ]]; then
        echo "  From line ${ck_line[${own_idx[k]}]}, ${own_where}:"
        prev_where="$own_where"
      fi
      printf '%s\n' "${ck_text[${own_idx[k]}]}" | sed 's/^/    /'
    done
  fi
  # A block now at the end wins over a setting your old file set again after it.
  local bvar
  for bvar in "${!block_vars[@]}"; do
    if [[ -n "${user_line[$bvar]:-}" ]] && ((user_line[$bvar] > block_line[$bvar])); then
      echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} line ${user_line[$bvar]} set ${bvar} after your block at line ${block_line[$bvar]}. The block now comes last, so its value wins."
    fi
  done

  if $dry_run; then
    echo -e "\n${CHIEF_COLOR_CYAN}Dry run completed. Use without --dry-run to apply changes.${CHIEF_NO_COLOR}"
    return 0
  fi

  # Create backup only if changes are needed and backup is enabled
  local backup_file=""
  local backup_enabled="${CHIEF_CFG_CONFIG_UPDATE_BACKUP:-true}"
  if ! $no_backup && [[ "$backup_enabled" == "true" ]]; then
    backup_file="${CHIEF_CONFIG}.backup.$(date +%Y%m%d_%H%M%S)"
    echo -e "${CHIEF_COLOR_YELLOW}Creating backup: ${backup_file}${CHIEF_NO_COLOR}"
    cp "$CHIEF_CONFIG" "$backup_file" || {
      echo -e "${CHIEF_COLOR_RED}Error: Failed to create backup${CHIEF_NO_COLOR}"
      return 1
    }
  elif [[ "$backup_enabled" != "true" ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Backup skipped (CHIEF_CFG_CONFIG_UPDATE_BACKUP=false)${CHIEF_NO_COLOR}"
  fi

  if ! $force_update; then
    echo
    __chief_yn_prompt "Apply these changes to your configuration?"
    read -r REPLY
    if [[ ! $REPLY =~ ^[Yy]([Ee][Ss])?$ ]]; then
      echo -e "${CHIEF_COLOR_YELLOW}Configuration update cancelled.${CHIEF_NO_COLOR}"
      return 0
    fi
  fi

  # Create updated config
  local temp_config="${CHIEF_CONFIG}.tmp.$$"
  
  echo -e "\n${CHIEF_COLOR_BLUE}Updating configuration...${CHIEF_NO_COLOR}"
  
  # Start with template structure and inject user values
  {
    while IFS='|' read -r var_name var_value template_is_commented comments; do
      # Print comments
      if [[ -n "$comments" ]]; then
        echo -e "$comments"
      fi

      # Your own lines that came before this setting in your file, as they were.
      local k own_prev=-2 own_ci
      for k in "${!own_idx[@]}"; do
        [[ "${own_anchor[k]}" == "$var_name" ]] || continue
        own_ci="${own_idx[k]}"
        ((own_prev >= 0 && own_ci > 0)) && [[ ${ck_type[own_ci - 1]} == blank ]] && echo
        printf '%s\n' "${ck_text[own_ci]}"
        own_prev="$own_ci"
      done
      
      # Handle renamed variables
      local user_value=""
      local old_var_for_status=""
      
      # Check if this is a renamed variable (new name)
      for old_var in "${!renames[@]}"; do
        if [[ "${renames[$old_var]}" == "$var_name" && -n "${user_vars[$old_var]:-}" ]]; then
          user_value="${user_vars[$old_var]}"
          old_var_for_status="$old_var"
          echo "# Renamed from $old_var"
          break
        fi
      done
      
      # Use existing user value if available
      if [[ -z "$user_value" && -n "${user_vars[$var_name]:-}" ]]; then
        user_value="${user_vars[$var_name]}"
      fi
      
      # Upgrade: before CHIEF_CFG_SSH_LOAD_KEYS existed, setting CHIEF_CFG_SSH_KEYS_PATH meant
      # "auto-load keys". Keep that behavior instead of the template's default (false).
      if [[ -z "$user_value" && "$var_name" == "CHIEF_CFG_SSH_LOAD_KEYS" && -n "${user_vars[CHIEF_CFG_SSH_KEYS_PATH]:-}" ]]; then
        user_value="true"
        echo "# Set on upgrade: this config already auto-loaded keys from CHIEF_CFG_SSH_KEYS_PATH"
      fi

      # Not in this file but set in the shared settings: keep the template's line, commented,
      # and say where it comes from.
      local from_layer=false
      if [[ -z "$user_value" && -n "${layer_vars[$var_name]:-}" ]]; then
        from_layer=true
        echo "# Set in the shared settings (chief.config shared), which win over this file."
      fi

      # Set only inside a block of your own (kept at the end): the template's line stays a
      # comment, so it doesn't override the block.
      local in_block=false
      if [[ -z "$user_value" && -n "${block_vars[$var_name]:-}" ]]; then
        in_block=true
        echo "# Also set in your own lines at the end of this file, kept as they were."
      fi

      # Use template default if no user value
      if [[ -z "$user_value" ]]; then
        user_value="$var_value"
      fi
      
      # Determine if should be commented
      local comment_prefix=""
      $from_layer && comment_prefix="#"
      $in_block && comment_prefix="#"
      local check_var="$var_name"
      
      # For renamed variables, check the old variable's status
      if [[ -n "$old_var_for_status" ]]; then
        check_var="$old_var_for_status"
      fi
      
      # Use user's existing status if available, otherwise use template status
      local var_status="${user_status[$check_var]:-$template_is_commented}"
      if [[ "$var_status" == "commented" ]]; then
        comment_prefix="#"
      fi
      
      if [[ -n "${user_text[$check_var]:-}" && "$user_value" == "${user_vars[$check_var]}" ]]; then
        # A multi-line value, written back as it was.
        printf '%s\n' "${comment_prefix}${var_name}=${user_text[$check_var]#*=}"
      else
        echo "${comment_prefix}${var_name}=${user_value}"
      fi
      echo
    done <<< "$template_options"

    if ((own_at_end > 0)); then
      echo "####################################"
      echo "$CHIEF_CONFIG_OWN_LINES_HEADER"
      local k own_prev=-2 own_ci
      for k in "${!own_idx[@]}"; do
        [[ -z "${own_anchor[k]}" ]] || continue
        own_ci="${own_idx[k]}"
        ((own_prev >= 0 && own_ci > 0)) && [[ ${ck_type[own_ci - 1]} == blank ]] && echo
        printf '%s\n' "${ck_text[own_ci]}"
        own_prev="$own_ci"
      done
    fi
  } > "$temp_config"
  
  # Validate the new config by checking syntax
  local gen_errs err_line
  if ! gen_errs="$("${BASH:-bash}" -n "$temp_config" 2>&1)"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} the rewritten config would have a shell syntax error, so ${CHIEF_CONFIG} was not changed:" >&2
    while IFS= read -r err_line; do
      echo "  ${err_line#"$temp_config": }" >&2
      # Show the lines it names (e.g. "line 270: ... from `if' command on line 269").
      local err_rest="$err_line" err_n
      while [[ "$err_rest" =~ line\ ([0-9]+) ]]; do
        err_n="${BASH_REMATCH[1]}"
        err_rest="${err_rest#*"${BASH_REMATCH[0]}"}"
        sed -n "${err_n}p" "$temp_config" | sed "s/^/      ${err_n}: /" >&2
      done
    done <<< "$gen_errs"
    rm -f "$temp_config"
    return 1
  fi
  
  # Apply the changes
  mv "$temp_config" "$CHIEF_CONFIG" || {
    echo -e "${CHIEF_COLOR_RED}Error: Failed to update configuration file${CHIEF_NO_COLOR}"
    rm -f "$temp_config"
    return 1
  }
  
  echo -e "${CHIEF_COLOR_GREEN}✓ Configuration updated successfully${CHIEF_NO_COLOR}"
  
  if [[ -n "$backup_file" ]]; then
    echo -e "${CHIEF_COLOR_BLUE}✓ Backup saved: ${backup_file}${CHIEF_NO_COLOR}"
  fi
  
  # Reload Chief configuration
  echo -e "\n${CHIEF_COLOR_BLUE}Reloading Chief...${CHIEF_NO_COLOR}"
  if __chief_load_library --verbose; then
    echo -e "${CHIEF_COLOR_GREEN}✓ Chief reloaded successfully with updated configuration${CHIEF_NO_COLOR}"
  else
    echo -e "${CHIEF_COLOR_YELLOW}⚠ Configuration updated but reload had issues${CHIEF_NO_COLOR}"
  fi
  
  echo
  echo -e "${CHIEF_COLOR_CYAN}Configuration update complete!${CHIEF_NO_COLOR}"
  if [[ ${#new_options[@]} -gt 0 ]]; then
    echo -e "${CHIEF_COLOR_GREEN}Added ${#new_options[@]} new configuration option(s)${CHIEF_NO_COLOR}"
  fi
  if [[ ${#renamed_options[@]} -gt 0 ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Renamed ${#renamed_options[@]} configuration option(s)${CHIEF_NO_COLOR}"
  fi
  if [[ ${#retired_options[@]} -gt 0 ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Left out ${#retired_options[@]} setting(s) the template no longer has${CHIEF_NO_COLOR}"
  fi
  if [[ ${#own_idx[@]} -gt 0 ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Kept your own lines: ${own_in_place} where they were, ${own_at_end} at the end of the file (listed above)${CHIEF_NO_COLOR}"
  fi
  # Breaking renames this rewrite doesn't cover (vault→secrets files, old commands in
  # ~/.bash_profile, symlink plugins → EXTRA_PATHS). Quiet when there is nothing to do.
  __chief_migrations_run --quiet
}

function __chief_plugin_root() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.plugin root

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Change directory (cd) into the Chief plugins directory.

${CHIEF_COLOR_GREEN}Plugin Directory Types:${CHIEF_NO_COLOR}
- Local plugins: ~/chief_plugins/ (default)
- Remote plugins: Git repository clone location
- Custom: User-defined CHIEF_CFG_PLUGINS path

${CHIEF_COLOR_BLUE}Current Plugin Directory:${CHIEF_NO_COLOR}
$CHIEF_CFG_PLUGINS

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.plugin root        # Navigate to plugins directory
  ls -la                   # List all plugin files
  vim my_plugin            # Edit a plugin file
"

  if [[ ${1:-} == "-?" || ${1:-} == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return 0
  fi

  # Determine the correct plugin directory based on plugin type
  local plugin_dir
  if [[ ${CHIEF_CFG_PLUGINS_TYPE} == "remote" && -n ${CHIEF_CFG_PLUGINS_GIT_PATH} ]]; then
    plugin_dir="${CHIEF_CFG_PLUGINS_PATH}/${CHIEF_CFG_PLUGINS_GIT_PATH}"
  else
    plugin_dir=${CHIEF_CFG_PLUGINS_PATH}
  fi

  if [[ ! -d "$plugin_dir" ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} Plugin directory does not exist: $plugin_dir"
    echo -e "${CHIEF_COLOR_BLUE}Creating directory...${CHIEF_NO_COLOR}"
    mkdir -p "$plugin_dir"
  fi

  cd "$plugin_dir"
  echo -e "${CHIEF_COLOR_GREEN}Changed directory to plugin directory: $plugin_dir${CHIEF_NO_COLOR}"
}

# Directory Chief loads user plugins from. Empty when plugins are not configured.
function __chief_user_plugins_dir() {
  if [[ ${CHIEF_CFG_PLUGINS_TYPE:-} == "remote" && -n ${CHIEF_CFG_PLUGINS_GIT_PATH:-} ]]; then
    printf '%s\n' "${CHIEF_CFG_PLUGINS_PATH}/${CHIEF_CFG_PLUGINS_GIT_PATH}"
  else
    printf '%s\n' "${CHIEF_CFG_PLUGINS_PATH:-}"
  fi
}

# True once per shell for this key. Not reset when the library is re-sourced, so chief.reload
# does not print the same notice again. Non-interactive shells stay quiet.
function __chief_plugin_notice_once() {
  local key="$1"
  [[ $- == *i* ]] || return 1
  [[ " ${__CHIEF_PLUGIN_NOTICES:-} " == *" |${key}| "* ]] && return 1
  __CHIEF_PLUGIN_NOTICES="${__CHIEF_PLUGIN_NOTICES:-} |${key}|"
  return 0
}

# One extra-path entry per line. Splits CHIEF_CFG_PLUGINS_EXTRA_PATHS on spaces and colons.
# A leading ~ expands to $HOME. An empty setting prints nothing.
function __chief_plugin_extra_paths() {
  local raw="${CHIEF_CFG_PLUGINS_EXTRA_PATHS:-}" entry
  raw="${raw//:/ }"
  for entry in $raw; do
    [[ -n "$entry" ]] || continue
    if [[ "$entry" == "~" ]]; then
      entry="$HOME"
    elif [[ "$entry" == "~/"* ]]; then
      entry="${HOME}/${entry:2}"
    fi
    printf '%s\n' "$entry"
  done
}

# Physical directory of $1, or nothing when it is not a directory.
function __chief_plugin_path_phys() {
  local p="${1%/}"
  [[ -d "$p" ]] || return 1
  (cd "$p" && pwd -P)
}

# Absolute path Chief stores for an extra entry. A directory is the package folder.
# A file keeps its own name, so a bare <name>_chief-plugin.sh stays that file.
function __chief_plugin_entry_abs() {
  local p="${1%/}" parent base
  if [[ -d "$p" ]]; then
    (cd "$p" && pwd -P)
    return 0
  fi
  if [[ -e "$p" || -L "$p" ]]; then
    parent="$(dirname "$p")"
    base="$(basename "$p")"
    if [[ -d "$parent" ]]; then
      printf '%s/%s\n' "$(cd "$parent" && pwd -P)" "$base"
      return 0
    fi
  fi
  printf '%s\n' "$p"
}

# True when two paths name the same file or directory. A missing path compares as text.
function __chief_plugin_same_path() {
  local a="$1" b="$2"
  [[ "$(__chief_plugin_entry_abs "$a")" == "$(__chief_plugin_entry_abs "$b")" ]]
}

# Plugin id of a bare <name>_chief-plugin.sh file. The id is the text before the first _.
function __chief_plugin_file_id() {
  local base
  base="$(basename "$1")"
  [[ "$base" == *"${CHIEF_PLUGIN_SUFFIX}" ]] || return 1
  base="${base%%_*}"
  __chief_plugin_valid_name "$base" || return 1
  printf '%s\n' "$base"
}

# Plugin id of an extra-path entry: a package folder's name, or a bare file's id.
function __chief_plugin_entry_id() {
  local p="${1%/}"
  if [[ -d "$p" ]]; then
    __chief_plugin_dir_name "$p"
    return 0
  fi
  __chief_plugin_file_id "$p"
}

# Basename of a package directory.
function __chief_plugin_dir_name() {
  local d="${1%/}"
  printf '%s' "${d##*/}"
}

# Print <dir>/<name>_chief-plugin.sh when <dir> is a plugin package. Returns 1 otherwise.
function __chief_plugin_in_package() {
  local dir="${1%/}" name f
  [[ -n "$dir" && -d "$dir" ]] || return 1
  name="$(__chief_plugin_dir_name "$dir")"
  __chief_plugin_valid_name "$name" || return 1
  f="${dir}/${name}${CHIEF_PLUGIN_SUFFIX}"
  if [[ -e "$f" || -L "$f" ]]; then
    printf '%s\n' "$f"
    return 0
  fi
  return 1
}

# Directory to pass to chief.plugin link for a symlink in the plugins directory.
function __chief_plugin_symlink_suggestion() {
  local file="$1" parent target dest_dir
  parent="$(dirname "$file")"
  if [[ -L "$parent" ]]; then
    __chief_plugin_path_phys "$parent" && return 0
  fi
  if [[ -L "$file" && -e "$file" ]]; then
    target="$(readlink "$file")"
    if [[ "$target" != /* ]]; then
      dest_dir="$(builtin cd -- "$(dirname "$file")" && builtin cd -- "$(dirname "$target")" 2>/dev/null && pwd)" || return 1
      target="${dest_dir}/$(basename "$target")"
    fi
    dest_dir="$(dirname "$target")"
    if __chief_plugin_in_package "$dest_dir" >/dev/null; then
      __chief_plugin_path_phys "$dest_dir"
      return 0
    fi
    # A bare plugin file: link the file itself.
    printf '%s\n' "$target"
    return 0
  fi
  return 1
}

# User plugins, one per line, sorted by name. Seven fields separated by ASCII unit
# separator (not a tab: empty fields must survive). name, state, origin, where, note, file, clash.
# state: enabled, disabled, symlink (in the plugins directory: not loaded), skipped
# origin: plugins or extra
# A name in the plugins directory wins over the same name on an extra path.
function __chief_user_plugin_inventory() {
  local dir="${1:-}" plugin name file parent state note clash
  local extra xname xfile i n s o w nt f c owner
  local -a rows=()
  local row
  local names=" "
  # Start-up builds this once (__chief_load_user_plugins) and the banner reuses it.
  if [[ -n ${__CHIEF_INVENTORY_CACHE+x} ]] && [[ -z "$dir" || "$dir" == "${__CHIEF_INVENTORY_DIR:-}" ]]; then
    [[ -n "${__CHIEF_INVENTORY_CACHE}" ]] && printf '%s\n' "${__CHIEF_INVENTORY_CACHE}"
    return 0
  fi
  [[ -n "$dir" ]] || dir="$(__chief_user_plugins_dir)"
  if [[ -n "$dir" && -d "$dir" ]]; then
    while IFS= read -r plugin; do
      [[ -n "$plugin" ]] || continue
      file="$plugin"
      name="${file##*/}"
      name="${name%%_*}"
      parent="${file%/*}"
      note=""
      clash=""
      if __chief_plugin_disabled user "$name"; then
        state="disabled"
      elif [[ -L "$file" && ! -e "$file" ]]; then
        state="skipped"
        note="link target missing"
      elif [[ -L "$file" || ( "$parent" != "$dir" && -L "$parent" ) ]]; then
        # A symlink in the plugins directory is not loaded (since v3.3.1): chief.plugin link.
        state="symlink"
        note="$(__chief_plugin_symlink_suggestion "$file" 2>/dev/null || true)"
      else
        state="enabled"
      fi
      printf -v row '%s\037%s\037%s\037%s\037%s\037%s\037%s' "$name" "$state" "plugins" "plugins dir" "$note" "$file" "$clash"
      rows+=("$row")
      names+="${name} "
    done < <(__chief_plugin_files "$dir")
    local ent base
    for ent in "$dir"/*; do
      [[ -e "$ent" || -L "$ent" ]] || continue
      [[ -L "$ent" && ! -e "$ent" ]] || continue
      base="${ent##*/}"
      [[ "$base" == *"*"* ]] && continue
      if [[ "$base" == *"${CHIEF_PLUGIN_SUFFIX}" ]]; then
        name="${base%%_*}"
      else
        name="$base"
      fi
      __chief_plugin_valid_name "$name" || continue
      [[ " ${names} " == *" ${name} "* ]] && continue
      if __chief_plugin_disabled user "$name"; then
        state="disabled"
        note=""
      else
        state="skipped"
        note="link target missing"
      fi
      printf -v row '%s\037%s\037%s\037%s\037%s\037%s\037%s' "$name" "$state" "plugins" "plugins dir" "$note" "$ent" ""
      rows+=("$row")
      names+="${name} "
    done
  fi
  while IFS= read -r extra; do
    [[ -n "$extra" ]] || continue
    xname="$(__chief_plugin_entry_id "$extra" 2>/dev/null || __chief_plugin_dir_name "$extra")"
    xfile=""
    if [[ -L "$extra" && ! -e "$extra" ]]; then
      printf -v row '%s\037%s\037%s\037%s\037%s\037%s\037%s' "${xname:-?}" "skipped" "extra" "$extra" "link target missing" "" ""
      rows+=("$row")
      continue
    fi
    if [[ -d "$extra" ]]; then
      if ! xfile="$(__chief_plugin_in_package "$extra")"; then
        printf -v row '%s\037%s\037%s\037%s\037%s\037%s\037%s' "${xname:-?}" "skipped" "extra" "$extra" "no plugin file" "" ""
        rows+=("$row")
        continue
      fi
    elif [[ -f "$extra" ]]; then
      if ! xname="$(__chief_plugin_file_id "$extra")"; then
        printf -v row '%s\037%s\037%s\037%s\037%s\037%s\037%s' "$(basename "$extra")" "skipped" "extra" "$extra" "no plugin file" "" ""
        rows+=("$row")
        continue
      fi
      xfile="$(__chief_plugin_entry_abs "$extra")"
    else
      printf -v row '%s\037%s\037%s\037%s\037%s\037%s\037%s' "${xname:-?}" "skipped" "extra" "$extra" "not on this host" "" ""
      rows+=("$row")
      continue
    fi
    if [[ " ${names} " == *" ${xname} "* ]]; then
      # The name is taken. A plugins-directory entry wins, unless it is a link whose target is
      # missing: then nothing would load, so this extra path loads instead. An earlier extra
      # path with the same name wins over a later one, and the later one is reported.
      owner=""
      for i in "${!rows[@]}"; do
        IFS=$'\037' read -r n s o w nt f c <<<"${rows[$i]}"
        [[ "$n" == "$xname" ]] || continue
        if [[ "$o" == "plugins" && "$s" == "skipped" ]]; then
          owner="dead-link"
          continue
        fi
        if [[ "$o" == "plugins" ]]; then
          printf -v "rows[$i]" '%s\037%s\037%s\037%s\037%s\037%s\037%s' "$n" "$s" "$o" "$w" "$nt" "$f" "$extra"
          owner="plugins"
        else
          owner="extra:${w}"
        fi
        break
      done
      case "$owner" in
        plugins) continue ;;
        extra:*)
          printf -v row '%s\037%s\037%s\037%s\037%s\037%s\037%s' "$xname" "skipped" "extra" "$(__chief_plugin_entry_abs "$extra")" "same name as ${owner#extra:}" "" ""
          rows+=("$row")
          continue
          ;;
      esac
    fi
    if __chief_plugin_disabled user "$xname"; then
      state="disabled"
      note=""
    elif [[ -L "$xfile" && ! -e "$xfile" ]]; then
      state="skipped"
      note="link target missing"
    else
      state="enabled"
      note=""
    fi
    w="$(__chief_plugin_entry_abs "$extra")"
    printf -v row '%s\037%s\037%s\037%s\037%s\037%s\037%s' "$xname" "$state" "extra" "$w" "$note" "$xfile" ""
    rows+=("$row")
    names+="${xname} "
  done < <(__chief_plugin_extra_paths)
  if (( ${#rows[@]} > 0 )); then
    printf '%s\n' "${rows[@]}" | sort
  fi
}

# Plugin file of a user plugin loaded from an extra path (chief.plugin link). Returns 1 when
# that name is not linked or its file is missing.
function __chief_plugin_linked_file() {
  local want="$1" name state origin where note file clash
  while IFS=$'\037' read -r name state origin where note file clash; do
    [[ "$name" == "$want" && "$origin" == "extra" && -n "$file" && -f "$file" ]] || continue
    printf '%s\n' "$file"
    return 0
  done < <(__chief_user_plugin_inventory)
  return 1
}

# Load user plugins from the plugins directory, then from CHIEF_CFG_PLUGINS_EXTRA_PATHS.
# An empty extra-path setting leaves this the same as loading the plugins directory alone.
function __chief_load_user_plugins() {
  local verbose="$1" dir name state origin where note file clash
  local loaded_list="" disabled_list="" skipped_list=""
  local -a skip_names=() miss_paths=()
  dir="$(__chief_user_plugins_dir)"
  if [[ -z ${CHIEF_CFG_PLUGINS_PATH:-} && -z ${CHIEF_CFG_PLUGINS_EXTRA_PATHS:-} ]]; then
    __chief_framework_print "plugins: user not enabled." "$verbose"
    return 0
  fi
  if [[ ! -d ${dir} && -z ${CHIEF_CFG_PLUGINS_EXTRA_PATHS:-} ]]; then
    __chief_framework_print "user plugins directory does not exist." "$verbose"
    return 0
  fi
  local inventory
  inventory="$(__chief_user_plugin_inventory "$dir")"
  if [[ -n ${__CHIEF_STARTUP:-} ]]; then
    __CHIEF_INVENTORY_CACHE="$inventory"
    __CHIEF_INVENTORY_DIR="$dir"
  fi
  while IFS=$'\037' read -r name state origin where note file clash; do
    [[ -n "$name" ]] || continue
    case "$state" in
      disabled)
        [[ -n ${disabled_list} ]] && disabled_list+=", "
        disabled_list+="${CHIEF_COLOR_YELLOW}${name}${CHIEF_NO_COLOR}"
        ;;
      skipped)
        [[ -n ${skipped_list} ]] && skipped_list+=", "
        skipped_list+="${CHIEF_COLOR_YELLOW}${name}${CHIEF_NO_COLOR}"
        if [[ "$origin" == "extra" && "$note" == "same name as "* ]]; then
          if __chief_plugin_notice_once "dup:${name}:${where}"; then
            echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} plugin '${name}' is linked twice, from ${note#same name as } and ${where}. The first in CHIEF_CFG_PLUGINS_EXTRA_PATHS wins; not loading both." >&2
          fi
        elif [[ "$origin" == "extra" ]]; then
          miss_paths+=("$where")
        else
          skip_names+=("$name")
        fi
        ;;
      symlink)
        [[ -n ${skipped_list} ]] && skipped_list+=", "
        skipped_list+="${CHIEF_COLOR_YELLOW}${name}${CHIEF_NO_COLOR}"
        if __chief_plugin_notice_once "symlink:${name}"; then
          local symlink_path="$file"
          [[ -L "$file" ]] || symlink_path="$(dirname "$file")"
          echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} plugin '${name}' is a symlink in the plugins directory, so it was not loaded. Run ${CHIEF_COLOR_CYAN}chief.plugin link ${note:-<package-dir>}${CHIEF_NO_COLOR}, then remove the symlink ${symlink_path}." >&2
        fi
        ;;
      enabled)
        if [[ -n "$file" && -f "$file" ]]; then
          [[ -n ${loaded_list} ]] && loaded_list+=", "
          loaded_list+="${CHIEF_COLOR_GREEN}${name}${CHIEF_NO_COLOR}"
          __chief_load_file "$file"
        fi
        if [[ -n "$clash" ]]; then
          if __chief_plugin_notice_once "clash:${name}"; then
            echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} plugin '${name}' is in the plugins directory (${file}) and also at ${clash}. The plugins directory wins; not loading both." >&2
          fi
        fi
        ;;
    esac
    if [[ -n "$clash" && "$state" != "enabled" ]]; then
      if __chief_plugin_notice_once "clash:${name}"; then
        echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} plugin '${name}' is in the plugins directory (${file}) and also at ${clash}. The plugins directory wins; not loading both." >&2
      fi
    fi
  done <<<"$inventory"
  if (( ${#skip_names[@]} > 0 )); then
    local joined
    joined="$(printf '%s, ' "${skip_names[@]}")"
    joined="${joined%, }"
    if __chief_plugin_notice_once "dangling:${joined}"; then
      echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} skipped ${joined} (link target missing)." >&2
    fi
  fi
  if (( ${#miss_paths[@]} > 0 )); then
    local joinedm
    joinedm="$(printf '%s, ' "${miss_paths[@]}")"
    joinedm="${joinedm%, }"
    if __chief_plugin_notice_once "extra-missing:${joinedm}"; then
      echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} skipped extra plugin path ${joinedm} (not there, or no plugin file)." >&2
    fi
  fi
  local summary_line=""
  if [[ -n ${loaded_list} ]]; then
    summary_line+="${loaded_list}"
  fi
  if [[ -n ${disabled_list} ]]; then
    [[ -n ${summary_line} ]] && summary_line+=" · "
    summary_line+="off: ${disabled_list}"
  fi
  if [[ -n ${skipped_list} ]]; then
    [[ -n ${summary_line} ]] && summary_line+=" · "
    summary_line+="skipped: ${skipped_list}"
  fi
  if [[ -z ${summary_line} ]]; then
    summary_line="${CHIEF_COLOR_YELLOW}(no plugins)${CHIEF_NO_COLOR}"
  fi
  __chief_framework_print "user: ${summary_line}" "$verbose"
}

# Print where each user plugin came from. Used by chief.plugin status.
function __chief_plugin_status_where() {
  local name state origin where note file clash loc any=false
  while IFS=$'\037' read -r name state origin where note file clash; do
    [[ -n "$name" ]] || continue
    any=true
    case "$state" in
      symlink)
        loc="not loaded (symlink; use chief.plugin link${note:+ ${note}})"
        ;;
      skipped)
        if [[ "$note" == "link target missing" ]]; then
          loc="skipped, link target missing"
          [[ "$origin" == "extra" && -n "$where" ]] && loc+=" (${where})"
        elif [[ "$origin" == "extra" && "$note" == "same name as "* ]]; then
          loc="skipped, ${note} (${where})"
        elif [[ "$origin" == "extra" && "$note" == "no plugin file" ]]; then
          loc="skipped, no plugin file (${where})"
        elif [[ "$origin" == "extra" ]]; then
          loc="skipped, not on this host (${where})"
        else
          loc="skipped, link target missing"
        fi
        ;;
      *)
        if [[ "$origin" == "extra" ]]; then
          loc="$where"
        else
          loc="plugins dir"
        fi
        [[ "$state" == "disabled" ]] && loc+=" (off)"
        [[ -n "$clash" ]] && loc+=" (wins over ${clash})"
        ;;
    esac
    echo -e "    ${CHIEF_COLOR_CYAN}${name}${CHIEF_NO_COLOR}  ${loc}"
  done < <(__chief_user_plugin_inventory)
  $any
}

# A shareable plugin name: lowercase letter, then lowercase letters and digits.
function __chief_plugin_valid_name() {
  [[ "$1" =~ ^[a-z][a-z0-9]*$ ]]
}

# Print owner, repo, ref, path (one per line) for a public GitHub URL.
# Ref and path are empty when the URL is only the repository.
# Returns 1 when the URL is not a github.com repository or tree URL.
function __chief_plugin_parse_github_url() {
  local url="$1" rest owner after_owner repo after_repo after_tree ref path
  url="${url%%\?*}"
  url="${url%/}"
  if [[ $url == https://github.com/* ]]; then
    rest="${url#https://github.com/}"
  elif [[ $url == github.com/* ]]; then
    rest="${url#github.com/}"
  else
    return 1
  fi
  owner="${rest%%/*}"
  after_owner="${rest#*/}"
  [[ -n $owner && $after_owner != "$rest" && $owner != *.* ]] || return 1
  if [[ $after_owner != */* ]]; then
    repo="${after_owner%.git}"
    [[ $repo =~ ^[A-Za-z0-9._-]+$ ]] || return 1
    printf '%s\n%s\n%s\n%s\n' "$owner" "$repo" "" ""
    return 0
  fi
  repo="${after_owner%%/*}"
  repo="${repo%.git}"
  after_repo="${after_owner#*/}"
  [[ $repo =~ ^[A-Za-z0-9._-]+$ && $after_repo == tree/* ]] || return 1
  after_tree="${after_repo#tree/}"
  ref="${after_tree%%/*}"
  if [[ $after_tree == */* ]]; then
    path="${after_tree#*/}"
  else
    path=""
  fi
  [[ -n $ref && $ref != *".."* && $path != *".."* && $path != /* ]] || return 1
  printf '%s\n%s\n%s\n%s\n' "$owner" "$repo" "$ref" "$path"
}

# Usage: __chief_resolve_path <path>
# Prints the physical path <path> resolves to, following every link. Returns 1 when it can't be
# resolved (a dangling link, or no realpath and no perl).
function __chief_resolve_path() {
  local p="$1" out=""
  [[ -e "$p" ]] || return 1
  if command -v realpath >/dev/null 2>&1; then
    out="$(realpath "$p" 2>/dev/null)"
  fi
  if [[ -z "$out" ]] && command -v perl >/dev/null 2>&1; then
    out="$(perl -MCwd -e 'my $r = Cwd::realpath($ARGV[0]); print $r if defined $r' "$p" 2>/dev/null)"
  fi
  [[ -n "$out" ]] || return 1
  printf '%s\n' "$out"
}

# Usage: __chief_plugin_drop_outside_links <dir> <what: install|pack> [<source_dir>]
# Removes every symlink under <dir> that points outside the package or at nothing, and says
# which. Links are judged where they really are: in <source_dir> when given (pack copies the
# package to a temp folder first, where a relative or absolute link would resolve differently),
# else in <dir>. With <source_dir>, a link that stays inside the package is re-pointed at the
# same file under <dir>, so following it later never reads the original tree. Returns 0.
function __chief_plugin_drop_outside_links() {
  local root="$1" what="$2" src="${3:-$1}" src_abs root_abs link rel target why
  src_abs="$(builtin cd -- "$src" 2>/dev/null && pwd -P)" || return 0
  root_abs="$(builtin cd -- "$root" 2>/dev/null && pwd -P)" || return 0
  while IFS= read -r -d '' link; do
    rel="${link#"$src"/}"
    # Only links that are still links in <dir> (pack stores the plugin and usage file as files).
    [[ -L "$root/$rel" ]] || continue
    target="$(__chief_resolve_path "$link")" || target=""
    if [[ -n "$target" && ( "$target" == "$src_abs" || "$target" == "$src_abs"/* ) ]]; then
      if [[ "$src" != "$root" ]]; then
        ln -sfn "${root_abs}${target#"$src_abs"}" "$root/$rel"
      fi
      continue
    fi
    why="a link out of the plugin, or to a missing file."
    [[ -n "$target" ]] && why="a link to ${target}, outside the plugin."
    rm -f "$root/$rel"
    if [[ $what == pack ]]; then
      echo -e "${CHIEF_COLOR_YELLOW}Left out${CHIEF_NO_COLOR} ${rel}: ${why}" >&2
    else
      echo -e "${CHIEF_COLOR_YELLOW}Not installed${CHIEF_NO_COLOR} ${rel}: ${why}" >&2
    fi
  done < <(find "$src" -type l -print0 2>/dev/null)
  return 0
}

# Create <plugins-dir>/<name>/ with the plugin file, README.md, and empty
# files/, scripts/, and templates/ directories (.gitkeep so git keeps them).
function __chief_plugin_write_skeleton() {
  local name="$1" dir pkg plugin template
  name="$(__chief_lower "$name")"
  if ! __chief_plugin_valid_name "$name"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} '${name}' is not a plugin name (lowercase letter, then letters and digits)." >&2
    return 1
  fi
  dir="$(__chief_user_plugins_dir)"
  if [[ -z $dir ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} CHIEF_CFG_PLUGINS_PATH is not set." >&2
    return 1
  fi
  if __chief_plugin_resolve "$dir" "$name" >/dev/null; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${name} already exists in ${dir}." >&2
    return 1
  fi
  if ! mkdir -p "$dir"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} could not create ${dir}." >&2
    return 1
  fi
  pkg="${dir}/${name}"
  plugin="${pkg}/${name}${CHIEF_PLUGIN_SUFFIX}"
  template="${CHIEF_CFG_PLUGIN_TEMPLATE:-}"
  if [[ -z $template || ! -f $template ]]; then
    template="${CHIEF_DEFAULT_PLUGIN_TEMPLATE}"
  fi
  if [[ ! -f $template ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} plugin template not found (${template})." >&2
    return 1
  fi
  mkdir -p "${pkg}/files" "${pkg}/scripts" "${pkg}/templates" || return 1
  : > "${pkg}/files/.gitkeep"
  : > "${pkg}/scripts/.gitkeep"
  : > "${pkg}/templates/.gitkeep"
  if ! cp "$template" "$plugin"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} could not create ${plugin}." >&2
    return 1
  fi
  sed -i.bak -e "s/\$CHIEF_PLUGIN_NAME/${name}/g" -- "$plugin" && rm -f "${plugin}.bak"
  # A README.md already in the folder (a package whose plugin file went missing, or one you
  # wrote first) is yours: keep it.
  if [[ -e "${pkg}/README.md" || -L "${pkg}/README.md" ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Kept${CHIEF_NO_COLOR} the existing ${pkg}/README.md"
  else
    cat > "${pkg}/README.md" <<EOF
# ${name}

Chief user plugin \`${name}\`.

\`${name}.help\` lists the commands. \`${name}.<command> -?\` prints one command's usage.

## Package

The directory layout is optional. The simple form is one file, \`${name}_chief-plugin.sh\`, in the plugins directory. Chief sources that file. Nothing else is required.

When you use a directory, \`${name}_chief-plugin.sh\` is the plugin file. It is sourced. It is not run as a script. \`files/\`, \`scripts/\`, and \`templates/\` are optional places for extra files, helper scripts, and files copied for the user. Chief does not load plugins from those three directories.

## Install

**With Chief (the best experience).** Chief loads the plugin in every shell, and turns it on and off (\`chief.plugin enable|disable ${name}\`), reloads it (\`chief.reload\`), completes its commands with Tab, and packs it for sharing (\`chief.plugin pack ${name}\`). Install Chief (https://chief.randyo.dev):

\`\`\`bash
bash -c "\$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"
\`\`\`

Then add the plugin: \`chief.plugin install ${name}-chief-plugin.tgz\` for a packed plugin, or \`chief.plugin link /path/to/${name}\` for this folder.

**Without Chief.** The plugin also works on its own. Source the plugin file from \`~/.bashrc\`:

\`\`\`bash
source /path/to/${name}/${name}_chief-plugin.sh
\`\`\`
EOF
  fi
  echo -e "${CHIEF_COLOR_GREEN}Created${CHIEF_NO_COLOR} ${pkg}"
}

# Copy a package directory into a stage, following symlinks so the archive
# does not point at this machine. <name>.md is stored as README.md.
# The plugin file and the usage file are followed wherever they point (chief.plugin link makes
# the plugin file a link). Any other link that points outside the package (or nowhere) is left
# out with a note: otherwise a link such as files/key -> ~/.ssh/id_ed25519 would put that file
# in the archive.
function __chief_plugin_stage_tree() {
  local from="$1" stage="$2" name="$3" item base raw
  mkdir -p "$stage" || return 1
  raw="$(mktemp -d "${TMPDIR:-/tmp}/chief-plugin-raw.XXXXXX")" || return 1
  for item in "$from"/*; do
    [[ -e $item || -L $item ]] || continue
    base="$(basename "$item")"
    [[ $base == "${name}.md" ]] && continue
    if [[ $base == "${name}${CHIEF_PLUGIN_SUFFIX}" || $base == "README.md" ]]; then
      cp -L "$item" "${raw}/${base}" || { rm -rf "$raw"; return 1; }
      continue
    fi
    # Copy links as links first (-R does not follow them), so they can be checked.
    cp -R "$item" "${raw}/${base}" || { rm -rf "$raw"; return 1; }
  done
  __chief_plugin_drop_outside_links "$raw" pack "$from"
  # Every link left points inside the package: store what it points at.
  if [[ -n "$(ls -A "$raw")" ]]; then
    cp -RL "$raw"/. "$stage"/ || { rm -rf "$raw"; return 1; }
  fi
  rm -rf "$raw"
  if [[ ! -e "${stage}/README.md" && -f "$from/${name}.md" ]]; then
    cp -L "$from/${name}.md" "${stage}/README.md" || return 1
  fi
}

# Write the tree under $1 into a gzip tar at $2. Names are relative to $1.
# Only the top-level names are passed. Listing a directory and the files
# inside it makes GNU tar store the second copy as a hard link, which
# install rejects.
function __chief_plugin_tar_stage() {
  local stage="$1" output="$2" member
  local -a members=()
  while IFS= read -r -d '' member; do
    member="${member#./}"
    [[ -n $member ]] && members+=("$member")
  done < <(cd "$stage" && find . -mindepth 1 -maxdepth 1 -print0)
  [[ ${#members[@]} -gt 0 ]] || return 1
  COPYFILE_DISABLE=1 tar -czf "$output" -C "$stage" "${members[@]}"
}

# Install one plugin package at <plugins-dir>/<name>/.
# The source holds one <name>_chief-plugin.sh and README.md or <name>.md,
# plus files/, scripts/, templates/, and any other top-level entries.
function __chief_plugin_install_from_dir() {
  local from="$1" force="$2"
  local f base name dest_root dest_pkg flat_plugin
  local -a matches=()
  for f in "$from"/*"${CHIEF_PLUGIN_SUFFIX}"; do
    [[ -f $f && ! -L $f ]] || continue
    matches+=("$f")
  done
  if [[ ${#matches[@]} -eq 0 ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} no ${CHIEF_PLUGIN_SUFFIX} file in ${from}." >&2
    return 1
  fi
  if [[ ${#matches[@]} -gt 1 ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} expected one plugin file in ${from}, found ${#matches[@]}." >&2
    return 1
  fi
  base="$(basename "${matches[0]}")"
  name="${base%"${CHIEF_PLUGIN_SUFFIX}"}"
  if ! __chief_plugin_valid_name "$name" || [[ $base != "${name}${CHIEF_PLUGIN_SUFFIX}" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} plugin file must be named <name>_chief-plugin.sh, with a lowercase name (${base})." >&2
    return 1
  fi
  if [[ -f "$from/README.md" && -f "$from/${name}.md" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${from} has both README.md and ${name}.md. Keep one usage file." >&2
    return 1
  fi
  if [[ ! -f "$from/README.md" && ! -f "$from/${name}.md" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${name} has no usage file. Add README.md or ${name}.md." >&2
    return 1
  fi
  dest_root="$(__chief_user_plugins_dir)"
  if [[ -z $dest_root ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} CHIEF_CFG_PLUGINS_PATH is not set." >&2
    return 1
  fi
  if ! mkdir -p "$dest_root"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} could not create ${dest_root}." >&2
    return 1
  fi
  dest_pkg="${dest_root}/${name}"
  flat_plugin="${dest_root}/${name}${CHIEF_PLUGIN_SUFFIX}"
  if ! bash -n "${matches[0]}"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${name}${CHIEF_PLUGIN_SUFFIX} has a shell syntax error." >&2
    return 1
  fi
  if [[ $force -eq 1 ]]; then
    rm -rf "$dest_pkg"
    rm -f "$flat_plugin" "${dest_root}/${name}.md"
  elif [[ -e $dest_pkg || -L $dest_pkg || -e $flat_plugin || -L $flat_plugin || -e "${dest_root}/${name}.md" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${name} is already in ${dest_root}. Re-run with --force to replace it." >&2
    return 1
  fi
  mkdir -p "$dest_pkg" || return 1
  for f in "$from"/*; do
    [[ -e $f || -L $f ]] || continue
    base="$(basename "$f")"
    if [[ $base == "${name}.md" && ! -f "$from/README.md" ]]; then
      cp -R "$f" "${dest_pkg}/README.md" || return 1
      continue
    fi
    cp -R "$f" "${dest_pkg}/${base}" || return 1
  done
  # A link that points outside the package (a cloned repo can hold links to anything, such as
  # ../../../.ssh) is not installed: a later chief.plugin pack would follow it.
  __chief_plugin_drop_outside_links "$dest_pkg" install
  echo -e "${CHIEF_COLOR_GREEN}Installed${CHIEF_NO_COLOR} ${name} into ${dest_pkg}"
  echo -e "Usage: ${dest_pkg}/README.md"
  echo -e "Run ${CHIEF_COLOR_GREEN}chief.reload${CHIEF_NO_COLOR} to load it. Chief does not commit these files."
}

function __chief_plugin_pack() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.plugin pack <name> [-o <file.tgz>] [--with <file>]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Pack a user plugin into <name>-chief-plugin.tgz so someone else can install it.
A package directory is archived whole: <name>_chief-plugin.sh, README.md, and
files/, scripts/, and templates/. A flat plugin is packed from
<name>_chief-plugin.sh and <name>.md. Install places either archive at
<plugins-dir>/<name>/. A symlink is packed as a regular file, so the archive
does not point at this machine. A link that points outside the plugin (or at
nothing) is left out, and pack says so; the plugin file and usage file are
always followed.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  name    User plugin to pack

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -o, --output <file.tgz>  Where to write the archive (default: ./<name>-chief-plugin.tgz)
  --with <file>            Extra file to put at the archive root (repeatable)
  -?, --help               Show this help

${CHIEF_COLOR_GREEN}Files:${CHIEF_NO_COLOR}
  <name>_chief-plugin.sh   The plugin
  README.md                Usage
  files/ scripts/ templates/   Package directories, when the plugin is a package
  Each --with file         Stored under its own file name

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.plugin pack weather
  chief.plugin pack weather -o /tmp/weather-chief-plugin.tgz
  chief.plugin pack weather --with ./weather-notes.txt"
  local name="" output="" stage="" readme plugin_file dir base pkg_dir="" layout=""
  local -a withs=()
  while [[ $# -gt 0 ]]; do
    case $1 in
      -\?|--help)
        __chief_help_print "${USAGE}"
        return 0
        ;;
      -o|--output)
        [[ -n ${2:-} && $2 != -* ]] || { echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} -o needs a file path." >&2; return 1; }
        output="$2"
        shift 2
        ;;
      --with)
        [[ -n ${2:-} && $2 != -* ]] || { echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} --with needs a file." >&2; return 1; }
        withs+=("$2")
        shift 2
        ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unknown option: $1" >&2
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        [[ -z $name ]] || { echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unexpected argument: $1" >&2; return 1; }
        name="$1"
        shift
        ;;
    esac
  done
  if [[ -z $name ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} pack requires a plugin name." >&2
    __chief_help_print "${USAGE}"
    return 1
  fi
  name="$(__chief_lower "$name")"
  if ! __chief_plugin_valid_name "$name"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} '${name}' is not a plugin name (lowercase letter, then letters and digits)." >&2
    return 1
  fi
  dir="$(__chief_user_plugins_dir)"
  if [[ -z $dir || ! -d $dir ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} user plugins directory is not set or does not exist." >&2
    return 1
  fi
  pkg_dir="${dir}/${name}"
  plugin_file="${pkg_dir}/${name}${CHIEF_PLUGIN_SUFFIX}"
  if [[ -e $plugin_file || -L $plugin_file ]]; then
    layout="package"
    if [[ -f "${pkg_dir}/README.md" && -f "${pkg_dir}/${name}.md" ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${pkg_dir} has both README.md and ${name}.md. Keep one usage file." >&2
      return 1
    fi
    if [[ -f "${pkg_dir}/README.md" ]]; then
      readme="${pkg_dir}/README.md"
    elif [[ -f "${pkg_dir}/${name}.md" ]]; then
      readme="${pkg_dir}/${name}.md"
    else
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${name} has no usage file. Add ${pkg_dir}/README.md, then pack again." >&2
      return 1
    fi
  else
    layout="flat"
    plugin_file="${dir}/${name}${CHIEF_PLUGIN_SUFFIX}"
    readme="${dir}/${name}.md"
  fi
  if [[ -L $plugin_file && ! -e $plugin_file ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${plugin_file} is a link to a file that isn't here." >&2
    return 1
  fi
  if [[ ! -f $plugin_file ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${name} is not a user plugin. Pack reads your plugins directory, not core or contrib." >&2
    return 1
  fi
  if [[ ! -f $readme ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${name} has no usage file. Add ${readme}, then pack again." >&2
    return 1
  fi
  output="${output:-./${name}-chief-plugin.tgz}"
  if [[ -e $output ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${output} already exists." >&2
    return 1
  fi
  stage="$(mktemp -d "${TMPDIR:-/tmp}/chief-plugin-pack.XXXXXX")" || return 1
  if [[ $layout == package ]]; then
    if ! __chief_plugin_stage_tree "$pkg_dir" "$stage" "$name"; then
      rm -rf "$stage"
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} could not read ${pkg_dir}." >&2
      return 1
    fi
  else
    if ! cp -L "$plugin_file" "${stage}/${name}${CHIEF_PLUGIN_SUFFIX}"; then
      rm -rf "$stage"
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} could not read ${plugin_file}." >&2
      return 1
    fi
    if ! cp -L "$readme" "${stage}/README.md"; then
      rm -rf "$stage"
      return 1
    fi
  fi
  for base in "${withs[@]}"; do
    if [[ ! -f $base ]]; then
      rm -rf "$stage"
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} --with file not found: ${base}" >&2
      return 1
    fi
    local extra_name
    extra_name="$(basename "$base")"
    if [[ $extra_name == "${name}${CHIEF_PLUGIN_SUFFIX}" || $extra_name == "README.md" || $extra_name == "${name}.md" || $extra_name == .* || $extra_name == *"/"* ]]; then
      rm -rf "$stage"
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} --with cannot be named ${extra_name}." >&2
      return 1
    fi
    if [[ -e "${stage}/${extra_name}" ]]; then
      rm -rf "$stage"
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} two --with files are both named ${extra_name}." >&2
      return 1
    fi
    cp -L "$base" "${stage}/${extra_name}" || { rm -rf "$stage"; return 1; }
  done
  if ! __chief_plugin_tar_stage "$stage" "$output"; then
    rm -rf "$stage"
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} could not write ${output}." >&2
    return 1
  fi
  rm -rf "$stage"
  echo -e "${CHIEF_COLOR_GREEN}Packed${CHIEF_NO_COLOR} ${name} -> ${output}"
}

# Reject a tarball member Chief will not extract.
function __chief_plugin_tar_member_ok() {
  local member="$1"
  member="${member#./}"
  [[ -z $member || $member == "." || $member == */ ]] && return 0
  [[ $member == /* || $member == *".."* || $member == *$'\n'* ]] && return 1
  return 0
}

function __chief_plugin_install() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.plugin install <file.tgz>
       chief.plugin install <https://github.com/owner/repo> --path <dir> [--ref <branch>]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Install a shared user plugin as <plugins-dir>/<name>/.
A local archive is a .tgz from chief.plugin pack. A GitHub URL is a public
repository cloned over https (no SSH keys). --path is the directory in that
repository that holds one <name>_chief-plugin.sh and its usage file (README.md
or <name>.md), plus files/, scripts/, and templates/ when the plugin has them.
Links in the repository that point outside the plugin are not installed.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  file.tgz     Archive to install
  github-url   https://github.com/owner/repo, or a .../tree/<ref>/<dir> URL

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --path <dir>   Directory inside the GitHub repository (required unless the URL already has it)
  --ref <name>   Branch or tag to clone (default: the repository's default branch)
  --force        Replace a plugin of the same name already in the plugins directory
  -?, --help     Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.plugin install ./weather-chief-plugin.tgz
  chief.plugin install https://github.com/example/tools --path plugins/weather
  chief.plugin install https://github.com/example/tools/tree/main/plugins/weather"
  local src="" path_opt="" ref_opt="" force=0
  while [[ $# -gt 0 ]]; do
    case $1 in
      -\?|--help)
        __chief_help_print "${USAGE}"
        return 0
        ;;
      --path)
        [[ -n ${2:-} && $2 != -* ]] || { echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} --path needs a directory." >&2; return 1; }
        path_opt="$2"
        shift 2
        ;;
      --ref)
        [[ -n ${2:-} && $2 != -* ]] || { echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} --ref needs a branch or tag." >&2; return 1; }
        ref_opt="$2"
        shift 2
        ;;
      --force)
        force=1
        shift
        ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unknown option: $1" >&2
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        [[ -z $src ]] || { echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unexpected argument: $1" >&2; return 1; }
        src="$1"
        shift
        ;;
    esac
  done
  if [[ -z $src ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} install requires a .tgz file or a GitHub URL." >&2
    __chief_help_print "${USAGE}"
    return 1
  fi
  if [[ -n $path_opt && ( $path_opt == /* || $path_opt == *".."* ) ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} --path must be a relative directory inside the repository." >&2
    return 1
  fi

  local spec_owner="" spec_repo="" spec_ref="" spec_path=""
  if [[ -f $src ]]; then
    if [[ -n $path_opt || -n $ref_opt ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} --path and --ref apply to a GitHub URL, not a local archive." >&2
      return 1
    fi
    local list member bad=0 extract bundle top="" seen_top="" member_top
    list="$(mktemp "${TMPDIR:-/tmp}/chief-plugin-tar.XXXXXX")" || return 1
    if ! tar -tzf "$src" >"$list" 2>/dev/null; then
      rm -f "$list"
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${src} is not a gzip tar archive." >&2
      return 1
    fi
    while IFS= read -r member || [[ -n $member ]]; do
      if ! __chief_plugin_tar_member_ok "$member"; then
        bad=1
        break
      fi
    done <"$list"
    if [[ $bad -eq 0 ]]; then
      local types
      types="$(mktemp "${TMPDIR:-/tmp}/chief-plugin-tar.XXXXXX")" || { rm -f "$list"; return 1; }
      if ! tar -tvzf "$src" >"$types" 2>/dev/null; then
        rm -f "$list" "$types"
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} could not read ${src}." >&2
        return 1
      fi
      if grep -q '^[^d-]' "$types"; then
        bad=1
      fi
      rm -f "$types"
    fi
    if [[ $bad -ne 0 ]]; then
      rm -f "$list"
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${src} contains a link, a special file, or a path Chief will not extract." >&2
      return 1
    fi
    extract="$(mktemp -d "${TMPDIR:-/tmp}/chief-plugin-install.XXXXXX")" || { rm -f "$list"; return 1; }
    if ! COPYFILE_DISABLE=1 tar -xzf "$src" -C "$extract"; then
      rm -rf "$extract"
      rm -f "$list"
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} could not extract ${src}." >&2
      return 1
    fi
    while IFS= read -r member || [[ -n $member ]]; do
      member="${member#./}"
      [[ -z $member || $member == "." || $member == */ ]] && continue
      [[ $member == .* || $member == */.* ]] && continue
      if [[ $member == */* ]]; then
        member_top="${member%%/*}"
        if [[ -z $seen_top ]]; then
          seen_top="$member_top"
          top="$member_top"
        elif [[ $seen_top != "$member_top" ]]; then
          top=""
        fi
      else
        top=""
        seen_top="FILE"
      fi
    done <"$list"
    rm -f "$list"
    bundle="$extract"
    [[ -n $top && -d "$extract/$top" ]] && bundle="$extract/$top"
    __chief_plugin_install_from_dir "$bundle" "$force"
    local install_rc=$?
    rm -rf "$extract"
    return $install_rc
  fi

  if ! __chief_plugin_parse_github_url "$src" >/dev/null; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${src} is not a local archive or a public https://github.com URL." >&2
    return 1
  fi
  spec_owner="$(__chief_plugin_parse_github_url "$src" | sed -n '1p')"
  spec_repo="$(__chief_plugin_parse_github_url "$src" | sed -n '2p')"
  spec_ref="$(__chief_plugin_parse_github_url "$src" | sed -n '3p')"
  spec_path="$(__chief_plugin_parse_github_url "$src" | sed -n '4p')"
  if [[ -n $path_opt && -n $spec_path && $path_opt != "$spec_path" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} --path ${path_opt} does not match the path in the URL (${spec_path})." >&2
    return 1
  fi
  if [[ -n $ref_opt && -n $spec_ref && $ref_opt != "$spec_ref" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} --ref ${ref_opt} does not match the ref in the URL (${spec_ref})." >&2
    return 1
  fi
  [[ -n $path_opt ]] && spec_path="$path_opt"
  [[ -n $ref_opt ]] && spec_ref="$ref_opt"
  if [[ -z $spec_path ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} a GitHub install needs --path, the directory that holds the plugin." >&2
    return 1
  fi
  if ! command -v git >/dev/null 2>&1; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git is required to install from GitHub." >&2
    return 1
  fi
  local clone url bundle
  clone="$(mktemp -d "${TMPDIR:-/tmp}/chief-plugin-clone.XXXXXX")" || return 1
  url="https://github.com/${spec_owner}/${spec_repo}.git"
  local -a clone_args=(clone --depth 1)
  [[ -n $spec_ref ]] && clone_args+=(--branch "$spec_ref")
  if ! git "${clone_args[@]}" "$url" "$clone" >/dev/null 2>&1; then
    rm -rf "$clone"
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} could not clone ${url}${spec_ref:+ (ref ${spec_ref})}. The repository must be public." >&2
    return 1
  fi
  bundle="${clone}/${spec_path}"
  if [[ ! -d $bundle ]]; then
    rm -rf "$clone"
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${spec_path} is not a directory in ${spec_owner}/${spec_repo}." >&2
    return 1
  fi
  # The directory itself must be in the clone, not a link out of it.
  local clone_abs bundle_abs
  clone_abs="$(builtin cd -- "$clone" && pwd -P)"
  bundle_abs="$(builtin cd -- "$bundle" && pwd -P)"
  # --path . (the plugin at the repository root) is the clone itself, which is fine.
  if [[ -z $clone_abs || -z $bundle_abs || ( $bundle_abs != "$clone_abs" && $bundle_abs != "$clone_abs"/* ) ]]; then
    rm -rf "$clone"
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${spec_path} in ${spec_owner}/${spec_repo} is a link out of the repository. Nothing was installed." >&2
    return 1
  fi
  __chief_plugin_install_from_dir "$bundle" "$force"
  local install_rc=$?
  rm -rf "$clone"
  return $install_rc
}

# True when <target> may be removed as a user plugin path under <root>.
# A symlink is allowed only as the symlink itself (the caller must not follow it).
# A real directory must resolve inside <root>. Returns 1 otherwise.
function __chief_plugin_delete_allowed() {
  local root="$1" target="$2" root_phys parent phys
  [[ -n "$root" && -n "$target" ]] || return 1
  [[ -e "$target" || -L "$target" ]] || return 1
  root_phys="$(cd "$root" 2>/dev/null && pwd -P)" || return 1
  parent="$(cd "$(dirname "$target")" 2>/dev/null && pwd -P)" || return 1
  [[ "$parent" == "$root_phys" ]] || return 1
  if [[ -L "$target" ]]; then
    return 0
  fi
  if [[ -d "$target" ]]; then
    phys="$(cd "$target" 2>/dev/null && pwd -P)" || return 1
    [[ "$phys" == "$root_phys"/* ]] || return 1
    return 0
  fi
  [[ -f "$target" ]]
}

# Remove a user plugin: the package directory, the flat file, or both.
# Asks first. --yes skips the prompt. A non-interactive shell with no tty
# refuses unless --yes was passed.
function __chief_plugin_delete() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.plugin delete <name> [--yes]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Delete a user plugin from the plugins directory. Removes the package directory
<name>/ when it contains <name>_chief-plugin.sh, the flat file
<name>_chief-plugin.sh, or both after one confirmation. A plugin added with
chief.plugin link is refused; remove that one with chief.plugin unlink.
Core and contrib plugins are refused. A symlink is removed as a symlink and
is not followed. The default answer is no.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  name    User plugin name (lowercase letter, then letters and digits)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --yes           Delete without asking
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.plugin delete weather
  chief.plugin delete weather --yes"
  local name="" yes=false reply dir pkg flat shipped
  local -a targets=()
  while [[ $# -gt 0 ]]; do
    case $1 in
      -\?|--help)
        __chief_help_print "${USAGE}"
        return 0
        ;;
      --yes)
        yes=true
        shift
        ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unknown option: $1" >&2
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        [[ -z $name ]] || { echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unexpected argument: $1" >&2; return 1; }
        name="$1"
        shift
        ;;
    esac
  done
  if [[ -z $name ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} delete requires a plugin name." >&2
    __chief_help_print "${USAGE}"
    return 1
  fi
  name="$(__chief_lower "$name")"
  if [[ "$name" == core.* || "$name" == contrib.* ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} delete only removes a user plugin. Core and contrib plugins stay with Chief." >&2
    return 1
  fi
  if ! __chief_plugin_valid_name "$name"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} '${name}' is not a plugin name (lowercase letter, then letters and digits)." >&2
    return 1
  fi
  for shipped in \
    "${CHIEF_PATH}/libs/core/plugins/${name}${CHIEF_PLUGIN_SUFFIX}" \
    "${CHIEF_PATH}/libs/contrib/plugins/${name}${CHIEF_PLUGIN_SUFFIX}" \
    "${CHIEF_PATH}/libs/core/plugins/${name}/${name}${CHIEF_PLUGIN_SUFFIX}" \
    "${CHIEF_PATH}/libs/contrib/plugins/${name}/${name}${CHIEF_PLUGIN_SUFFIX}"
  do
    if [[ -e "$shipped" || -L "$shipped" ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} delete only removes a user plugin. Core and contrib plugins stay with Chief." >&2
      return 1
    fi
  done
  dir="$(__chief_user_plugins_dir)"
  if [[ -z $dir || ! -d $dir ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} CHIEF_CFG_PLUGINS_PATH is not set." >&2
    return 1
  fi
  pkg="${dir}/${name}"
  flat="${dir}/${name}${CHIEF_PLUGIN_SUFFIX}"
  if [[ -e "${pkg}/${name}${CHIEF_PLUGIN_SUFFIX}" || -L "${pkg}/${name}${CHIEF_PLUGIN_SUFFIX}" ]]; then
    targets+=("$pkg")
  fi
  if [[ -e "$flat" || -L "$flat" ]]; then
    targets+=("$flat")
  fi
  if (( ${#targets[@]} == 0 )); then
    local linked="" extra
    while IFS= read -r extra; do
      [[ -n "$extra" ]] || continue
      if [[ "$(__chief_plugin_entry_id "$extra" 2>/dev/null || true)" == "$name" ]]; then
        linked="$extra"
        break
      fi
    done < <(__chief_plugin_extra_paths)
    if [[ -n "$linked" ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${name} is linked from ${linked}, not the plugins directory. Remove it with: ${CHIEF_COLOR_CYAN}chief.plugin unlink ${name}${CHIEF_NO_COLOR}" >&2
      return 1
    fi
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${name} is not in ${dir}." >&2
    return 1
  fi
  local target
  for target in "${targets[@]}"; do
    if ! __chief_plugin_delete_allowed "$dir" "$target"; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} refused to delete ${target} (it is not inside ${dir})." >&2
      return 1
    fi
  done
  if (( ${#targets[@]} > 1 )); then
    echo "${name} is both a package directory and a flat file. One yes deletes both."
  fi
  if [[ "$yes" != true ]]; then
    if [[ ! -t 0 ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} delete asks before it removes anything. Re-run in a terminal, or pass --yes." >&2
      return 1
    fi
    local shown=""
    for target in "${targets[@]}"; do shown+="${shown:+, }${target/#$HOME/\~}"; done
    echo -ne "${CHIEF_COLOR_YELLOW}Delete the user plugin ${CHIEF_COLOR_CYAN}${name}${CHIEF_COLOR_YELLOW} (${shown})?${CHIEF_NO_COLOR} ([${CHIEF_COLOR_GREEN}y${CHIEF_NO_COLOR}]es or [${CHIEF_COLOR_RED}N${CHIEF_NO_COLOR}]o): "
    read -r reply
    case "$(printf '%s' "$reply" | tr '[:upper:]' '[:lower:]')" in
      y|yes) ;;
      *)
        echo -e "${CHIEF_COLOR_RED}Cancelled.${CHIEF_NO_COLOR}"
        return 1
        ;;
    esac
  fi
  for target in "${targets[@]}"; do
    if ! __chief_plugin_delete_allowed "$dir" "$target"; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} refused to delete ${target} (it is not inside ${dir})." >&2
      return 1
    fi
    if [[ -L "$target" ]]; then
      rm -- "$target" || return 1
    elif [[ -d "$target" ]]; then
      rm -rf -- "$target" || return 1
    else
      rm -f -- "$target" || return 1
    fi
    echo -e "${CHIEF_COLOR_GREEN}Removed${CHIEF_NO_COLOR} ${target}"
  done
}

function __chief_plugin_init() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.plugin init <name>

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Create a user plugin package at <plugins-dir>/<name>/. The package holds
<name>_chief-plugin.sh, README.md, and empty files/, scripts/, and templates/
directories. A flat <name>_chief-plugin.sh in the plugins directory still loads.
init does not replace a plugin that is already there.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  name    New plugin name (lowercase letter, then letters and digits)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_GREEN}Files:${CHIEF_NO_COLOR}
  <name>/<name>_chief-plugin.sh
  <name>/README.md
  <name>/files/.gitkeep
  <name>/scripts/.gitkeep
  <name>/templates/.gitkeep

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.plugin init weather"
  local name=""
  while [[ $# -gt 0 ]]; do
    case $1 in
      -\?|--help)
        __chief_help_print "${USAGE}"
        return 0
        ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unknown option: $1" >&2
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        [[ -z $name ]] || { echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unexpected argument: $1" >&2; return 1; }
        name="$1"
        shift
        ;;
    esac
  done
  if [[ -z $name ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} init requires a plugin name." >&2
    __chief_help_print "${USAGE}"
    return 1
  fi
  __chief_plugin_write_skeleton "$name"
}

# Add one package directory, or one bare plugin file, to CHIEF_CFG_PLUGINS_EXTRA_PATHS and reload.
function __chief_plugin_link() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.plugin link <dir|file> [--yes]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Load a plugin that lives outside the plugins directory. Pass a package folder,
<name>/ holding <name>_chief-plugin.sh, or a bare <name>_chief-plugin.sh file,
the same flat file the plugins directory still loads. Chief adds that path to
CHIEF_CFG_PLUGINS_EXTRA_PATHS on this host (the same write as chief.config set)
and reloads. Running it again with the same path changes nothing.
Pack, install, and delete still use the plugins directory only.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  dir|file   Package folder, or a bare <name>_chief-plugin.sh file. ~ is expanded.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --yes           Don't ask before writing the config
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.plugin link ~/code/mytools
  chief.plugin link ~/code/team_chief-plugin.sh
  chief.plugin link ~/code/mytools --yes"
  local dir="" yes=false phys name root root_phys entry current="" seen=false
  while [[ $# -gt 0 ]]; do
    case $1 in
      -\?|--help) __chief_help_print "${USAGE}"; return 0 ;;
      --yes) yes=true; shift ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unknown option: $1" >&2
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        [[ -z $dir ]] || { echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unexpected argument: $1" >&2; return 1; }
        dir="$1"
        shift
        ;;
    esac
  done
  if [[ -z $dir ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} link requires a package folder or a plugin file." >&2
    __chief_help_print "${USAGE}"
    return 1
  fi
  if [[ "$dir" == "~" ]]; then
    dir="$HOME"
  elif [[ "$dir" == "~/"* ]]; then
    dir="${HOME}/${dir:2}"
  fi
  if [[ -d "$dir" ]]; then
    name="$(__chief_plugin_dir_name "$dir")"
    if ! __chief_plugin_valid_name "$name" || ! __chief_plugin_in_package "$dir" >/dev/null; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${dir} is not a plugin package. It needs ${name}/${name}_chief-plugin.sh, and the folder name has to be a lowercase plugin name." >&2
      return 1
    fi
  elif [[ -f "$dir" ]]; then
    if ! name="$(__chief_plugin_file_id "$dir")"; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${dir} is not a plugin file. A bare file is named <name>_chief-plugin.sh, and <name> is a lowercase plugin name." >&2
      return 1
    fi
  else
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${dir} is not a package folder or a plugin file." >&2
    return 1
  fi
  phys="$(__chief_plugin_entry_abs "$dir")"
  # CHIEF_CFG_PLUGINS_EXTRA_PATHS is split on spaces and colons, so such a path can't be stored.
  if [[ "$phys" == *[[:space:]:]* ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${phys} has a space or a colon, and CHIEF_CFG_PLUGINS_EXTRA_PATHS separates paths with those. Move the plugin, or link it from a path without them (a symlinked folder works)." >&2
    return 1
  fi
  root="$(__chief_user_plugins_dir)"
  if [[ -n "$root" && -d "$root" ]]; then
    root_phys="$(cd "$root" && pwd -P)" || root_phys=""
    if [[ -n "$root_phys" && ( "$phys" == "$root_phys" || "$phys" == "$root_phys"/* ) ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${phys} is already inside the plugins directory. chief.plugin link is for a plugin that lives outside it." >&2
      return 1
    fi
  fi
  while IFS= read -r entry; do
    [[ -n "$entry" ]] || continue
    if __chief_plugin_same_path "$entry" "$phys"; then
      seen=true
    fi
    [[ -n "$current" ]] && current+=" "
    current+="$(__chief_plugin_entry_abs "$entry")"
  done < <(__chief_plugin_extra_paths)
  if $seen; then
    echo -e "${CHIEF_COLOR_YELLOW}Already linked:${CHIEF_NO_COLOR} ${phys}"
    return 0
  fi
  [[ -n "$current" ]] && current+=" "
  current+="$phys"
  if $yes; then
    chief.config set --yes plugins_extra_paths "$current"
  else
    chief.config set plugins_extra_paths "$current"
  fi
}

# Remove one extra path, by plugin name or by folder.
function __chief_plugin_unlink() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.plugin unlink <name|dir|file> [--yes]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Remove a path from CHIEF_CFG_PLUGINS_EXTRA_PATHS and reload. Pass the plugin
name, the package folder, or the bare plugin file chief.plugin link used.
The file on disk is left alone. This does not delete a plugin in the plugins directory.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  name|dir|file   Plugin name, package folder, or bare plugin file

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --yes           Don't ask before writing the config
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.plugin unlink chiefbb
  chief.plugin unlink ~/code/team_chief-plugin.sh --yes"
  local arg="" yes=false entry match="" current="" removed=false
  while [[ $# -gt 0 ]]; do
    case $1 in
      -\?|--help) __chief_help_print "${USAGE}"; return 0 ;;
      --yes) yes=true; shift ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unknown option: $1" >&2
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        [[ -z $arg ]] || { echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unexpected argument: $1" >&2; return 1; }
        arg="$1"
        shift
        ;;
    esac
  done
  if [[ -z $arg ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unlink requires a plugin name or a folder." >&2
    __chief_help_print "${USAGE}"
    return 1
  fi
  if [[ "$arg" == "~" ]]; then
    arg="$HOME"
  elif [[ "$arg" == "~/"* ]]; then
    arg="${HOME}/${arg:2}"
  fi
  while IFS= read -r entry; do
    [[ -n "$entry" ]] || continue
    match=false
    # A plugin name has no slash, so only something with a slash is treated as a path.
    if [[ "$arg" == */* ]]; then
      __chief_plugin_same_path "$entry" "$arg" && match=true
    elif [[ "$(__chief_plugin_entry_id "$entry" 2>/dev/null || true)" == "$arg" ]]; then
      match=true
    fi
    if $match; then
      removed=true
      continue
    fi
    [[ -n "$current" ]] && current+=" "
    current+="$(__chief_plugin_entry_abs "$entry")"
  done < <(__chief_plugin_extra_paths)
  if ! $removed; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${arg} is not a linked plugin. Add one with: ${CHIEF_COLOR_CYAN}chief.plugin link <dir|file>${CHIEF_NO_COLOR}" >&2
    return 1
  fi
  if $yes; then
    chief.config set --yes plugins_extra_paths "$current"
  else
    chief.config set plugins_extra_paths "$current"
  fi
}

function chief.plugin() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [OPTIONS] [plugin_name] [existing_file_path]
       $FUNCNAME enable <name>         Enable a user plugin (e.g. mytools, team)
       $FUNCNAME enable core.<name>    Enable a core plugin (e.g. core.ssl)
       $FUNCNAME disable <name>        Disable a user plugin (e.g. mytools, team)
       $FUNCNAME disable core.<name>   Disable a core plugin (e.g. core.ssl)
       $FUNCNAME enable contrib.<name> Enable a contrib plugin (off by default; e.g. contrib.ddc)
       $FUNCNAME disable contrib.<name> Disable a contrib plugin
       $FUNCNAME status                Show enabled/disabled for core and user plugins
       $FUNCNAME init <name>           Create a <name>/ package (plugin, README, files, scripts, templates)
       $FUNCNAME delete <name>         Delete a user plugin (asks first; --yes skips the prompt)
       $FUNCNAME link <dir|file>       Load a package folder or a bare plugin file outside the plugins directory
       $FUNCNAME unlink <name|path>    Stop loading a linked package or bare plugin file
       $FUNCNAME pack <name>           Pack a user plugin into <name>-chief-plugin.tgz
       $FUNCNAME install <file.tgz>    Install a packed plugin as <plugins-dir>/<name>/
       $FUNCNAME install <github-url> --path <dir>   Install one plugin from a public GitHub repo
       $FUNCNAME repo <git-url>        Adopt a shared plugins repo on this host
       $FUNCNAME update [--force]      Update and reload remote plugins
       $FUNCNAME root                  Change to the plugins directory
       $FUNCNAME dev-help              Alias of chief.help plugin-dev

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Edit a Chief plugin file with automatic reload on changes.
Enable/disable core or user plugins so they are skipped when Chief loads.
Pack and install share a user plugin as a tarball. The package is
<plugins-dir>/<name>/ (<name>_chief-plugin.sh, README.md, files/, scripts/,
templates/). A flat <name>_chief-plugin.sh in the plugins directory still loads.
The archive stores the usage file as README.md.
repo adopts a shared plugins repo. update refreshes a remote one. root opens its directory.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  plugin_name         Name of plugin to edit (without _chief-plugin.sh suffix)
  existing_file_path  No longer supported: symlinks in the plugins directory are not loaded.
                      A plugin that lives elsewhere uses chief.plugin link <dir|file>.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --code, --vscode  Use GUI editor (Cursor if available, else VSCode; set CHIEF_CFG_EDITOR_GUI_CMD to override)
  -?, --help      Show this help

${CHIEF_COLOR_GREEN}User plugins:${CHIEF_NO_COLOR} ${CHIEF_COLOR_BLUE}(editable; core built-in plugins: cf.help plugins)${CHIEF_NO_COLOR}
$(__chief_get_plugins)

${CHIEF_COLOR_MAGENTA}Plugin Naming Convention:${CHIEF_NO_COLOR}
- Package: <name>/<name>_chief-plugin.sh (files/, scripts/, and templates/ stay inside it)
- Flat file: <name>_chief-plugin.sh in the plugins directory still loads
- Plugin id: the text before the first _ in the filename
- Function format: <name>.<function_name>()
- Must be sourced, not executed

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME                    # Edit the df plugin
  $FUNCNAME enable team        # Enable user plugin team
  $FUNCNAME disable core.ssl   # Disable core plugin ssl
  $FUNCNAME status             # List enabled/disabled plugins
  $FUNCNAME mytools            # Edit mytools_chief-plugin.sh
  $FUNCNAME --code df          # Edit df/df_chief-plugin.sh with Cursor/VSCode
  $FUNCNAME init weather       # Create weather/weather_chief-plugin.sh and README.md
  $FUNCNAME delete weather     # Ask, then delete the weather package or flat file
  $FUNCNAME link ~/code/mytools               # Load that package without copying it
  $FUNCNAME link ~/code/team_chief-plugin.sh  # Load a bare plugin file the same way
  $FUNCNAME unlink chiefbb                    # Stop loading the linked plugin
  $FUNCNAME pack weather       # Pack the weather package
  $FUNCNAME install ./weather-chief-plugin.tgz
  $FUNCNAME install https://github.com/example/tools --path plugins/weather
  $FUNCNAME repo git@github.com:you/plugins.git
  $FUNCNAME repo git@github.com:you/dotfiles.git --path bash/plugins
  $FUNCNAME update
  $FUNCNAME root
  $FUNCNAME repo -?                # Help for adopting a shared repo

${CHIEF_COLOR_BLUE}Features:${CHIEF_NO_COLOR}
- Opens in your configured editor (respects CHIEF_CFG_DEFAULT_EDITOR_PATH, \$EDITOR)
- Cursor/VSCode support with --code/--vscode flag (Cursor preferred if in PATH)
- Automatically reloads plugin on save
- Creates new plugin from template if the plugin file does not exist yet
- A symlink in the plugins directory is not loaded; chief.plugin status marks it. Use
  chief.plugin link on the package folder or the bare <name>_chief-plugin.sh file instead.
"

  # --- Enable/disable/status subcommands (no options before the subcommand) ---
  if [[ $# -gt 0 ]]; then
    local subcmd=$(echo "$1" | tr '[:upper:]' '[:lower:]')
    case "$subcmd" in
      enable)
        shift
        if [[ -z "$1" ]]; then
          echo -e "${CHIEF_COLOR_RED}Error: ${CHIEF_NO_COLOR}chief.plugin enable requires a plugin name (e.g. team or core.ssl)"
          return 1
        fi
        local name="$1"
        local module="user"
        if [[ "$name" == core.* ]]; then
          module="core"
          name="${name#core.}"
        elif [[ "$name" == contrib.* ]]; then
          module="contrib"
          name="${name#contrib.}"
        fi
        __chief_plugin_enable_disable "$module" "$name" "enable"
        return
        ;;
      disable)
        shift
        if [[ -z "$1" ]]; then
          echo -e "${CHIEF_COLOR_RED}Error: ${CHIEF_NO_COLOR}chief.plugin disable requires a plugin name (e.g. team or core.ssl)"
          return 1
        fi
        local name="$1"
        local module="user"
        if [[ "$name" == core.* ]]; then
          module="core"
          name="${name#core.}"
        elif [[ "$name" == contrib.* ]]; then
          module="contrib"
          name="${name#contrib.}"
        fi
        __chief_plugin_enable_disable "$module" "$name" "disable"
        return
        ;;
      dev-help)   # the same guide as chief.help plugin-dev
        __chief_plugin_dev_help
        return
        ;;
      init)
        shift
        __chief_plugin_init "$@"
        return
        ;;
      delete)
        shift
        __chief_plugin_delete "$@"
        return
        ;;
      link)
        shift
        __chief_plugin_link "$@"
        return
        ;;
      unlink)
        shift
        __chief_plugin_unlink "$@"
        return
        ;;
      pack)
        shift
        __chief_plugin_pack "$@"
        return
        ;;
      install)
        shift
        __chief_plugin_install "$@"
        return
        ;;
      repo)
        shift
        __chief_plugin_repo "$@"
        return
        ;;
      update)
        shift
        __chief_plugin_update "$@"
        return
        ;;
      root)
        shift
        __chief_plugin_root "$@"
        return
        ;;
      status|list)
        shift
        local core_all core_disabled user_all user_disabled c_fmt cdis_fmt u_fmt udis_fmt
        core_all=$(__chief_get_core_plugins)
        user_all=$(__chief_get_plugins)
        core_disabled="$(__chief_get_core_plugins_disabled)"
        user_disabled="$(__chief_plugin_normalize_disabled_list "${CHIEF_CFG_PLUGINS_DISABLED_USER:-}")"
        c_fmt="$(__chief_format_plugin_list "${core_all:-}")"
        cdis_fmt="$(__chief_format_plugin_list "${core_disabled:-}")"
        u_fmt="$(__chief_format_plugin_list "${user_all:-}")"
        udis_fmt="$(__chief_format_plugin_list "${user_disabled:-}")"
        echo -e "${CHIEF_COLOR_GREEN}Core (built-in):${CHIEF_NO_COLOR}"
        echo -e "  Enabled:  ${CHIEF_COLOR_CYAN}${c_fmt:-<none>}${CHIEF_NO_COLOR}"
        echo -e "  Disabled: ${CHIEF_COLOR_YELLOW}${cdis_fmt:-<none>}${CHIEF_NO_COLOR}"
        echo
        local k_fmt kdis_fmt
        k_fmt="$(__chief_format_plugin_list "$(__chief_get_contrib_plugins enabled)")"
        kdis_fmt="$(__chief_format_plugin_list "$(__chief_get_contrib_plugins disabled)")"
        echo -e "${CHIEF_COLOR_GREEN}Contrib (shipped, off by default):${CHIEF_NO_COLOR}"
        echo -e "  Enabled:  ${CHIEF_COLOR_CYAN}${k_fmt:-<none>}${CHIEF_NO_COLOR}"
        echo -e "  Disabled: ${CHIEF_COLOR_YELLOW}${kdis_fmt:-<none>}${CHIEF_NO_COLOR}"
        echo
        echo -e "${CHIEF_COLOR_GREEN}User plugins:${CHIEF_NO_COLOR}"
        echo -e "  Enabled:  ${CHIEF_COLOR_CYAN}${u_fmt:-<none>}${CHIEF_NO_COLOR}"
        echo -e "  Disabled: ${CHIEF_COLOR_YELLOW}${udis_fmt:-<none>}${CHIEF_NO_COLOR}"
        local where_out
        where_out="$(__chief_plugin_status_where 2>/dev/null)" || true
        if [[ -n "$where_out" ]]; then
          echo
          echo -e "  ${CHIEF_COLOR_GREEN}Where:${CHIEF_NO_COLOR}"
          printf '%s\n' "$where_out"
        fi
        echo
        echo -e "${CHIEF_COLOR_BLUE}Use ${CHIEF_NO_COLOR}chief.plugin enable|disable <name>${CHIEF_COLOR_BLUE} or ${CHIEF_NO_COLOR}core.<name>${CHIEF_COLOR_BLUE}."
        echo -e "${CHIEF_COLOR_BLUE}For example, notes, core.ssl, or contrib.ddc. Config updated; Chief reloads.${CHIEF_NO_COLOR}"
        return
        ;;
    esac
  fi

  # Parse arguments for edit flow
  local use_vscode=""
  local plugin_name=""
  local existing_path=""

  while [[ $# -gt 0 ]]; do
    case $1 in
      -\?|--help)
        __chief_help_print "${USAGE}"
        return 0
        ;;
      --code|--vscode)
        use_vscode="vscode"
        shift
        ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error: Unknown option: $1${CHIEF_NO_COLOR}"
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        plugin_name="$1"
        shift
        if [[ $# -gt 0 && $1 != -* ]]; then
          existing_path="$1"
          shift
        fi
        ;;
    esac
  done

  # Determine plugin name
  if [[ -z "$plugin_name" ]]; then
    plugin_name="df"
  fi

  __chief_edit_plugin "$plugin_name" "$use_vscode" "$existing_path"
}

function chief.bash_profile() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [options]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Edit your ~/.bash_profile file with automatic reload on changes.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -r, --reload      Reload ~/.bash_profile without editing
  -?, --help        Show this help

${CHIEF_COLOR_GREEN}What is .bash_profile:${CHIEF_NO_COLOR}
- Login shell initialization script
- Executed when you start a new terminal session
- Contains environment variables, aliases, functions
- Preferred over .bashrc for login shells

${CHIEF_COLOR_BLUE}Features:${CHIEF_NO_COLOR}
- Opens in your configured editor (CHIEF_CFG_DEFAULT_EDITOR_PATH or \$EDITOR)
- Automatically sources file on save
- Detects and reports syntax errors
- Creates file if it doesn't exist

${CHIEF_COLOR_MAGENTA}Best Practices:${CHIEF_NO_COLOR}
- Put personal variables here (not in shared plugins)
- Set PATH modifications
- Configure personal aliases and functions
- Source other configuration files

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME                        # Edit ~/.bash_profile
  $FUNCNAME -r                     # Reload ~/.bash_profile
  $FUNCNAME --reload               # Reload ~/.bash_profile

${CHIEF_COLOR_YELLOW}File Location:${CHIEF_NO_COLOR}
~/.bash_profile
"

  # Parse options
  while [[ $# -gt 0 ]]; do
    case $1 in
      -r|--reload)
        if [[ -f "$HOME/.bash_profile" ]]; then
          echo -e "${CHIEF_COLOR_BLUE}Reloading ~/.bash_profile...${CHIEF_NO_COLOR}"
          source "$HOME/.bash_profile"
          echo -e "${CHIEF_COLOR_GREEN}Successfully reloaded ~/.bash_profile${CHIEF_NO_COLOR}"
        else
          echo -e "${CHIEF_COLOR_YELLOW}Warning: ~/.bash_profile does not exist${CHIEF_NO_COLOR}"
          return 1
        fi
        return
        ;;
      -\?|--help)
        __chief_help_print "${USAGE}"
        return
        ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error: Unknown option: $1${CHIEF_NO_COLOR}"
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        echo -e "${CHIEF_COLOR_RED}Error: Unexpected argument: $1${CHIEF_NO_COLOR}"
        __chief_help_print "${USAGE}"
        return 1
        ;;
    esac
    shift
  done

  # Always reloads on save (unlike chief.edit-file, which only reloads Chief files).
  __chief_edit_file "$HOME/.bash_profile" "" "source"
}

function chief.bashrc() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [options]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Edit your ~/.bashrc file with automatic reload on changes.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -r, --reload      Reload ~/.bashrc without editing
  -?, --help        Show this help

${CHIEF_COLOR_GREEN}What is .bashrc:${CHIEF_NO_COLOR}
- Non-login shell initialization script
- Executed for interactive non-login shells
- Contains aliases, functions, and interactive settings
- Sourced by terminal multiplexers and some terminals

${CHIEF_COLOR_BLUE}Features:${CHIEF_NO_COLOR}
- Opens in your configured editor (CHIEF_CFG_DEFAULT_EDITOR_PATH or \$EDITOR)
- Automatically sources file on save
- Detects and reports syntax errors
- Creates file if it doesn't exist

${CHIEF_COLOR_MAGENTA}Usage Notes:${CHIEF_NO_COLOR}
- .bash_profile is preferred for login shells (Chief recommendation)
- .bashrc is better for non-login interactive shells
- Some systems source .bashrc from .bash_profile

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME                        # Edit ~/.bashrc
  $FUNCNAME -r                     # Reload ~/.bashrc
  $FUNCNAME --reload               # Reload ~/.bashrc

${CHIEF_COLOR_YELLOW}File Location:${CHIEF_NO_COLOR}
~/.bashrc

${CHIEF_COLOR_BLUE}Recommendation:${CHIEF_NO_COLOR}
Use chief.bash_profile for most Chief and personal configurations.
"

  # Parse options
  while [[ $# -gt 0 ]]; do
    case $1 in
      -r|--reload)
        if [[ -f "$HOME/.bashrc" ]]; then
          echo -e "${CHIEF_COLOR_BLUE}Reloading ~/.bashrc...${CHIEF_NO_COLOR}"
          source "$HOME/.bashrc"
          echo -e "${CHIEF_COLOR_GREEN}Successfully reloaded ~/.bashrc${CHIEF_NO_COLOR}"
        else
          echo -e "${CHIEF_COLOR_YELLOW}Warning: ~/.bashrc does not exist${CHIEF_NO_COLOR}"
          return 1
        fi
        return
        ;;
      -\?|--help)
        __chief_help_print "${USAGE}"
        return
        ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error: Unknown option: $1${CHIEF_NO_COLOR}"
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        echo -e "${CHIEF_COLOR_RED}Error: Unexpected argument: $1${CHIEF_NO_COLOR}"
        __chief_help_print "${USAGE}"
        return 1
        ;;
    esac
    shift
  done

  # Always reloads on save (unlike chief.edit-file, which only reloads Chief files).
  __chief_edit_file "$HOME/.bashrc" "" "source"
}

function chief.profile() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [options]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Edit your ~/.profile file with automatic reload on changes.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -r, --reload      Reload ~/.profile without editing
  -?, --help        Show this help

${CHIEF_COLOR_GREEN}What is .profile:${CHIEF_NO_COLOR}
- POSIX-compliant shell initialization script
- Executed by login shells (bash, dash, zsh, etc.)
- Contains environment variables and paths
- Most portable shell configuration file

${CHIEF_COLOR_BLUE}Features:${CHIEF_NO_COLOR}
- Opens in your configured editor (CHIEF_CFG_DEFAULT_EDITOR_PATH or \$EDITOR)
- Automatically sources file on save
- Detects and reports syntax errors
- Creates file if it doesn't exist

${CHIEF_COLOR_MAGENTA}Compatibility:${CHIEF_NO_COLOR}
- Works with any POSIX-compliant shell
- Avoid bash-specific features in this file
- Use for environment variables and paths
- Shell-agnostic configurations

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME                        # Edit ~/.profile
  $FUNCNAME -r                     # Reload ~/.profile
  $FUNCNAME --reload               # Reload ~/.profile

${CHIEF_COLOR_YELLOW}File Location:${CHIEF_NO_COLOR}
~/.profile

${CHIEF_COLOR_BLUE}Best Practice:${CHIEF_NO_COLOR}
Use ~/.profile for cross-shell environment settings and ~/.bash_profile for bash-specific configurations.
"

  # Parse options
  while [[ $# -gt 0 ]]; do
    case $1 in
      -r|--reload)
        if [[ -f "$HOME/.profile" ]]; then
          echo -e "${CHIEF_COLOR_BLUE}Reloading ~/.profile...${CHIEF_NO_COLOR}"
          source "$HOME/.profile"
          echo -e "${CHIEF_COLOR_GREEN}Successfully reloaded ~/.profile${CHIEF_NO_COLOR}"
        else
          echo -e "${CHIEF_COLOR_YELLOW}Warning: ~/.profile does not exist${CHIEF_NO_COLOR}"
          return 1
        fi
        return
        ;;
      -\?|--help)
        __chief_help_print "${USAGE}"
        return
        ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error: Unknown option: $1${CHIEF_NO_COLOR}"
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        echo -e "${CHIEF_COLOR_RED}Error: Unexpected argument: $1${CHIEF_NO_COLOR}"
        __chief_help_print "${USAGE}"
        return 1
        ;;
    esac
    shift
  done

  # Always reloads on save (unlike chief.edit-file, which only reloads Chief files).
  __chief_edit_file "$HOME/.profile" "" "source"
}

# ---- Tab completion (Bash 4+) ----
# One function completes every chief.* command and its alias form (e.g. cf.*). Options
# are read from each command's own code (its help text and case patterns), never by
# running it. A few commands know their arguments: config-set (setting names, then
# values), plugin (subcommands, plugin names) and shared (profile, config). Anything
# else falls back to file names. Plugins add words for their own commands with
# chief.complete. Off unless CHIEF_CFG_COMPLETION=true.

# The setting names chief.config set takes, lowercase, from Chief's template.
function __chief_complete_settings() {
  local tpl="${CHIEF_PATH}/templates/chief_config_template.sh" v
  [[ -f "$tpl" ]] || return 0
  while IFS= read -r v; do
    [[ "$1" == shared && " ${CHIEF_LOCAL_ONLY_SETTINGS} " == *" ${v} "* ]] && continue
    v="${v#CHIEF_CFG_}"
    __chief_lower "$v"
  done < <(grep -oE '^CHIEF_CFG_[A-Z0-9_]+' "$tpl")
}

# Values chief.config set can take for one setting (lowercase name): true/false for a
# true/false setting, else the listed choices. Nothing for paths and free text, so
# file names complete instead.
function __chief_complete_setting_values() {
  local var tpl="${CHIEF_PATH}/templates/chief_config_template.sh" desc w out=""
  var="CHIEF_CFG_$(echo "$1" | tr '[:lower:]-' '[:upper:]_')"
  desc="$(__chief_setting_values "$var")"
  if [[ -z "$desc" ]]; then
    [[ -f "$tpl" ]] && grep -qE "^${var}=\"?(true|false)\"?\$" "$tpl" && echo "true false"
    return 0
  fi
  case "$desc" in
    "any of: "*)
      desc="${desc#any of: }"
      echo "${desc%% (*}" ;;
    *" | "*)
      # Each choice is one word; a note in parentheses or a <placeholder> is not a value.
      desc="$(echo "$desc" | sed -E 's/ *\([^)]*\)//g')"
      while IFS= read -r w; do
        [[ "$w" =~ ^[a-z0-9][a-z0-9_-]*$ ]] && out+="${out:+ }$w"
      done <<<"${desc// | /$'\n'}"
      echo "$out" ;;
  esac
}

# The user plugin names (what chief.plugin enable/disable/delete/pack take).
function __chief_complete_user_plugins() {
  local dir="${CHIEF_CFG_PLUGINS_PATH:-}" f
  if [[ ${CHIEF_CFG_PLUGINS_TYPE:-} == remote && -n ${CHIEF_CFG_PLUGINS_GIT_PATH:-} ]]; then
    dir="${dir}/${CHIEF_CFG_PLUGINS_GIT_PATH}"
  fi
  [[ -n "$dir" && -d "$dir" ]] || return 0
  while IFS= read -r f; do
    f="${f##*/}"
    echo "${f%_chief-plugin.sh}"
  done < <(__chief_plugin_files "$dir")
}

# Core or contrib plugin names, with their prefix (core.ssl, contrib.ddc).
function __chief_complete_builtin_plugins() {
  local f
  for f in "${CHIEF_PATH}/libs/$1/plugins/"*_chief-plugin.sh; do
    [[ -f "$f" ]] || continue
    f="${f##*/}"
    echo "$1.${f%_chief-plugin.sh}"
  done
}

# The --options a command takes, read from its code and cached until the next reload.
function __chief_complete_options() {
  local cmd="$1" key
  key="__CHIEF_COMPLETE_OPTS_${cmd//[^a-zA-Z0-9_]/_}"
  if [[ -z "${!key+x}" ]]; then
    # A case branch that only prints an error (an option kept to point elsewhere) is left out.
    printf -v "$key" '%s' "$(declare -f "$cmd" 2>/dev/null \
      | awk '{ l[NR] = $0 } END { for (i = 1; i <= NR; i++) {
          if (l[i] ~ /^[[:space:]]+[-a-z?| ]*--[a-z][^)]*\)[[:space:]]*$/ && l[i+1] ~ /Error/) continue
          print l[i] } }' \
      | grep -E -- '^[[:space:]]+[-a-z?| ]*--[a-z][^)]*\)[[:space:]]*$|^[[:space:]]*(-[a-zA-Z?], )?--[a-z][a-z0-9-]*' \
      | grep -oE -- '(^|[ |(])--[a-z][a-z0-9-]*' | grep -oE -- '--[a-z0-9-]+' | sort -u | tr '\n' ' ')"
  fi
  echo "${!key}"
}

# The words a command's help lists under Categories:, Commands: or Subcommands: (the first
# Next patch, minor and major after the version in VERSION (or $1). No network.
function __chief_complete_versions() {
  local ver ma mi pa
  ver="${1:-}"
  [[ -n "$ver" ]] || ver="$(grep -o 'CHIEF_VERSION="[^"]*"' "${CHIEF_PATH}/VERSION" 2>/dev/null | head -1 | cut -d'"' -f2)"
  ver="${ver%-dev}"
  [[ "$ver" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] || return 0
  ma="${BASH_REMATCH[1]}" mi="${BASH_REMATCH[2]}" pa="${BASH_REMATCH[3]}"
  echo "v${ma}.${mi}.$((pa + 1)) v${ma}.$((mi + 1)).0 v$((ma + 1)).0.0"
}

# Host names from ~/.ssh/config (Host lines) and known_hosts. No network.
function __chief_complete_ssh_hosts() {
  local f h out="" known="${HOME}/.ssh/known_hosts"
  f="${HOME}/.ssh/config"
  if [[ -r "$f" ]]; then
    while read -r h; do
      [[ -n "$h" && "$h" != "*" && "$h" != *"?"* && "$h" != *"*"* ]] || continue
      [[ " $out " == *" $h "* ]] || out+="${out:+ }$h"
    done < <(awk 'BEGIN{IGNORECASE=1} /^[[:space:]]*Host[[:space:]]+/ {
      for (i = 2; i <= NF; i++) {
        if ($i ~ /^#/) break
        if ($i != "*" && $i !~ /[?*]/) print $i
      }
    }' "$f" 2>/dev/null)
  fi
  if [[ -r "$known" ]]; then
    while read -r h; do
      [[ -n "$h" ]] || continue
      [[ " $out " == *" $h "* ]] || out+="${out:+ }$h"
    done < <(awk -F'[, ]' '/^[^#|]/{print $1}' "$known" 2>/dev/null | sed 's/^\[//;s/\]:[0-9]*$//' | head -200)
  fi
  echo "$out"
}

# Key names chief.ssh_load-keys / chief.ssh_host-key would use (*.key in the keys dir).
function __chief_complete_ssh_keys() {
  local dir f name out=""
  dir="$(__chief_ssh_keys_path 2>/dev/null)" || return 0
  [[ -d "$dir" ]] || return 0
  for f in "$dir"/*.key; do
    [[ -e "$f" || -L "$f" ]] || continue
    name="${f##*/}"
    out+="${out:+ }${name} ${name%.key}"
  done
  echo "$out"
}

# Local branches, or tags, or remotes. Quiet outside a git checkout. No network.
# Usage: __chief_complete_git <branches|tags|remotes>
function __chief_complete_git() {
  local kind="${1:-branches}" out=""
  git rev-parse --git-dir >/dev/null 2>&1 || return 0
  case "$kind" in
    branches) out="$(git for-each-ref --format='%(refname:short)' refs/heads 2>/dev/null)" ;;
    tags) out="$(git for-each-ref --format='%(refname:short)' refs/tags 2>/dev/null)" ;;
    remotes) out="$(git remote 2>/dev/null)" ;;
  esac
  echo "$out" | tr '\n' ' '
}

# kubeconfig context names (kubectl, else oc). No network beyond local config read.
function __chief_complete_k8s_contexts() {
  local cli out=""
  if command -v kubectl >/dev/null 2>&1; then
    cli=kubectl
  elif command -v oc >/dev/null 2>&1; then
    cli=oc
  else
    return 0
  fi
  out="$("$cli" config get-contexts -o name 2>/dev/null)" || return 0
  echo "$out" | tr '\n' ' '
}

# Namespaces in the current context. Needs a reachable API; quiet on failure.
function __chief_complete_k8s_namespaces() {
  local cli out=""
  if command -v kubectl >/dev/null 2>&1; then
    cli=kubectl
  elif command -v oc >/dev/null 2>&1; then
    cli=oc
  else
    return 0
  fi
  # An unreachable API used to make Tab wait with no limit. Two seconds, then no names.
  if command -v timeout >/dev/null 2>&1; then
    out="$(timeout 2 "$cli" get ns -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null)" || return 0
  else
    out="$("$cli" get ns -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null)" || return 0
  fi
  echo "$out" | tr '\n' ' '
}

# word of each indented line), read once per session. For the command's first argument.
function __chief_complete_help_words() {
  local cmd="$1" key
  key="__CHIEF_COMPLETE_HELPW_${cmd//[^a-zA-Z0-9_]/_}"
  if [[ -z "${!key+x}" ]]; then
    printf -v "$key" '%s' "$("$cmd" -? 2>/dev/null </dev/null | awk '
      { gsub(/\033\[[0-9;]*m/, "") }
      /^(Categories|Commands|Subcommands):/ { inl = 1; next }
      inl && /^  [a-z][a-z0-9_-]*( |$)/ { printf "%s ", $1; next }
      inl && !/^  / { inl = 0 }')"
  fi
  echo "${!key}"
}

# Command-name completion for chief.* (and the alias prefix). Bash's own command
# completion runs compgen -c, which stats every directory on PATH. On WSL that
# includes /mnt/c (Windows), and one Tab takes tens of seconds. Function names
# are already in this shell. Other command names still use Bash's completion.
function __chief_complete_initial() {
  local cur="${COMP_WORDS[COMP_CWORD]}" prefix
  COMPREPLY=()
  prefix="$(__chief_get_command_prefix)"
  if [[ "$cur" != chief.* && ( -z "$prefix" || "$prefix" == chief. || "$cur" != "$prefix"* ) ]]; then
    return 0
  fi
  COMPREPLY=($(compgen -A function -- "$cur"))
}

function __chief_complete() {
  local cmd="${COMP_WORDS[0]}" cur="${COMP_WORDS[COMP_CWORD]}" base key words="" pre="" i w
  local -a args=()
  COMPREPLY=()
  # "name=value": Bash usually splits at "=", so the value is its own word.
  [[ "$cur" == "=" ]] && cur=""
  if [[ "$cur" == *=* ]]; then
    pre="${cur%%=*}="
    cur="${cur#*=}"
  fi
  # The words before this one, without options and "=".
  for ((i = 1; i < COMP_CWORD; i++)); do
    w="${COMP_WORDS[i]}"
    [[ "$w" == -* || "$w" == "=" ]] && continue
    args+=("$w")
  done
  [[ -n "$pre" ]] && args+=("${pre%=}")
  # The alias form (cf.config) completes like chief.config.
  base="$cmd"
  [[ "$cmd" != chief.* ]] && declare -F "chief.${cmd#*.}" >/dev/null && base="chief.${cmd#*.}"

  # chief.config, chief.secrets and chief.release: a subcommand's options come from the function behind it.
  local optsrc="$base"
  if [[ "$base" == chief.config ]]; then
    case "${args[0]:-}" in
      set)
        # set --list hands its options to chief.config list.
        if [[ " ${COMP_WORDS[*]} " == *" --list "* || " ${COMP_WORDS[*]} " == *" -l "* ]]; then
          optsrc=__chief_config_list
        else
          optsrc=__chief_config_set_cmd
        fi ;;
      update) optsrc=__chief_config_update_cmd ;;
      migrate) optsrc=__chief_config_migrate_cmd ;;
      shared) optsrc=__chief_shared_config_command ;;
      profile) optsrc=__chief_shared_profile_edit ;;
      list) optsrc=__chief_config_list ;;
    esac
  elif [[ ( "$base" == chief.secrets || "$base" == chief.release ) && -n "${args[0]:-}" ]]; then
    optsrc="__chief_${base#chief.}_cmd_${args[0]}"
    declare -F "$optsrc" >/dev/null || optsrc=""
  fi

  # Value after --next (release versions): the previous word is --next.
  # Subcommands that take only options (no file, name or version): a plain Tab offers them
  # too, since there's nothing else to complete. Ones that take a file keep path completion.
  local opts_only=" chief.config:list chief.config:update chief.config:migrate chief.config:shared chief.config:profile chief.release:prepare chief.release:publish chief.release:pages "
  if [[ "${COMP_WORDS[COMP_CWORD-1]:-}" == --next ]]; then
    words="$(__chief_complete_versions)"
  elif [[ "$base" == chief.release && "${COMP_WORDS[COMP_CWORD-1]:-}" == --track ]]; then
    words="main dev"
  elif [[ "$cur" != -* && -n "$optsrc" && -n "${args[0]:-}" && "$opts_only" == *" $base:${args[0]} "* ]]; then
    # Not ones already on the line, nor --help (it's on -? anyway).
    for w in $(__chief_complete_options "$optsrc"); do
      [[ "$w" == --help || " ${COMP_WORDS[*]} " == *" $w "* ]] || words+=" $w"
    done
  elif [[ "$cur" == -* ]]; then
    [[ -n "$optsrc" ]] && words="$(__chief_complete_options "$optsrc")"
    # chief.secrets edit/load parse their options in __chief_secrets_file_<command>.
    if [[ -z "$words" && "$base" == chief.secrets ]] && declare -F "__chief_secrets_file_${args[0]:-}" >/dev/null; then
      words="$(__chief_complete_options "__chief_secrets_file_${args[0]}")"
    fi
    # Options given to chief.complete count too (a command that hands its options to a helper).
    key="__CHIEF_COMPLETE_WORDS_${cmd//[^a-zA-Z0-9_]/_}"
    [[ -z "${!key:-}" ]] && key="__CHIEF_COMPLETE_WORDS_${base//[^a-zA-Z0-9_]/_}"
    for w in ${!key:-}; do [[ "$w" == -* && " $words " != *" $w "* ]] && words+=" $w"; done
  else
    case "$base" in
      chief.config)
        if (( ${#args[@]} == 0 )); then
          words="set update migrate list shared profile"
        elif [[ "${args[0]}" == set && ( " ${COMP_WORDS[*]} " == *" --list "* || " ${COMP_WORDS[*]} " == *" -l "* ) ]]; then
          # set --list hands its options to chief.config list: offer them on a plain Tab too.
          for w in $(__chief_complete_options __chief_config_list); do
            [[ " ${COMP_WORDS[*]} " == *" $w "* ]] || words+=" $w"
          done
        elif [[ "${args[0]}" == set ]]; then
          case ${#args[@]} in
          1)
            if [[ " ${COMP_WORDS[*]} " == *" --shared "* || " ${COMP_WORDS[*]} " == *" --personal "* ]]; then
              words="$(__chief_complete_settings shared)"
            else
              words="$(__chief_complete_settings)"
            fi ;;
          2) words="$(__chief_complete_setting_values "${args[1]}")" ;;
          esac
        fi ;;
      chief.secrets)
        (( ${#args[@]} == 0 )) && words="edit load save status forget" ;;
      chief.release)
        if (( ${#args[@]} == 0 )); then
          words="status prepare publish retarget pages notes"
        elif [[ "${args[0]}" == retarget && ${#args[@]} -eq 1 ]]; then
          words="$(__chief_complete_versions)"
        fi ;;
      chief.ssh_host-key)
        case ${#args[@]} in
          0) words="$(__chief_complete_ssh_hosts)" ;;
          1) words="$(__chief_complete_ssh_keys)" ;;
        esac ;;
      chief.git_delete-branch|chief.git_rename-branch)
        (( ${#args[@]} < 2 )) && words="$(__chief_complete_git branches)" ;;
      chief.git_delete-tag)
        (( ${#args[@]} == 0 )) && words="$(__chief_complete_git tags)" ;;
      chief.k8s_use|chief.k8s_ctx)
        if [[ "${COMP_WORDS[COMP_CWORD-1]:-}" == -n || "${COMP_WORDS[COMP_CWORD-1]:-}" == --namespace ]]; then
          words="$(__chief_complete_k8s_namespaces)"
        elif (( ${#args[@]} == 0 )); then
          words="$(__chief_complete_k8s_contexts)"
        fi ;;
      chief.k8s_ns)
        (( ${#args[@]} == 0 )) && words="list $(__chief_complete_k8s_namespaces)" ;;
      chief.plugin)
        case ${#args[@]} in
          0) words="enable disable status list init delete link unlink pack install repo update root dev-help $(__chief_complete_user_plugins)" ;;
          1)
            case "${args[0]}" in
              enable|disable)
                words="$(__chief_complete_user_plugins) $(__chief_complete_builtin_plugins core) $(__chief_complete_builtin_plugins contrib)" ;;
              delete|pack|unlink) words="$(__chief_complete_user_plugins)" ;;
            esac ;;
        esac ;;
      *)
        key="__CHIEF_COMPLETE_WORDS_${cmd//[^a-zA-Z0-9_]/_}"
        [[ -z "${!key:-}" ]] && key="__CHIEF_COMPLETE_WORDS_${base//[^a-zA-Z0-9_]/_}"
        words="${!key:-}"
        # A word already typed after the command isn't offered again (cg.term help<Tab> stays put).
        if [[ -n "$words" && ${#args[@]} -gt 0 ]]; then
          local kept="" seen
          for w in $words; do
            for seen in "${args[@]}"; do [[ "$w" == "$seen" ]] && continue 2; done
            kept+=" $w"
          done
          words="${kept# }"
        fi
        # The first word: the list the command's own help names (Categories:, Commands:), e.g. chief.help.
        [[ -z "$words" && ${#args[@]} -eq 0 && "$base" == chief.* ]] && words="$(__chief_complete_help_words "$base")" ;;
    esac
  fi
  [[ -z "$words" ]] && return 0
  COMPREPLY=($(compgen -W "$words" -- "$cur"))
  if [[ -n "$pre" ]]; then
    for i in "${!COMPREPLY[@]}"; do COMPREPLY[i]="${pre}${COMPREPLY[i]}"; done
  fi
  return 0
}

# Register the completion for every chief.* command and its alias form. A command that
# already has a completion someone else set (you, bash-completion) keeps it.
function __chief_complete_register() {
  (( ${CHIEF_TEST_BASH_VERSINFO_MAJOR:-${BASH_VERSINFO[0]:-0}} >= 4 )) || return 0
  local prefix f spec
  # Turned off (the default): remove the completions Chief set, keep everyone else's.
  if ! __chief_true "${CHIEF_CFG_COMPLETION:-false}"; then
    while read -r spec; do
      [[ "$spec" == *" -F __chief_complete "* ]] && complete -r "${spec##* }" 2>/dev/null
    done < <(complete -p 2>/dev/null)
    [[ "$(complete -p -I 2>/dev/null)" == *"__chief_complete_initial"* ]] && complete -r -I 2>/dev/null
    return 0
  fi
  # Options are read again after a reload, in case a command changed.
  unset "${!__CHIEF_COMPLETE_OPTS_@}" "${!__CHIEF_COMPLETE_HELPW_@}" 2>/dev/null
  prefix="$(__chief_get_command_prefix)"
  # Every existing completion in one read, not one "complete -p" per command.
  local -A others=()
  while read -r spec; do
    [[ "$spec" == *" __chief_complete "* ]] || others["${spec##* }"]=1
  done < <(complete -p 2>/dev/null)
  for f in $(compgen -A function chief.) $([[ "$prefix" != chief. ]] && compgen -A function "$prefix"); do
    [[ -n "${others[$f]:-}" ]] && continue
    complete -o default -F __chief_complete "$f"
  done
  # Plugin commands registered with chief.complete.
  for f in "${!__CHIEF_COMPLETE_CMD_@}"; do
    [[ -n "${!f}" ]] && complete -o default -F __chief_complete "${!f}"
  done
  # WSL only: complete the command name from this shell's functions, not PATH.
  # Leave a completion someone else set for the initial word alone.
  if __chief_is_wsl; then
    spec="$(complete -p -I 2>/dev/null || true)"
    if [[ -z "$spec" || "$spec" == *"__chief_complete_initial"* ]]; then
      complete -I -o bashdefault -F __chief_complete_initial
    fi
  fi
  return 0
}

function chief.complete() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <command> <word>...

${CHIEF_COLOR_RED}Not for the prompt:${CHIEF_NO_COLOR} a helper for plugin files. Call it in your plugin file
(<name>_chief-plugin.sh, opened with chief.plugin <name>), on its own line right after the function
it completes. At the prompt it works only until this shell closes.

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Add tab completion for a command, usually one of your plugin's. Pressing Tab after the
command offers these words. Options (--name) the command shows in its help, or matches
in a case statement, complete too; so do the words you give that start with -, when you
type a -. Needs Bash 4 or later.
It still applies after chief.reload.
Completion is off until you turn it on: chief.config set completion true

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help    Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.complete mytools.vm start stop status
  chief.complete chief.mytool list show --verbose
"
  if [[ $# -lt 2 || "$1" == "-?" || "$1" == "--help" ]]; then
    __chief_help_print "${USAGE}"
    [[ "$1" == "-?" || "$1" == "--help" ]] && return 0
    return 1
  fi
  local cmd="$1" key
  shift
  key="${cmd//[^a-zA-Z0-9_]/_}"
  printf -v "__CHIEF_COMPLETE_WORDS_${key}" '%s' "$*"
  printf -v "__CHIEF_COMPLETE_CMD_${key}" '%s' "$cmd"
  (( ${CHIEF_TEST_BASH_VERSINFO_MAJOR:-${BASH_VERSINFO[0]:-0}} >= 4 )) || return 0
  __chief_true "${CHIEF_CFG_COMPLETION:-false}" || return 0
  complete -o default -F __chief_complete "$cmd"
}

function chief.reload() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Reload Chief's library and plugins, then SSH keys when configured. One short line per part
(the same step progress UI as chief.release), instead of the old │ frame.

${CHIEF_COLOR_YELLOW}Not reloaded (open a new terminal instead):${CHIEF_NO_COLOR}
- The prompt: CHIEF_CFG_PROMPT, COLORED_PROMPT, GIT_PROMPT, SHORT_PATH
- ls colors: CHIEF_CFG_COLORED_LS
- Start-up only: CHIEF_CFG_BANNER, HINTS, CHECK_UPDATES, BASH_WARN
- Commands from a previous CHIEF_CFG_ALIAS stay until a new terminal
- Turning CHIEF_CFG_HISTORY off (turning it on, or a Chief update that adds it, does apply now)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help    Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME
  chief.config && $FUNCNAME
"

  if [[ $1 == "-?" || $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  local t0=$SECONDS alias_bit="" title plain
  [[ -n ${CHIEF_CFG_ALIAS:-} ]] && alias_bit=" ($(__chief_lower "${CHIEF_CFG_ALIAS}"))"
  title="Chief${alias_bit} — reloading…"

  # Load first (re-sourcing the library resets the steps state), collecting the │ lines.
  __CHIEF_LOAD_COLLECT=1
  __CHIEF_LOAD_CORE="" __CHIEF_LOAD_CONTRIB="" __CHIEF_LOAD_USER="" __CHIEF_LOAD_DEV="" __CHIEF_LOAD_SECRETS=""
  __CHIEF_LOAD_NOTES=()
  __chief_load_library
  unset __CHIEF_LOAD_COLLECT
  # An update that adds the history setting reaches this shell now, not only the next terminal.
  __chief_history_apply
  # Strip color codes from collected lines for the step detail.
  plain() { printf '%s' "$1" | sed $'s/\033\\[[0-9;]*m//g'; }

  local -a step_names=(library core contrib)
  [[ -n ${__CHIEF_LOAD_DEV:-} ]] && step_names+=(dev)
  step_names+=(user)
  [[ -n ${__CHIEF_LOAD_SECRETS:-} ]] && step_names+=(secrets)
  step_names+=(ssh)
  __chief_steps_begin "$title" "${step_names[@]}"
  __chief_steps_start "library"
  __chief_steps_done "reloaded"
  __chief_steps_start "core"
  __chief_steps_done "$(plain "${__CHIEF_LOAD_CORE:-none}")"
  __chief_steps_start "contrib"
  __chief_steps_done "$(plain "${__CHIEF_LOAD_CONTRIB:-none}")"
  if [[ -n ${__CHIEF_LOAD_DEV:-} ]]; then
    __chief_steps_start "dev"
    __chief_steps_done "$(plain "${__CHIEF_LOAD_DEV}")"
  fi
  __chief_steps_start "user"
  __chief_steps_done "$(plain "${__CHIEF_LOAD_USER:-none}")"
  if [[ -n ${__CHIEF_LOAD_SECRETS:-} ]]; then
    __chief_steps_start "secrets"
    if declare -F __chief_secrets_step_desc >/dev/null && [[ -n "${CHIEF_SECRETS_FILE:-}" ]]; then
      if [[ -n "${CHIEF_SECRETS_LOADED[${CHIEF_SECRETS_FILE}]:-}" ]]; then
        __chief_steps_done "$(__chief_secrets_step_desc "${CHIEF_SECRETS_FILE}")"
      else
        __chief_steps_skip "$(__chief_secrets_step_desc "${CHIEF_SECRETS_FILE}") (run $(__chief_get_command_prefix)secrets load)"
      fi
    else
      __chief_steps_done "$(plain "${__CHIEF_LOAD_SECRETS}")"
    fi
    # The legacy-name note, if any, is its own line.
    [[ "${__CHIEF_LOAD_SECRETS}" == *"rename .chief_shared-vault"* ]] && \
      __chief_steps_note "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} rename .chief_shared-vault → .chief_shared-secrets when you can."
  fi
  local note
  for note in "${__CHIEF_LOAD_NOTES[@]:-}"; do
    [[ -n "$note" ]] && __chief_steps_note "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} $(plain "$note")"
  done

  if __chief_ssh_autoload_on && ([[ ${PLATFORM} == "MacOS" ]] || [[ $(uname) == "Linux" ]]); then
    __chief_steps_ssh
  else
    __chief_steps_start "ssh"
    __chief_steps_skip "off"
  fi
  __chief_steps_end "Chief — ready ($((SECONDS - t0))s)."
}

# The "ssh" step (chief.reload, and start-up with CHIEF_CFG_STARTUP_STEPS): add the keys and
# show the summary ("1 added (work.key) · 1 in the agent").
function __chief_steps_ssh() {
  __chief_steps_start "ssh" "adding keys"
  __chief_ssh_ensure_agent >/dev/null 2>&1
  __CHIEF_SSH_LOAD_SUMMARY=""
  if __chief_load_ssh_keys --summary; then
    __chief_steps_done "${__CHIEF_SSH_LOAD_SUMMARY:-keys loaded}"
  else
    __chief_steps_fail "${__CHIEF_SSH_LOAD_SUMMARY:-SSH key load failed}" "Run: chief.ssh_load-keys"
  fi
}

# Start-up with CHIEF_CFG_STARTUP_STEPS=true: the slow parts as step lines, no title or footer.
# Secrets were already loaded (quietly, before the banner); this shows what was loaded.
# Returns 1 when there is nothing to show (no secrets loaded, SSH key loading off).
function __chief_startup_steps() {
  local -a names=()
  local sec=false ssh=false
  if [[ -n "${CHIEF_SECRETS_FILE:-}" ]] && declare -F __chief_secrets_step_desc >/dev/null \
    && [[ -n "${CHIEF_SECRETS_LOADED[${CHIEF_SECRETS_FILE}]:-}" ]]; then
    sec=true; names+=(secrets)
  fi
  if __chief_ssh_autoload_on && ([[ ${PLATFORM} == "MacOS" ]] || [[ $(uname) == "Linux" ]]); then
    ssh=true; names+=(ssh)
  fi
  (( ${#names[@]} )) || return 1
  __chief_steps_begin "" "${names[@]}"
  if $sec; then
    __chief_steps_start "secrets"
    __chief_steps_done "$(__chief_secrets_step_desc "${CHIEF_SECRETS_FILE}")"
  fi
  $ssh && __chief_steps_ssh
  __chief_steps_end ""
  return 0
}

# Show Chief statistics and status
function __chief_show_chief_stats() {
  local total_functions=$(compgen -A function | grep "^chief\." | wc -l | tr -d ' ')
  local core_plugins=$(__chief_get_core_plugins)
  local user_plugins=$(__chief_get_plugins)
  local core_count=0
  local user_count=0
  local core_disabled user_disabled

  if [[ -n "$core_plugins" ]]; then
    core_count=$(echo "$core_plugins" | tr '|' '\n' | wc -l | tr -d ' ')
  fi
  if [[ -n "$user_plugins" ]]; then
    user_count=$(echo "$user_plugins" | tr '|' '\n' | wc -l | tr -d ' ')
  fi

  core_disabled="$(__chief_get_core_plugins_disabled)"
  user_disabled="$(__chief_plugin_normalize_disabled_list "${CHIEF_CFG_PLUGINS_DISABLED_USER:-}")"
  local contrib_on contrib_off
  contrib_on="$(__chief_get_contrib_plugins enabled)"
  contrib_off="$(__chief_get_contrib_plugins disabled)"

  echo -e "${CHIEF_COLOR_BLUE}Chief Status:${CHIEF_NO_COLOR}"
  echo -e "• Functions available: ${CHIEF_COLOR_CYAN}$total_functions${CHIEF_NO_COLOR}"
  echo -e "• Core (built-in): ${CHIEF_COLOR_CYAN}$core_count${CHIEF_NO_COLOR} ($(__chief_format_plugin_list "$core_plugins"))"
  local kon_fmt koff_fmt
  kon_fmt="$(__chief_format_plugin_list "$contrib_on")"
  koff_fmt="$(__chief_format_plugin_list "$contrib_off")"
  echo -e "• Contrib: ${CHIEF_COLOR_CYAN}on:${CHIEF_NO_COLOR} ${kon_fmt:-<none>}; ${CHIEF_COLOR_CYAN}off:${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}${koff_fmt:-<none>}${CHIEF_NO_COLOR}"
  echo -e "• User plugins: ${CHIEF_COLOR_CYAN}$user_count${CHIEF_NO_COLOR} ($(__chief_format_plugin_list "$user_plugins"))"
  if [[ -n "$core_disabled" ]] || [[ -n "$user_disabled" ]]; then
    local cdis_fmt udis_fmt
    cdis_fmt="$(__chief_format_plugin_list "${core_disabled:-}")"
    udis_fmt="$(__chief_format_plugin_list "${user_disabled:-}")"
    echo -e "• Disabled plugins: ${CHIEF_COLOR_CYAN}core:${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}${cdis_fmt:-<none>}${CHIEF_NO_COLOR}; ${CHIEF_COLOR_CYAN}user:${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}${udis_fmt:-<none>}${CHIEF_NO_COLOR} ${CHIEF_COLOR_CYAN}(chief.plugin status)${CHIEF_NO_COLOR}"
  fi
  echo -e "• Configuration: ${CHIEF_COLOR_CYAN}$CHIEF_CONFIG${CHIEF_NO_COLOR}"
}

# Show core Chief commands
function __chief_show_core_commands() {
  local cmd_prefix=$(__chief_get_command_prefix)
  echo -e "${CHIEF_COLOR_YELLOW}Core Chief Commands:${CHIEF_NO_COLOR}"
  echo
  echo -e "${CHIEF_COLOR_CYAN}Configuration & Setup:${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}config${CHIEF_NO_COLOR}         Edit Chief configuration file"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}config set${CHIEF_NO_COLOR}     Change one setting"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}config update${CHIEF_NO_COLOR}  Add new settings from the template"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}config list${CHIEF_NO_COLOR}    Every setting, its value and where it comes from"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}reload${CHIEF_NO_COLOR}         Reload Chief environment"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}update${CHIEF_NO_COLOR}         Update Chief to latest version"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}uninstall${CHIEF_NO_COLOR}      Remove Chief from system"
  echo
  echo -e "${CHIEF_COLOR_CYAN}File Management:${CHIEF_NO_COLOR} ${CHIEF_COLOR_BLUE}(auto-reloads after editing)${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}edit-file${CHIEF_NO_COLOR}      Edit any file with auto-reload detection"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}bash_profile${CHIEF_NO_COLOR}   Edit ~/.bash_profile"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}bashrc${CHIEF_NO_COLOR}         Edit ~/.bashrc"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}profile${CHIEF_NO_COLOR}        Edit ~/.profile"
  echo
  echo -e "${CHIEF_COLOR_CYAN}Plugin Management:${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}plugin${CHIEF_NO_COLOR}         Create/edit plugins"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}plugin -?${CHIEF_NO_COLOR}      List subcommands | ${CHIEF_COLOR_GREEN}${cmd_prefix}plugin status${CHIEF_NO_COLOR} enabled/disabled"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}plugin root${CHIEF_NO_COLOR}    Navigate to the plugins directory"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}plugin update${CHIEF_NO_COLOR}  Update remote plugins"
  echo
  echo -e "${CHIEF_COLOR_CYAN}Shared Repo (solo or team):${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}plugin repo${CHIEF_NO_COLOR}    Adopt a shared plugins repo on this host"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}config profile${CHIEF_NO_COLOR} Start-up code for every host"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}config shared${CHIEF_NO_COLOR}  Chief settings for every host"
  echo
  echo -e "${CHIEF_COLOR_CYAN}Config/profile helpers:${CHIEF_NO_COLOR} ${CHIEF_COLOR_BLUE}(in your files, not at the prompt)${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}host_is${CHIEF_NO_COLOR}        Code for matching hosts only (profile, config)"
  echo -e "  ${CHIEF_COLOR_GREEN}! ${cmd_prefix}host_is${CHIEF_NO_COLOR}      Code for every other host"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}on_startup${CHIEF_NO_COLOR}     Run a plugin command once start-up is done (profile)"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}complete${CHIEF_NO_COLOR}       Tab completion for your command (plugin file)"
  echo
  echo -e "${CHIEF_COLOR_CYAN}Utilities:${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}secrets${CHIEF_NO_COLOR}        Encrypted secrets: edit, load, save, status, forget"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}status${CHIEF_NO_COLOR}         Chief status: banner, stats, disabled plugins"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}whereis${CHIEF_NO_COLOR}        Find aliases, functions, and variables"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}blesh${CHIEF_NO_COLOR}          Type-ahead suggestions: keys, status, update"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}hints${CHIEF_NO_COLOR}          Show quick tips and workflow"
  echo
  echo -e "${CHIEF_COLOR_BLUE}Usage tip:${CHIEF_NO_COLOR} All commands support ${CHIEF_COLOR_GREEN}-?${CHIEF_NO_COLOR} or ${CHIEF_COLOR_GREEN}--help${CHIEF_NO_COLOR} for detailed help"
}

# chief.help plugin-dev (and chief.plugin dev-help): how to write a plugin, short. The same rules head docs/plugin-development.md;
# AGENTS.md in Chief has the full ones. Keep the three in step.
function __chief_plugin_dev_help() {
  local cmd_prefix
  cmd_prefix=$(__chief_get_command_prefix)
  echo -e "${CHIEF_COLOR_YELLOW}Writing a Chief plugin:${CHIEF_NO_COLOR}"
  echo -e "• Start one: ${CHIEF_COLOR_GREEN}${cmd_prefix}plugin <name>${CHIEF_NO_COLOR} (from the template); ${CHIEF_COLOR_GREEN}${cmd_prefix}reload${CHIEF_NO_COLOR} after a change"
  echo -e "• Commands are ${CHIEF_COLOR_CYAN}<name>.<verb>${CHIEF_NO_COLOR}; helpers are ${CHIEF_COLOR_CYAN}__<name>_*${CHIEF_NO_COLOR} (not commands); ${CHIEF_COLOR_CYAN}<name>.help${CHIEF_NO_COLOR} lists them"
  echo -e "• Nothing prints while the file loads, no ${CHIEF_COLOR_CYAN}set -e${CHIEF_NO_COLOR}/${CHIEF_COLOR_CYAN}shopt${CHIEF_NO_COLOR} at the top, no secrets or personal paths (secrets: ${CHIEF_COLOR_GREEN}${cmd_prefix}secrets${CHIEF_NO_COLOR})"
  echo -e "• Help: a ${CHIEF_COLOR_CYAN}local USAGE${CHIEF_NO_COLOR} in each command, printed on ${CHIEF_COLOR_CYAN}-?${CHIEF_NO_COLOR}/${CHIEF_COLOR_CYAN}--help${CHIEF_NO_COLOR} with __chief_help_print; errors: red Error: on stderr, return 1"
  echo -e "• Tab completion: ${CHIEF_COLOR_GREEN}chief.complete <command> <word>...${CHIEF_NO_COLOR} right after the function (Chief's setting turns it on: ${CHIEF_COLOR_GREEN}${cmd_prefix}config set completion true${CHIEF_NO_COLOR})"
  echo -e "• In a plugin file: ${CHIEF_COLOR_GREEN}chief.on_startup <command>${CHIEF_NO_COLOR} runs it once after all plugins load; ${CHIEF_COLOR_GREEN}chief.host_is <pattern>${CHIEF_NO_COLOR} for per-host blocks"
  echo -e "• Share it: ${CHIEF_COLOR_GREEN}${cmd_prefix}plugin pack <name>${CHIEF_NO_COLOR} (needs a README.md); each command above has ${CHIEF_COLOR_CYAN}-?${CHIEF_NO_COLOR} for details"
  echo -e "• Works without Chief: sourced from ~/.bashrc it still loads and runs; the template's stand-ins cover ${CHIEF_COLOR_CYAN}__chief_help_print${CHIEF_NO_COLOR} and ${CHIEF_COLOR_CYAN}chief.complete${CHIEF_NO_COLOR}. Chief is the best experience"
  echo
  echo -e "The full guide: ${CHIEF_COLOR_CYAN}https://chief.randyo.dev/plugin-development${CHIEF_NO_COLOR}"
}

# Show plugin-related help
function __chief_show_plugin_help() {
  local cmd_prefix=$(__chief_get_command_prefix)
  echo -e "${CHIEF_COLOR_YELLOW}Plugin Management:${CHIEF_NO_COLOR}"
  echo -e "${CHIEF_COLOR_BLUE}Note:${CHIEF_NO_COLOR} All commands below should be prefixed with ${CHIEF_COLOR_GREEN}${cmd_prefix}${CHIEF_NO_COLOR}"
  echo
  echo -e "${CHIEF_COLOR_MAGENTA}Core vs User plugins:${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}Core (built-in)${CHIEF_NO_COLOR}  — Part of Chief; loaded from \$CHIEF_PATH/libs/core/plugins. Not editable via ${cmd_prefix}plugin."
  echo -e "  ${CHIEF_COLOR_GREEN}Contrib${CHIEF_NO_COLOR}          — Shipped with Chief in \$CHIEF_PATH/libs/contrib/plugins; off until ${cmd_prefix}plugin enable contrib.<name>."
  echo -e "  ${CHIEF_COLOR_GREEN}User plugins${CHIEF_NO_COLOR}     — Your plugins from CHIEF_CFG_PLUGINS_PATH, plus package folders and bare plugin files in CHIEF_CFG_PLUGINS_EXTRA_PATHS (chief.plugin link)."
  echo
  echo -e "${CHIEF_COLOR_CYAN}Plugin Commands:${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}plugin${CHIEF_NO_COLOR}               Edit default plugin"
  echo -e "  ${CHIEF_COLOR_GREEN}plugin <name>${CHIEF_NO_COLOR}        Create/edit named user plugin"
  echo -e "  ${CHIEF_COLOR_GREEN}plugin enable [core.|contrib.]<name>${CHIEF_NO_COLOR}   Enable a plugin (load on reload)"
  echo -e "  ${CHIEF_COLOR_GREEN}plugin disable [core.|contrib.]<name>${CHIEF_NO_COLOR}  Disable a plugin (skip loading)"
  echo -e "  ${CHIEF_COLOR_GREEN}plugin status${CHIEF_NO_COLOR}         Show enabled/disabled plugins"
  echo -e "  ${CHIEF_COLOR_GREEN}plugin delete <name>${CHIEF_NO_COLOR}  Delete a user plugin in the plugins directory (asks first)"
  echo -e "  ${CHIEF_COLOR_GREEN}plugin link <dir|file>${CHIEF_NO_COLOR}  Load a package folder or a bare plugin file outside the plugins directory"
  echo -e "  ${CHIEF_COLOR_GREEN}plugin unlink <name>${CHIEF_NO_COLOR}  Stop loading a linked package or bare plugin file"
  echo -e "  ${CHIEF_COLOR_GREEN}plugin pack <name>${CHIEF_NO_COLOR}    Pack a user plugin into a tarball"
  echo -e "  ${CHIEF_COLOR_GREEN}plugin install <file>${CHIEF_NO_COLOR} Install a packed plugin"
  echo -e "  ${CHIEF_COLOR_GREEN}plugin repo <git-url>${CHIEF_NO_COLOR} Adopt a shared plugins repo on this host"
  echo -e "  ${CHIEF_COLOR_GREEN}plugin update${CHIEF_NO_COLOR}         Update remote plugins"
  echo -e "  ${CHIEF_COLOR_GREEN}plugin root${CHIEF_NO_COLOR}           Change to the plugins directory"
  echo -e "  ${CHIEF_COLOR_GREEN}plugin -?${CHIEF_NO_COLOR}            List subcommands"
  echo

  local core_plugins=$(__chief_get_core_plugins)
  local user_plugins=$(__chief_get_plugins)
  local core_disabled user_disabled contrib_on
  core_disabled="$(__chief_get_core_plugins_disabled)"
  user_disabled="$(__chief_plugin_normalize_disabled_list "${CHIEF_CFG_PLUGINS_DISABLED_USER:-}")"
  contrib_on="$(__chief_get_contrib_plugins enabled)"
  if [[ -n "$core_plugins" ]]; then
    echo -e "${CHIEF_COLOR_CYAN}Core (built-in):${CHIEF_NO_COLOR}"
    echo -e "  ${CHIEF_COLOR_CYAN}$(__chief_format_plugin_list "$core_plugins")${CHIEF_NO_COLOR}"
    echo
  fi
  if [[ -n "$contrib_on" ]]; then
    echo -e "${CHIEF_COLOR_CYAN}Contrib (enabled):${CHIEF_NO_COLOR}"
    echo -e "  ${CHIEF_COLOR_CYAN}$(__chief_format_plugin_list "$contrib_on")${CHIEF_NO_COLOR}"
    echo
  fi
  if [[ -n "$user_plugins" ]]; then
    echo -e "${CHIEF_COLOR_CYAN}User plugins (loaded):${CHIEF_NO_COLOR}"
    echo -e "  ${CHIEF_COLOR_CYAN}$(__chief_format_plugin_list "$user_plugins")${CHIEF_NO_COLOR}"
    echo
  fi
  if [[ -n "$core_disabled" ]] || [[ -n "$user_disabled" ]]; then
    local cdis_fmt udis_fmt
    cdis_fmt="$(__chief_format_plugin_list "${core_disabled:-}")"
    udis_fmt="$(__chief_format_plugin_list "${user_disabled:-}")"
    echo -e "${CHIEF_COLOR_YELLOW}Disabled plugins (skipped on load):${CHIEF_NO_COLOR}"
    echo -e "  ${CHIEF_COLOR_CYAN}Core:${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}${cdis_fmt:-<none>}${CHIEF_NO_COLOR}  |  ${CHIEF_COLOR_CYAN}User:${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}${udis_fmt:-<none>}${CHIEF_NO_COLOR}"
    echo -e "  ${CHIEF_COLOR_CYAN}chief.plugin status${CHIEF_NO_COLOR} for full list | ${CHIEF_COLOR_GREEN}chief.plugin enable [core.]<name>${CHIEF_NO_COLOR} to re-enable"
    echo
  fi

  echo -e "${CHIEF_COLOR_CYAN}Core plugin functions:${CHIEF_NO_COLOR} ${CHIEF_COLOR_BLUE}(from built-in plugins above)${CHIEF_NO_COLOR}"
  
  # Check for each plugin category and show organized functions
  local found_plugins=false
  
  if compgen -A function | grep -q "^chief\.git_"; then
    echo -e "  ${CHIEF_COLOR_GREEN}Git Plugin:${CHIEF_NO_COLOR}"
    echo "    git_branch, git_commit, git_clone, git_tag, git_delete-branch"
    echo "    git_delete-tag, git_legend, git_rename-branch, git_reset-soft"
    echo "    git_reset-hard, git_set-url, git_untrack, git_update, git_cred-cache"
    echo "    git_amend, git_url"
    found_plugins=true
  fi
  
  if compgen -A function | grep -q "^chief\.ssl_"; then
    echo -e "  ${CHIEF_COLOR_GREEN}SSL Plugin:${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}(requires openssl)${CHIEF_NO_COLOR}"
    echo "    ssl_create-ca, ssl_create-tls-cert, ssl_renew-tls-cert, ssl_view-cert, ssl_get-cert"
    found_plugins=true
  fi
  
  if compgen -A function | grep -q "^chief\.secrets_"; then
    echo -e "  ${CHIEF_COLOR_GREEN}Secrets Plugin:${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}(ansible-vault or gpg)${CHIEF_NO_COLOR}"
    echo "    secrets edit, secrets load (--shared / --personal / --local),"
    echo "    secrets save, secrets status, secrets forget"
    found_plugins=true
  fi
  if compgen -A function | grep -q "^chief\.vault_"; then
    echo -e "  ${CHIEF_COLOR_GREEN}Vault Plugin:${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}(HashiCorp Vault CLI)${CHIEF_NO_COLOR}"
    echo "    vault_read-secret, vault_write-secret, vault_list-secrets"
    found_plugins=true
  fi
  
  if compgen -A function | grep -q "^chief\.aws_"; then
    echo -e "  ${CHIEF_COLOR_GREEN}AWS Plugin:${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}(requires aws CLI)${CHIEF_NO_COLOR}"
    echo "    aws_set-role, aws_export-creds"
    found_plugins=true
  fi
  
  if compgen -A function | grep -q "^chief\.ssh_"; then
    echo -e "  ${CHIEF_COLOR_GREEN}SSH Plugin:${CHIEF_NO_COLOR}"
    echo "    ssh_create-keypair, ssh_get-publickey, ssh_rm-host, ssh_terminfo, ssh_load-keys"
    found_plugins=true
  fi
  
  if compgen -A function | grep -q "^chief\.python_"; then
    echo -e "  ${CHIEF_COLOR_GREEN}Python Plugin:${CHIEF_NO_COLOR}"
    echo "    python_create-ve, python_start-ve, python_stop-ve, python_ve-dep"
    found_plugins=true
  fi
  
  if compgen -A function | grep -q "^chief\.oc_"; then
    echo -e "  ${CHIEF_COLOR_GREEN}OpenShift Plugin:${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}(requires oc CLI)${CHIEF_NO_COLOR}"
    echo "    oc_login, oc_get-all-objects, oc_clean-olm, oc_clean-replicasets"
    echo "    oc_approve-csrs, oc_show-stuck-resources, oc_delete-stuck-ns"
    echo "    oc_vault-kubeadmin, oc_whoami"
    found_plugins=true
  fi
  
  if compgen -A function | grep -q "^chief\.etc_"; then
    echo -e "  ${CHIEF_COLOR_GREEN}Utilities Plugin:${CHIEF_NO_COLOR}"
    echo "    etc_ask-yes-or-no, etc_spinner, etc_prompt, etc_mount-share"
    echo "    etc_isvalid-ip, etc_broadcast, etc_at-run, etc_folder-diff"
    echo "    etc_shared-term-create, etc_shared-term-connect, etc_chmod-f, etc_chmod-d"
    echo "    etc_create-bootusb, etc_copy-dotfiles, etc_create-cipher, type-writer"
    found_plugins=true
  fi
  
  if [[ "$found_plugins" == false ]]; then
    echo -e "  ${CHIEF_COLOR_YELLOW}No core plugin functions loaded yet${CHIEF_NO_COLOR}"
    echo
    echo -e "${CHIEF_COLOR_BLUE}User plugins:${CHIEF_NO_COLOR}"
    echo -e "  • Run ${CHIEF_COLOR_GREEN}${cmd_prefix}plugin -?${CHIEF_NO_COLOR} to see your user plugins"
    echo -e "  • Create your first user plugin: ${CHIEF_COLOR_GREEN}${cmd_prefix}plugin mytools${CHIEF_NO_COLOR}"
  fi

  echo
  echo -e "${CHIEF_COLOR_BLUE}User plugin development:${CHIEF_NO_COLOR}"
  echo -e "• User plugin location: ${CHIEF_COLOR_CYAN}${CHIEF_CFG_PLUGINS_PATH:-~/.chief_plugins}${CHIEF_NO_COLOR}"
  echo -e "• Template: ${CHIEF_COLOR_CYAN}${CHIEF_DEFAULT_PLUGIN_TEMPLATE}${CHIEF_NO_COLOR}"
  echo -e "• Edit config: ${CHIEF_COLOR_GREEN}${cmd_prefix}config${CHIEF_NO_COLOR} to set CHIEF_CFG_PLUGINS_PATH"
  echo -e "• Writing one: ${CHIEF_COLOR_GREEN}${cmd_prefix}help plugin-dev${CHIEF_NO_COLOR} (conventions, help, completion, helpers)"
}

# Show configuration help
function __chief_show_configuration_help() {
  local cmd_prefix=$(__chief_get_command_prefix)
  echo -e "${CHIEF_COLOR_YELLOW}Chief Configuration:${CHIEF_NO_COLOR}"
  echo -e "${CHIEF_COLOR_BLUE}Note:${CHIEF_NO_COLOR} All configuration variables below should be prefixed with ${CHIEF_COLOR_GREEN}CHIEF_CFG_${CHIEF_NO_COLOR}"
  echo
  echo -e "${CHIEF_COLOR_CYAN}Configuration File:${CHIEF_NO_COLOR}"
  echo -e "  Location: ${CHIEF_COLOR_CYAN}$CHIEF_CONFIG${CHIEF_NO_COLOR}"
  echo -e "  Edit: ${CHIEF_COLOR_GREEN}${cmd_prefix}config${CHIEF_NO_COLOR}"
  echo -e "  Set directly: ${CHIEF_COLOR_GREEN}${cmd_prefix}config_set <option> <value>${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}(omit CHIEF_CFG_ prefix)${CHIEF_NO_COLOR}"
  echo
  
  echo -e "${CHIEF_COLOR_CYAN}Display & Interface:${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}BANNER${CHIEF_NO_COLOR}                 Show/hide startup banner (true/false)"
  echo -e "    ${CHIEF_COLOR_GREEN}BANNER_INDICATORS${CHIEF_NO_COLOR}    Banner status items, in order: alias plugins tracking secrets (\"\" for none)"
  echo -e "    ${CHIEF_COLOR_GREEN}BANNER_ICONS${CHIEF_NO_COLOR}         Apple/penguin icon for the platform: true, nerd (Nerd Font glyphs) or false ([MacOS] text)"
  echo -e "    ${CHIEF_COLOR_GREEN}BANNER_STYLE${CHIEF_NO_COLOR}         Banner logo: full or compact (smaller, for narrow screens)"
  echo -e "  ${CHIEF_COLOR_GREEN}BASH_WARN${CHIEF_NO_COLOR}              Warn at start-up if Bash is older than 4.0 (true/false)"
  echo -e "  ${CHIEF_COLOR_GREEN}HINTS${CHIEF_NO_COLOR}                  Show/hide startup hints (true/false)"
  echo -e "  ${CHIEF_COLOR_GREEN}VERBOSE${CHIEF_NO_COLOR}              Enable verbose output (true/false)"
  echo -e "  ${CHIEF_COLOR_GREEN}COLORED_LS${CHIEF_NO_COLOR}           Enable colored ls output (true/false)"
  echo -e "  ${CHIEF_COLOR_GREEN}CONFIG_SET_INTERACTIVE${CHIEF_NO_COLOR} Enable confirmation prompts for chief.config set (true/false)"
  echo
  
  echo -e "${CHIEF_COLOR_CYAN}Prompt Configuration:${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}PROMPT${CHIEF_NO_COLOR}               Enable/disable Chief prompt (true/false)"
  echo -e "  ${CHIEF_COLOR_GREEN}COLORED_PROMPT${CHIEF_NO_COLOR}       Enable colored prompts (true/false)"
  echo -e "  ${CHIEF_COLOR_GREEN}GIT_PROMPT${CHIEF_NO_COLOR}           Show git status in prompt (true/false)"
  echo -e "  ${CHIEF_COLOR_GREEN}MULTILINE_PROMPT${CHIEF_NO_COLOR}     Use multi-line prompt layout (true/false)"
  echo -e "  ${CHIEF_COLOR_GREEN}PROMPT_STYLE${CHIEF_NO_COLOR}         Prompt style: chief (default) or legacy (Chief's original)"
  echo -e "  ${CHIEF_COLOR_GREEN}PROMPT_RIGHT${CHIEF_NO_COLOR}         Right side: status, venv, last command's time, clock (true/false, Bash 4.4+)"
  echo -e "  ${CHIEF_COLOR_GREEN}PROMPT_CLOCK${CHIEF_NO_COLOR}         The right side's clock: 24 (15:07) or 12 (3:07p)"
  echo -e "  ${CHIEF_COLOR_GREEN}PROMPT_HOST${CHIEF_NO_COLOR}          Show the host: always, never or auto (only over SSH or as root)"
  echo -e "  ${CHIEF_COLOR_GREEN}PROMPT_USER${CHIEF_NO_COLOR}          Show the user: always, never or auto (only over SSH or as root)"
  echo -e "  ${CHIEF_COLOR_GREEN}SHORT_PATH${CHIEF_NO_COLOR}           Show short paths in prompt (true/false)"
  echo -e "  ${CHIEF_COLOR_GREEN}COMPLETION${CHIEF_NO_COLOR}           Tab completion for chief.* commands (true/false, Bash 4+)"
  echo -e "  ${CHIEF_COLOR_GREEN}TERM_FALLBACK${CHIEF_NO_COLOR}        Use xterm-256color when the host doesn't know \$TERM (true/false)"
  echo -e "  ${CHIEF_COLOR_GREEN}BLESH${CHIEF_NO_COLOR}                Type-ahead suggestions as you type, from ble.sh (true/false, Bash 4+)"
  echo -e "  ${CHIEF_COLOR_GREEN}BLESH_TAB_STYLE${CHIEF_NO_COLOR}      How Tab completes: bash (Tab Tab lists, default) or menu (lists at once)"
  echo
  echo -e "${CHIEF_COLOR_CYAN}Environment Variables:${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}CHIEF_HOST${CHIEF_NO_COLOR}           Override hostname display in prompt (export CHIEF_HOST=\"my-server\")"
  echo
  
  echo -e "${CHIEF_COLOR_CYAN}Plugin Management:${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}PLUGINS${CHIEF_NO_COLOR}              Plugin directory path"
  echo -e "  ${CHIEF_COLOR_GREEN}PLUGINS_TYPE${CHIEF_NO_COLOR}         Plugin type (local/remote)"
  echo -e "  ${CHIEF_COLOR_GREEN}PLUGIN_DEFAULT${CHIEF_NO_COLOR}       Default plugin file path"
  echo -e "  ${CHIEF_COLOR_GREEN}PLUGIN_TEMPLATE${CHIEF_NO_COLOR}      Plugin template file path"
  echo
  
  echo -e "${CHIEF_COLOR_CYAN}Remote Plugin Options:${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}(when PLUGINS_TYPE=remote)${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}PLUGINS_GIT_REPO${CHIEF_NO_COLOR}     Git repository URL for remote plugins"
  echo -e "  ${CHIEF_COLOR_GREEN}PLUGINS_GIT_BRANCH${CHIEF_NO_COLOR}   Git branch to use (default: main)"
  echo -e "  ${CHIEF_COLOR_GREEN}PLUGINS_GIT_PATH${CHIEF_NO_COLOR}     Local path for remote plugin cache"
  echo -e "  ${CHIEF_COLOR_GREEN}PLUGINS_CHECK_UPDATES${CHIEF_NO_COLOR} Check remote plugins at start-up and ask before updating (true/false)"
  echo
  
  echo -e "${CHIEF_COLOR_CYAN}System & Security:${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}CHECK_UPDATES${CHIEF_NO_COLOR}    Check for Chief updates at start-up and ask before updating (true/false)"
  echo -e "  ${CHIEF_COLOR_GREEN}SSH_KEYS_PATH${CHIEF_NO_COLOR}        Path to SSH keys directory (keys must end in .key)"
  echo -e "  ${CHIEF_COLOR_GREEN}ALIAS${CHIEF_NO_COLOR}                Custom alias for chief commands"
  echo
  
  echo -e "${CHIEF_COLOR_CYAN}Current Settings:${CHIEF_NO_COLOR}"
  echo -e "  Prompt: ${CHIEF_COLOR_CYAN}${CHIEF_CFG_PROMPT:-false}${CHIEF_NO_COLOR} | Git prompt: ${CHIEF_COLOR_CYAN}${CHIEF_CFG_GIT_PROMPT:-true}${CHIEF_NO_COLOR} | Multi-line: ${CHIEF_COLOR_CYAN}${CHIEF_CFG_MULTILINE_PROMPT:-false}${CHIEF_NO_COLOR} | Style: ${CHIEF_COLOR_CYAN}$(__chief_prompt_style)${CHIEF_NO_COLOR} | Right side: ${CHIEF_COLOR_CYAN}${CHIEF_CFG_PROMPT_RIGHT:-false}${CHIEF_NO_COLOR}"
  echo -e "  Short path: ${CHIEF_COLOR_CYAN}${CHIEF_CFG_SHORT_PATH:-false}${CHIEF_NO_COLOR} | Hints: ${CHIEF_COLOR_CYAN}${CHIEF_CFG_HINTS:-true}${CHIEF_NO_COLOR} | Banner: ${CHIEF_COLOR_CYAN}${CHIEF_CFG_BANNER:-true}${CHIEF_NO_COLOR}"
  echo -e "  Plugins type: ${CHIEF_COLOR_CYAN}${CHIEF_CFG_PLUGINS_TYPE:-local}${CHIEF_NO_COLOR} | Update check: ${CHIEF_COLOR_CYAN}${CHIEF_CFG_CHECK_UPDATES:-false}${CHIEF_NO_COLOR}"
  if [[ -n "$CHIEF_CFG_ALIAS" ]]; then
    echo -e "  Custom alias: ${CHIEF_COLOR_CYAN}$CHIEF_CFG_ALIAS${CHIEF_NO_COLOR}"
  fi
  if [[ "$CHIEF_CFG_PLUGINS_TYPE" == "remote" ]]; then
    echo -e "  Remote repo: ${CHIEF_COLOR_CYAN}${CHIEF_CFG_PLUGINS_GIT_REPO:-not set}${CHIEF_NO_COLOR}"
    echo -e "  Remote branch: ${CHIEF_COLOR_CYAN}${CHIEF_CFG_PLUGINS_GIT_BRANCH:-main}${CHIEF_NO_COLOR}"
    echo -e "  Plugin update check: ${CHIEF_COLOR_CYAN}${CHIEF_CFG_PLUGINS_CHECK_UPDATES:-false}${CHIEF_NO_COLOR}"
  fi
  echo
  
  echo -e "${CHIEF_COLOR_BLUE}Configuration Commands:${CHIEF_NO_COLOR}"
  echo -e "• Edit config file: ${CHIEF_COLOR_GREEN}${cmd_prefix}config${CHIEF_NO_COLOR}"
  echo -e "• Set config directly: ${CHIEF_COLOR_GREEN}${cmd_prefix}config set <option> <value>${CHIEF_NO_COLOR}"
  echo -e "• List all config vars: ${CHIEF_COLOR_GREEN}${cmd_prefix}config list${CHIEF_NO_COLOR}"
  echo -e "• Update config with latest options: ${CHIEF_COLOR_GREEN}${cmd_prefix}config update${CHIEF_NO_COLOR}"
  echo -e "• View current config: ${CHIEF_COLOR_GREEN}cat $CHIEF_CONFIG${CHIEF_NO_COLOR}"
  echo -e "• Reload after changes: ${CHIEF_COLOR_GREEN}${cmd_prefix}reload${CHIEF_NO_COLOR}"
  echo -e "• Test prompt: ${CHIEF_COLOR_GREEN}${cmd_prefix}git.legend${CHIEF_NO_COLOR} (if git prompt enabled)"
  echo
  echo -e "${CHIEF_COLOR_BLUE}Configuration Examples:${CHIEF_NO_COLOR}"
  echo -e "• ${CHIEF_COLOR_GREEN}${cmd_prefix}config set banner false${CHIEF_NO_COLOR}     # Disable startup banner (with prompt)"
  echo -e "• ${CHIEF_COLOR_GREEN}${cmd_prefix}config set --yes prompt true${CHIEF_NO_COLOR}      # Enable Chief prompt (no prompt)"  
  echo -e "• ${CHIEF_COLOR_GREEN}${cmd_prefix}config set colored_ls true${CHIEF_NO_COLOR}  # Enable colored ls (with prompt)"
  echo -e "• ${CHIEF_COLOR_GREEN}${cmd_prefix}config set config_set_interactive false${CHIEF_NO_COLOR} # Disable prompts globally"
}

# Show compact command reference
function __chief_show_compact_reference() {
  local cmd_prefix=$(__chief_get_command_prefix)
  echo -e "${CHIEF_COLOR_YELLOW}Chief Quick Reference:${CHIEF_NO_COLOR}"
  echo -e "${CHIEF_COLOR_BLUE}Note:${CHIEF_NO_COLOR} All commands below should be prefixed with ${CHIEF_COLOR_GREEN}${cmd_prefix}${CHIEF_NO_COLOR}"
  echo
  echo -e "${CHIEF_COLOR_CYAN}Core Commands:${CHIEF_NO_COLOR}"
  echo "  config (set, update, list, shared, profile), secrets, reload, update, uninstall, status, whereis, blesh, hints, help"
  echo
  echo -e "${CHIEF_COLOR_CYAN}File Editors:${CHIEF_NO_COLOR}"
  echo "  edit-file, bash_profile, bashrc, profile"
  echo
  echo -e "${CHIEF_COLOR_CYAN}Plugin Management:${CHIEF_NO_COLOR}"
  echo "  plugin [name], plugins_root (navigate), plugin -? (list), plugin status (enabled/disabled)"
  echo

  # Show core (built-in) and user plugin lists
  local core_list=$(__chief_get_core_plugins)
  local user_list=$(__chief_get_plugins)
  local core_disabled_compact user_disabled_compact
  core_disabled_compact="$(__chief_get_core_plugins_disabled)"
  user_disabled_compact="$(__chief_plugin_normalize_disabled_list "${CHIEF_CFG_PLUGINS_DISABLED_USER:-}")"
  if [[ -n "$core_list" ]]; then
    echo -e "${CHIEF_COLOR_CYAN}Core (built-in):${CHIEF_NO_COLOR}"
    echo "  $(__chief_format_plugin_list "$core_list")"
    echo
  fi
  local contrib_list=$(__chief_get_contrib_plugins enabled)
  if [[ -n "$contrib_list" ]]; then
    echo -e "${CHIEF_COLOR_CYAN}Contrib (enabled):${CHIEF_NO_COLOR}"
    echo "  $(__chief_format_plugin_list "$contrib_list")"
    echo
  fi
  if [[ -n "$user_list" ]]; then
    echo -e "${CHIEF_COLOR_CYAN}User plugins:${CHIEF_NO_COLOR}"
    echo "  $(__chief_format_plugin_list "$user_list")"
    echo
  fi
  if [[ -n "$core_disabled_compact" ]] || [[ -n "$user_disabled_compact" ]]; then
    local cdis_fmt udis_fmt
    cdis_fmt="$(__chief_format_plugin_list "${core_disabled_compact:-}")"
    udis_fmt="$(__chief_format_plugin_list "${user_disabled_compact:-}")"
    echo -e "${CHIEF_COLOR_YELLOW}Disabled (skipped):${CHIEF_NO_COLOR} ${CHIEF_COLOR_CYAN}core:${CHIEF_NO_COLOR} ${cdis_fmt:-<none>}; ${CHIEF_COLOR_CYAN}user:${CHIEF_NO_COLOR} ${udis_fmt:-<none>}"
    echo
  fi
  if [[ -z "$core_list" && -z "$user_list" ]]; then
    echo -e "${CHIEF_COLOR_CYAN}Plugins:${CHIEF_NO_COLOR}"
    echo "  No user plugins loaded - try '${cmd_prefix}plugin -?' to see/create user plugins; core: ${cmd_prefix}help plugins"
    echo
  fi
  
  echo -e "${CHIEF_COLOR_BLUE}Quick Tips:${CHIEF_NO_COLOR}"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}[tab][tab]${CHIEF_NO_COLOR} - see all commands"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}help${CHIEF_NO_COLOR} - detailed help system"
  echo -e "  ${CHIEF_COLOR_GREEN}${cmd_prefix}config${CHIEF_NO_COLOR} - customize settings"
}

# Search through Chief commands and help
function __chief_search_help() {
  local search_term="$1"
  local cmd_prefix=$(__chief_get_command_prefix)
  local search_prefix="chief"
  
  # If alias is configured, also search for alias functions
  if [[ -n ${CHIEF_CFG_ALIAS} ]]; then
    local alias=$(__chief_lower ${CHIEF_CFG_ALIAS})
    search_prefix="(chief|$alias)"
  fi
  
  if [[ -z "$search_term" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Please provide a search term"
    echo -e "${CHIEF_COLOR_BLUE}Usage:${CHIEF_NO_COLOR} ${cmd_prefix}help --search <term>"
    return 1
  fi
  
  echo -e "${CHIEF_COLOR_CYAN}Searching for: ${CHIEF_COLOR_YELLOW}$search_term${CHIEF_NO_COLOR}"
  echo
  
  # Search function names (look for both chief.* and alias.* if applicable)
  local matching_functions=($(compgen -A function | grep -iE "^${search_prefix}.*$search_term" | sort))
  if [[ ${#matching_functions[@]} -gt 0 ]]; then
    echo -e "${CHIEF_COLOR_GREEN}Matching Functions:${CHIEF_NO_COLOR}"
    for func in "${matching_functions[@]}"; do
      echo -e "  ${CHIEF_COLOR_CYAN}$func${CHIEF_NO_COLOR}"
    done
    echo
  fi
  
  # Search aliases (look for both chief.* and alias.* if applicable)
  local matching_aliases=($(compgen -A alias | grep -iE "^${search_prefix}.*$search_term" | sort))
  if [[ ${#matching_aliases[@]} -gt 0 ]]; then
    echo -e "${CHIEF_COLOR_GREEN}Matching Aliases:${CHIEF_NO_COLOR}"
    for alias_name in "${matching_aliases[@]}"; do
      echo -e "  ${CHIEF_COLOR_CYAN}$alias_name${CHIEF_NO_COLOR}"
    done
    echo
  fi
  
  if [[ ${#matching_functions[@]} -eq 0 && ${#matching_aliases[@]} -eq 0 ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}No matches found for '$search_term'${CHIEF_NO_COLOR}"
    echo
    echo -e "${CHIEF_COLOR_BLUE}Try:${CHIEF_NO_COLOR}"
    echo -e "• ${CHIEF_COLOR_GREEN}${cmd_prefix}help commands${CHIEF_NO_COLOR} - see all core commands"
    echo -e "• ${CHIEF_COLOR_GREEN}${cmd_prefix}help plugins${CHIEF_NO_COLOR} - see plugin commands"
    echo -e "• ${CHIEF_COLOR_GREEN}${cmd_prefix}[tab][tab]${CHIEF_NO_COLOR} - bash completion"
  fi
}

# The first file:line in the given files that defines an alias or variable (Bash doesn't
# record where those came from, only functions). Same rule as chief.whereis: the definition
# starts a statement. Prints nothing when none is found (set at the prompt, or elsewhere).
# Variables chief.whereis reports: environment variables (exported) and Chief's own CHIEF_*
# settings, which are shell variables. Other shell variables are a script's internals.
function __chief_whereis_is_envvar() {
  [[ "$1" == CHIEF_* ]] && return 0
  [[ "$(declare -p "$1" 2>/dev/null)" =~ ^declare\ -[a-zA-Z]*x ]]
}

# Definitions of <name> in <file>, as "line:text". kind: var, alias or any (var, alias, function);
# eval lists the eval statements that run when the file loads (outside functions; name unused).
# A definition starts a shell statement: at the start of a line, or after ; & | ( or then/do/else;
# text in strings and comments doesn't count. Inside a function body (from "name() {" or
# "function name" at the start of a line to the "}" at the start of a line), a variable counts
# only when it's exported (export, declare -g/-x): plain and local assignments there are the
# function's working code, not definitions. Quotes are read the way Bash reads them, so text in
# "..." or '...' strings (one line or many) and heredoc bodies is skipped.
# A variable that isn't CHIEF_* or exported in this shell counts only where a line exports it.
function __chief_whereis_defs() {
  local kind="$1" name="$2" file="$3" esc start var func al re
  esc="$(printf '%s' "$name" | sed 's/[][\\.*^$+?(){}|/]/\\&/g')"
  start="(^[[:space:]]*|[;&|(][[:space:]]*|(then|do|else)[[:space:]]+)"
  var="${start}((export|local|readonly|declare([[:space:]]+-[a-zA-Z]+)*)[[:space:]]+)?${esc}\\+?="
  func="${start}(function[[:space:]]+${esc}([[:space:]]|\\(|$)|${esc}[[:space:]]*\\(\\))"
  al="${start}alias[[:space:]]+${esc}="
  [[ -f "$file" && -r "$file" ]] || return 0
  local envonly=1
  [[ -n "$name" ]] && __chief_whereis_is_envvar "$name" && envonly=0
  WD_ENVONLY="$envonly" \
  WD_EXPORT="(export([[:space:]]+-[a-zA-Z]+)*|declare([[:space:]]+-[a-zA-Z]+)*[[:space:]]+-[a-zA-Z]*x[a-zA-Z]*([[:space:]]+-[a-zA-Z]+)*)[[:space:]]+${esc}\\+?=" \
  WD_VAR="$var" WD_FUNC="$func" WD_ALIAS="$al" WD_KIND="$kind" WD_EVAL="${start}eval[[:space:]]" \
  WD_GLOBAL="(export|declare([[:space:]]+-[a-zA-Z]+)*[[:space:]]+-[a-zA-Z]*[gx][a-zA-Z]*)([[:space:]]+-[a-zA-Z]+)*[[:space:]]+${esc}\\+?=" \
  awk '
    BEGIN { k = ENVIRON["WD_KIND"]; q = "\047" }
    {
      # Heredoc bodies are text, not code.
      if (hd != "") { if ($0 ~ ("^[[:space:]]*" hd "[[:space:]]*$")) hd = ""; next }
      # Lines that start inside a multi-line "..." or '...' string (help text, awk or sed
      # programs) are not code. Quotes are tracked the way Bash reads them: a " inside
      # '...' is a plain character, and so is a quote in a # comment.
      instr_at_start = instr || sq
      # code: the line with quoted text blanked, so a definition shown inside a string
      # (an example in help text) is not taken for one.
      s = $0; L = length(s); prev = " "; code = ""
      for (i = 1; i <= L; i++) {
        c = substr(s, i, 1)
        if (sq) {
          if (ansi && c == "\\") { i++; code = code "  "; continue }
          if (c == q) { sq = 0; code = code c } else code = code " "
          prev = c; continue
        }
        if (c == "\\") { code = code substr(s, i, 2); i++; prev = "x"; continue }
        code = code ((instr && c != "\"") ? " " : c)
        if (instr) { if (c == "\"") instr = 0 }
        else if (c == "\"") instr = 1
        else if (c == q) { sq = 1; ansi = (prev == "$") }
        else if (c == "#" && prev ~ /[[:space:];&|(]/) break
        else if (c == "<" && substr(s, i, 2) == "<<" && substr(s, i + 2, 1) != "<") {
          w = substr(s, i + 2); sub(/^-?[[:space:]]*/, "", w)
          if (match(w, /^["\047]?[A-Za-z_][A-Za-z0-9_]*/)) {
            hd = substr(w, 1, RLENGTH); gsub(/["\047]/, "", hd)
          }
          i++; c = "<"
        }
        prev = c
      }
      if (instr_at_start || $0 ~ /^[[:space:]]*#/) next
      if ($0 ~ /^(function[[:space:]]+[^[:space:](){}]+|[A-Za-z_][A-Za-z0-9_.:-]*[[:space:]]*\(\))/) infunc = 1
      hit = 0
      if ((k == "any" || k == "alias") && code ~ ENVIRON["WD_ALIAS"]) hit = 1
      if (k == "any" && code ~ ENVIRON["WD_FUNC"]) hit = 1
      if (k == "eval" && !infunc && code ~ ENVIRON["WD_EVAL"]) hit = 1
      if (!hit && (k == "any" || k == "var") && code ~ ENVIRON["WD_VAR"]) {
        if (ENVIRON["WD_ENVONLY"] == 1) { if (code ~ ENVIRON["WD_EXPORT"]) hit = 1 }
        else if (!infunc || code ~ ENVIRON["WD_GLOBAL"]) hit = 1
      }
      if (hit) print NR ":" $0
      if ($0 ~ /^}/) infunc = 0
    }' "$file" 2>/dev/null
}

# Every definition of <name> in the files, one "~/file:line" per line, in search order.
# kind: alias or var.
function __chief_whereis_all_defs() {
  local kind="$1" name="$2" f hit
  shift 2
  local -a with=()   # only the files that mention the name (grep -l keeps their order)
  mapfile -t with < <(grep -lF -- "$name" "$@" 2>/dev/null)
  for f in "${with[@]}"; do
    while IFS=: read -r hit _; do
      [[ -n "$hit" ]] && echo "${f/#$HOME/\~}:${hit}"
    done < <(__chief_whereis_defs "$kind" "$name" "$f")
  done
}

# Where <name> is first defined in the files: "~/file:line". kind: alias or var.
function __chief_whereis_first_def() {
  __chief_whereis_all_defs "$@" | head -1
}

# Where a set variable came from when no searched file sets it directly. Bash doesn't record it,
# so this says what it can: Bash's own variable, or an exported one, maybe set by one of the
# eval lines that run at startup (e.g. eval "$(brew shellenv)"). Those are never run here.
# Usage: __chief_whereis_origin <name> <evals: "~/file:line" list, may be empty> <files searched>
function __chief_whereis_origin() {
  local name="$1" evals="$2" nfiles="$3"
  local none="none of the ${nfiles} files searched sets it"
  if [[ "$(declare -p "$name" 2>/dev/null)" == "declare -"*x* ]]; then
    # Bash doesn't record where it came from; these are only places it may have come from.
    if [[ -n "$evals" ]]; then
      echo "${none}; it may have been passed in when the shell started, or set by an eval that ran at startup (${evals})"
    else
      echo "${none}; it may have been passed in when the shell started"
    fi
  elif env -i "${BASH:-bash}" --noprofile --norc -c 'compgen -v' 2>/dev/null | grep -qx -- "$name"; then
    echo "set by Bash itself"
  else
    echo "${none}"
  fi
}

# The startup eval lines in the files, as "~/file:line, ...".
function __chief_whereis_evals() {
  local f n out=""
  for f in "$@"; do
    while IFS=: read -r n _; do
      [[ -n "$n" ]] && out+="${out:+, }${f/#$HOME/\~}:${n}"
    done < <(__chief_whereis_defs eval "" "$f")
  done
  echo "$out"
}

# chief.whereis with part of a name: list the loaded functions, aliases and variables whose
# names contain it. Functions show the file and line Bash loaded them from; variable values are
# never shown. Returns 1 when nothing matches (the caller then reports "not found").
function __chief_whereis_partial() {
  local part="$1" page="$2" f line file where per=40
  shift 2
  local -a files=("$@")   # the files chief.whereis searches: aliases and variables are found there
  local -a funcs=() aliases=() vars=() items=()
  mapfile -t funcs < <(compgen -A function | grep -iF -- "$part" | grep -v '^_' | sort)
  mapfile -t aliases < <(compgen -a | grep -iF -- "$part" | sort)
  mapfile -t vars < <({ compgen -e; compgen -v | grep '^CHIEF_'; } | grep -iF -- "$part" | grep -v '^_' | sort -u)
  for f in "${funcs[@]}"; do items+=("function $f"); done
  for f in "${aliases[@]}"; do items+=("alias $f"); done
  for f in "${vars[@]}"; do items+=("var $f"); done
  local total=${#items[@]}
  (( total )) || return 1
  local pages=$(( (total + per - 1) / per ))
  if (( page > pages )); then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${total} loaded names contain '${part}': there is no page ${page} (pages 1 to ${pages})." >&2
    return 0
  fi
  local pageinfo=""
  (( pages > 1 )) && pageinfo=", page ${page} of ${pages}"
  echo -e "${CHIEF_COLOR_GREEN}Loaded names containing '${part}' (any case): ${total}${pageinfo}${CHIEF_NO_COLOR}"
  local had_extdebug=false
  shopt -q extdebug && had_extdebug=true
  shopt -s extdebug
  local evals="" evals_done=false kind item def first n
  local -a defs=()
  for item in "${items[@]:$(( (page - 1) * per )):per}"; do
    kind="${item%% *}"; f="${item#* }"
    case "$kind" in
      function)
        read -r _ line file < <(declare -F "$f")
        if [[ -f "$file" ]]; then
          echo -e "  ${CHIEF_SYMBOL_CHECK} Function: ${CHIEF_COLOR_GREEN}${f}${CHIEF_NO_COLOR}  ${CHIEF_COLOR_CYAN}(${file/#$HOME/\~}:${line})${CHIEF_NO_COLOR}"
        else
          echo -e "  ${CHIEF_SYMBOL_CHECK} Function: ${CHIEF_COLOR_GREEN}${f}${CHIEF_NO_COLOR}  ${CHIEF_COLOR_CYAN}(defined at the prompt)${CHIEF_NO_COLOR}"
        fi
        ;;
      alias|var)
        mapfile -t defs < <(__chief_whereis_all_defs "$kind" "$f" "${files[@]}")
        n=${#defs[@]}; where=""
        if (( n == 1 )); then
          where="${defs[0]}"
        elif (( n > 1 )); then
          where="${defs[0]}, first of ${n}; chief.whereis ${f} lists them all"
        fi
        if [[ "$kind" == alias ]]; then
          def="$(alias "$f" 2>/dev/null)"
          echo -e "  ${CHIEF_SYMBOL_CHECK} Alias: ${CHIEF_COLOR_GREEN}${f}${CHIEF_NO_COLOR}=${def#alias "$f"=}${where:+  ${CHIEF_COLOR_CYAN}(${where})${CHIEF_NO_COLOR}}"
        else
          if [[ -z "$where" ]]; then
            $evals_done || { evals="$(__chief_whereis_evals "${files[@]}")"; evals_done=true; }
            where="$(__chief_whereis_origin "$f" "$evals" "${#files[@]}")"
          fi
          echo -e "  ${CHIEF_SYMBOL_CHECK} Variable: ${CHIEF_COLOR_GREEN}${f}${CHIEF_NO_COLOR} ${CHIEF_COLOR_CYAN}(value hidden${where:+; ${where}})${CHIEF_NO_COLOR}"
        fi
        ;;
    esac
  done
  $had_extdebug || shopt -u extdebug
  if (( page < pages )); then
    echo -e "  ${CHIEF_COLOR_YELLOW}Page ${page} of ${pages}. Next: chief.whereis ${part} --page $(( page + 1 )), or try a longer part of the name.${CHIEF_NO_COLOR}"
  fi
  return 0
}

function __chief_whereis_hide_value() {
  # Usage: __chief_whereis_hide_value <name> <line>
  #
  # Developer usage: Prints <line> with the value of any "<name>=value" assignment replaced by
  # "<value hidden>", so chief.whereis can show where a variable is set without printing it
  # (it is often a token or password). Function and alias lines are left as they are.
  local name="$1" line="$2"
  if [[ "$line" =~ alias[[:space:]]+${name}= ]]; then
    printf '%s\n' "$line"
  else
    printf '%s\n' "$line" | sed -E "s/((^|[[:space:]])${name}[[:space:]]*=).*/\1<value hidden>/"
  fi
}

function chief.whereis() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.whereis <name or part of one> [--page N]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Find where environment variables, functions, and aliases are defined across your system and Chief
configuration. Only true environment variables (exported) are shown, plus Chief's own CHIEF_*
settings, exported or not. Shell variables that aren't exported (a script's internals) are not shown.
An exact name is case-sensitive, as in Bash; when it matches one loaded name apart from case, that
name is searched instead. Know only part of a name? When nothing by that exact name is loaded, it lists
the loaded functions, aliases and environment variables whose names contain it, in any case, and where
each one is defined, 40 to a page. When more than one file defines an alias or variable there, the row
shows the first and says how many; search for the full name to see them all.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  name    A name (case-sensitive), or part of one (any case)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --page N        Page N of a part-of-a-name listing (40 names a page)
  -?, --help      Show this help

${CHIEF_COLOR_GREEN}Search Locations:${CHIEF_NO_COLOR}
  ${CHIEF_COLOR_MAGENTA}System Startup Scripts:${CHIEF_NO_COLOR}
    • ~/.bashrc, ~/.bash_profile, ~/.bash_login, ~/.profile
    • /etc/bashrc, /etc/bash.bashrc, /etc/profile
    • ~/.bashrc.d/*.sh, ~/.bash/*.sh
    
  ${CHIEF_COLOR_MAGENTA}Chief Core Files:${CHIEF_NO_COLOR}
    • \$CHIEF_CONFIG (your configuration)
    • \$CHIEF_PATH/chief.sh (main script)
    • \$CHIEF_PATH/libs/core/chief_library.sh (core library)
    • \$CHIEF_PATH/libs/core/plugins/*.sh (core plugins)
    
  ${CHIEF_COLOR_MAGENTA}User Plugin Directories:${CHIEF_NO_COLOR}
    • \$CHIEF_CFG_PLUGINS_PATH/*.sh (configured: ${CHIEF_CFG_PLUGINS_PATH:-"not set"})
    • ~/.chief_plugins/*.sh (default location)
    • ~/.local/share/chief/plugins/*.sh (XDG standard)
    • Plugins linked with chief.plugin link (CHIEF_CFG_PLUGINS_EXTRA_PATHS)

  ${CHIEF_COLOR_MAGENTA}Contrib Plugins:${CHIEF_NO_COLOR}
    • \$CHIEF_PATH/libs/contrib/plugins, the ones enabled (CHIEF_CFG_PLUGINS_ENABLED_CONTRIB)

${CHIEF_COLOR_BLUE}Search Patterns:${CHIEF_NO_COLOR} (where a statement starts; not in comments or strings)
  Variables:  export VAR=, declare -x VAR=; VAR= when VAR is exported here or is CHIEF_*
  Functions:  function name, name()
  Aliases:    alias name=

${CHIEF_COLOR_GREEN}Status Indicators:${CHIEF_NO_COLOR}
  ${CHIEF_SYMBOL_CHECK} Currently loaded and active
  ${CHIEF_SYMBOL_CROSS} Found in files but not loaded

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.whereis CHIEF_PATH         # A variable
  chief.whereis chief.git_commit   # A function
  chief.whereis begin              # An alias
  chief.whereis git_               # Every loaded name containing git_ (chief.git_commit, ...)
  chief.whereis cfg_plugins        # Part of a name, any case: CHIEF_CFG_PLUGINS_PATH, ...
  chief.whereis chief --page 2     # The second page of names containing chief

${CHIEF_COLOR_BLUE}Output Features:${CHIEF_NO_COLOR}
- Shows exact file locations and line numbers
- Indicates if definitions are currently active
- Warns about duplicate definitions
- Cross-references runtime status with file locations"

  if [[ -z $1 ]] || [[ $1 == "-?" ]] || [[ $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  local name="" page=1
  while (( $# )); do
    case "$1" in
      -\?|--help) __chief_help_print "${USAGE}"; return ;;
      --page)
        if [[ ! "${2:-}" =~ ^[1-9][0-9]*$ ]]; then
          echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} --page needs a page number (1, 2, ...)." >&2
          return 1
        fi
        page="$2"; shift 2 ;;
      --page=*)
        page="${1#--page=}"
        if [[ ! "$page" =~ ^[1-9][0-9]*$ ]]; then
          echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} --page needs a page number (1, 2, ...)." >&2
          return 1
        fi
        shift ;;
      *)
        if [[ -n "$name" ]]; then
          echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} one name at a time ('${name}', then '$1')." >&2
          return 1
        fi
        name="$1"; shift ;;
    esac
  done
  if [[ -z "$name" ]]; then
    __chief_help_print "${USAGE}"
    return 1
  fi
  local total_found=0
  local -a found_files=()
  
  # Build search file list
  local search_files=()
  local file dir plugin_dir line_num line_content
  
  # System startup scripts
  for file in ~/.bashrc ~/.bash_profile ~/.bash_login ~/.profile /etc/bashrc /etc/bash.bashrc /etc/profile; do
    [[ -f "$file" ]] && search_files+=("$file")
  done
  
  # Shell config directories  
  for dir in ~/.bashrc.d ~/.bash; do
    if [[ -d "$dir" ]]; then
      while IFS= read -r -d '' file; do
        search_files+=("$file")
      done < <(find -L "$dir" \( -name "*.sh" -o -name "*.bash" \) -type f -print0 2>/dev/null)
    fi
  done
  
  # Chief core files
  for file in "${CHIEF_CONFIG}" "${CHIEF_PATH}/chief.sh" "${CHIEF_PATH}/libs/core/chief_library.sh"; do
    [[ -f "$file" ]] && search_files+=("$file")
  done
  
  # Chief core plugins
  if [[ -d "${CHIEF_PATH}/libs/core/plugins" ]]; then
    while IFS= read -r -d '' file; do
      search_files+=("$file")
    done < <(find -L "${CHIEF_PATH}/libs/core/plugins" -name "*.sh" -type f -print0 2>/dev/null)
  fi
  
  # User plugins
  # Determine the correct plugin directory for search
  local configured_plugin_dir
  if [[ ${CHIEF_CFG_PLUGINS_TYPE} == "remote" && -n ${CHIEF_CFG_PLUGINS_GIT_PATH} ]]; then
    configured_plugin_dir="${CHIEF_CFG_PLUGINS_PATH}/${CHIEF_CFG_PLUGINS_GIT_PATH}"
  else
    configured_plugin_dir=${CHIEF_CFG_PLUGINS_PATH}
  fi
  
  # Same discovery as the loader: flat *_chief-plugin.sh and <name>/<name>_chief-plugin.sh.
  # files/, scripts/, and templates/ are not walked.
  for plugin_dir in "${configured_plugin_dir}" ~/.chief_plugins ~/.local/share/chief/plugins; do
    if [[ -n "$plugin_dir" && -d "$plugin_dir" ]]; then
      while IFS= read -r file; do
        [[ -n "$file" && -f "$file" ]] && search_files+=("$file")
      done < <(__chief_plugin_files "$plugin_dir")
    fi
  done

  # Plugins linked from CHIEF_CFG_PLUGINS_EXTRA_PATHS (chief.plugin link), as the loader sees them
  local p_name p_state p_origin p_where p_note p_file p_clash
  while IFS=$'\037' read -r p_name p_state p_origin p_where p_note p_file p_clash; do
    [[ "$p_origin" == "extra" && "$p_state" == "enabled" && -f "$p_file" ]] && search_files+=("$p_file")
  done < <(__chief_user_plugin_inventory 2>/dev/null)

  # Contrib plugins that are enabled (CHIEF_CFG_PLUGINS_ENABLED_CONTRIB)
  while IFS= read -r file; do
    p_name="${file##*/}"; p_name="${p_name%%_*}"
    [[ -f "$file" ]] && ! __chief_plugin_disabled contrib "$p_name" && search_files+=("$file")
  done < <(__chief_plugin_files "${CHIEF_PATH}/libs/contrib/plugins")

  # Spelled with a different case than one loaded name (git_editor for GIT_EDITOR)? Search for
  # that name in full, so every definition is listed and duplicates are flagged.
  if ! declare -F "$name" >/dev/null 2>&1 && ! alias "$name" >/dev/null 2>&1 \
     && ! { [[ "$name" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]] && declare -p "$name" >/dev/null 2>&1 && __chief_whereis_is_envvar "$name"; }; then
    local -a same_case=()
    mapfile -t same_case < <({ compgen -A function; compgen -a; compgen -e; compgen -v | grep '^CHIEF_'; } \
      | grep -ixF -- "$name" | sort -u)
    if (( ${#same_case[@]} == 1 )) && [[ "${same_case[0]}" != "$name" ]]; then
      echo -e "${CHIEF_COLOR_CYAN}No loaded name is spelled '${name}'; using ${CHIEF_COLOR_YELLOW}${same_case[0]}${CHIEF_NO_COLOR}"
      name="${same_case[0]}"
    fi
  fi

  echo -e "${CHIEF_COLOR_CYAN}Searching for: ${CHIEF_COLOR_YELLOW}${name}${CHIEF_NO_COLOR}"
  echo -e "${CHIEF_COLOR_CYAN}Checking ${#search_files[@]} files...${CHIEF_NO_COLOR}"
  echo

  # Search all files for definitions (see __chief_whereis_defs for what counts)
  for file in "${search_files[@]}"; do
    if [[ -f "$file" && -r "$file" ]] && grep -qF -- "$name" "$file" 2>/dev/null; then
      local matches
      matches=$(__chief_whereis_defs any "$name" "$file")

      if [[ -n "$matches" ]]; then
        found_files+=("$file")
        echo -e "${CHIEF_COLOR_GREEN}Found in:${CHIEF_NO_COLOR} $file"
        while IFS=: read -r line_num line_content; do
          # Never print a value: a variable found here is often a token or password.
          line_content="$(__chief_whereis_hide_value "$name" "$line_content")"
          echo -e "  ${CHIEF_COLOR_CYAN}Line ${line_num}:${CHIEF_NO_COLOR} ${line_content}"
          ((total_found++))
        done <<< "$matches"
        echo
      fi
    fi
  done

  # Check current runtime status
  local is_var=false is_func=false is_alias=false
  
  # Environment variable or Chief setting (only check if valid bash variable name)
  if [[ "$name" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]] && declare -p "$name" >/dev/null 2>&1 && __chief_whereis_is_envvar "$name"; then
    is_var=true
  fi
  
  # Function
  if declare -f "$name" >/dev/null 2>&1; then
    is_func=true
  fi

  # A loaded function can come from a file outside the list above, e.g. a helper file a
  # plugin sources from elsewhere (~/.config/<tool>/...). Bash records
  # where each function was defined: `declare -F` with extdebug prints "name line file".
  local func_file="" func_line=""
  if $is_func; then
    local had_extdebug=false
    shopt -q extdebug && had_extdebug=true
    shopt -s extdebug
    local _fname
    read -r _fname func_line func_file < <(declare -F "$name")
    $had_extdebug || shopt -u extdebug
    local f seen=false
    for f in "${found_files[@]}"; do
      [[ "$f" -ef "$func_file" ]] && seen=true
    done
    if [[ -f "$func_file" ]] && ! $seen; then
      echo -e "${CHIEF_COLOR_GREEN}Found in:${CHIEF_NO_COLOR} $func_file ${CHIEF_COLOR_CYAN}(where Bash loaded it from; not a plugin file)${CHIEF_NO_COLOR}"
      echo -e "  ${CHIEF_COLOR_CYAN}Line ${func_line}:${CHIEF_NO_COLOR} $(sed -n "${func_line}p" "$func_file")"
      echo
      ((total_found++))
    fi
  fi
  
  # Alias
  if alias "$name" >/dev/null 2>&1; then
    is_alias=true
  fi

  # Show runtime status
  if $is_var || $is_func || $is_alias; then
    echo -e "${CHIEF_COLOR_GREEN}CURRENTLY LOADED:${CHIEF_NO_COLOR}"
    
    if $is_var; then
      local var_where=""
      [[ -z "$(__chief_whereis_first_def var "$name" "${search_files[@]}")" ]] &&
        var_where="; $(__chief_whereis_origin "$name" "$(__chief_whereis_evals "${search_files[@]}")" "${#search_files[@]}")"
      echo -e "  ${CHIEF_SYMBOL_CHECK} Variable: ${name} is set ${CHIEF_COLOR_CYAN}(value hidden${var_where})${CHIEF_NO_COLOR}"
    fi
    
    if $is_func; then
      if [[ -f "$func_file" ]]; then
        echo -e "  ${CHIEF_SYMBOL_CHECK} Function: ${name}()  ${CHIEF_COLOR_CYAN}(defined at ${func_file}:${func_line})${CHIEF_NO_COLOR}"
      else
        echo -e "  ${CHIEF_SYMBOL_CHECK} Function: ${name}()  ${CHIEF_COLOR_CYAN}(defined at the prompt or in a file that's gone)${CHIEF_NO_COLOR}"
      fi
    fi
    
    if $is_alias; then
      local alias_def
      alias_def=$(alias "$name" 2>/dev/null)
      echo -e "  ${CHIEF_SYMBOL_CHECK} Alias: ${CHIEF_COLOR_GREEN}${name}${CHIEF_NO_COLOR}=${alias_def#alias "$name"=}"
    fi
    echo
  fi

  # Only part of a name? List the loaded names that contain it (functions with where they're defined).
  if ! $is_var && ! $is_func && ! $is_alias; then
    __chief_whereis_partial "$name" "$page" "${search_files[@]}" && return 0
  fi

  # Summary
  if [[ $total_found -eq 0 ]]; then
    echo -e "${CHIEF_COLOR_RED}No definitions found for '${name}'${CHIEF_NO_COLOR}"
    if ! $is_var && ! $is_func && ! $is_alias; then
      echo -e "${CHIEF_COLOR_YELLOW}Not currently loaded in memory${CHIEF_NO_COLOR}"
    fi
  else
    echo -e "${CHIEF_COLOR_GREEN}Found ${total_found} definition(s)${CHIEF_NO_COLOR}"
    if [[ $total_found -gt 1 ]]; then
      echo -e "${CHIEF_COLOR_YELLOW}WARNING: Multiple definitions detected${CHIEF_NO_COLOR}"
    fi
    
    if ! $is_var && ! $is_func && ! $is_alias; then
      echo -e "${CHIEF_COLOR_YELLOW}Found in files but not currently loaded${CHIEF_NO_COLOR}"
    fi
  fi
}
