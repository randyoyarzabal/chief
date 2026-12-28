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

# Read one NAME="value" constant from a Chief VERSION file without running the file.
# Prints the value; returns 1 if the file or the name isn't there.
__chief_install_read_const() {
  local file="$1" name="$2" line value
  [[ -f "$file" ]] || return 1
  line="$(grep -m1 -E "^[[:space:]]*(export[[:space:]]+)?${name}=" "$file" 2>/dev/null)" || return 1
  value="${line#*=}"
  if [[ "$value" == \"* ]]; then
    value="${value#\"}"; value="${value%%\"*}"
  elif [[ "$value" == \'* ]]; then
    value="${value#\'}"; value="${value%%\'*}"
  else
    value="${value%%[[:space:]#]*}"
  fi
  printf '%s' "$value"
}

# Values from the environment (CHIEF_PATH, CHIEF_CONFIG, CHIEF_INSTALL_GIT_BRANCH) are the
# defaults; --path, --config and --branch still override them. Capture them before the
# VERSION file is read.
__chief_env_branch="${CHIEF_INSTALL_GIT_BRANCH:-}"

# Built-in defaults, then the constants from the VERSION file beside this script when it runs
# from a Chief checkout or release. Under bash -c "$(curl ...)" there is no script file, so
# nothing is read from the current directory.
CHIEF_GIT_REPO="https://github.com/randyoyarzabal/chief.git"
CHIEF_INSTALL_GIT_BRANCH="main"
SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
if [[ -n "$SCRIPT_DIR" && -f "${SCRIPT_DIR}/../VERSION" && -f "${SCRIPT_DIR}/../chief.sh" ]]; then
  VERSION_FILE="${SCRIPT_DIR}/../VERSION"
  __v="$(__chief_install_read_const "$VERSION_FILE" CHIEF_GIT_REPO)" && [[ -n "$__v" ]] && CHIEF_GIT_REPO="$__v"
  __v="$(__chief_install_read_const "$VERSION_FILE" CHIEF_INSTALL_GIT_BRANCH)" && [[ -n "$__v" ]] && CHIEF_INSTALL_GIT_BRANCH="$__v"
  unset __v
fi
[[ -n "$__chief_env_branch" ]] && CHIEF_INSTALL_GIT_BRANCH="$__chief_env_branch"
unset __chief_env_branch
export CHIEF_GIT_REPO CHIEF_INSTALL_GIT_BRANCH

# An option that takes a value must have one: stop with an error instead of looping forever.
__chief_install_need_value() {
  if [[ "$2" -lt 2 || -z "$3" || "$3" == -* ]]; then
    echo "ERROR: $1 needs a value" >&2
    echo "Use --help for usage information" >&2
    exit 1
  fi
}

# Default settings
CHIEF_BASH_PROFILE="$HOME/.bash_profile"
CHIEF_BASHRC="$HOME/.bashrc"
# Make Bash the login shell: only with --default-shell, or a yes to the question at the end.
SET_DEFAULT_SHELL=false
CHIEF_CONFIG="${CHIEF_CONFIG:-$HOME/.chief_config.sh}"
# Remember when the install folder came from the environment, so prompts can say so.
CHIEF_PATH_FROM_ENV=false
[[ -n "${CHIEF_PATH:-}" ]] && CHIEF_PATH_FROM_ENV=true
CHIEF_PATH="${CHIEF_PATH:-$HOME/.chief}"
LOCAL_INSTALL=false
BRANCH_SPECIFIED=false
# Shared plugins repo to adopt (--repo): plugins, shared/personal settings, profile and secrets.
REPO_URL=""
REPO_PATH=""
REPO_BRANCH=""
REPO_DIR="$HOME/chief_plugins"
CHIEF_USER_NAME=""

# Parse command line arguments
while [[ $# -gt 0 ]]; do
  case $1 in
    --local)
      LOCAL_INSTALL=true
      shift
      ;;
    --branch)
      __chief_install_need_value "$1" "$#" "${2:-}"
      CHIEF_INSTALL_GIT_BRANCH="$2"
      BRANCH_SPECIFIED=true
      shift 2
      ;;
    --path)
      __chief_install_need_value "$1" "$#" "${2:-}"
      CHIEF_PATH="$2"
      CHIEF_PATH_FROM_ENV=false
      shift 2
      ;;
    --config)
      __chief_install_need_value "$1" "$#" "${2:-}"
      CHIEF_CONFIG="$2"
      shift 2
      ;;
    --repo)
      __chief_install_need_value "$1" "$#" "${2:-}"
      REPO_URL="$2"
      shift 2
      ;;
    --repo-path)
      __chief_install_need_value "$1" "$#" "${2:-}"
      REPO_PATH="$2"
      shift 2
      ;;
    --repo-branch)
      __chief_install_need_value "$1" "$#" "${2:-}"
      REPO_BRANCH="$2"
      shift 2
      ;;
    --repo-dir)
      __chief_install_need_value "$1" "$#" "${2:-}"
      REPO_DIR="$2"
      shift 2
      ;;
    --user)
      __chief_install_need_value "$1" "$#" "${2:-}"
      CHIEF_USER_NAME="$2"
      shift 2
      ;;
    --default-shell)
      SET_DEFAULT_SHELL=true
      shift
      ;;
    --help|-h)
      echo "Usage: $0 [OPTIONS]"
      echo ""
      echo "Install Chief - Bash Plugin Manager & Terminal Enhancement Tool"
      echo ""
      echo "Options:"
      echo "  --local           Install from local directory (for disconnected"
      echo "                    environments without git connectivity)"
      echo "  --branch BRANCH   Git branch to install from (default: \$CHIEF_INSTALL_GIT_BRANCH, else main)"
      echo "                    Note: Ignored when using --local"
      echo "  --path PATH       Installation directory (default: \$CHIEF_PATH, else ~/.chief)"
      echo "  --config CONFIG   Configuration file path (default: \$CHIEF_CONFIG, else ~/.chief_config.sh)"
      echo "  --default-shell   Also make Bash your default (login) shell, with chsh. Without"
      echo "                    it, the installer asks, and the default answer is no"
      echo ""
      echo "Adopt a shared plugins repo (onboard a new host in one step):"
      echo "  --repo URL        Git URL of your shared plugins repo (plugins, shared settings,"
      echo "                    profile and secrets)"
      echo "  --repo-path DIR   Optional. Default: the repo root. Pass it only"
      echo "                    when Chief's files are a subfolder of a repo"
      echo "                    that also holds other things (e.g. bash/plugins)"
      echo "  --repo-branch B   Branch to use (default: the repo's default branch)"
      echo "  --repo-dir DIR    Where to clone it (default: ~/chief_plugins)"
      echo "  --user NAME       Your Chief identity: your folder users/NAME/ in the repo."
      echo "                    Needed when the repo has a users/ folder (a team repo);"
      echo "                    asked for when there's a terminal"
      echo ""
      echo "Example (dedicated repo, files at the root):"
      echo "  $0 --repo git@github.com:yourusername/my-plugins.git --user alice"
      echo "Subfolder of a repo that also holds other things:"
      echo "  $0 --repo git@github.com:yourusername/dotfiles.git \\"
      echo "     --repo-path bash/plugins --user alice"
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

