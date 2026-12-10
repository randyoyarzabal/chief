# Adopt a local throwaway repo. Writes /tmp/r/config.sh only.
# __chief_load_library is stubbed so the command does not reload this machine's Chief.
# Git identity is local to that repo. Do not change global git config.
# Re-render from the repo root:
#   env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-repo.tape

Output docs/assets/chief-demo-repo.gif

Set Shell bash
Set FontFamily "MesloLGLDZ Nerd Font Mono"
Set FontSize 16
Set Columns 80
Set Rows 9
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
Type@10ms 'rm -rf /tmp/r && mkdir -p /tmp/r/src/bash/plugins/users/riley && printf "%s\n" "# Shared settings. A host block uses chief.host_is." > /tmp/r/src/bash/plugins/.chief_shared-config.sh && printf "%s\n" "# Shared profile. A host block uses chief.host_is." > /tmp/r/src/bash/plugins/.chief_shared-profile.sh && printf "%s\n" "# Placeholder so this user folder exists in the clone." > /tmp/r/src/bash/plugins/users/riley/.keep && git -C /tmp/r/src init -q -b main && git -C /tmp/r/src config user.email riley@example.com && git -C /tmp/r/src config user.name Riley && git -C /tmp/r/src add -A && git -C /tmp/r/src -c user.email=riley@example.com -c user.name=Riley commit -q -m "Shared settings and profile" && cp templates/chief_config_template.sh /tmp/r/config.sh && export CHIEF_CONFIG=/tmp/r/config.sh && export CHIEF_CFG_USER=riley && unset CHIEF_CFG_PLUGINS_GIT_REPO && __chief_load_library() { return 0; }'
Enter
Sleep 3s
Type "clear"
Enter
Sleep 600ms
Show

Sleep 1s
Type "chief.plugin repo /tmp/r/src --path bash/plugins --user riley --dir /tmp/r/lib"
Enter
Sleep 8s
