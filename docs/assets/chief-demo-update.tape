# Updates: the start-up check in a new terminal. Throwaway checkout and throwaway plugins repo. Never the real checkout.
# Setup is hidden. It prints demo-update-ready when the local remotes are one commit ahead.
# Re-render from the repo root:
#   env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-update.tape

Output docs/assets/chief-demo-update.gif

Set Shell bash
# Keep what the clip types out of your shell history.
Env HISTFILE "/dev/null"
Set FontFamily "MesloLGLDZ Nerd Font Mono"
Set FontSize 16
Set Columns 80
Set Rows 52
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
Sleep 3s
Type@10ms "source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-update-setup.sh"
Enter
Wait+Screen@60s /demo-update-ready/
Type "clear"
Enter
Sleep 600ms
Show

Sleep 1s
Type "chief.config set check_updates true"
Type@30ms "   # check for Chief at start-up"
Enter
Sleep 1.5s
Type "chief.config set plugins_check_updates true"
Type@30ms "   # and for shared plugins"
Enter
Sleep 1.5s
Type "# Open a new terminal: Chief checks and asks before it pulls"
Enter
Sleep 1.5s
Hide
Type "clear; __chief.banner; __chief_plugins_startup_check; chief.update --startup; cd /tmp/cu/work"
Enter
Sleep 300ms
Show
Wait+Screen@60s /Update plugins now/
Sleep 1.5s
Type "y"
Enter
Wait+Screen@60s /Update Chief now/
Sleep 1.5s
Type "y"
Enter
Wait+Screen@60s /Updated Chief to/
Sleep 8s
