# README clip: what Chief is for. Start-up with the banner, the shared secrets loaded and the hints,
# the secrets file encrypted on disk, then edited (decrypted copy, encrypted again on save), a plugin's commands under its
# own namespace, chief.whereis, chief.git_commit and chief.hints; a closing tip on the alias.
# Everything is throwaway (/tmp/riley): made-up secrets, plugin and remote.
# Re-render from the repo root:
#   env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-hero.tape

Output docs/assets/chief-demo-hero.gif

Set Shell bash
Set FontFamily "MesloLGLDZ Nerd Font Mono"
Set FontSize 14
Set Columns 100
Set Rows 18
Set Padding 18
Set TypingSpeed 45ms
Set Framerate 24
Set Theme { "name": "Chief Dark", "background": "#1c1c1c", "foreground": "#e8e6e3", "black": "#1c1c1c", "red": "#e06c75", "green": "#98c379", "yellow": "#d19a66", "blue": "#61afef", "magenta": "#c678dd", "cyan": "#56b6c2", "white": "#e8e6e3", "brightBlack": "#5c6370", "brightRed": "#ff6b6b", "brightGreen": "#b6e890", "brightYellow": "#ffe066", "brightBlue": "#79b8ff", "brightMagenta": "#d2a8ff", "brightCyan": "#7fdbda", "brightWhite": "#ffffff" }
# Keep what the clip types out of your shell history.
Env HISTFILE "/dev/null"
Env TERM "xterm-256color"
Env LANG "en_US.UTF-8"
Env EDITOR "vi"

Hide
Type@5ms "source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-shell.sh --setup && source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-secrets-setup.sh >/dev/null && source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-hero-setup.sh"
Enter
Sleep 3s
Type@5ms "clear; chief.secrets load --shared >/dev/null; __chief.banner"
Enter
Sleep 1s
Show

Sleep 2s
Type@30ms "# start-up: the banner, plugins and shared secrets loaded"
Enter
Sleep 2.5s
Type "head -4 ~/plugins/.chief_shared-secrets   # encrypted at rest"
Enter
Sleep 3s
Type "echo $DEPLOY_TOKEN   # decrypted in your shell"
Enter
Sleep 2.5s
Type "clear"
Enter
Sleep 500ms
Type "chief.secrets edit --shared"
Type@30ms "   # edit, encrypt again, share"
Enter
Sleep 1.5s
Type "Go"
Type@40ms 'export SLACK_TOKEN="xoxb-demo"'
Escape
Sleep 400ms
Type ":wq"
Enter
Wait+Screen@15s /shared repo now/
Sleep 800ms
Type "y"
Enter
Wait+Screen@15s /pushed|Pushed|main -> main|completed/
Sleep 3.5s
Type "clear"
Enter
Sleep 500ms
Type@30ms "# your plugins: each command under its own namespace"
Enter
Sleep 600ms
Type "ship."
Sleep 300ms
Tab@200ms 2
Sleep 2.5s
Type "st"
Tab
Type@30ms "   # run one"
Enter
Sleep 2.5s
Type "clear"
Enter
Sleep 500ms
Type "chief.whereis ship.deploy"
Type@30ms "   # where is it defined?"
Enter
Sleep 3.5s
Type "clear"
Enter
Sleep 500ms
Type "cd ~/plugins && chief.git_commit 'Add ship.promote'"
Type@30ms "   # pull, commit, push"
Enter
Sleep 4s
Type "clear"
Enter
Sleep 500ms
Type "chief.hints --no-banner"
Type@30ms "   # and much more"
Enter
Sleep 6s
Type@30ms "# tip: chief.config set alias cf makes every chief.* command cf.* too"
Enter
Sleep 4s
