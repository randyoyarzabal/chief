# Banner. Full style, chief.config set banner_style compact, then compact; a throwaway config copy.
# Re-render: PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-banner.tape

Output docs/assets/chief-demo-banner.gif

Set Shell bash
# Keep what the clip types out of your shell history.
Env HISTFILE "/dev/null"
Set FontFamily "MesloLGLDZ Nerd Font Mono"
Set FontSize 16
Set Columns 80
Set Rows 28
Set Padding 16
Set TypingSpeed 100ms
Set Framerate 24
Set Theme { "name": "Chief Dark", "background": "#1c1c1c", "foreground": "#e8e6e3", "black": "#1c1c1c", "red": "#e06c75", "green": "#98c379", "yellow": "#d19a66", "blue": "#61afef", "magenta": "#c678dd", "cyan": "#56b6c2", "white": "#e8e6e3", "brightBlack": "#5c6370", "brightRed": "#ff6b6b", "brightGreen": "#b6e890", "brightYellow": "#ffe066", "brightBlue": "#79b8ff", "brightMagenta": "#d2a8ff", "brightCyan": "#7fdbda", "brightWhite": "#ffffff" }
Env TERM "xterm-256color"
Env LANG "en_US.UTF-8"
Env CHIEF_DEMO_IN_REPO "1"

Hide
Type@10ms "source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-shell.sh --setup"
Enter
Sleep 2s
Type@10ms "source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-banner-setup.sh"
Enter
Sleep 500ms
Type "clear"
Enter
Sleep 600ms
Show

Sleep 1s
Type "chief.banner"
Enter
Sleep 2s
Type "chief.config set banner_style compact"
Enter
Sleep 2s
Type "chief.banner"
Enter
Sleep 6s
