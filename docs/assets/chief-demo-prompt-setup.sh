#!/bin/bash
# Hidden setup for the Prompt features clip. Sources after chief-demo-shell.sh --setup.
# A throwaway git checkout at /tmp/riley-home/project, shown as ~/project (HOME points at
# /tmp/riley-home for the clip), with one commit on main, so the clip can make the git
# marks appear. Nothing outside /tmp/riley-home is touched.

__home=/tmp/riley-home
rm -rf "${__home:?}/project"
mkdir -p "$__home/project"
export HOME="$__home"
unset __home
cd "$HOME/project" || return 1
git init -q -b main
git config user.name riley
git config user.email riley@example.com
printf '# Project\n' > README.md
git add README.md
git commit -q -m "First commit"
