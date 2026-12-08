#!/bin/bash
# Hidden banner-clip setup. Sources after chief-demo-shell.sh --setup.
# The clip shows the full logo, switches to compact with chief.config-set, then shows
# the compact logo. chief.config-set writes a throwaway config copy, never
# ~/.chief_config.sh, and the reload is stubbed (it would list this machine's plugins).

export CHIEF_CFG_ALIAS=c
export CHIEF_CFG_BANNER_INDICATORS='alias plugins'
export CHIEF_CFG_BANNER_STYLE=full
export CHIEF_CFG_CONFIG_SET_INTERACTIVE=false
export CHIEF_CFG_HINTS=false
__dest="/tmp/riley-demo-config.sh"
cp "${CHIEF_PATH}/templates/chief_config_template.sh" "$__dest"
sed -i '' -e 's/^CHIEF_CFG_BANNER_STYLE=.*/CHIEF_CFG_BANNER_STYLE="full"/' "$__dest"
export CHIEF_CONFIG="$__dest"
unset __dest
__chief_config_layer_note() { return 0; }
__chief_load_library() {
  # Re-read only the setting the clip changes.
  eval "$(grep -E '^CHIEF_CFG_BANNER_STYLE=' "$CHIEF_CONFIG" | tail -1)"
  export CHIEF_CFG_BANNER_STYLE
  return 0
}
__chief_demo_prompt
