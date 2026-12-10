# Still picture of the two prompt styles (two lines, right side on, 12-hour clock), in the
# Chief checkout so the git branch shows. The docs use the last frame as a PNG:
#   env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-gallery.tape
#   ffmpeg -y -sseof -0.5 -i docs/assets/chief-demo-gallery.gif -frames:v 1 -update 1 docs/assets/chief-prompt-styles.png
#   rm docs/assets/chief-demo-gallery.gif

Output docs/assets/chief-demo-gallery.gif

Set Shell bash
Set FontFamily "MesloLGLDZ Nerd Font Mono"
Set FontSize 18
Set Columns 72
Set Rows 9
Set Padding 20
Set Framerate 10
Set Theme { "name": "Chief Dark", "background": "#1c1c1c", "foreground": "#e8e6e3", "black": "#1c1c1c", "red": "#e06c75", "green": "#98c379", "yellow": "#d19a66", "blue": "#61afef", "magenta": "#c678dd", "cyan": "#56b6c2", "white": "#e8e6e3", "brightBlack": "#5c6370", "brightRed": "#ff6b6b", "brightGreen": "#b6e890", "brightYellow": "#ffe066", "brightBlue": "#79b8ff", "brightMagenta": "#d2a8ff", "brightCyan": "#7fdbda", "brightWhite": "#ffffff" }
# Keep what the clip types out of your shell history.
Env HISTFILE "/dev/null"
Env TERM "xterm-256color"
Env LANG "en_US.UTF-8"

Hide
Type@10ms "export CHIEF_DEMO_IN_REPO=1; source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-shell.sh --setup && source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-styles-setup.sh && source /Users/randy.oyarzabal/.chief/docs/assets/chief-demo-gallery.sh && PS1= PROMPT_COMMAND= && __chief_demo_gallery"
Enter
Sleep 3s
Show
Sleep 1s
