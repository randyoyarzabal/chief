# Shared secrets: the first load asks for the password, save it once, check status,
# and the next load does not ask. The typed password (demo-pass) is hidden by the prompt.
# Setup is hidden. Nothing here reads this machine's secrets or keychain.
# Re-render from the repo root:
#   env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-secrets.tape

Output docs/assets/chief-demo-secrets.gif

Set Shell bash
# Keep what the clip types out of your shell history.
Env HISTFILE "/dev/null"
Set FontFamily "MesloLGLDZ Nerd Font Mono"
Set FontSize 16
Set Columns 80
Set Rows 34
Set Padding 16
Set TypingSpeed 100ms
Set Framerate 24
Set Theme { "name": "Chief Dark", "background": "#1c1c1c", "foreground": "#e8e6e3", "black": "#1c1c1c", "red": "#e06c75", "green": "#98c379", "yellow": "#d19a66", "blue": "#61afef", "magenta": "#c678dd", "cyan": "#56b6c2", "white": "#e8e6e3", "brightBlack": "#5c6370", "brightRed": "#ff6b6b", "brightGreen": "#b6e890", "brightYellow": "#ffe066", "brightBlue": "#79b8ff", "brightMagenta": "#d2a8ff", "brightCyan": "#7fdbda", "brightWhite": "#ffffff" }
Env TERM "xterm-256color"
Env LANG "en_US.UTF-8"
Env CHIEF_DEMO_SECRETS_ASK "1"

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
Type "chief.secrets load"
Type@30ms "   # asks for the password"
Enter
Sleep 1.5s
Type@80ms "demo-pass"
Enter
Sleep 2.5s
Type "chief.secrets save"
Type@30ms "   # once: macOS Keychain or Linux keyring"
Enter
Sleep 1.5s
Type@80ms "demo-pass"
Enter
Sleep 2.5s
Type "chief.secrets status"
Type@30ms "   # where the password comes from"
Enter
Sleep 3s
Type "chief.secrets load"
Type@30ms "   # no password prompt now"
Enter
Sleep 8s
