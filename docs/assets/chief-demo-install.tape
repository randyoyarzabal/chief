# Quick install. Plain Mac prompt, not the Chief prompt. Do not source the demo shell.
# HOME is a throwaway directory, so the installer does not touch the real home.
# The visible command is the documented one-liner. It clones Chief from GitHub main.
# Wait holds until the summary is on screen. Sleep is wall-clock and does not wait
# for the clone. After it, the clip starts Chief and sets the blocks style in one line, so
# no legacy prompt (which shows the real login) is recorded; the styled prompt reads the
# made-up $USER. Render only once main has prompt styles (v3.3.1+). Re-render from the repo root:
#   env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-install.tape

# Hide clears CHIEF_* from the recording shell, or the installer finds this host's install.
# The throwaway home gets a Nerd Font file name, so the blocks style is accepted.
# The two-line layout and the right side are set while hidden: their reload output
# doubled the gif's size. After rendering, re-encode to keep it small (see the guide).
Output docs/assets/chief-demo-install.gif

Set Shell bash
Set FontFamily "MesloLGLDZ Nerd Font Mono"
Set FontSize 16
Set Columns 80
Set Rows 24
Set Padding 16
Set TypingSpeed 100ms
Set Framerate 12
Set Theme { "name": "Chief Dark", "background": "#1c1c1c", "foreground": "#e8e6e3", "black": "#1c1c1c", "red": "#e06c75", "green": "#98c379", "yellow": "#d19a66", "blue": "#61afef", "magenta": "#c678dd", "cyan": "#56b6c2", "white": "#e8e6e3", "brightBlack": "#5c6370", "brightRed": "#ff6b6b", "brightGreen": "#b6e890", "brightYellow": "#ffe066", "brightBlue": "#79b8ff", "brightMagenta": "#d2a8ff", "brightCyan": "#7fdbda", "brightWhite": "#ffffff" }
Env TERM "xterm-256color"
Env LANG "en_US.UTF-8"

Hide
Type@10ms `unset $(compgen -v CHIEF_); export HOME=/tmp/ada-install; mkdir -p "$HOME/Library/Fonts" && touch "$HOME/.bash_profile" "$HOME/Library/Fonts/MesloLGSNerdFont-Regular.ttf"; rm -rf "$HOME/.chief" "$HOME/.chief_config.sh"; cd "$HOME"; unset PROMPT_COMMAND; PS1='devbox:\W riley\$ '; export USER=riley CHIEF_HOST=devbox; set +m; clear`
Enter
Sleep 2s
Show

Sleep 1s
Type@30ms `bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"`
Enter
Wait+Screen@180s /Installation script finished/
Sleep 8s
Type "clear"
Enter
Sleep 500ms
Type "source ~/.bash_profile && chief.config set -y prompt_style blocks"
Sleep 500ms
Enter
Sleep 6s
Hide
Type "chief.config set -y multiline_prompt true >/dev/null && chief.config set -y prompt_right true >/dev/null; clear"
Enter
Sleep 6s
Show
Type "cd ~/.chief"
Sleep 300ms
Enter
Sleep 4s
