# Command help: search for a command, Tab for its subcommands, -? for its help.
# Setup loads the core plugins (search finds their commands) and turns on completion.
# Setup is hidden. See chief-demo-shell.sh for the shell note.
# Re-render from the repo root:
#   PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-help.tape

Output docs/assets/chief-demo-help.gif

Set Shell bash
Set FontFamily "MesloLGLDZ Nerd Font Mono"
Set FontSize 16
Set Columns 80
Set Rows 36
Set Padding 16
Set TypingSpeed 100ms
Set Framerate 24
Set Theme { "name": "Chief Dark", "background": "#1c1c1c", "foreground": "#e8e6e3", "black": "#1c1c1c", "red": "#e06c75", "green": "#98c379", "yellow": "#d19a66", "blue": "#61afef", "magenta": "#c678dd", "cyan": "#56b6c2", "white": "#e8e6e3", "brightBlack": "#5c6370", "brightRed": "#ff6b6b", "brightGreen": "#b6e890", "brightYellow": "#ffe066", "brightBlue": "#79b8ff", "brightMagenta": "#d2a8ff", "brightCyan": "#7fdbda", "brightWhite": "#ffffff" }
# Keep what the clip types out of your shell history.
Env HISTFILE "/dev/null"
Env TERM "xterm-256color"
Env LANG "en_US.UTF-8"
Env CHIEF_DEMO_IN_REPO "1"

Hide
Type@10ms "source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-shell.sh --setup"
Enter
Sleep 2s
Type@10ms "for p in etc git secrets ssh ssl; do source $CHIEF_PATH/libs/core/plugins/${p}_chief-plugin.sh; done; export CHIEF_CFG_COMPLETION=true; __chief_complete_register"
Enter
Sleep 2s
Type "clear"
Enter
Sleep 600ms
Show

Sleep 1s
Type "chief.help --search secret"
Type@30ms "   # can't remember a name?"
Enter
Sleep 3s
Type "# Tab lists a command's subcommands"
Enter
Sleep 800ms
Type "chief.plugin "
Tab
Sleep 300ms
Tab
Sleep 3.5s
Ctrl+C
Sleep 500ms
Type "clear"
Enter
Sleep 500ms
Type "chief.config -?"
Type@30ms "   # every command explains itself (-? or --help)"
Enter
Sleep 8s