# How to get a current Bash on macOS, with a first step when Homebrew isn't installed either.
__chief_install_bash_steps() {
  if ! command -v brew >/dev/null 2>&1 && [[ ! -x /opt/homebrew/bin/brew && ! -x /usr/local/bin/brew ]]; then
    echo -e "${CYAN}  - Install Homebrew, a free package manager: https://brew.sh (do its \"Next steps\" too)${NC}"
  fi
  echo -e "${CYAN}  - Install a current Bash:  brew install bash${NC}"
  echo -e "${CYAN}  - Open a new terminal and type 'bash'. zsh can stay your default shell.${NC}"
}

# Chief itself needs Bash 4.0+ (associative arrays, declare -g). This installer runs fine on 3.2,
# but the shell you load Chief in must be newer. Warn only; never block the install.
__chief_install_bash_notice() {
  local cand brew_bash=""
  for cand in /opt/homebrew/bin/bash /usr/local/bin/bash; do
    [[ -x "$cand" ]] && { brew_bash="$cand"; break; }
  done
  local current_major="${BASH_VERSINFO[0]:-0}"
  local newer_ok=false
  if [[ -n "$brew_bash" ]] && "$brew_bash" -c '(( BASH_VERSINFO[0] >= 4 ))' 2>/dev/null; then
    newer_ok=true
  fi
  (( current_major >= 4 )) && return 0
  if [[ "$(uname -s)" == "Darwin" ]]; then
    echo -e "${YELLOW}NOTE: Chief needs Bash 4.0+, but this shell is Bash ${BASH_VERSION} (the macOS system bash).${NC}"
    if $newer_ok; then
      echo -e "${CYAN}A newer Bash is installed at ${brew_bash}. Make your terminal use it (set the terminal's${NC}"
      echo -e "${CYAN}command to '${brew_bash} -l'), otherwise Chief plugins will fail with 'declare: -A: invalid option'.${NC}"
    else
      echo -e "${CYAN}You can finish this install now. To get a current Bash:${NC}"
      __chief_install_bash_steps
    fi
    echo -e "${CYAN}Chief will also print these steps at start-up until it is running under Bash 4+.${NC}"
  else
    echo -e "${YELLOW}NOTE: Chief needs Bash 4.0+, but this shell is Bash ${BASH_VERSION}. Upgrade Bash with your package manager.${NC}"
  fi
  echo ""
}
__chief_install_bash_notice

# Validate argument combinations
if $LOCAL_INSTALL && $BRANCH_SPECIFIED; then
  echo -e "${YELLOW}WARNING: --branch option is ignored when using --local installation.${NC}"
  echo -e "${CYAN}Local installations use the files present in the current directory,${NC}"
  echo -e "${CYAN}not a specific git branch. This is intended for disconnected environments.${NC}"
  echo ""
fi

# --repo: ask for --user (your Chief identity) now if there's a terminal. Without one, carry on;
# setup_repo warns if the repo turns out to be a team repo (it has users/), where it's needed.
if [[ -n "$REPO_URL" ]]; then
  REPO_PATH="${REPO_PATH#/}"; REPO_PATH="${REPO_PATH%/}"
  REPO_DIR="${REPO_DIR/#\~/$HOME}"
  if [[ -z "$CHIEF_USER_NAME" ]] && { : </dev/tty; } 2>/dev/null; then
    printf 'Your Chief user name (your folder users/<name>/ in a team repo; the same on every host) [%s]: ' "${USER:-$(id -un)}"
    read -r CHIEF_USER_NAME </dev/tty
    CHIEF_USER_NAME="${CHIEF_USER_NAME:-${USER:-$(id -un)}}"
  fi
  if [[ -n "$CHIEF_USER_NAME" && ! "$CHIEF_USER_NAME" =~ ^[A-Za-z0-9._-]+$ ]]; then
    echo -e "${RED}ERROR: '$CHIEF_USER_NAME' isn't a valid user name (letters, digits, . _ -).${NC}"
    exit 1
  fi
