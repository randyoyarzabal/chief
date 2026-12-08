#!/bin/bash
# Prints each prompt style once, as it looks in the checkout, for the still picture of the
# styles (chief-demo-gallery.tape). Sourced inside Hide after chief-demo-shell.sh --setup
# and chief-demo-styles-setup.sh; prints the real prompts (PS1 expanded with @P).

__chief_demo_gallery() {
  local style label
  clear
  for style in legacy blocks classic lean; do
    case "$style" in
      legacy) label="legacy (the default)" ;;
      blocks) label="blocks (Nerd Font)" ;;
      classic) label="classic (Nerd Font)" ;;
      lean) label="lean" ;;
    esac
    printf '\033[2m# %s\033[0m\n' "$label"
    CHIEF_CFG_PROMPT_STYLE="$style"
    ( exit 0 ); __chief_build_git_prompt
    PS1="${PS1//\\u/riley}"
    printf '%s%s\n' "${PS1@P}" "git pull"
    [[ "$style" == lean ]] || printf '\n'
  done
  # No prompt under the last style.
  PS1='' PROMPT_COMMAND=''
}
