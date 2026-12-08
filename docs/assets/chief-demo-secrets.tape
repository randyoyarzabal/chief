# Shared secrets file. Status, then load, of .chief_shared-secrets.
# Setup is hidden. Nothing here reads this machine's secrets or keychain.
# Re-render from the repo root:
#   env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-secrets.tape

Output docs/assets/chief-demo-secrets.gif

Set Shell bash
Set FontFamily "MesloLGLDZ Nerd Font Mono"
Set FontSize 16
Set Columns 80
Set Rows 14
Set Padding 16
Set TypingSpeed 100ms
Set Framerate 24
Set Theme { "name": "Chief Dark", "background": "#1c1c1c", "foreground": "#e8e6e3", "black": "#1c1c1c", "red": "#e06c75", "green": "#98c379", "yellow": "#d19a66", "blue": "#61afef", "magenta": "#c678dd", "cyan": "#56b6c2", "white": "#e8e6e3", "brightBlack": "#5c6370", "brightRed": "#ff6b6b", "brightGreen": "#b6e890", "brightYellow": "#ffe066", "brightBlue": "#79b8ff", "brightMagenta": "#d2a8ff", "brightCyan": "#7fdbda", "brightWhite": "#ffffff" }
Env TERM "xterm-256color"
Env LANG "en_US.UTF-8"

Hide
Type@10ms "source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-shell.sh --setup"
Enter
Sleep 2s
Type@10ms "source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-secrets-setup.sh"
Enter
Sleep 3s
Type "clear"
Enter
Sleep 600ms
Show

Sleep 1s
Type "chief.secrets_password-status --shared"
Enter
Sleep 2s
Type "chief.secrets_file-load --shared"
Enter
Sleep 8s
