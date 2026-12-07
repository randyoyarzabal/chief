# Git-aware prompt. The visible input is only `cd`.
# VHS 2.0 accepts a shell name, not a path. It runs bash --noprofile --norc.
# The absolute demo shell is sourced in Hide, which is not recorded.
# Re-render from the repo root:
#   PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-prompt.tape

Output docs/assets/chief-demo-prompt.gif

Set Shell bash
Set FontFamily "Menlo"
Set FontSize 16
Set Columns 80
Set Rows 5
Set Padding 16
Set TypingSpeed 100ms
Set Framerate 24
Set Theme { "name": "Chief Dark", "background": "#1c1c1c", "foreground": "#e8e6e3", "black": "#1c1c1c", "red": "#e06c75", "green": "#98c379", "yellow": "#d19a66", "blue": "#61afef", "magenta": "#c678dd", "cyan": "#56b6c2", "white": "#e8e6e3", "brightBlack": "#5c6370", "brightRed": "#ff6b6b", "brightGreen": "#b6e890", "brightYellow": "#ffe066", "brightBlue": "#79b8ff", "brightMagenta": "#d2a8ff", "brightCyan": "#7fdbda", "brightWhite": "#ffffff" }
Env TERM "xterm-256color"

Hide
Type@10ms "source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-shell.sh --setup"
Enter
Sleep 2s
Type "clear"
Enter
Sleep 600ms
Show

Sleep 2s
Type "cd ~/.chief"
Enter
Sleep 5s
