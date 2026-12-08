#!/usr/bin/env bash
# Chief plugin: $CHIEF_PLUGIN_NAME
###################################################################################################
# A starting point: keep, change or delete anything here, this header too.
# Edit: chief.plugin $CHIEF_PLUGIN_NAME    Reload: chief.reload    Try: $CHIEF_PLUGIN_NAME.<Tab>
# How to write a plugin (conventions, help, completion, helpers): chief.help plugin-dev
###################################################################################################

# Sourced, never run.
if [[ $0 == "${BASH_SOURCE[0]}" ]]; then
  echo "Error: $0 (Chief plugin) must be sourced, not run." >&2
  exit 1
fi

# Sample alias.
alias $CHIEF_PLUGIN_NAME.weather='curl -s --connect-timeout 3 -m 5 "https://wttr.in/?0"'

# Sample command, with Chief's color-coded help.
function $CHIEF_PLUGIN_NAME.greet() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [morning|evening] [--loud]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Say hello. A sample command: change it to do something useful.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --loud        Say it in capitals
  -?, --help    Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME morning --loud
"
  local when="day" loud=false
  while [[ $# -gt 0 ]]; do
    case $1 in
      -\? | --help) __chief_help_print "${USAGE}"; return 0 ;;
      --loud) loud=true ;;
      morning | evening) when=$1 ;;
      *) echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unknown argument: $1 ($FUNCNAME -? for help)" >&2; return 1 ;;
    esac
    shift
  done
  local msg="Good ${when}!"
  $loud && msg=${msg^^}
  echo "$msg"
}
# Tab completion: the words Tab offers after the command (--options complete by themselves).
chief.complete $CHIEF_PLUGIN_NAME.greet morning evening

# The plugin's command list.
function $CHIEF_PLUGIN_NAME.help() {
  echo -e "${CHIEF_COLOR_GREEN}$CHIEF_PLUGIN_NAME commands${CHIEF_NO_COLOR} (each has -? for details):"
  compgen -A function $CHIEF_PLUGIN_NAME. | grep -vx "$CHIEF_PLUGIN_NAME.help" | sed 's/^/  /'
  compgen -a $CHIEF_PLUGIN_NAME. | sed 's/^/  /'
}
