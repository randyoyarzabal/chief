#!/bin/bash
# Hidden setup for the prompt-style clips. Sources after chief-demo-shell.sh --setup.
# A made-up login (the styled prompts read $USER), the right side on, the PS0 timer
# for "time taken", and a throwaway config copy so chief.config-set can change the
# style without touching yours. The reload is stubbed (it would list this machine's
# plugins). CHIEF_DEMO_STYLE picks the starting style (default rainbow).

export USER=riley
__dest="/tmp/riley-demo-config.sh"
cp "${CHIEF_PATH}/templates/chief_config_template.sh" "$__dest"
export CHIEF_CONFIG="$__dest"
# The copy holds the demo's values, so "Previous" and the reload match what is shown.
sed -i '' -e "s/^CHIEF_CFG_PROMPT_STYLE=.*/CHIEF_CFG_PROMPT_STYLE=\"${CHIEF_DEMO_STYLE:-rainbow}\"/" \
  -e 's/^CHIEF_CFG_PROMPT_RIGHT=.*/CHIEF_CFG_PROMPT_RIGHT=true/' \
  -e 's/^CHIEF_CFG_PROMPT_CLOCK=.*/CHIEF_CFG_PROMPT_CLOCK="12"/' \
  -e 's/^CHIEF_CFG_MULTILINE_PROMPT=.*/CHIEF_CFG_MULTILINE_PROMPT=true/' "$__dest"
unset __dest
# Job control off: macOS bash prints "child setpgid" for pipelines in a recorded shell.
set +m
export CHIEF_CFG_PROMPT_STYLE="${CHIEF_DEMO_STYLE:-rainbow}"
export CHIEF_CFG_PROMPT_RIGHT=true
export CHIEF_CFG_PROMPT_CLOCK=12
export CHIEF_CFG_CONFIG_SET_INTERACTIVE=false
export CHIEF_CFG_HINTS=false
export CHIEF_CFG_COMPLETION=true
PS0='${__CHIEF_PS0[__CHIEF_CMD_T0=SECONDS,0]}'

__chief_config_layer_note() { return 0; }
__chief_prompt_font_check() { return 0; }
__chief_load_library() {
  # Re-read only the settings a clip changes; keep the demo identity.
  local v
  for v in PROMPT_STYLE PROMPT_RIGHT PROMPT_CLOCK PROMPT_HOST PROMPT_USER MULTILINE_PROMPT; do
    eval "$(grep -E "^CHIEF_CFG_${v}=" "$CHIEF_CONFIG" | tail -1)"
  done
  export CHIEF_HOST=devbox USER=riley
  __chief_get_plugins() { echo "tf|helm|ship|logs"; }
  __chief_complete_register
  PROMPT_COMMAND=__chief_demo_prompt
  return 0
}
# The demo prompt wrapper keeps the exit status for the right side.
__chief_demo_prompt() {
  local rc=$?
  ( exit $rc )
  __chief_build_git_prompt
  PS1="${PS1//\\u/riley}"
}
PROMPT_COMMAND=__chief_demo_prompt
__chief_complete_register
