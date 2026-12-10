# Prompt styles with Tab completion: chief.config set completes the setting name and its
# values, and the prompt changes right away. Starts in chief, then legacy, then chief.
# Re-render from the repo root:
#   env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-styles.tape

Output docs/assets/chief-demo-styles.gif

Set Shell bash
# Keep what the clip types out of your shell history.
Env HISTFILE "/dev/null"
Set FontFamily "MesloLGLDZ Nerd Font Mono"
Set FontSize 18
Set Columns 72
Set Rows 14
Set Padding 20
Set TypingSpeed 70ms
Set Framerate 24
Set Theme { "name": "Chief Dark", "background": "#1c1c1c", "foreground": "#e8e6e3", "black": "#1c1c1c", "red": "#e06c75", "green": "#98c379", "yellow": "#d19a66", "blue": "#61afef", "magenta": "#c678dd", "cyan": "#56b6c2", "white": "#e8e6e3", "brightBlack": "#5c6370", "brightRed": "#ff6b6b", "brightGreen": "#b6e890", "brightYellow": "#ffe066", "brightBlue": "#79b8ff", "brightMagenta": "#d2a8ff", "brightCyan": "#7fdbda", "brightWhite": "#ffffff" }
Env TERM "xterm-256color"
Env LANG "en_US.UTF-8"

Hide
Type@10ms "export CHIEF_DEMO_IN_REPO=1; source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-shell.sh --setup && source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-styles-setup.sh"
Enter
Sleep 2s
Type "clear"
Enter
Sleep 600ms
Show

Sleep 1.5s
Type "chief.config set prompt_st"
Sleep 500ms
Tab
Sleep 800ms
Tab@300ms 2
Sleep 1.5s
Type "le"
Tab
Sleep 800ms
Enter
Sleep 3s
Type "clear"
Enter
Sleep 300ms
Type "chief.config set prompt_style ch"
Tab
Sleep 800ms
Enter
Sleep 3s
Type "clear"
Enter
Sleep 2.5s
