#!/bin/bash
# Sourced inside Hide, after chief-demo-shell.sh --setup.
# chief.config profile and chief.config shared open these files with cat,
# which prints them and leaves them unchanged. Not a git repo, so nothing
# is committed. Does not read or write this machine's plugins repo or
# ~/.chief_config.sh.

root=/tmp/riley-shared
rm -rf "$root"
mkdir -p "$root"

# Already on disk, so chief.config shared/profile does not print Created or write the starter comments.
cat > "$root/.chief_shared-profile.sh" <<'EOF'
# Start-up code for every host that uses this repo.
export EDITOR=vim

# Only on build machines.
if chief.host_is 'build-*'; then
  alias k=kubectl
fi

# Only for the login riley, on any host.
if chief.host_is 'riley@*'; then
  export GIT_AUTHOR_NAME="Riley"
fi

# Once, after the banner.
chief.on_startup "chief.plugin status"
EOF

cat > "$root/.chief_shared-config.sh" <<'EOF'
# Chief settings for every host that uses this repo.
CHIEF_CFG_BANNER_STYLE="compact"
CHIEF_CFG_PROMPT_STYLE="blocks"
CHIEF_CFG_CHECK_UPDATES=true
EOF

# chief.config shared would list every setting in the template's order. The clip
# keeps the short file above.
__chief_shared_settings_refresh() { return 1; }

export CHIEF_CFG_PLUGINS_TYPE=local
export CHIEF_CFG_PLUGINS_PATH="$root"
export CHIEF_CFG_PLUGINS_GIT_PATH=
unset CHIEF_CFG_PLUGINS_GIT_REPO
export CHIEF_CFG_DEFAULT_EDITOR_PATH=cat
export EDITOR=cat