fi

# Configuration lines to add to .bash_profile
CONFIG_LINES=(
  "export CHIEF_PATH=$CHIEF_PATH"
  "export CHIEF_CONFIG=$CHIEF_CONFIG"
  "source $CHIEF_PATH/chief.sh"
)

# The one line for ~/.bashrc. "bash" typed in another shell (zsh, the macOS default) starts a
# non-login shell, which reads ~/.bashrc and not ~/.bash_profile. The line does nothing in a
# script, in a login shell (~/.bash_profile loads Chief there, and often sources ~/.bashrc too),
# or when Chief is already loaded. uninstall.sh removes it (is_chief_bashrc_line): keep in step.
BASHRC_LINE="if [[ \$- == *i* ]] && ! shopt -q login_shell && ! declare -F chief.help >/dev/null; then export CHIEF_PATH=$CHIEF_PATH; export CHIEF_CONFIG=$CHIEF_CONFIG; source $CHIEF_PATH/chief.sh; fi"

confirm() {
  read -p "$1 ([y]es or [N]o): " -r
  [[ $REPLY =~ ^[Yy]$ ]]
}

# Before deleting an existing install folder: if it is (part of) a git checkout with work that
# would be lost (uncommitted changes, commits not on any remote, stashes), say so and require
# the full path to be typed. Anything else stops the install with nothing changed.
guard_checkout_removal() {
  local dir="$1" reasons=() top real n
  command -v git >/dev/null 2>&1 || return 0
  git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 0
  real="$(cd "$dir" && pwd -P)"
  top="$(cd "$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null && pwd -P)"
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
    echo -e "${YELLOW}Installation aborted. Nothing was changed.${NC}"
    exit 1
  fi
}

print_banner() {
  # Read version and website from installed Chief VERSION file
  local version="Unknown"
  local website="https://chief.randyo.dev"  # Default fallback
  
  local value
  if value="$(__chief_install_read_const "$CHIEF_PATH/VERSION" CHIEF_VERSION)" && [[ -n "$value" ]]; then
    version="$value"
  fi
  if value="$(__chief_install_read_const "$CHIEF_PATH/VERSION" CHIEF_WEBSITE)" && [[ -n "$value" ]]; then
    website="$value"
  fi
  
  echo -e "${YELLOW}        __    _      ____${NC}"
  echo -e "${YELLOW}  _____/ /_  (_)__  / __/${NC}"
  echo -e "${YELLOW} / ___/ __ \\/ / _ \\/ /_  ${NC}"
  echo -e "${YELLOW}/ /__/ / / / /  __/ __/ ${NC}${version}"
  echo -e "${YELLOW}\\___/_/ /_/_/\\___/_/ ${CYAN}${website}${NC}"
  echo ""
  echo -e "${GREEN}SUCCESS: Chief installed successfully!${NC}"
}

