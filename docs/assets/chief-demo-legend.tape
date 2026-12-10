# Git prompt legend. Public command chief.git_legend. Setup is hidden.
# Re-render: PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-legend.tape

Output docs/assets/chief-demo-legend.gif

Set Shell bash
Set FontFamily "MesloLGLDZ Nerd Font Mono"
Set FontSize 16
Set Columns 80
Set Rows 21
Set Padding 16
Set TypingSpeed 100ms
Set Framerate 24
Set Theme { "name": "Chief Dark", "background": "#1c1c1c", "foreground": "#e8e6e3", "black": "#1c1c1c", "red": "#e06c75", "green": "#98c379", "yellow": "#d19a66", "blue": "#61afef", "magenta": "#c678dd", "cyan": "#56b6c2", "white": "#e8e6e3", "brightBlack": "#5c6370", "brightRed": "#ff6b6b", "brightGreen": "#b6e890", "brightYellow": "#ffe066", "brightBlue": "#79b8ff", "brightMagenta": "#d2a8ff", "brightCyan": "#7fdbda", "brightWhite": "#ffffff" }
# Keep what the clip types out of your shell history.
Env HISTFILE "/dev/null"
Env TERM "xterm-256color"
Env LANG "en_US.UTF-8"
Env CHIEF_DEMO_IN_REPO "1"

Hide
Type@10ms "source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-shell.sh --setup"
Enter
Sleep 2s
Type@10ms 'source "$CHIEF_PATH/libs/core/plugins/git_chief-plugin.sh"'
Enter
Type "clear"
Enter
Sleep 600ms
Show

Sleep 1s
Type "chief.git_legend"
Enter
Sleep 6s
