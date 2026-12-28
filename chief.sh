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

# Block interactive execution
if [[ $0 == "${BASH_SOURCE[0]}" ]]; then
  echo "Error: $0 (Chief) must be sourced; not executed interactively."
  echo 'To use Chief, source it in your shell or add it to your shell configuration file (e.g. ~/.bashrc).'
  echo 'Be sure that the environment variables $CHIEF_PATH and $CHIEF_CONFIG are set before sourcing.'
  echo "To use the libraries only, use: source ${BASH_SOURCE[0]} --lib-only"
  exit 1
fi

# Check for prerequisite environment variable
if [[ -z ${CHIEF_PATH} ]] || [[ -z ${CHIEF_CONFIG} ]]; then
  echo 'Error: $CHIEF_PATH and/or $CHIEF_CONFIG environment var must be set before using Chief.'
  # Sourced: "exit" would close your shell, so return (stop loading Chief). Run as a script
  # (return is not allowed there): exit.
  return 1 2>/dev/null || exit 1
fi

# Load the Chief configuration file and core library.
CHIEF_GIT_TOOLS="${CHIEF_PATH}/libs/extras/git"
CHIEF_LIBRARY="${CHIEF_PATH}/libs/core/chief_library.sh"
# Clear optional config keys before sourcing so commented/removed lines take effect (no stale env).
unset CHIEF_CFG_ALIAS
# No config file yet (a new user on a host with a shared Chief install, say): in an
# interactive shell, create it from the template (mode 600); otherwise use the defaults.
if [[ ! -f ${CHIEF_CONFIG} ]]; then
  if [[ $- == *i* ]] && [[ -f ${CHIEF_PATH}/templates/chief_config_template.sh ]] \
    && (umask 077; cp "${CHIEF_PATH}/templates/chief_config_template.sh" "${CHIEF_CONFIG}") 2>/dev/null; then
    echo "Chief: created ${CHIEF_CONFIG} from the template. Edit it with chief.config."
  elif [[ $- == *i* ]]; then
    echo "Chief: no config file at ${CHIEF_CONFIG}; using the defaults."
  fi
fi
# A syntax error must not be sourced: bash would print it and skip the whole file, and the
# next start-up would do the same. Say so, and keep going with the defaults.
if [[ -f ${CHIEF_CONFIG} ]]; then
  if __chief_cfg_err="$(bash -n "${CHIEF_CONFIG}" 2>&1)"; then
    source "${CHIEF_CONFIG}"
  else
    echo "Error: ${CHIEF_CONFIG} has a shell syntax error, so it was not loaded:" >&2
    printf '%s\n' "$__chief_cfg_err" >&2
    echo "Fix it with chief.config, then open a new terminal." >&2
  fi
  unset __chief_cfg_err
fi
source ${CHIEF_LIBRARY}

########################################################################
# Main script starts here
########################################################################

# Allow the script to be called with --lib-only to load only the libraries
if [[ $1 == "--lib-only" ]]; then
  # For lib-only mode, only the core library functions are loaded (lines 53-54)
  # Skip plugin loading to avoid hangs in CI/testing environments
  return 0
fi

# Bash < 4 in a non-interactive shell (scripts, editors, AI tools running macOS's
# /bin/bash 3.2 with `bash -c`): plugins can fail there with "declare: -A" errors,
# and re-exec'ing a newer Bash would drop the command being run. So load only the
# core library (as with --lib-only), quietly: no warning, banner, plugins or SSH keys.
# Interactive shells switch to a newer Bash below, or warn and explain how to get one.
if (( ${CHIEF_TEST_BASH_VERSINFO_MAJOR:-${BASH_VERSINFO[0]:-0}} < 4 )) && [[ $- != *i* ]]; then
  return 0
fi

# Typed "bash" and got macOS's 3.2 while Homebrew's is installed: continue in that one.
__chief_switch_bash

# Warn (once, before plugins load) if running on Bash < 4, e.g. the macOS system bash.
__chief_check_bash_version

# Load core libraries (including plugins) for full interactive mode. __CHIEF_STARTUP: the config
# and library were just sourced above, and the user-plugin list is built once (until the banner).
__CHIEF_STARTUP=1
__chief_load_library

# A terminal type this host doesn't know (CHIEF_CFG_TERM_FALLBACK): switch to one it does, before
# ble.sh and the prompt, so the line redraws in place.
__chief_term_check

