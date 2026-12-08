# README clip: the rainbow prompt with its right side. A checkout shows the branch and
# status, a failed command shows ✘ and its code, a slow one shows how long it took.
# Needs a Nerd Font (MesloLGLDZ Nerd Font Mono here) for the arrows.
# Re-render from the repo root:
#   env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-hero.tape

Output docs/assets/chief-demo-hero.gif

Set Shell bash
Set FontFamily "MesloLGLDZ Nerd Font Mono"
Set FontSize 18
Set Columns 72
Set Rows 9
Set Padding 20
Set TypingSpeed 70ms
Set Framerate 24
Set Theme { "name": "Chief Dark", "background": "#1c1c1c", "foreground": "#e8e6e3", "black": "#1c1c1c", "red": "#e06c75", "green": "#98c379", "yellow": "#d19a66", "blue": "#61afef", "magenta": "#c678dd", "cyan": "#56b6c2", "white": "#e8e6e3", "brightBlack": "#5c6370", "brightRed": "#ff6b6b", "brightGreen": "#b6e890", "brightYellow": "#ffe066", "brightBlue": "#79b8ff", "brightMagenta": "#d2a8ff", "brightCyan": "#7fdbda", "brightWhite": "#ffffff" }
Env TERM "xterm-256color"
Env LANG "en_US.UTF-8"

Hide
Type@10ms "source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-shell.sh --setup && source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-styles-setup.sh"
Enter
Sleep 2s
Type "clear"
Enter
Sleep 600ms
Show

Sleep 1.5s
Type "cd ~/.chief"
Enter
Sleep 2s
Type "sleep 3"
Enter
Sleep 4.5s
Type "false"
Enter
Sleep 2s
Sleep 2s
