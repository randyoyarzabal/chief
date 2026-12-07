# Secrets status and load. A throwaway file under /tmp/riley only.
# Do not call these commands with no file: that reads this machine's secrets.
# Re-render from the repo root:
#   env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-secrets.tape

Output docs/assets/chief-demo-secrets.gif

Set Shell bash
Set FontFamily "Menlo"
Set FontSize 16
Set Columns 80
Set Rows 12
Set Padding 16
Set TypingSpeed 100ms
Set Framerate 24
Set Theme { "name": "Chief Dark", "background": "#1c1c1c", "foreground": "#e8e6e3", "black": "#1c1c1c", "red": "#e06c75", "green": "#98c379", "yellow": "#d19a66", "blue": "#61afef", "magenta": "#c678dd", "cyan": "#56b6c2", "white": "#e8e6e3", "brightBlack": "#5c6370", "brightRed": "#ff6b6b", "brightGreen": "#b6e890", "brightYellow": "#ffe066", "brightBlue": "#79b8ff", "brightMagenta": "#d2a8ff", "brightCyan": "#7fdbda", "brightWhite": "#ffffff" }
Env TERM "xterm-256color"
Env CHIEF_DEMO_IN_REPO "1"

Hide
Type@10ms "source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-shell.sh --setup"
Enter
Sleep 2s
Type@10ms 'source "$CHIEF_PATH/libs/core/plugins/secrets_chief-plugin.sh"'
Enter
Type@10ms 'rm -rf /tmp/riley && mkdir -p /tmp/riley && printf "%s\n" example-pass > /tmp/riley/password && printf "%s\n" "export DEMO_NOTE=loaded" > /tmp/riley/plain && gpg --batch --yes --pinentry-mode loopback --passphrase-file /tmp/riley/password --armor --symmetric --cipher-algo AES256 -o /tmp/riley/app.secrets /tmp/riley/plain && rm -f /tmp/riley/plain && export CHIEF_SECRETS_PASSWORD_FILE=/tmp/riley/password'
Enter
Sleep 5s
Type "clear"
Enter
Sleep 600ms
Show

Sleep 1s
Type "chief.secrets_password-status /tmp/riley/app.secrets"
Enter
Sleep 2s
Type "chief.secrets_file-load /tmp/riley/app.secrets"
Enter
Sleep 8s