# Type-ahead suggestions (CHIEF_CFG_BLESH): load ble.sh without attaching it yet (that is last,
# below). After the library, so the shared and personal settings count too. It has to be sourced
# here at the top level, not from a function. Installs it the first time. Not again when chief.sh
# is sourced a second time in the same shell.
if [[ -z "${BLE_VERSION:-}" ]] && __chief_blesh_wanted; then
  __chief_blesh_src="$(__chief_blesh_ensure)" && source -- "$__chief_blesh_src" --attach=none
  unset __chief_blesh_src
fi

# With a shared repo, CHIEF_CFG_USER is required: warn (interactive shells) if it's missing.
__chief_user_check

# Load secrets at start-up if enabled (CHIEF_CFG_SECRETS_LOAD; for scripts and tools,
# CHIEF_CFG_SECRETS_LOAD_NONINTERACTIVE). Before the banner, so its secrets indicator shows it.
if declare -F __chief_secrets_autoload >/dev/null; then
  __chief_secrets_autoload
fi

# Load banner and hints. __chief_starting tells banner indicators this is start-up (e.g. the
# secrets indicator says "found", since ~/.bash_profile only loads secrets after this).
if __chief_true "${CHIEF_CFG_BANNER}"; then
  __chief_starting=1
  __chief.banner
  unset __chief_starting
  __chief.hints_text --no-tracking
fi
unset __CHIEF_STARTUP __CHIEF_INVENTORY_CACHE __CHIEF_INVENTORY_DIR

# SSH keys and both update checks run after the banner, so the spinners read as Chief.
# Quiet when that checkout is already current. With CHIEF_CFG_STARTUP_STEPS, secrets and SSH
# show as step lines instead (the same ones chief.reload prints).
if __chief_true "${CHIEF_CFG_STARTUP_STEPS:-false}" && [[ $- == *i* ]] && declare -F __chief_startup_steps >/dev/null; then
  __chief_startup_steps || true
elif __chief_ssh_autoload_on && ([[ ${PLATFORM} == "MacOS" ]] || [[ $(uname) == "Linux" ]]); then
  # Start the agent (Linux) in this shell first: the spinner runs the loader in a subshell.
  __chief_ssh_ensure_agent >/dev/null
  __chief_spin "Loading SSH keys..." "__chief_load_ssh_keys" tmp_out
  [[ -n "${tmp_out}" ]] && echo -e "${tmp_out}"
  unset tmp_out
fi
if __chief_true "${CHIEF_CFG_PLUGINS_CHECK_UPDATES:-false}"; then
  __chief_plugins_startup_check
fi
if __chief_true "${CHIEF_CFG_CHECK_UPDATES:-false}"; then
  chief.update --startup
fi
# Renamed settings, files or commands from an older Chief (asks once; one file read when current).
__chief_migrations_startup

# Apply colored LS
if __chief_true "${CHIEF_CFG_COLORED_LS}"; then
  __chief_print "Applying ls colors..."
  if [[ ${PLATFORM} == "MacOS" ]]; then
    export CLICOLOR=1
    export LSCOLORS=ExFxBxDxCxegedabagacad
    alias ls='ls -GFh'
  else
    alias ls='ls --color=auto'
  fi
else
  if [[ ! ${PLATFORM} == "MacOS" ]]; then
    alias ls='ls --color=never'
  fi
fi

# Command history that survives tabs, crashes and restarts (CHIEF_CFG_HISTORY, on by default).
# Before the prompt block, so Chief's prompt builder still ends up last in PROMPT_COMMAND.
__chief_history_apply

