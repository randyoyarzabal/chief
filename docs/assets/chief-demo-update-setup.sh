#!/bin/bash
# Hidden setup for the Updates clip. Sourced inside Hide, after the demo shell.
# Builds a throwaway Chief checkout and a throwaway plugins repo, each one commit
# behind a local remote. Does not fetch or pull the real Chief checkout or the
# real plugins repo, and does not change git config outside /tmp/cu.

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  echo "Error: source this file from the update tape; do not run it." >&2
  exit 1
fi

_demo_repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export GIT_TERMINAL_PROMPT=0

rm -rf /tmp/cu
mkdir -p /tmp/cu || return 1

git clone --no-hardlinks --quiet "$_demo_repo" /tmp/cu/work || return 1
git clone --bare --quiet /tmp/cu/work /tmp/cu/origin.git || return 1
git -C /tmp/cu/work remote set-url origin /tmp/cu/origin.git || return 1

git clone --quiet /tmp/cu/origin.git /tmp/cu/ahead || return 1
printf '%s\n' demo > /tmp/cu/ahead/DEMO.txt
git -C /tmp/cu/ahead add DEMO.txt || return 1
git -C /tmp/cu/ahead -c user.email=riley@example.com -c user.name=Riley commit -q -m "Demo update" || return 1
git -C /tmp/cu/ahead push --quiet origin HEAD || return 1

mkdir -p /tmp/cu/psrc
git -C /tmp/cu/psrc init -q || return 1
git -C /tmp/cu/psrc symbolic-ref HEAD refs/heads/main || return 1
local_name=""
for local_name in tf helm ship logs scan; do
  printf '%s\n' "# ${local_name} demo plugin" > "/tmp/cu/psrc/${local_name}_chief-plugin.sh"
done
printf '%s\n' base > /tmp/cu/psrc/marker.txt
git -C /tmp/cu/psrc add . || return 1
git -C /tmp/cu/psrc -c user.email=riley@example.com -c user.name=Riley commit -q -m "base" || return 1
git clone --bare --quiet /tmp/cu/psrc /tmp/cu/plug.git || return 1
git clone --quiet /tmp/cu/plug.git /tmp/cu/plug || return 1
printf '%s\n' newer > /tmp/cu/psrc/marker.txt
git -C /tmp/cu/psrc add marker.txt || return 1
git -C /tmp/cu/psrc -c user.email=riley@example.com -c user.name=Riley commit -q -m "refresh" || return 1
git -C /tmp/cu/psrc push --quiet /tmp/cu/plug.git main || return 1

export CHIEF_PATH=/tmp/cu/work
export CHIEF_CONFIG=/tmp/cu/config.sh
if [[ -f "${HOME}/.chief_config.sh" ]]; then
  cp "${HOME}/.chief_config.sh" /tmp/cu/config.sh || return 1
fi
export CHIEF_CFG_UPDATE_BRANCH=auto
export CHIEF_CFG_PLUGINS_TYPE=remote
export CHIEF_CFG_PLUGINS_GIT_REPO=/tmp/cu/plug.git
export CHIEF_CFG_PLUGINS_GIT_BRANCH=main
export CHIEF_CFG_PLUGINS_PATH=/tmp/cu/plug
export CHIEF_CFG_PLUGINS_GIT_PATH=

# shellcheck disable=SC1091
source /tmp/cu/work/libs/core/plugins/etc_chief-plugin.sh || return 1

# A real reload would source this machine's config and reset CHIEF_PATH.
chief.reload() {
  echo -e "${CHIEF_COLOR_CYAN}Chief${CHIEF_NO_COLOR} — ${CHIEF_COLOR_BLUE}reloading…${CHIEF_NO_COLOR}"
  echo -e "${CHIEF_COLOR_CYAN}Chief${CHIEF_NO_COLOR} — ${CHIEF_COLOR_GREEN}ready.${CHIEF_NO_COLOR}"
}

# Second cd keeps OLDPWD in the sandbox, so chief.update's cd - does not
# return to the real checkout (that path would show up in the prompt).
cd /tmp/cu/work || return 1
cd /tmp/cu/work || return 1
unset _demo_repo local_name
echo demo-update-ready
return 0
