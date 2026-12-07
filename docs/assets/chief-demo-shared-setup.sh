#!/bin/bash
# Sourced inside Hide, after chief-demo-shell.sh --setup.
# chief.shared profile and chief.shared config open these files with cat,
# which prints them and leaves them unchanged. Not a git repo, so nothing
# is committed. Does not read or write this machine's plugins repo or
# ~/.chief_config.sh.

root=/tmp/riley-shared
rm -rf "$root"
mkdir -p "$root"

# Already on disk, so chief.shared does not print Created or write the starter comments.
cat > "$root/.chief_shared-profile.sh" <<'EOF'
export EDITOR=vim
export PATH="$HOME/bin:$PATH"

alias k=kubectl
EOF

cat > "$root/.chief_shared-config.sh" <<'EOF'
CHIEF_CFG_BANNER_STYLE="compact"
CHIEF_CFG_MULTILINE_PROMPT=true
CHIEF_CFG_GIT_PROMPT=true
EOF

export CHIEF_CFG_PLUGINS_TYPE=local
export CHIEF_CFG_PLUGINS_PATH="$root"
export CHIEF_CFG_PLUGINS_GIT_PATH=
unset CHIEF_CFG_PLUGINS_GIT_REPO
export CHIEF_CFG_DEFAULT_EDITOR_PATH=cat
export EDITOR=cat
