# Banner indicators. The compact banner with alias and plugins, then chief.config set adds
# the secrets indicator: "not loaded" until chief.secrets load, then "loaded".
# Throwaway secrets (chief-demo-secrets-setup.sh) and a throwaway config copy.
# Re-render from the repo root:
#   env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-indicators.tape

Output docs/assets/chief-demo-indicators.gif

Set Shell bash
Set FontFamily "MesloLGLDZ Nerd Font Mono"
Set FontSize 16
Set Columns 80
Set Rows 26
Set Padding 16
Set TypingSpeed 80ms
Set Framerate 24
Set Theme { "name": "Chief Dark", "background": "#1c1c1c", "foreground": "#e8e6e3", "black": "#1c1c1c", "red": "#e06c75", "green": "#98c379", "yellow": "#d19a66", "blue": "#61afef", "magenta": "#c678dd", "cyan": "#56b6c2", "white": "#e8e6e3", "brightBlack": "#5c6370", "brightRed": "#ff6b6b", "brightGreen": "#b6e890", "brightYellow": "#ffe066", "brightBlue": "#79b8ff", "brightMagenta": "#d2a8ff", "brightCyan": "#7fdbda", "brightWhite": "#ffffff" }
# Keep what the clip types out of your shell history.
Env HISTFILE "/dev/null"
Env TERM "xterm-256color"
Env LANG "en_US.UTF-8"
Env CHIEF_DEMO_BANNER_STYLE "compact"

Hide
Type@10ms "source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-shell.sh --setup && source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-secrets-setup.sh && source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-banner-setup.sh && __chief_discover_shared_secrets_file"
Enter
Sleep 3s
Type "clear"
Enter
Sleep 600ms
Show

Sleep 1s
Type "chief.banner"
Enter
Sleep 1.5s
Type 'chief.config set banner_indicators "alias plugins secrets"'
Enter
Sleep 2s
Type "clear; chief.banner"
Enter
Sleep 1.5s
Type "chief.secrets load --shared"
Enter
Sleep 1.5s
Type "chief.banner"
Enter
Sleep 5s
