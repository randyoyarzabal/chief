# Shared file host test. This shell's host is devbox.
# Do not run chief.host_is with no args or -?: that prints the real login.
# Re-render from the repo root:
#   env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-profile.tape

Output docs/assets/chief-demo-profile.gif

Set Shell bash
Set FontFamily "Menlo"
Set FontSize 16
Set Columns 80
Set Rows 14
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

Sleep 1s
Type `chief.host_is devbox && echo "this host's block runs"`
Enter
Sleep 1.2s
Type `chief.host_is 'build-*' || echo "build hosts are skipped"`
Enter
Sleep 1.2s
Type `if ! chief.host_is 'build-*'; then echo "every other host would run this"; fi`
Enter
Sleep 8s
