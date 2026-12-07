#!/bin/bash
# Hidden banner-clip setup. Sources after chief-demo-shell.sh --setup.
# The first chief.banner uses the full logo. The next prompt switches the
# shell to compact, so the second chief.banner shows that style. Nothing
# here writes ~/.chief_config.sh.

export CHIEF_CFG_ALIAS=c
export CHIEF_CFG_BANNER_INDICATORS='alias plugins'
export CHIEF_CFG_BANNER_STYLE=full

# Count includes this file's own call, the prompt after `source`, and the
# prompt after `clear`. The next one is the prompt between the two banners.
__chief_demo_banner_count=0
__chief_demo_prompt() {
  __chief_demo_banner_count=$((__chief_demo_banner_count + 1))
  if (( __chief_demo_banner_count >= 4 )); then
    export CHIEF_CFG_BANNER_STYLE=compact
  fi
  __chief_build_git_prompt
  PS1="${PS1//\\u/riley}"
}
PROMPT_COMMAND=__chief_demo_prompt
__chief_demo_prompt
