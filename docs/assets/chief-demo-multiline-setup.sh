#!/bin/bash
# Hidden prompt-clip setup. Sources after chief-demo-shell.sh --setup.
# Points CHIEF_CONFIG at a regular-file copy and starts multiline off, so
# chief.config-set can turn it on. The reload is stubbed: sourcing the real
# library would print this machine's plugins and drop the demo prompt.

__dest="/tmp/riley-demo-config.sh"
cp "${HOME}/.chief_config.sh" "$__dest"
if grep -q '^[#]*CHIEF_CFG_MULTILINE_PROMPT=' "$__dest"; then
  sed -i '' 's/^[#]*CHIEF_CFG_MULTILINE_PROMPT=.*/CHIEF_CFG_MULTILINE_PROMPT=false/' "$__dest"
else
  printf '\nCHIEF_CFG_MULTILINE_PROMPT=false\n' >> "$__dest"
fi
export CHIEF_CONFIG="$__dest"
export CHIEF_CFG_MULTILINE_PROMPT=false
unset __dest

__chief_config_layer_note() { return 0; }

__chief_load_library() {
  # shellcheck disable=SC1090
  source "$CHIEF_CONFIG"
  export CHIEF_HOST=devbox
  export CHIEF_CFG_ALIAS=c
  export CHIEF_CFG_PLUGINS_DISABLED_USER=scan
  export CHIEF_CFG_PROMPT=true
  export CHIEF_CFG_GIT_PROMPT=true
  export CHIEF_CFG_COLORED_PROMPT=true
  __chief_get_plugins() { echo "tf|helm|ship|logs"; }
  PROMPT_COMMAND=__chief_demo_prompt
  __chief_demo_prompt
  return 0
}

__chief_demo_prompt