install_chief() {
  local existing_installation=false source_path=""
  if $LOCAL_INSTALL; then
    # Resolve the source now, before anything changes directory or deletes the old install.
    source_path="$(cd "$(dirname "$0")/.." && pwd -P)"
    if [[ -d "$CHIEF_PATH" ]]; then
      local target_real
      target_real="$(cd "$CHIEF_PATH" && pwd -P)"
      # Installing a folder onto itself (or into/over a folder that contains it) would delete
      # the source before copying it.
      if [[ "$source_path" == "$target_real" || "$source_path/" == "$target_real/"* || "$target_real/" == "$source_path/"* ]]; then
        echo -e "${RED}ERROR: --local source ($source_path) and the install directory ($CHIEF_PATH) overlap. Nothing was changed.${NC}"
        echo -e "${YELLOW}Run install.sh --local from a separate copy of Chief (for example an unpacked release).${NC}"
        exit 1
      fi
    fi
  fi
  echo -e "${BLUE}Installing Chief...${NC}"
  if $CHIEF_PATH_FROM_ENV; then
    echo -e "${CYAN}  Directory: ${NC}$CHIEF_PATH ${YELLOW}(from CHIEF_PATH in your environment; --path picks another)${NC}"
  else
    echo -e "${CYAN}  Directory: ${NC}$CHIEF_PATH"
  fi
  echo -e "${CYAN}  Config:    ${NC}$CHIEF_CONFIG"
  if ! $LOCAL_INSTALL; then
    echo -e "${CYAN}  Branch:    ${NC}$CHIEF_INSTALL_GIT_BRANCH"
  else
    echo -e "${CYAN}  Mode:      ${NC}Local installation (disconnected)"
  fi
  echo ""

  # Check if already installed
  if [[ -d "$CHIEF_PATH" ]]; then
    existing_installation=true
    local from_env=""
    $CHIEF_PATH_FROM_ENV && from_env=" (this folder comes from CHIEF_PATH in your environment; use --path to pick another)"
    # Someone else's folder (a shared install on a managed host): never replace it.
    if [[ ! -O "$CHIEF_PATH" ]] || [[ ! -w "$CHIEF_PATH" ]]; then
      echo -e "${RED}ERROR: $CHIEF_PATH belongs to another user or isn't writable${from_env}. Nothing was changed.${NC}"
      echo -e "${CYAN}To install your own copy, add: --path ~/.chief${NC}"
      exit 1
    fi
    if $LOCAL_INSTALL; then
      echo -e "${YELLOW}INFO: Chief is already installed at $CHIEF_PATH${from_env}${NC}"
      if ! confirm "Update existing installation with local files?"; then
        echo -e "${YELLOW}Update aborted${NC}"
        exit 1
      fi
      guard_checkout_removal "$CHIEF_PATH"
      echo -e "${CYAN}Updating existing installation...${NC}"
    else
      echo -e "${YELLOW}WARNING: Chief is already installed at $CHIEF_PATH${from_env}${NC}"
      if ! confirm "Remove existing installation and reinstall?"; then
        echo -e "${YELLOW}Installation aborted${NC}"
        exit 1
      fi
      guard_checkout_removal "$CHIEF_PATH"
      echo -e "${CYAN}Removing existing installation...${NC}"
    fi
    
    # Check if we're running from within the target directory
    local current_dir="$(pwd)"
    local target_dir="$(cd "$CHIEF_PATH" && pwd 2>/dev/null || echo "$CHIEF_PATH")"
    
    if [[ "$current_dir" == "$target_dir"* ]]; then
      echo -e "${CYAN}Script running from within target directory, changing to safe location...${NC}"
      cd "$HOME" || cd /tmp || {
        echo -e "${RED}ERROR: Cannot change to safe directory${NC}"
        exit 1
      }
    fi
    
    rm -rf "$CHIEF_PATH"
  fi

  # Install Chief
  if $LOCAL_INSTALL; then
    if $existing_installation; then
      echo -e "${BLUE}Updating from local directory (disconnected update)...${NC}"
    else
      echo -e "${BLUE}Copying from local directory (disconnected installation)...${NC}"
    fi
    cp -a "$source_path" "$CHIEF_PATH"
    
    # Remove any .git directory and git-related files to ensure disconnected mode
    if [[ -d "$CHIEF_PATH/.git" ]]; then
      echo -e "${CYAN}Removing git repository data for disconnected environment...${NC}"
      rm -rf "$CHIEF_PATH/.git"
    fi
    
    # Remove other git-related files that might exist  
    rm -f "$CHIEF_PATH/.gitignore" "$CHIEF_PATH/.gitattributes" 2>/dev/null || true
    
    # Confirm disconnected mode setup
    echo -e "${CYAN}Disconnected installation: git connectivity disabled${NC}"
    
    if $existing_installation; then
      echo -e "${GREEN}SUCCESS: Local files updated for disconnected environment${NC}"
    else
      echo -e "${GREEN}SUCCESS: Local files copied for disconnected environment${NC}"
    fi
  else
    echo -e "${BLUE}Cloning fresh installation from GitHub (branch: $CHIEF_INSTALL_GIT_BRANCH)...${NC}"
    
    # Check for git
    if ! command -v git >/dev/null 2>&1; then
      echo -e "${RED}ERROR: git is required but not installed${NC}"
      exit 1
    fi
    
    # Clone with full history to support branch switching
    git clone --branch "$CHIEF_INSTALL_GIT_BRANCH" "$CHIEF_GIT_REPO" "$CHIEF_PATH" || {
      echo -e "${RED}ERROR: Failed to clone from branch $CHIEF_INSTALL_GIT_BRANCH${NC}"
      echo -e "${YELLOW}Please check that the branch exists and you have internet connectivity${NC}"
      exit 1
    }
    
    # Ensure all remote branches are available for later branch switching
    cd "$CHIEF_PATH"
    git fetch origin || {
      echo -e "${YELLOW}WARNING: Failed to fetch additional remote branches${NC}"
    }
    cd - > /dev/null 2>&1
    
    echo -e "${GREEN}SUCCESS: Cloned ${CHIEF_INSTALL_GIT_BRANCH} branch with full remote branch access${NC}"
  fi

  echo -e "${GREEN}SUCCESS: Chief files installed${NC}"
  
  # Validate installation
  echo -e "${CYAN}Validating installation...${NC}"
  local missing_files=()
  
  if [[ ! -f "$CHIEF_PATH/chief.sh" ]]; then
    missing_files+=("$CHIEF_PATH/chief.sh")
  fi
  
  if [[ ! -f "$CHIEF_PATH/templates/chief_config_template.sh" ]]; then
    missing_files+=("$CHIEF_PATH/templates/chief_config_template.sh")
  fi
  
  if [[ ! -d "$CHIEF_PATH/libs/core" ]]; then
    missing_files+=("$CHIEF_PATH/libs/core")
  fi
  
  if [[ ${#missing_files[@]} -gt 0 ]]; then
    echo -e "${RED}ERROR: Installation incomplete. Missing files:${NC}"
    for file in "${missing_files[@]}"; do
      echo -e "${RED}  - $file${NC}"
    done
    exit 1
  fi
  
  echo -e "${GREEN}SUCCESS: All required files present${NC}"
}

setup_config() {
  echo ""
  echo -e "${BLUE}Setting up configuration...${NC}"
  
  # Copy config template if needed
  if [[ ! -f "$CHIEF_CONFIG" ]]; then
    if [[ -f "$CHIEF_PATH/templates/chief_config_template.sh" ]]; then
      cp "$CHIEF_PATH/templates/chief_config_template.sh" "$CHIEF_CONFIG"
      echo -e "${GREEN}SUCCESS: Configuration file created at $CHIEF_CONFIG${NC}"
    else
      echo -e "${RED}ERROR: Template file not found at $CHIEF_PATH/templates/chief_config_template.sh${NC}"
      exit 1
    fi
  else
    echo -e "${YELLOW}INFO: Configuration file already exists at $CHIEF_CONFIG${NC}"
  fi

  # Follow the installed branch automatically: "auto" tracks whatever branch the checkout is
  # on (skip for local installs). New configs already have it from the template.
  if ! $LOCAL_INSTALL; then
    if grep -q "^CHIEF_CFG_UPDATE_BRANCH=" "$CHIEF_CONFIG"; then
      if ! grep -q '^CHIEF_CFG_UPDATE_BRANCH="auto"' "$CHIEF_CONFIG" && [[ "$CHIEF_INSTALL_GIT_BRANCH" != "main" ]]; then
        # An existing config pinned elsewhere: follow the branch just installed instead.
        if sed -i.bak 's/^CHIEF_CFG_UPDATE_BRANCH=.*/CHIEF_CFG_UPDATE_BRANCH="auto"/' "$CHIEF_CONFIG" 2>/dev/null; then
          rm -f "$CHIEF_CONFIG.bak" 2>/dev/null
          echo -e "${GREEN}SUCCESS: Configuration now follows the installed branch (${CHIEF_INSTALL_GIT_BRANCH}) automatically${NC}"
        else
          echo -e "${YELLOW}WARNING: Could not update branch tracking in config file${NC}"
        fi
      fi
    else
      # Older config files without the setting
      echo "" >> "$CHIEF_CONFIG"
      echo "# Branch tracking: \"auto\" follows the branch Chief's checkout is on (added by installer)" >> "$CHIEF_CONFIG"
      echo 'CHIEF_CFG_UPDATE_BRANCH="auto"' >> "$CHIEF_CONFIG"
      echo -e "${GREEN}SUCCESS: Added branch tracking (auto: follows ${CHIEF_INSTALL_GIT_BRANCH})${NC}"
    fi
  elif $LOCAL_INSTALL; then
    echo -e "${CYAN}Disconnected installation: Setting stable branch configuration${NC}"
    # Set to 'main' (stable) branch for disconnected installs since it's more appropriate
    # than 'dev' even though the setting is ignored in disconnected mode
    if grep -q "CHIEF_CFG_UPDATE_BRANCH=" "$CHIEF_CONFIG"; then
      if sed -i.bak "s/CHIEF_CFG_UPDATE_BRANCH=.*/CHIEF_CFG_UPDATE_BRANCH=\"main\"/" "$CHIEF_CONFIG" 2>/dev/null; then
        rm -f "$CHIEF_CONFIG.bak" 2>/dev/null
        echo -e "${GREEN}SUCCESS: Configuration set to stable (main) branch${NC}"
      fi
    else
      # Add setting if it doesn't exist (for older config files)
      echo "" >> "$CHIEF_CONFIG"
      echo "# Branch tracking configuration (disconnected mode - setting ignored)" >> "$CHIEF_CONFIG"
      echo "CHIEF_CFG_UPDATE_BRANCH=\"main\"" >> "$CHIEF_CONFIG"
      echo -e "${GREEN}SUCCESS: Added stable branch configuration${NC}"
    fi
    echo -e "${CYAN}Note: Disconnected environments manage updates manually${NC}"
  fi

  echo ""
  echo -e "${BLUE}Setting up shell integration...${NC}"
  
  # Setup .bash_profile
  if [[ ! -f "$CHIEF_BASH_PROFILE" ]]; then
    echo -e "${CYAN}Chief needs to create $CHIEF_BASH_PROFILE to load automatically.${NC}"
    if confirm "Create $CHIEF_BASH_PROFILE?"; then
      touch "$CHIEF_BASH_PROFILE"
      echo -e "${GREEN}SUCCESS: Created $CHIEF_BASH_PROFILE${NC}"
    else
      echo -e "${YELLOW}WARNING: Skipping automatic shell setup${NC}"
      echo -e "${CYAN}You'll need to add these lines to your shell config manually:${NC}"
      echo ""
      for line in "${CONFIG_LINES[@]}"; do
        echo -e "${YELLOW}  $line${NC}"
      done
      echo ""
      echo -e "${CYAN}And this line to $CHIEF_BASHRC, so Chief also loads when you type 'bash':${NC}"
      echo ""
      printf '  %s\n' "$BASHRC_LINE"
      echo ""
      return
    fi
  fi

  # Add config lines if not already present
  echo -e "${CYAN}Adding Chief configuration to $CHIEF_BASH_PROFILE...${NC}"
  local added_lines=0
  for line in "${CONFIG_LINES[@]}"; do
    if ! grep -qxF "$line" "$CHIEF_BASH_PROFILE" 2>/dev/null; then
      # A profile whose last line has no newline would have our line glued onto it.
      if [[ -s "$CHIEF_BASH_PROFILE" && -n "$(tail -c 1 "$CHIEF_BASH_PROFILE")" ]]; then
        printf '\n' >> "$CHIEF_BASH_PROFILE"
      fi
      if echo "$line" >> "$CHIEF_BASH_PROFILE"; then
        echo -e "${CYAN}  Added: ${YELLOW}$line${NC}"
        ((added_lines++))
      else
        echo -e "${RED}ERROR: Failed to add line to $CHIEF_BASH_PROFILE${NC}"
        exit 1
      fi
    else
      echo -e "${CYAN}  Found: ${YELLOW}$line${NC}"
    fi
  done

  if [[ $added_lines -gt 0 ]]; then
    echo -e "${GREEN}SUCCESS: Added $added_lines new line(s) to $CHIEF_BASH_PROFILE${NC}"
  else
    echo -e "${GREEN}SUCCESS: Shell configuration already up to date${NC}"
  fi

  setup_bashrc
}

# Load Chief in non-login shells too ("bash" typed in zsh, most Linux terminal windows).
setup_bashrc() {
  local re_source='^[^#]*(source|\.)[[:space:]]+[^[:space:]]*chief\.sh'
  if grep -qxF -- "$BASHRC_LINE" "$CHIEF_BASHRC" 2>/dev/null; then
    echo -e "${GREEN}SUCCESS: $CHIEF_BASHRC already loads Chief${NC}"
    return 0
  fi
  if grep -qE "$re_source" "$CHIEF_BASHRC" 2>/dev/null; then
    echo -e "${YELLOW}INFO: $CHIEF_BASHRC already has its own line that loads Chief; left as it is${NC}"
    return 0
  fi
  # A file whose last line has no newline would have our line glued onto it.
  if [[ -s "$CHIEF_BASHRC" && -n "$(tail -c 1 "$CHIEF_BASHRC")" ]]; then
    printf '\n' >> "$CHIEF_BASHRC"
  fi
  if ! printf '%s\n' "$BASHRC_LINE" >> "$CHIEF_BASHRC"; then
    echo -e "${RED}ERROR: Failed to add line to $CHIEF_BASHRC${NC}"
    exit 1
  fi
  echo -e "${GREEN}SUCCESS: Added 1 line to $CHIEF_BASHRC (loads Chief when you type 'bash')${NC}"
}

# Optional: make Bash the login shell, so new terminals start in it. Never without a yes
# (--default-shell, or the question when there's a terminal). Chief works without it. Never uses
# sudo: when /etc/shells has to change first, print the commands.
setup_default_shell() {
  local cand new_bash="" shells="${CHIEF_TEST_SHELLS_FILE:-/etc/shells}" old="${SHELL:-}"
  if [[ "${old##*/}" == bash ]] && ! $SET_DEFAULT_SHELL; then return 0; fi
  if ! $SET_DEFAULT_SHELL && [[ ! -t 0 ]]; then return 0; fi
  for cand in "$(command -v bash)" /opt/homebrew/bin/bash /usr/local/bin/bash; do
    if [[ -x "$cand" ]] && "$cand" -c '(( BASH_VERSINFO[0] >= 4 ))' 2>/dev/null; then
      new_bash="$cand"
      break
    fi
  done
  echo ""
  echo -e "${BLUE}Default shell (optional)...${NC}"
  if [[ -z "$new_bash" ]]; then
    echo -e "${YELLOW}INFO: Your default shell was not changed: no Bash 4+ was found, and Chief needs it.${NC}"
    [[ "$(uname -s)" == "Darwin" ]] && __chief_install_bash_steps
    echo -e "${CYAN}Once you have it, run this installer again with --default-shell to make it your default.${NC}"
    return 0
  fi
  if [[ "$old" == "$new_bash" ]]; then
    echo -e "${GREEN}SUCCESS: $new_bash is already your default shell${NC}"
    return 0
  fi
  if ! $SET_DEFAULT_SHELL; then
    echo -e "${CYAN}Your default shell is ${old:-unknown}. Chief loads when you type 'bash', so you can keep it.${NC}"
    if ! confirm "Make Bash ($new_bash) your default shell instead?"; then
      echo -e "${YELLOW}INFO: Default shell not changed${NC}"
      return 0
    fi
  fi
  if ! grep -qxF -- "$new_bash" "$shells" 2>/dev/null; then
    echo -e "${YELLOW}INFO: $new_bash isn't in $shells yet, and adding it needs sudo. Run these two commands:${NC}"
    echo "  echo '$new_bash' | sudo tee -a $shells"
    echo "  chsh -s '$new_bash'"
    return 0
  fi
  if chsh -s "$new_bash"; then
    echo -e "${GREEN}SUCCESS: Default shell set to $new_bash (new terminals use it)${NC}"
    [[ -n "$old" ]] && echo -e "${CYAN}To go back: chsh -s $old${NC}"
  else
    echo -e "${YELLOW}WARNING: chsh didn't change your default shell. To try again: chsh -s $new_bash${NC}"
  fi
  return 0
}

setup_prompt() {
  echo ""
  echo -e "${BLUE}Checking prompt configuration...${NC}"
  
  # Check current CHIEF_CFG_PROMPT value in the config file
  local current_prompt_setting
  if [[ -f "$CHIEF_CONFIG" ]] && grep -q "CHIEF_CFG_PROMPT=" "$CHIEF_CONFIG"; then
    current_prompt_setting=$(grep "^CHIEF_CFG_PROMPT=" "$CHIEF_CONFIG" | cut -d'=' -f2)
  else
    current_prompt_setting="false"  # Default fallback
  fi
  
  # Only prompt if current setting is false
  if [[ "$current_prompt_setting" == "true" ]]; then
    echo -e "${GREEN}SUCCESS: Git-aware prompt already enabled in template${NC}"
    echo -e "${CYAN}INFO: The prompt will show branch status and repository information${NC}"
    echo -e "${CYAN}TIP: Use 'chief.git_legend' to see color meanings, or 'chief.config' to modify${NC}"
  else
    echo -e "${CYAN}Current template setting: ${YELLOW}CHIEF_CFG_PROMPT=$current_prompt_setting${NC}"
    echo -e "${BLUE}Would you like to enable Chief's git-aware prompt?${NC}"
    echo -e "${CYAN}  If you are using a custom prompt, such as Oh-My-BASH, this will have no effect.${NC}"
    echo -e "${CYAN}  Note that you can disable this later by running 'chief.config'.${NC}"
    echo ""
    
    if confirm "Enable git-aware prompt?"; then
      if sed -i.bak 's/CHIEF_CFG_PROMPT=false/CHIEF_CFG_PROMPT=true/' "$CHIEF_CONFIG" 2>/dev/null; then
        rm -f "$CHIEF_CONFIG.bak" 2>/dev/null
        echo -e "${GREEN}SUCCESS: Git-aware prompt enabled${NC}"
        echo -e "${CYAN}INFO: The prompt will show branch status and repository information${NC}"
        echo ""
        echo -e "${CYAN}Additional prompt options:${NC}"
        echo -e "${CYAN}  • Enable multi-line prompt: Set CHIEF_CFG_MULTILINE_PROMPT=true in chief.config${NC}"
        echo -e "${CYAN}  • View prompt legend: Run 'chief.git_legend' to see color meanings${NC}"
      else
        echo -e "${RED}ERROR: Failed to update configuration file${NC}"
        exit 1
      fi
    else
      echo -e "${YELLOW}INFO: Git-aware prompt disabled (you can enable it later with chief.config)${NC}"
      echo -e "${CYAN}TIP: When you enable it, use 'chief.git_legend' to learn the prompt colors${NC}"
    fi
  fi
}

# Set VAR="value" in the config file (replace an existing or commented line, else append).
# Temp file + cp -f: works with noclobber on macOS, Linux, and WSL (noclobber only
# blocks shell > redirects, not cp).
config_write() {
  local file="$1" var="$2" value="$3" line out="" done=false q tmp
  q="${value//\\/\\\\}"; q="${q//\"/\\\"}"; q="${q//\$/\\\$}"; q="${q//\`/\\\`}"
  while IFS= read -r line || [[ -n "$line" ]]; do
    if ! $done && [[ "$line" =~ ^#?${var}= ]]; then
      out+="${var}=\"${q}\""$'\n'
      done=true
    else
      out+="${line}"$'\n'
    fi
  done < "$file"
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

# Clone the shared plugins repo (--repo) and point the new config at it.
setup_repo() {
  [[ -n "$REPO_URL" ]] || return 0
  echo ""
  echo -e "${BLUE}Adopting shared plugins repo...${NC}"
  if [[ -d "$REPO_DIR/.git" ]]; then
    local origin
    origin="$(git -C "$REPO_DIR" remote get-url origin 2>/dev/null)"
    if [[ "$origin" != "$REPO_URL" ]]; then
      echo -e "${RED}ERROR: $REPO_DIR is already a clone of ${origin:-another repo}. Use --repo-dir to pick another place.${NC}"
      exit 1
    fi
    echo -e "${YELLOW}INFO: Using the existing clone in $REPO_DIR${NC}"
  else
    # Non-empty local plugins folder (not a clone of this URL): move aside, then clone.
    if [[ -e "$REPO_DIR" && -n "$(ls -A "$REPO_DIR" 2>/dev/null)" ]]; then
      local backup_path="${REPO_DIR}_backup_$(date +%Y%m%d_%H%M%S)"
      echo -e "${YELLOW}INFO: $REPO_DIR exists and isn't empty (local plugins?). Backing up to $backup_path${NC}"
      if ! mv "$REPO_DIR" "$backup_path"; then
        echo -e "${RED}ERROR: Could not back up $REPO_DIR. Use --repo-dir to pick another place.${NC}"
        exit 1
      fi
      echo -e "${GREEN}SUCCESS: Backed up local plugins to $backup_path${NC}"
    elif [[ -d "$REPO_DIR" ]]; then
      rmdir "$REPO_DIR" 2>/dev/null || true
    fi
    if ! git clone -q ${REPO_BRANCH:+--branch "$REPO_BRANCH"} "$REPO_URL" "$REPO_DIR"; then
      echo -e "${RED}ERROR: Could not clone $REPO_URL (see git's message above).${NC}"
      exit 1
    fi
    echo -e "${GREEN}SUCCESS: Cloned $REPO_URL into $REPO_DIR${NC}"
  fi
  [[ -n "$REPO_BRANCH" ]] || REPO_BRANCH="$(git -C "$REPO_DIR" rev-parse --abbrev-ref HEAD 2>/dev/null)"
  local folder="${REPO_DIR}${REPO_PATH:+/$REPO_PATH}"
  if [[ ! -d "$folder" ]]; then
    mkdir -p "$folder"
    echo -e "${YELLOW}INFO: '$REPO_PATH' didn't exist in the repo yet; created it locally${NC}"
  fi
  config_write "$CHIEF_CONFIG" CHIEF_CFG_PLUGINS_TYPE remote
  config_write "$CHIEF_CONFIG" CHIEF_CFG_PLUGINS_GIT_REPO "$REPO_URL"
  config_write "$CHIEF_CONFIG" CHIEF_CFG_PLUGINS_GIT_BRANCH "${REPO_BRANCH:-main}"
  config_write "$CHIEF_CONFIG" CHIEF_CFG_PLUGINS_GIT_PATH "$REPO_PATH"
  config_write "$CHIEF_CONFIG" CHIEF_CFG_PLUGINS_PATH "$REPO_DIR"
  [[ -n "$CHIEF_USER_NAME" ]] && config_write "$CHIEF_CONFIG" CHIEF_CFG_USER "$CHIEF_USER_NAME"
  echo -e "${GREEN}SUCCESS: Configuration points at the repo${REPO_PATH:+ (folder $REPO_PATH)}${CHIEF_USER_NAME:+, as user $CHIEF_USER_NAME}${NC}"
  if [[ -z "$CHIEF_USER_NAME" && -d "$folder/users" ]]; then
    echo -e "${YELLOW}WARNING: This is a team repo (it has a users/ folder). Set your Chief user to load your own settings, profile and secrets: chief.config set user <name>${NC}"
  fi
  local found=() user_dir="$folder/users/${CHIEF_USER_NAME:-__none__}"
  [[ -f "$folder/.chief_shared-config.sh" ]] && found+=("shared settings")
  [[ -f "$folder/.chief_shared-profile.sh" ]] && found+=("shared profile")
  [[ -f "$folder/.chief_shared-secrets" ]] && found+=("shared secrets")
  [[ -f "$user_dir/config.sh" ]] && found+=("your settings")
  [[ -f "$user_dir/profile.sh" ]] && found+=("your profile")
  [[ -f "$user_dir/secrets" ]] && found+=("your secrets")
  if (( ${#found[@]} > 0 )); then
    local list; list="$(printf '%s, ' "${found[@]}")"
    echo -e "${GREEN}SUCCESS: Found ${list%, } in the repo; they apply from your next terminal${NC}"
  fi
}

# Main installation flow
echo -e "${CYAN}========================================${NC}"
echo -e "${CYAN}        CHIEF INSTALLATION${NC}"
echo -e "${CYAN}========================================${NC}"
echo ""

echo -e "${BLUE}Step 1: Installing Chief files...${NC}"
install_chief

echo -e "${BLUE}Step 2: Setting up configuration...${NC}"
setup_config  
setup_repo

echo -e "${BLUE}Step 3: Configuring prompt...${NC}"
setup_prompt

echo -e "${BLUE}Step 4: Installation complete!${NC}"
print_banner

echo ""
echo -e "${CYAN}INSTALLATION SUMMARY:${NC}"
echo -e "${CYAN}The following changes were made to your system:${NC}"
if $LOCAL_INSTALL; then
  echo -e "${CYAN}  • Copied files from local directory to: ${YELLOW}$CHIEF_PATH${NC}"
else
  echo -e "${CYAN}  • Downloaded Chief files from GitHub to: ${YELLOW}$CHIEF_PATH${NC}"
fi
echo -e "${CYAN}  • Created/updated configuration file: ${YELLOW}$CHIEF_CONFIG${NC}"
if [[ -n "$REPO_URL" ]]; then
  echo -e "${CYAN}  • Cloned your shared plugins repo to: ${YELLOW}$REPO_DIR${NC}${CHIEF_USER_NAME:+${CYAN} (as user ${YELLOW}$CHIEF_USER_NAME${CYAN})}${NC}"
fi
if [[ -f "$CHIEF_BASH_PROFILE" ]]; then
  echo -e "${CYAN}  • Added 3 export/source lines to: ${YELLOW}$CHIEF_BASH_PROFILE${NC}"
else
  echo -e "${CYAN}  • Bash profile setup skipped (user choice)${NC}"
fi
if grep -qxF -- "$BASHRC_LINE" "$CHIEF_BASHRC" 2>/dev/null; then
  echo -e "${CYAN}  • Added 1 line to: ${YELLOW}$CHIEF_BASHRC${CYAN} (for when you type 'bash')${NC}"
fi
echo -e "${CYAN}  • No system-wide changes, no sudo required${NC}"
echo ""
echo -e "${CYAN}NEXT STEPS:${NC}"
case "${SHELL##*/}" in
  bash|"") echo -e "${CYAN}  1. Restart your terminal (or run: source ~/.bash_profile)${NC}" ;;
  *) echo -e "${CYAN}  1. Type 'bash' to start Chief (it runs in Bash; this terminal's shell is ${SHELL##*/})${NC}" ;;
esac
echo -e "${CYAN}  2. Run 'chief.config' to customize your settings${NC}"
echo -e "${CYAN}  3. Run 'chief.plugin -?' to learn about plugins${NC}"
echo -e "${CYAN}  4. Try 'chief.help' to explore all available commands${NC}"
if ! $LOCAL_INSTALL && [[ "$CHIEF_INSTALL_GIT_BRANCH" != "main" ]]; then
echo ""
echo -e "${CYAN}BRANCH TRACKING:${NC}"
echo -e "${CYAN}  • Installed from: ${YELLOW}${CHIEF_INSTALL_GIT_BRANCH}${NC} branch"
echo -e "${CYAN}  • Future updates will track: ${YELLOW}${CHIEF_INSTALL_GIT_BRANCH}${NC} branch"
echo -e "${CYAN}  • To switch branches: chief.config set update_branch <branch_name>${NC}"
elif $LOCAL_INSTALL; then
echo ""
echo -e "${CYAN}DISCONNECTED INSTALLATION:${NC}"
echo -e "${CYAN}  • Installed from local files (no git repository)${NC}"
echo -e "${CYAN}  • Updates must be done manually by replacing files${NC}"
echo -e "${CYAN}  • Auto-update features are disabled for security${NC}"
fi
setup_default_shell
echo ""
echo -e "${GREEN}Chief installation completed successfully!${NC}"
echo -e "${CYAN}Installation script finished at $(date)${NC}"