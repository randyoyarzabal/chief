# Profile and config. The editor prints each file and does not change it.
# Setup is hidden. Do not run chief.host_is. Do not open vim.
# Re-render from the repo root:
#   env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-profile.tape

Output docs/assets/chief-demo-profile.gif

Set Shell bash
Set FontFamily "MesloLGLDZ Nerd Font Mono"
Set FontSize 16
Set Columns 80
# 14 rows holds both files and the prompts. Menlo 16 cannot resolve 15 or 16.
Set Rows 44
Set Padding 16
Set TypingSpeed 100ms
Set Framerate 24
Set Theme { "name": "Chief Dark", "background": "#1c1c1c", "foreground": "#e8e6e3", "black": "#1c1c1c", "red": "#e06c75", "green": "#98c379", "yellow": "#d19a66", "blue": "#61afef", "magenta": "#c678dd", "cyan": "#56b6c2", "white": "#e8e6e3", "brightBlack": "#5c6370", "brightRed": "#ff6b6b", "brightGreen": "#b6e890", "brightYellow": "#ffe066", "brightBlue": "#79b8ff", "brightMagenta": "#d2a8ff", "brightCyan": "#7fdbda", "brightWhite": "#ffffff" }
# Keep what the clip types out of your shell history.
Env HISTFILE "/dev/null"
Env TERM "xterm-256color"
Env LANG "en_US.UTF-8"

Hide
Type@10ms "source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-shell.sh --setup"
Enter
Sleep 2s
Type@10ms "source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-shared-setup.sh"
Enter
Sleep 1s
Type "clear"
Enter
Sleep 600ms
Show

Sleep 1s
Type "chief.config profile"
Type@30ms "   # start-up code for every host"
Enter
Sleep 5s
Type "# chief.host_is picks the hosts. This is riley on devbox:"
Enter
Sleep 800ms
Type `chief.host_is 'build-*' && echo build host || echo not a build host`
Enter
Sleep 2s
Type `chief.host_is 'riley@*' && echo riley, any host`
Enter
Sleep 2.5s
Type "clear"
Enter
Sleep 500ms
Type "chief.config shared"
Type@30ms "   # Chief settings for every host"
Enter
Sleep 7s
