#!/bin/bash
# Prints each prompt style once, as it looks in the checkout, for the still picture of the
# styles (chief-demo-gallery.tape). Sourced inside Hide after chief-demo-shell.sh --setup
# and chief-demo-styles-setup.sh; prints the real prompts (PS1 expanded with @P).

__chief_demo_gallery() {
  local style label
  clear
  for style in chief legacy; do
    case "$style" in
      chief) label="chief (the default)" ;;
      legacy) label="legacy (Chief's original)" ;;
    esac
    printf '\033[2m# %s\033[0m\n' "$label"
    CHIEF_CFG_PROMPT_STYLE="$style"
    ( exit 0 ); __chief_build_git_prompt
    PS1="${PS1//\\u/riley}"
    printf '%s%s\n' "${PS1@P}" "git pull"
    [[ "$style" == legacy ]] || printf '\n'
  done
  # No prompt under the last style.
  PS1='' PROMPT_COMMAND=''
}
