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

set -e  # Exit on any error

# Parse command line arguments. CHIEF_PATH and CHIEF_CONFIG from the environment (set in every
# Chief shell) are the defaults; --path and --config override them.
CHIEF_PATH_FROM_ENV=false
[[ -n "${CHIEF_PATH:-}" ]] && CHIEF_PATH_FROM_ENV=true
CHIEF_PATH="${CHIEF_PATH:-$HOME/.chief}"
CHIEF_CONFIG="${CHIEF_CONFIG:-$HOME/.chief_config.sh}"
CHIEF_BASH_PROFILE="$HOME/.bash_profile"
CHIEF_BASHRC="$HOME/.bashrc"

# An option that takes a value must have one: stop with an error instead of looping forever.
__chief_uninstall_need_value() {
  if [[ "$2" -lt 2 || -z "$3" || "$3" == -* ]]; then
    echo "ERROR: $1 needs a value" >&2
    echo "Use --help for usage information" >&2
    exit 1
  fi
}

while [[ $# -gt 0 ]]; do
  case $1 in
    --path)
      __chief_uninstall_need_value "$1" "$#" "${2:-}"
      CHIEF_PATH="$2"
      CHIEF_PATH_FROM_ENV=false
      shift 2
      ;;
    --config)
      __chief_uninstall_need_value "$1" "$#" "${2:-}"
      CHIEF_CONFIG="$2"
      shift 2
      ;;
    --help|-h)
      echo "Usage: $0 [OPTIONS]"
      echo ""
      echo "Uninstall Chief - Bash Plugin Manager & Terminal Enhancement Tool"
      echo ""
      echo "Options:"
      echo "  --path PATH       Installation directory (default: \$CHIEF_PATH, else ~/.chief)"
      echo "  --config CONFIG   Configuration file path (default: \$CHIEF_CONFIG, else ~/.chief_config.sh)"
      echo "  --help, -h        Show this help message"
      echo ""
      exit 0
      ;;
    *)
      echo "Unknown option: $1"
      echo "Use --help for usage information"
      exit 1
      ;;
  esac
done

# Website for the banner: read from the installed VERSION file (not run), else the default.
CHIEF_WEBSITE="https://chief.randyo.dev"
if [[ -f "${CHIEF_PATH}/VERSION" ]]; then
  __w="$(grep -m1 -E '^[[:space:]]*(export[[:space:]]+)?CHIEF_WEBSITE=' "${CHIEF_PATH}/VERSION" 2>/dev/null || true)"
  __w="${__w#*=}"; __w="${__w#\"}"; __w="${__w%%\"*}"; __w="${__w%%[[:space:]]*}"
  [[ -n "$__w" ]] && CHIEF_WEBSITE="$__w"
  unset __w
fi

# Colors: ANSI only when stdout is a capable TTY (same policy as chief_library.sh).
__chief_tools_stdout_color_ok() {
  [[ -z "${NO_COLOR:-}" ]] || return 1
  [[ -n "${CHIEF_FORCE_COLOR:-}" ]] && return 0
  [[ -t 1 && -n "${TERM:-}" && "${TERM}" != dumb ]]
}
if __chief_tools_stdout_color_ok; then
  RED='\033[0;31m'
  BLUE='\033[0;34m'
  CYAN='\033[0;36m'
  GREEN='\033[0;32m'
  YELLOW='\033[1;33m'
  NC='\033[0m'
else
  RED=''
  BLUE=''
  CYAN=''
  GREEN=''
  YELLOW=''
  NC=''
fi

confirm() {
  read -p "$1 ([y]es or [N]o): " -r
  [[ $REPLY =~ ^[Yy]$ ]]
}

