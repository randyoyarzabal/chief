#!/bin/bash
# Hidden setup for the chief.config --list clip. Sources after chief-demo-styles-setup.sh.
# A throwaway shared plugins folder whose .chief_shared-config.sh sets a few settings, so
# the list shows the shared layer winning over the host copy.
__shared="/tmp/riley-demo-shared"
mkdir -p "$__shared"
cat > "$__shared/.chief_shared-config.sh" <<'CFG'
CHIEF_CFG_PROMPT_STYLE="rainbow"
CHIEF_CFG_PROMPT_HOST="auto"
CHIEF_CFG_COMPLETION=true
CFG
sed -i '' -e 's/^CHIEF_CFG_PROMPT_STYLE=.*/CHIEF_CFG_PROMPT_STYLE="lean"/' -e 's/^CHIEF_CFG_PROMPT_RIGHT=.*/CHIEF_CFG_PROMPT_RIGHT=true/' "$CHIEF_CONFIG"
eval "__chief_shared_dir() { echo '$__shared'; }"
__chief_user_dir() { return 1; }
unset __shared
export CHIEF_CONFIG_LAYERS="local shared" CHIEF_CFG_PROMPT_STYLE=rainbow CHIEF_CFG_PROMPT_HOST=auto CHIEF_CFG_COMPLETION=true