# Apply prompt configuration
if __chief_true "${CHIEF_CFG_PROMPT}"; then
  # Apply either a short (current dir) prompt or full (full path) one
  if __chief_true "${CHIEF_CFG_SHORT_PATH}"; then
    __CHIEF_PROMPT_TAG='\W'
  else
    __CHIEF_PROMPT_TAG='\w'
  fi

  __chief_print "Applying default prompt..."
  
  # If CHIEF_HOST is set, use it in the prompt
  if [[ -n ${CHIEF_HOST} ]]; then
    __CHIEF_PS1_HOST="${CHIEF_HOST}"
  else
    __CHIEF_PS1_HOST=$(hostname -s)  # Short hostname
  fi

  export PS1="\u@${__CHIEF_PS1_HOST}:${__CHIEF_PROMPT_TAG}$ "

  if __chief_true "${CHIEF_CFG_COLORED_PROMPT}"; then
    export PS1="${CHIEF_COLOR_CYAN}\u${CHIEF_NO_COLOR}@${CHIEF_COLOR_GREEN}${__CHIEF_PS1_HOST}${NC}:${CHIEF_COLOR_YELLOW}${__CHIEF_PROMPT_TAG}${CHIEF_NO_COLOR}\$ "
  fi

  # Apply Git Tools (completion/prompt)
  if __chief_true "${CHIEF_CFG_GIT_PROMPT}"; then
    __chief_print "Applying git prompt/completion..."

    # Variables and their respective output: https://blog.backslasher.net/git-prompt-variables.html
    export GIT_PS1_SHOWDIRTYSTATE=true     # '*'=unstaged, '+'=staged
    export GIT_PS1_SHOWSTASHSTATE=true     # '$'=stashed
    export GIT_PS1_SHOWUNTRACKEDFILES=true # '%'=untracked
    export GIT_PS1_SHOWUPSTREAM="auto"
    export GIT_PS1_STATESEPARATOR='|'

    source ${CHIEF_GIT_TOOLS}/git-prompt.sh
    source ${CHIEF_GIT_TOOLS}/git-completion.bash

    if __chief_true "${CHIEF_CFG_COLORED_PROMPT}"; then
      export GIT_PS1_SHOWCOLORHINTS=true
      __chief_print "Applying colored git prompt..."
    else
      __chief_print "Applying default non-colored git prompt..."
    fi
  fi

  # Build the prompt before each one (every style, with or without the git prompt). Added to
  # PROMPT_COMMAND instead of replacing it (direnv, iTerm2, history sync, ... use it too), and
  # only once, so chief.reload doesn't add it again. It runs last: another hook that also
  # sets PS1 (a prompt tool's theme) would otherwise replace Chief's prompt, and the shared
  # settings (style, multiline, who is shown) would never appear.
  if [[ "${PROMPT_COMMAND[*]}" != *__chief_build_git_prompt* ]]; then
    if [[ "$(declare -p PROMPT_COMMAND 2>/dev/null)" == "declare -a"* ]]; then
      PROMPT_COMMAND+=("__chief_build_git_prompt")
    else
      PROMPT_COMMAND="${PROMPT_COMMAND:+${PROMPT_COMMAND}; }__chief_build_git_prompt"
    fi
  fi
  # A style name Chief doesn't have (blocks, classic and lean were removed): say so once.
  __chief_prompt_style_note >&2
  # When each command starts, for the right side's timer: PS0 (Bash 4.4+) is expanded just
  # before a command runs; this part of it prints nothing and records SECONDS.
  if __chief_prompt_right_ok && [[ "${PS0:-}" != *__CHIEF_CMD_T0* ]]; then
    PS0="${PS0:-}"'${__CHIEF_PS0[__CHIEF_CMD_T0=SECONDS,0]}'
  fi
fi

unset __CHIEF_PS1_HOST

# Last: run what the shared/personal profile queued with chief.on_startup (once per shell).
__chief_run_on_startup

# Chief's prompt is on: if start-up (a plugin, an on_startup command) started a prompt tool
# whose hook now runs after Chief's and would draw over it, make Chief's run last again.
__chief_prompt_keep_last

# Attach ble.sh (CHIEF_CFG_BLESH), after everything else has set up the shell. Before job
# control comes back on: attaching starts helper processes, which macOS bash would otherwise
# announce with "child setpgid: Operation not permitted".
if __chief_blesh_active && [[ -z "${BLE_ATTACHED:-}" ]] && declare -F ble-attach >/dev/null; then
  __chief_blesh_setup
  ble-attach
fi

# Job control stayed off for start-up (see __chief_load_library) so macOS bash would not
# print "child setpgid: Operation not permitted" for the SSH spinner, hostname, or
# on_startup commands (e.g. curl/wttr). Put it back now for the interactive session.
if [[ -n ${__CHIEF_STARTUP_RESTORE_MONITOR:-} ]]; then
  set -m || true
  unset __CHIEF_STARTUP_RESTORE_MONITOR
fi