# Normalise a path as written in a profile: drop surrounding quotes, expand a leading ~, $HOME
# or ${HOME}, collapse // and drop trailing slashes. Anything else is left as written.
norm_profile_path() {
  local v="$1" lit_home='$HOME' lit_home_b='${HOME}' two='//' one='/'
  if [[ "$v" == \"*\" || "$v" == \'*\' ]]; then v="${v:1:${#v}-2}"; fi
  if [[ "$v" == "~" || "$v" == "~/"* ]]; then
    v="$HOME${v:1}"
  elif [[ "$v" == "$lit_home_b" || "$v" == "$lit_home_b/"* ]]; then
    v="$HOME${v#"$lit_home_b"}"
  elif [[ "$v" == "$lit_home" || "$v" == "$lit_home/"* ]]; then
    v="$HOME${v#"$lit_home"}"
  fi
  while [[ "$v" == *//* ]]; do v="${v//$two/$one}"; done
  while [[ "$v" == */ && "$v" != / ]]; do v="${v%/}"; done
  printf '%s' "$v"
}

# Is this profile line one the installer wrote for the install being removed? The three lines
# (export CHIEF_PATH=..., export CHIEF_CONFIG=..., source .../chief.sh) match in their usual
# spellings (~, $HOME, ${HOME}, quotes, trailing slash, "." for source), and only when they point
# at the path being removed. "source $CHIEF_PATH/chief.sh" matches too: that variable goes with it.
is_chief_profile_line() {
  local l="$1" want_path want_config v
  l="${l%$'\r'}"
  l="${l#"${l%%[![:space:]]*}"}"; l="${l%"${l##*[![:space:]]}"}"
  want_path="$(norm_profile_path "$CHIEF_PATH")"
  want_config="$(norm_profile_path "$CHIEF_CONFIG")"
  local re_path='^export[[:space:]]+CHIEF_PATH=([^[:space:]]+)$'
  local re_config='^export[[:space:]]+CHIEF_CONFIG=([^[:space:]]+)$'
  local re_source='^(source|\.)[[:space:]]+([^[:space:]]+)$'
  if [[ "$l" =~ $re_path ]]; then
    [[ "$(norm_profile_path "${BASH_REMATCH[1]}")" == "$want_path" ]]; return
  fi
  if [[ "$l" =~ $re_config ]]; then
    [[ "$(norm_profile_path "${BASH_REMATCH[1]}")" == "$want_config" ]]; return
  fi
  if [[ "$l" =~ $re_source ]]; then
    v="$(norm_profile_path "${BASH_REMATCH[2]}")"
    case "$v" in
      "$want_path/chief.sh"|'$CHIEF_PATH/chief.sh'|'${CHIEF_PATH}/chief.sh') return 0 ;;
    esac
  fi
  return 1
}

# Is this the one line the installer writes to ~/.bashrc (BASHRC_LINE in install.sh), for the
# install being removed?
is_chief_bashrc_line() {
  local l="${1%$'\r'}" start='if [[ $- == *i* ]] && ! shopt -q login_shell && ! declare -F chief.help >/dev/null; then export CHIEF_PATH='
  [[ "$l" == "$start"*"; source $CHIEF_PATH/chief.sh; fi" ]]
}

# Remove the lines the installer wrote to the profile, and only those (see is_chief_profile_line
# and is_chief_bashrc_line).
# Writes through the path, so a symlinked profile stays a link and its target is edited. Same on
# macOS and Linux (no sed -i).
remove_profile_lines() {
  local profile="$1" line out="" removed=0 tmp
  while IFS= read -r line || [[ -n "$line" ]]; do
    if is_chief_profile_line "$line" || is_chief_bashrc_line "$line"; then
      removed=$((removed + 1))
    else
      out+="${line}"$'\n'
    fi
  done < "$profile"
  if (( removed > 0 )); then
    tmp="$(mktemp "${TMPDIR:-/tmp}/chief-profile.XXXXXX")" || return 1
    # >| writes even with noclobber on; writing into the file keeps its owner, mode and links.
    if ! printf '%s' "$out" >| "$tmp" || ! cat "$tmp" >| "$profile"; then
      rm -f "$tmp"
      return 1
    fi
    rm -f "$tmp"
  fi
  echo "$removed"
}

# After removal: warn about each remaining profile line that sources a chief.sh that no longer
# exists (every new shell would print an error), and list other lines that mention Chief.
report_leftover_lines() {
  local profile="$1" line n=0 v broken=() other=()
  local re_source='^[[:space:]]*(source|\.)[[:space:]]+([^[:space:]]*chief\.sh)([[:space:];]|$)'
  local re_mention='CHIEF_PATH|CHIEF_CONFIG|chief\.sh'
  while IFS= read -r line || [[ -n "$line" ]]; do
    n=$((n + 1))
    line="${line%$'\r'}"
    if [[ "$line" =~ $re_source ]]; then
      v="$(norm_profile_path "${BASH_REMATCH[2]}")"
      if [[ "$v" == *CHIEF_PATH* || ( "$v" != *'$'* && ! -f "$v" ) ]]; then
        broken+=("$n: $line")
        continue
      fi
    fi
    [[ "$line" =~ $re_mention ]] && other+=("$n: $line")
  done < "$profile"
  local item
  if (( ${#broken[@]} > 0 )); then
    echo -e "${RED}WARNING: $profile still sources a chief.sh that no longer exists; every new shell will show an error. Remove or fix these lines:${NC}"
    for item in "${broken[@]}"; do echo -e "${RED}  $profile:$item${NC}"; done
  fi
  if (( ${#other[@]} > 0 )); then
    echo -e "${YELLOW}INFO: These lines in $profile still mention Chief; they were left as they are:${NC}"
    for item in "${other[@]}"; do echo "  $profile:$item"; done
  fi
  return 0
}

# Before deleting the install folder: if it is (part of) a git checkout with work that would be
# lost (uncommitted changes, commits not on any remote, stashes), say so and require the full
# path to be typed. Anything else stops with nothing changed.
guard_checkout_removal() {
  local dir="$1" reasons=() top real n
  command -v git >/dev/null 2>&1 || return 0
  git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 0
  real="$(cd "$dir" && pwd -P)"
  top="$(cd "$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null && pwd -P || true)"
  n="$(git -C "$dir" status --porcelain -- . 2>/dev/null | wc -l | tr -d ' ')"
  [[ "$n" -gt 0 ]] && reasons+=("$n uncommitted change(s)")
  if [[ -n "$top" && "$top" == "$real" ]]; then
    n="$(git -C "$dir" log --branches --not --remotes --oneline 2>/dev/null | wc -l | tr -d ' ')"
    [[ "$n" -gt 0 ]] && reasons+=("$n commit(s) not pushed to any remote")
    n="$(git -C "$dir" stash list 2>/dev/null | wc -l | tr -d ' ')"
    [[ "$n" -gt 0 ]] && reasons+=("$n stash(es)")
  fi
  (( ${#reasons[@]} == 0 )) && return 0
  echo -e "${RED}WARNING: $dir is a git checkout with work that would be lost:${NC}"
  local r
  for r in "${reasons[@]}"; do echo -e "${RED}  - $r${NC}"; done
  echo -e "${YELLOW}Deleting it cannot be undone. To go ahead anyway, type the full path: $dir${NC}"
  local answer=""
  read -r -p "Path to delete (anything else cancels): " answer || answer=""
  if [[ "$answer" != "$dir" ]]; then
    echo -e "${YELLOW}Uninstallation cancelled. Nothing was changed.${NC}"
    exit 1
  fi
  return 0
}

print_banner() {
  echo -e "${YELLOW}        __    _      ____${NC}"
  echo -e "${YELLOW}  _____/ /_  (_)__  / __/${NC}"
  echo -e "${YELLOW} / ___/ __ \\/ / _ \\/ /_  ${NC}"
  echo -e "${YELLOW}/ /__/ / / / /  __/ __/ ${NC}"
  echo -e "${YELLOW}\\___/_/ /_/_/\\___/_/ ${CYAN}${CHIEF_WEBSITE}${NC}"
  echo ""
  echo -e "${GREEN}SUCCESS: Chief uninstalled successfully!${NC}"
  echo -e "${CYAN}Thank you for using Chief!${NC}"
}

uninstall_chief() {
  echo -e "${CYAN}========================================${NC}"
  echo -e "${CYAN}       CHIEF UNINSTALLATION${NC}"
  echo -e "${CYAN}========================================${NC}"
  echo ""
  echo -e "${CYAN}  Directory: ${NC}$CHIEF_PATH"
  if $CHIEF_PATH_FROM_ENV; then
    echo -e "${YELLOW}             (from CHIEF_PATH in your environment; use --path to pick another)${NC}"
  fi
  echo -e "${CYAN}  Config:    ${NC}$CHIEF_CONFIG"
  echo ""

  # Check if Chief is installed
  if [[ ! -d "$CHIEF_PATH" ]]; then
    echo -e "${YELLOW}WARNING: Chief is not installed at $CHIEF_PATH${NC}"
    exit 1
  fi

  # Confirm uninstallation
  echo -e "${RED}WARNING: This will completely remove Chief from your system${NC}"
  echo -e "${YELLOW}INFO: Your configuration will be backed up as ${CHIEF_CONFIG}.backup${NC}"
  echo -e "${YELLOW}INFO: Custom plugins will NOT be removed${NC}"
  echo ""
  
  if ! confirm "Are you sure you want to uninstall Chief?"; then
    echo -e "${YELLOW}Uninstallation cancelled${NC}"
    exit 0
  fi
  guard_checkout_removal "$CHIEF_PATH"

  # Remove installation directory
  echo -e "${BLUE}Removing installation directory...${NC}"
  # Change to home directory to avoid issues if running from within Chief directory
  cd "$HOME"
  rm -rf "$CHIEF_PATH"
  echo -e "${GREEN}SUCCESS: Installation directory removed${NC}"

  # Backup and remove configuration file
  if [[ -f "$CHIEF_CONFIG" ]]; then
    echo -e "${BLUE}Backing up configuration file...${NC}"
    cp "$CHIEF_CONFIG" "${CHIEF_CONFIG}.backup"
    rm -f "$CHIEF_CONFIG"
    echo -e "${GREEN}SUCCESS: Configuration backed up and removed${NC}"
  fi

  # Remove lines from .bash_profile and .bashrc
  local profile removed
  for profile in "$CHIEF_BASH_PROFILE" "$CHIEF_BASHRC"; do
    [[ -f "$profile" ]] || continue
    echo -e "${BLUE}Cleaning up $profile...${NC}"
    if ! removed="$(remove_profile_lines "$profile")"; then
      echo -e "${RED}ERROR: Could not update $profile; remove the Chief lines by hand${NC}"
      exit 1
    fi
    echo -e "${GREEN}SUCCESS: Shell configuration cleaned (${removed} Chief line(s) removed)${NC}"
    # Lines we did not write: warn about broken chief.sh sources, list the rest.
    report_leftover_lines "$profile"
  done

  print_banner
}

# Main uninstallation flow
uninstall_chief