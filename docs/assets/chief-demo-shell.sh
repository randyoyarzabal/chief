#!/bin/bash
# VHS demo shell for the Chief docs clips.
# Run directly, it re-execs Homebrew bash when present, otherwise bash, with
# --noprofile --norc -i so ~/.bash_profile and ~/.bashrc are not read and
# Chief's secret autoload does not run.
# VHS 2.0 can only Set Shell to a name, and that bash is already
# --noprofile --norc. The tapes source this file with --setup inside Hide.

if [[ "${1:-}" == "--setup" ]]; then
  export TERM=xterm-256color
  unset NO_COLOR
  unset CHIEF_NO_COLOR
  # CHIEF_COLOR_* is set when stdout is a color TTY (and NO_COLOR is unset).
  # CHIEF_FORCE_COLOR keeps the sequences if a recorder's stdout check fails.
  export CHIEF_FORCE_COLOR=1

  export CHIEF_PATH="${HOME}/.chief"
  export CHIEF_CONFIG="${HOME}/.chief_config.sh"

  # shellcheck disable=SC1090
  source "${CHIEF_PATH}/chief.sh" --lib-only

  export CHIEF_CFG_PROMPT=true
  export CHIEF_CFG_GIT_PROMPT=true
  export CHIEF_CFG_COLORED_PROMPT=true
  export CHIEF_CFG_MULTILINE_PROMPT=true
  # Every clip shows the chief style on two lines (CHIEF_DEMO_STYLE picks another).
  # The chief style reads $USER, so the clip's made-up login goes there too.
  export CHIEF_CFG_PROMPT_STYLE="${CHIEF_DEMO_STYLE:-chief}"
  # And the right side (status, time taken, 12-hour clock), as in the Prompt clips.
  export CHIEF_CFG_PROMPT_RIGHT=true
  export CHIEF_CFG_PROMPT_CLOCK=12
  PS0='${__CHIEF_PS0[__CHIEF_CMD_T0=SECONDS,0]}'
  export USER=riley
  export CHIEF_HOST=devbox
  # Job control off: macOS bash prints "child setpgid" for pipelines in a recorded shell.
  set +m
  # The recording must not list this machine's plugins.
  export CHIEF_CFG_PLUGINS_DISABLED_USER=scan
  __chief_get_plugins() { echo "tf|helm|ship|logs"; }
  # Tab completion lists plugin names from the plugins folder; same made-up list.
  __chief_complete_user_plugins() { printf '%s\n' tf helm ship logs; }
  # Nor where this machine's plugins live (chief.plugin status "Where:").
  __chief_plugin_status_where() { return 0; }
  # No alias: clips show chief.*, not the host config's alias (the banner clips set their own).
  unset CHIEF_CFG_ALIAS
  prompt_tag='\w'

  export GIT_PS1_SHOWDIRTYSTATE=true
  export GIT_PS1_SHOWSTASHSTATE=true
  export GIT_PS1_SHOWUNTRACKEDFILES=true
  export GIT_PS1_SHOWUPSTREAM=auto
  export GIT_PS1_STATESEPARATOR='|'
  export GIT_PS1_SHOWCOLORHINTS=true

  # shellcheck disable=SC1090
  source "${CHIEF_PATH}/libs/extras/git/git-prompt.sh"

  if [[ "${CHIEF_DEMO_IN_REPO:-}" == 1 ]]; then
    cd "${CHIEF_PATH}" || cd "${HOME}" || true
  else
    cd "${HOME}" || true
  fi

  __chief_demo_prompt() {
    local rc=$?
    ( exit $rc )
    __chief_build_git_prompt
    # \u is the real login. The clip uses a made-up name.
    PS1="${PS1//\\u/riley}"
  }
  PROMPT_COMMAND=__chief_demo_prompt
  __chief_demo_prompt
  return 0
fi

# The clips type commands into this shell: keep them out of your shell history.
export HISTFILE=/dev/null
export TERM=xterm-256color
unset NO_COLOR
unset CHIEF_NO_COLOR

_demo="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
export PROMPT_COMMAND="source $(printf '%q' "$_demo") --setup"
unset _demo

if [[ -x /opt/homebrew/bin/bash ]]; then
  exec /opt/homebrew/bin/bash --noprofile --norc -i
fi
exec bash --noprofile --norc -i
