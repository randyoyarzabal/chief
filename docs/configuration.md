---
layout: default
title: Configuration
description: "Advanced configuration, multi-system setup, and team collaboration"
---

[← Back to Home](https://chief.randyo.dev/)

# Configuration

Advanced configuration options, multi-system setup, and team collaboration workflows.
{: .fs-6 .fw-300 }

## Table of contents
{: .no_toc .text-delta }

1. TOC
{:toc}

---

## Configuration Management

Chief is highly customizable. Use `chief.config` to edit the config file or `chief.config set <option> <value>` for direct command-line configuration.

**Interactive Behavior:** By default, `chief.config set` prompts for confirmation before modifying your configuration file. Use `--yes` (or `-y`) to skip prompts for scripting.

### Basic Configuration Commands

```bash
# Edit configuration file
chief.config

# Set configuration variables directly (use option name without CHIEF_CFG_ prefix)
chief.config set banner false         # Sets CHIEF_CFG_BANNER=false (prompts for confirmation)
chief.config set banner=false         # Same as above using key=value syntax
chief.config set --yes prompt true    # Sets CHIEF_CFG_PROMPT=true (no prompt)  
chief.config set colored_ls=true      # Sets CHIEF_CFG_COLORED_LS=true (prompts for confirmation)

# Every setting: the value in effect, the layer it came from (host, shared, personal or
# default) and what it overrides
chief.config list                   # sorted A-Z; same as chief.config set --list
chief.config list --file-order      # in config-file order, grouped by topic

# Update configuration with new template options (perfect for upgrades)
chief.config update                   # Add missing options, handle renames, drop retired settings
chief.config update --dry-run         # Preview changes without applying them

# Disable interactive prompts globally
chief.config set config_set_interactive false
```

**When a change takes effect.** `chief.config set` (and `chief.reload`) reload Chief's library and plugins, so most changes apply right away. A few settings are applied only when a terminal starts. For those, `chief.config set` saves the change but skips the reload (it couldn't apply them, so it would only print noise) and prints a yellow **Note** with what to do:

| Setting | When it takes effect |
|---------|----------------------|
| `PROMPT`, `COLORED_PROMPT`, `GIT_PROMPT`, `SHORT_PATH`, `COLORED_LS` | A new terminal (`chief.reload` doesn't re-apply them) |
| `ALIAS` | Now, but a previous alias's commands stay until a new terminal |
| `BANNER`, `HINTS`, `CHECK_UPDATES`, `BASH_WARN`, `STARTUP_STEPS` | The next terminal you open (they only run at start-up) |
| `SSH_LOAD_KEYS`, `SSH_KEYS_PATH` | Start-up or `chief.reload`; run `chief.ssh_load-keys` to load keys now |

---

## Configuration Options

### Core Settings

| Configuration | Default | Description |
|---------------|---------|-------------|
| `CHIEF_CFG_BANNER` | `true` | Show startup banner |
| `CHIEF_CFG_BANNER_INDICATORS` | `"alias plugins tracking secrets"` | Status items to the right of the banner logo, in order (space- or comma-separated; `""` for none). See [Banner indicators](#banner-indicators) |
| `CHIEF_CFG_BANNER_ICONS` | `true` | The platform after the banner's version as an icon: the Apple logo on macOS, a penguin on Linux. `true` uses Nerd Font glyphs (full text height) in Ghostty and plain symbols elsewhere; `nerd` uses the Nerd Font glyphs in any terminal with a Nerd Font; `false` shows text (`[MacOS]`), as Chief does without a UTF-8 locale |
| `CHIEF_CFG_BANNER_STYLE` | `"full"` | Banner logo: `full` (classic) or `compact` (a 3-line, 13-column logo that leaves more room on narrow screens) |
| `CHIEF_CFG_HINTS` | `true` | Display helpful tips on startup |
| `CHIEF_CFG_VERBOSE` | `false` | Show output while plugins and SSH keys load at start-up |
| `CHIEF_CFG_STARTUP_STEPS` | `false` | Show the slow parts of start-up (secrets, SSH keys) as step lines, like `chief.reload` (`✓ ssh (1 added · 1 in the agent)`), instead of a spinner |
| `CHIEF_CFG_BASH_WARN` | `true` | Warn at start-up when Chief runs under Bash older than 4.0 (e.g. macOS's system Bash 3.2) and show how to fix it. Silence with `chief.config set -y BASH_WARN=false`. Non-interactive shells on old Bash load only the core library, with no warning |
| `CHIEF_CFG_DEFAULT_EDITOR_PATH` | _unset_ | Editor for Chief's edit commands (configs, plugins, bash files). Unset: `$EDITOR`, then `vim`, then `vi`. Example: `chief.config set default_editor_path "vim"` |
| `CHIEF_CFG_EDITOR_GUI_CMD` | _unset_ | Editor used with `--code` / `--vscode` (e.g. `chief.plugin mytools --code`). Unset: `cursor --wait` if Cursor is installed, else `code --wait` |
| `CHIEF_CFG_PROMPT` | `false` | Chief's own prompt. Off until you opt in: Chief works with any prompt manager and doesn't touch your prompt (`PS1`, `PROMPT_COMMAND`, `PS0`) while it's off. On, Chief's prompt is the one drawn, even when a prompt tool starts after Chief (a plugin, `~/.bashrc`): Chief's builder runs after the other prompt hooks. When a tool starts from `~/.bashrc` after Chief's line, the first prompt is still the tool's; start the tool before Chief's line, or from `chief.on_startup` or a plugin, and every prompt is Chief's |
| `CHIEF_CFG_COLORED_PROMPT` | `true` | Colorize the prompt |
| `CHIEF_CFG_GIT_PROMPT` | `true` | Git-aware prompt features |
| `CHIEF_CFG_MULTILINE_PROMPT` | `false` | Enable multiline prompt display |
| `CHIEF_CFG_PROMPT_STYLE` | `"chief"` | `chief` or `legacy`. See [Prompt styles](#prompt-styles) |
| `CHIEF_CFG_PROMPT_RIGHT` | `false` | Right side of the prompt (`chief` style, Bash 4.4+): status, venv, last command's time, clock |
| `CHIEF_CFG_PROMPT_CLOCK` | `"24"` | The right side's clock: `24` (15:07) or `12` (3:07p) |
| `CHIEF_CFG_PROMPT_HOST` | `"always"` | Show the host: `always`, `never`, or `auto` (only over SSH or as root) |
| `CHIEF_CFG_PROMPT_USER` | `"always"` | Show the user: `always`, `never`, or `auto` (only over SSH or as root) |
| `CHIEF_CFG_SHORT_PATH` | `false` | Show only current directory name in prompt |
| `CHIEF_CFG_COLORED_LS` | `false` | Colorize ls command output |
| `CHIEF_CFG_COMPLETION` | `false` | Tab completion for `chief.*` commands (Bash 4+). See [Tab completion](#tab-completion) |
| `CHIEF_CFG_HISTORY` | `true` | Keep your command history across tabs, crashes and restarts. See [Command history](#command-history) |
| `CHIEF_CFG_BLESH` | `false` | Type-ahead suggestions from history as you type, like zsh-autosuggestions (ble.sh, Bash 4+). See [Type-ahead suggestions](#type-ahead-suggestions-blesh) |
| `CHIEF_CFG_BLESH_TAB_STYLE` | `"bash"` | With type-ahead on, how Tab completes: `bash` (Tab completes, Tab Tab lists) or `menu` (ble.sh's list at once) |
| `CHIEF_CFG_TERM_FALLBACK` | `true` | When the host doesn't know `$TERM` (e.g. Ghostty over SSH), use `xterm-256color` so the line redraws in place. See [Unknown terminal type](#unknown-terminal-type) |
| `CHIEF_CFG_CONFIG_SET_INTERACTIVE` | `true` | Prompt for confirmation in `chief.config set` |
| `CHIEF_CFG_CONFIG_UPDATE_BACKUP` | `true` | Create backups during config updates (only when changes made) |
| `CHIEF_CFG_PLUGINS_TYPE` | `"local"` | Use `"local"` or `"remote"` plugins |
| `CHIEF_CFG_SSH_LOAD_KEYS` | `false` | Load SSH keys into ssh-agent at start-up and on `chief.reload` |
| `CHIEF_CFG_SSH_KEYS_PATH` | _unset_ (`~/.ssh`) | Optional: a different directory to load keys from |
| `CHIEF_CFG_SSH_KEY_LIMIT_WARN` | `true` | Warn once when ssh would offer so many keys (agent keys plus `~/.ssh/id_*`) that a server may disconnect before the right one. Quiet when `Host *` sets `IdentitiesOnly yes`. Turn off once your hosts pin their keys |
| `CHIEF_CFG_ALIAS` | _unset_ | Create short alias (e.g., `"cf"`) |
| `CHIEF_CFG_CHECK_UPDATES` | `false` | Check for Chief updates on startup and ask before updating. A current checkout stays quiet. |
| `CHIEF_CFG_GIT_COMMIT_WARN_MB` | `50` | `chief.git_commit` warns before committing staged files larger than this many MB (skip the check with `-f`) |
| `CHIEF_CFG_DEV_TOOLS` | `false` | Maintainers only: load the release commands (`chief.release status`, `chief.release prepare`, `chief.release publish`). Takes effect only when Chief's own checkout is on the `dev` branch |
| `CHIEF_CFG_UPDATE_BRANCH` | `"auto"` | Branch to update from. `auto`: whatever branch `$CHIEF_PATH` is checked out on (switch with `git -C ~/.chief switch dev` / `main`; tag or detached HEAD → `main`). A branch name pins it (⚠ non-main may be unstable) |

### Environment Variables

These are environment variables (not configuration settings) that affect Chief's behavior:

| Variable | Default | Description |
|----------|---------|-------------|
| `CHIEF_HOST` | _unset_ | Override hostname display in prompt. Useful for marking systems without changing hostname. |
| `NO_COLOR` | _unset_ | When set, disables all ANSI colors in Chief output (core, plugins, install/uninstall scripts). |
| `CHIEF_FORCE_COLOR` | _unset_ | When set, forces ANSI colors even when stdout is not a TTY (e.g. piped output or CI logs). By default colors are emitted only on a capable TTY. |

**Example:**

```bash
# Add to your ~/.bashrc or ~/.bash_profile
export CHIEF_HOST="production-server"

# Or set temporarily for current session
CHIEF_HOST="dev-box" bash
```

### Plugin Configuration

| Configuration | Description |
|---------------|-------------|
| `CHIEF_CFG_PLUGINS_GIT_REPO` | Remote Git repository URL for plugins |
| `CHIEF_CFG_PLUGINS_GIT_BRANCH` | Git branch to use (default: "main") |
| `CHIEF_CFG_PLUGINS_PATH` | Local plugin directory (also remote repo clone location) |
| `CHIEF_CFG_PLUGINS_EXTRA_PATHS` | Package folders or bare `<name>_chief-plugin.sh` files outside the plugins directory, on this host only. Space- or colon-separated, so a path can't contain a space or a colon (`chief.plugin link` refuses one). `~` expands. Empty by default. `chief.plugin link` adds one; `chief.plugin unlink` removes it. A plugin of the same name in the plugins directory wins, unless it is a link whose target is missing; between two extra paths with the same name, the first wins and Chief warns once. `chief.plugin <name>` edits a linked plugin in place. A shared config cannot set this. |
| `CHIEF_CFG_PLUGINS_GIT_PATH` | [Remote only] Relative path within repo containing plugins (empty = repo root) |
| `CHIEF_CFG_PLUGINS_CHECK_UPDATES` | Check the remote plugins repo on startup and ask before updating. A current clone stays quiet. |
| `CHIEF_CFG_PLUGIN_TEMPLATE` | Starting template for new plugins created with `chief.plugin <name>` (default: `${CHIEF_PATH}/templates/chief_plugin_template.sh`) |
| `CHIEF_CFG_PLUGINS_DISABLED_CORE` | Comma- or space-separated list of **core** plugin names to skip loading. New installs: `"aws k8s vault"` (they need extra tools or accounts). Empty = all core plugins enabled. |
| `CHIEF_CFG_PLUGINS_DISABLED_USER` | Comma- or space-separated list of **user** plugin names to skip loading (e.g. `mytools,team` or `mytools team`). Empty = all user plugins enabled. |
| `CHIEF_CFG_PLUGINS_ENABLED_CONTRIB` | Comma- or space-separated list of **contrib** plugins to load (e.g. `ddc`). Contrib plugins are off unless listed here. Managed by `chief.plugin enable\|disable contrib.<name>`. |

### Enabling and disabling plugins

You can disable specific **core** (built-in) or **user** plugins so they are not loaded at startup. Disabled plugins are skipped on load; you can re-enable them anytime.

**From the command line (updates config and reloads Chief):**

```bash
chief.plugin disable ssl          # Disable user plugin "ssl" (if you have one)
chief.plugin disable core.ssl     # Disable core plugin "ssl"
chief.plugin enable core.ssl      # Re-enable core plugin "ssl"
chief.plugin status               # Show which plugins are enabled/disabled
```

**In configuration:** set `CHIEF_CFG_PLUGINS_DISABLED_CORE` and/or `CHIEF_CFG_PLUGINS_DISABLED_USER` in your config file. Both accept comma- or space-separated names. Core plugin names are the built-in ones (e.g. `aws`, `git`, `ssl`); user plugin names are the prefixes of your `*_chief-plugin.sh` files (e.g. `mytools`, `team`).

```bash
# In chief.config or via chief.config set:
CHIEF_CFG_PLUGINS_DISABLED_CORE="aws,ssl"    # Skip core aws and ssl
CHIEF_CFG_PLUGINS_DISABLED_USER="team"      # Skip user plugin "team"
```

### Core plugins that are off by default

`aws`, `k8s` and `vault` need tools or accounts most users don't have, so new installs list them in `CHIEF_CFG_PLUGINS_DISABLED_CORE`. They follow the same rule as every other core plugin: loaded unless they're in the disabled list.

```bash
chief.plugin enable core.k8s   # Removes it from CHIEF_CFG_PLUGINS_DISABLED_CORE
chief.plugin disable core.k8s  # Adds it back
chief.plugin status                  # Shows what's on and off
```

| Plugin | Needs |
|--------|-------|
| `aws` | AWS credentials, `python3` |
| `k8s` | `kubectl` (or `oc`) and a cluster; `oc` for the OpenShift-only commands; `jq` for some commands |
| `vault` | HashiCorp `vault` CLI and a Vault server |

**Upgrading:** existing configs already have their own `CHIEF_CFG_PLUGINS_DISABLED_CORE` line, so whatever was loading keeps loading. Only new installs start with these three off.

### Contrib plugins

Chief also ships optional plugins for specific teams or workflows in `libs/contrib/plugins/`. Chief scans that directory on every load, but **every contrib plugin is off by default**, so it has no effect until you turn it on:

```bash
chief.plugin enable contrib.ddc    # Turn on (adds it to CHIEF_CFG_PLUGINS_ENABLED_CONTRIB)
chief.plugin disable contrib.ddc   # Turn off again
chief.plugin status                # Contrib plugins are listed in their own section
```

Chief does not ship `cg`. Copy that package into your plugins repo. On a host that uses it, put the helper-file path in `~/.config/cg/helper-path`.

| Plugin | What it does |
|--------|--------------|
| `ddc` | External-monitor inputs. Needs a monitor with DDC/CI on. `chief.plugin enable contrib.ddc`, then `ddc.setup`, which installs the host tool (m1ddc on Apple Silicon, winddcutil on WSL), detects the external monitors, and asks you to number them. `ddc.setup --reset` warns, then deletes those numbers only after yes. `ddc.help` lists the prerequisites. |
| `kvm` | Switch the desk to computers you name. `kvm.setup` asks which monitor inputs change and whether an Easy-Switch mouse, keyboard, both, or neither moves. Answering mouse, keyboard, or both installs mxswitch. A Mac needs git and clang. Linux needs git. Windows and WSL need PowerShell; setup copies the script shipped with Chief and refreshes it on the next `kvm.setup`. A receiver is discovered from its short and long reports. You do not name it. Answering none installs nothing. `chief.plugin enable contrib.kvm`, then `kvm.setup`. Run `kvm.setup` again to rename a computer. `kvm.setup --reset` warns, then deletes the saved computers only after yes. `kvm.layout` on Windows and WSL lists the displays Windows is using, or applies `pc` / `pc_pm` from `~/.config/kvm/layout.conf`. A saved layout on a computer, such as `pc=3:1=dp,2=hdmi2:pc`, is applied by `kvm.pc`: locally on WSL, or over SSH from a Mac. `kvm.setup` asks for the PC login, the SSH port, and the private key on the Mac, and saves them as `@layout_host`, `@layout_port`, and `@layout_identity`. `pc` and `pc_pm` can share one Easy-Switch channel. `kvm.help` lists the prerequisites. The map is saved per computer in `~/.config/kvm/channels.conf`; to share one map across computers, set `KVM_CONFIG` in your shared config to a file in your plugins repo (e.g. `KVM_CONFIG="${CHIEF_CFG_PLUGINS_PATH}/kvm/channels.conf"`) and commit it. `kvm.status` shows which file is used. |

---

## Advanced Features

### Banner indicators

The banner shows short status items to the right of the logo. Choose which ones and their order with `CHIEF_CFG_BANNER_INDICATORS`, and pick a smaller logo for narrow screens with `CHIEF_CFG_BANNER_STYLE`:

```bash
chief.config set banner_indicators "tracking secrets"   # just these two, in this order
chief.config set banner_indicators ""                   # logo and version only
chief.config set banner_style compact                   # smaller logo
```

| Indicator | Example | Shows |
|-----------|---------|-------|
| `alias` | `alias: cf.* = chief.*` | Your `CHIEF_CFG_ALIAS` and what it stands for (only when set) |
| `plugins` | `plugins: 22 on, 4 off · git, manual update` | Plugins loaded and turned off (core, contrib, user), and where user plugins come from |
| `tracking` | `tracking: dev (auto)` | The branch Chief updates from |
| `secrets` | `secrets: loaded` | Secrets in this shell: `loaded`, `loaded (2)`, `loaded, silent` (you loaded them with `--quiet`, from `~/.bash_profile` say; Chief's own start-up load is always quiet, so it doesn't say so), `not loaded`. At start-up it says `loaded` when `CHIEF_CFG_SECRETS_LOAD` loaded them, otherwise `found`, because a `chief.secrets load` line in `~/.bash_profile` runs after the banner prints. `chief.status` shows the details |

The banner keeps its size. Indicators fill the logo's lines (4 in the full style, 3 in the compact one), with any extras sharing the last line after a ` · `. An indicator with nothing to show takes no line.

```
  _____/ /_  (_)__  / __/ plugins: 22 on, 4 off · git, manual update
 / ___/ __ \/ / _ \/ /_   tracking: dev (auto)
/ /__/ / / / /  __/ __/   secrets: loaded
\___/_/ /_/_/\___/_/ v3.2.1-dev 

┌─┐┬ ┬┬┌─┐┌─┐  plugins: 22 on, 4 off · git, manual update
│  ├─┤│├┤ ├┤   tracking: dev (auto)
└─┘┴ ┴┴└─┘└    secrets: loaded
v3.2.1-dev 
```

After the version comes the platform: the Apple logo on macOS, a penguin on Linux (`🐧 Ubuntu 22.04` when the distribution is known). In Ghostty, which has Nerd Font symbols built in, they're the Nerd Font glyphs, as big as the text; elsewhere they're symbols that need no Nerd Font (`CHIEF_CFG_BANNER_ICONS=nerd` uses the Nerd Font glyphs in any terminal that has one). Where an icon might not draw, it's text: without a UTF-8 locale, on the Linux text console, over SSH outside Ghostty (the client's fonts are unknown), or with `CHIEF_CFG_BANNER_ICONS=false`. For example, `[MacOS]` or `[Ubuntu 22.04]`.

Older configs that set `CHIEF_CFG_BANNER_SHOW_PLUGINS=false` or `CHIEF_CFG_BANNER_SHOW_TRACKING=false` still hide those indicators until `chief.config update`. That command leaves out any `CHIEF_CFG_` name the template no longer has. Hide an indicator by taking its name out of `CHIEF_CFG_BANNER_INDICATORS`.

### SSH Key Auto-loading

```bash
# Turn on auto-loading (keys come from ~/.ssh):
chief.config set ssh_load_keys true

# Optional: load from a different directory instead of ~/.ssh
chief.config set ssh_keys_path "$HOME/keys"

# Chief loads all *.key files (and legacy *.private)
# Supports RSA, ed25519, and other key types
# Use symlinks for selective loading (e.g., ln -s id_rsa mykey.key)
```

### Custom Prompt Features

Chief works with any prompt manager: with its own prompt off (the default) it doesn't touch your prompt. Your prompt manager, or a prompt of your own, stays in place until you opt in:

```bash
# Opt in to Chief's prompt
CHIEF_CFG_PROMPT=true
CHIEF_CFG_GIT_PROMPT=true

# Shows (chief style): [user@host][~/project][main|+2-1] ❯
#          ↑          ↑          ↑    ↑  ↑
#          user       path       branch +staged -unstaged
```

#### Prompt styles

`CHIEF_CFG_PROMPT_STYLE` picks the look. Neither style needs a special font, and both work on one line or two (`CHIEF_CFG_MULTILINE_PROMPT`):

| Style | Looks like |
|-------|------------|
| `chief` (default) | Colored text in `[ ]` brackets, with an optional right side: `[riley@devbox][~/project][main *%] ❯` |
| `legacy` | Chief's original prompt, the lightest: `riley@devbox:~/project (main *%)$` |

```text
┌─[riley@devbox][~/project][main *%]              [✓][7s][15:07]
└─❯
```

![The chief and legacy prompt styles in a git checkout, each on two lines](assets/chief-prompt-styles.png)

- In `chief`, the brackets are dim. The user and host are blue, the path yellow, and git green (orange with changes). `❯` is green after a command that worked, red after one that failed. Without color it's the same text.
- Without a UTF-8 locale, `❯` becomes `$`, ✓ and ✘ become `ok` and `x`, and the two-line corners are left out.
- `CHIEF_CFG_PROMPT_RIGHT=true` adds a right side to `chief` (Bash 4.4 or newer): ✓ or ✘ with the last exit code, the Python virtual environment, how long the last command took (shown when over 2 seconds), and the time (`CHIEF_CFG_PROMPT_CLOCK`: `24` for 15:07, the default, or `12` for 3:07p). On two lines it ends the first line. On one line it's drawn at the right edge of the terminal; a long command you type covers it until the next prompt. Without the right side, a failed status and the virtual environment lead the left side.
- `CHIEF_CFG_PROMPT_HOST` and `CHIEF_CFG_PROMPT_USER` (both styles): `always` (default), `never`, or `auto`, which shows them only over SSH or as root. With both on `auto`, your own machine's prompt is just the path, and a server you SSH to still shows `user@host`. `CHIEF_HOST` still changes the host name shown.
- An unknown style name (such as `blocks`, `classic` or `lean`, which were removed) warns once at start-up and uses `chief`.
- Want themes, icons or Powerline blocks? Leave `CHIEF_CFG_PROMPT=false` and use any prompt manager. Chief's other features work the same.
- `chief.git_legend` explains the git marks of whatever draws your prompt. Tested: Chief's two styles, and Starship (its symbols, read from `$STARSHIP_CONFIG` or `~/.config/starship.toml`, with a link to Starship's docs; a format with text of its own is pointed out). Oh My Bash (tested) is recognized too: each theme has its own marks, so it names your theme and where they're set. Any other prompt gets a note that Chief can't tell, and a link to open a Chief issue.

```bash
chief.config set prompt_style legacy
chief.config set multiline_prompt true
chief.config set prompt_right true
chief.config set prompt_host auto
chief.config set prompt_user auto
```

### Tab completion

Tab completion for Chief's commands is off by default. With hints on, start-up says how to turn it on:

```bash
chief.config set completion true
```

It needs Bash 4 or newer and applies right away (Chief reloads). Then Tab completes:

- **Options** of any `chief.*` command: `chief.help --<Tab>` offers `--compact --help --search`.
- **`chief.config set`**: setting names, then their values. `chief.config set prompt_style <Tab>` offers `chief legacy`; `hints <Tab>` offers `true false`. Both `name value` and `name=value` work. With `--shared` or `--personal`, settings that only a host can set are left out.
- **`chief.plugin`**: subcommands and your plugin names; after `enable` or `disable`, also `core.<name>` and `contrib.<name>`.
- **`chief.config`**: `set update list shared profile`, then each one's options.
- **`chief.secrets`**: `edit load save status forget`, then each one's options.

The alias form completes the same way (`cf.config set <Tab>`). Anything else falls back to file names. A command that already has a completion (yours, or bash-completion's) keeps it. Turning it off (`chief.config set completion false`) removes only the completions Chief added. Plugins can add their own words with `chief.complete` (see [Plugin development](plugin-development.md#tab-completion-for-your-commands)).

### Command history

Bash saves `~/.bash_history` only when a shell exits, and without `histappend` the last shell to exit replaces the file. So commands from other tabs, or from a shell that was killed or force-quit, are often missing after a restart. `CHIEF_CFG_HISTORY` is on by default and fixes that. It needs no setup: an existing config without the setting gets it too.

What it adds when a terminal starts (and on `chief.reload`):

- **`histappend`**: shells add to the file instead of replacing it.
- **A save before every prompt** (`history -a` in `PROMPT_COMMAND`): each command reaches the file as you run it, so a crash or a closed terminal loses nothing. The hook gives your last command's exit status back untouched, so other prompt hooks and the prompt still see it.
- **`HISTSIZE=100000` and `HISTFILESIZE=200000`** (bash's default is 500).
- **`ignoredups` and `erasedups` in `HISTCONTROL`**: a repeated command is kept once.
- **`HISTTIMEFORMAT='%F %T  '`**, only when you haven't set it: `history` shows when each command ran.

What it leaves alone: anything you already set stays, and a size you set higher is never lowered. Other open tabs still don't see each other's new commands until a new shell starts (that takes `history -n`, which makes the up-arrow list jump around, so Chief leaves it out). Non-interactive shells are untouched.

To turn it all off and use bash's own history settings:

```bash
chief.config set history false
```

It applies when a terminal starts, so open a new one. `chief.reload` applies it in the current terminal when it is on, but can't undo it once on.

### Unknown terminal type

A newer terminal over SSH, such as Ghostty (`TERM=xterm-ghostty`) to an older Linux, can name a terminal type the host has no description for. Bash then can't move the cursor to redraw the line, so the up arrow and Tab print a new prompt line each time. With `CHIEF_CFG_TERM_FALLBACK` on (the default), Chief checks the type when a terminal starts; if the host doesn't know it, Chief uses `xterm-256color` (or `xterm`) instead and prints a one-line note. Nothing changes when the host knows the type or has no `tput`.

To keep your terminal's own type on that host, copy its description there once, from your own computer:

```bash
chief.ssh_terminfo <host>
```

That runs `infocmp -x $TERM | ssh <host> -- tic -x -`, which saves it in the host's `~/.terminfo` (no root needed). Ghostty can also do this itself on each SSH: `shell-integration-features = ssh-terminfo` in its config.

### Type-ahead suggestions (ble.sh)

Chief can suggest the rest of a command from your history as you type, in gray, like zsh-autosuggestions. It uses [ble.sh](https://github.com/akinomyoga/ble.sh) (Bash Line Editor) and is off by default:

```bash
chief.config set blesh true
```

- **Accept** the whole suggestion with Right arrow, Ctrl+F or Ctrl+E; one word of it with Alt+F (Option+F or Option+→ on a Mac). Ctrl+G dismisses it, or keep typing. `chief.blesh` shows the keys with your keyboard's names, how it's set up, and `--keys` lists every bound key.
- **Tab** completes as in plain bash: as far as the matches agree, and Tab Tab lists them. For ble.sh's own way (the list at once, under the line), `chief.config set blesh_tab_style menu`. A Tab binding in your `~/.blerc` wins over both.
- **Install:** if ble.sh isn't found (in `~/.local/share/blesh`, or a Homebrew or system copy), Chief downloads the nightly build into `~/.local/share/blesh`. That needs `curl` or `wget`, and `xz` on Linux; if one is missing, Chief offers your package manager's command first. Update it later with `chief.blesh --update`.
- **Starts in the next new terminal.** ble.sh must load when Bash starts, so turning it on or off doesn't change the terminal you're in (`ble-detach` turns it off there).
- **Needs** Bash 4 or newer and an interactive terminal. Scripts, pipes and `TERM=dumb` sessions never load it.
- **Your prompt stays the same,** right side included. ble.sh also colors the command line as you type (an unknown command shows red).
- **Your own settings** in `~/.blerc` (or `~/.config/blesh/init.sh`) still apply. Chief only sets the suggestion color to gray, and not when your file sets `auto_complete` itself.

### Personal Plugin Sync

```bash
# Sync your personal plugins across machines
CHIEF_CFG_PLUGINS_TYPE="remote"
CHIEF_CFG_PLUGINS_GIT_REPO="git@github.com:yourusername/my-bash-plugins.git"

# Check on startup and ask before pulling
CHIEF_CFG_PLUGINS_CHECK_UPDATES="true"
```

---

## Multi-System Setup

### One person, several machines

One command covers a single machine. The shared repo is what makes the next machine the same Chief: plugins, settings, start-up profile, and the opt-in features you enable once, such as contrib `kvm` and `ddc`.

- **Personal workflows**: Your plugins, settings, and profile sync from laptop to server to the next machine
- **Opt-in features travel**: Turn one on in the shared settings and every host that uses the repo has it
- **One machine can differ**: `chief.host_is` keeps a line on the host it belongs to

```bash
# Your personal setup works the same everywhere:
# Laptop:     chief.secrets load → access your secrets
# Server:     chief.secrets load → same secrets, same functions  
# CI/CD:      chief.secrets load → consistent automation
```

### Portable Setup Configuration

**Real-world example**: Set up Chief with remote plugins and vault that follows you across all systems.

#### Onboard a host

```bash
# A host that has no Chief. Dedicated repo: files at the root, so no --repo-path.
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)" -- \
  --repo git@github.com:yourusername/my-plugins.git

# A host that already has Chief (switches it onto the shared settings and profile)
chief.plugin repo git@github.com:yourusername/my-plugins.git
```

Add `--user <name>` when the repo has a `users/` folder. If the repo has no shared files yet, run `chief.config profile` and `chief.config shared` once on a host that already uses it. See [Shared repo: the same Chief everywhere](#shared-repo-the-same-chief-everywhere).

For detailed secrets and vault setup, see: [Secrets and Vault Configuration](configuration.html#secrets-and-vault-configuration)

#### Result

- ✓ **Same plugins everywhere**: Functions, aliases, and tools sync across laptop, server, CI/CD
- ✓ **Encrypted secrets**: Secrets files travel with your setup (shared + personal)
- ✓ **Zero reconfiguration**: New systems work identically after this setup
- ✓ **Version controlled**: Track changes to your shell environment

#### Daily Workflow

```bash
chief.plugin update           # Get latest team plugins
chief.secrets load          # Load secrets when needed
chief.plugin mytools           # Edit/create plugins
chief.whereis chief.git_commit # Find any function instantly
```

---

## Shared repo: the same Chief everywhere

One command covers a single machine ([Getting Started](getting-started.html)). This is the setup that travels: plugins, settings, start-up code, secrets, and the opt-in features you enable, on every host.

### TLDR

```bash
# A host that has no Chief. Dedicated repo: files at the root, so no --repo-path.
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)" -- \
  --repo git@github.com:yourusername/my-plugins.git

# A host that already has Chief. Switches it onto the shared settings and profile.
chief.plugin repo git@github.com:yourusername/my-plugins.git

# Subfolder only: Chief's files live in a repo that also holds other things.
#   --repo-path bash/plugins
#   chief.plugin repo git@github.com:yourusername/dotfiles.git --path bash/plugins

# Once, if the repo has no shared files yet
chief.config profile    # start-up code for every host
chief.config shared     # Chief settings for every host
```

Add `--user <name>` for a team repo. Open a new terminal.

Point every host at that repo and you get the same environment everywhere.

### Solo or team

- **Solo** (the default): a repo only you use. Everything goes in the shared files, which apply on every host. No user setting is needed.
- **Team:** add a `users/` folder, and each person gets `users/<name>/` for their own settings, profile and secrets, on top of the shared ones. Each person sets `CHIEF_CFG_USER` to their name on every host they use.

Chief tells them apart by that folder alone: a repo with `users/` is a team repo. `chief.status` shows `Shared repo: …` for a solo repo and `Team repo: user <name> · …` for a team repo, with the layers in use.

### What the repo can hold

Everything lives at the repo root of a dedicated Chief plugins repo. `--path` and `--repo-path` are optional and default to that root. A subfolder (`CHIEF_CFG_PLUGINS_GIT_PATH`, for example `bash/plugins`) is only for a repo that also holds other things:

| File | Whose | What |
|------|-------|------|
| `*_chief-plugin.sh` | Everyone | Plugins (functions, aliases) |
| `.chief_shared-config.sh` | Shared | Chief settings for every host (everyone, in a team repo) |
| `.chief_shared-profile.sh` | Shared | Start-up code for every host (a shared `~/.bash_profile`) |
| `.chief_shared-secrets` | Shared | Encrypted secrets for every host (one shared password) |
| `users/<you>/config.sh` | You (team repo) | Your settings |
| `users/<you>/profile.sh` | You (team repo) | Your start-up code |
| `users/<you>/secrets` | You (team repo) | Your encrypted secrets (your own password) |

`<you>` is **`CHIEF_CFG_USER`**, your Chief identity, the same on every host even where your login name differs (for example `alice.smith` on a laptop and `deploy` on a server, both `alice`). It's **required in a team repo**: one whose plugins folder has a `users/` folder. A repo only you use, with no `users/` folder, doesn't need it; the shared files are yours there. The repo becomes a team repo when someone first creates `users/<name>/`: only the `--personal` commands do that (`chief.config profile --personal`, `chief.config shared --personal`, `chief.secrets edit --personal`), and they say so. Close the editor without changes and nothing is kept. From then on, Chief loads only the shared layers on hosts where the user isn't set, and warns at start-up how to set it. Onboarding asks for it when there's a terminal; otherwise use `chief.config set user <name>`. `chief.status` shows the user and the layers in use.

### Onboarding a host

```bash
# A host that has no Chief. Dedicated repo: no --repo-path.
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)" -- \
  --repo <git-url>

# A host that already has Chief. Dedicated repo: no --path.
chief.plugin repo <git-url>

# Subfolder of a repo that also holds other things:
#   --repo-path bash/plugins
#   chief.plugin repo <git-url> --path bash/plugins
```

`--user` is for a team repo (one with `users/` folders); leave it out for a repo only you use.

`chief.plugin repo` is **idempotent**: the same URL/path/user again prints **Already using …** and skips config writes. If the clone directory has local files but is not already a clone of that URL, those files are backed up to `<dir>_backup_<timestamp>` first (same idea as `chief.plugin update`). Config updates use a temp file + `cp` so shells with `noclobber` still work (macOS, Linux, WSL).

Then open a new terminal. On each host, save your secrets passwords once with `chief.secrets save` so they don't prompt.

### Settings: shared, then yours

Settings apply in this order, later ones winning: this host's `~/.chief_config.sh` (defaults, plus where the repo is), then the shared `.chief_shared-config.sh`, then your `users/<you>/config.sh` (team repo). Edit them with `chief.config shared` and `chief.config shared --personal` (plain `chief.config` edits this host's file). A save offers to commit and push. Closing the editor with no changes asks nothing.

- **One setting from the command line:** `chief.config set --shared <option> <value>` sets it in the shared settings, and `--personal` in yours (`users/<you>/config.sh`), with the same checks as on this host's config. Then Chief offers to commit and push; with `--yes` it prints the commands instead. Settings that always come from each host's own config (where the repo is, `CHIEF_CFG_USER`, `CHIEF_CFG_BASH_WARN`) are refused.
- **Every setting, in order:** a shared or personal settings file lists every setting it can set, in the same order and sections as `~/.chief_config.sh`. A setting the file sets is a plain line; the rest are commented out with the default, so each host's own config applies. A setting that isn't true/false has its options in a short comment above it (`# Options: legacy | blocks | classic | lean`); the full explanations stay in `~/.chief_config.sh`. To set one, remove its `#`. Chief keeps the file this way when you open it (`chief.config shared`), when you set something (`chief.config set --shared`) and when you run `chief.config update`. If-blocks and other code you add are kept, at the end, so they run after the plain settings. Local-only settings (where the repo is, `CHIEF_CFG_USER`) aren't listed.
- **Host exceptions** go inside the shared files: `if chief.host_is my-laptop; then CHIEF_CFG_PROMPT=false; fi`.
- **Shared wins:** a setting in `.chief_shared-config.sh` overrides the same setting in every host's `~/.chief_config.sh`, including one you change there with `chief.config set`. For a value that should differ on one host, put a `chief.host_is` block in the shared file, or leave the setting out of it.
- **Where the repo is** (`CHIEF_CFG_PLUGINS_TYPE`, `_PATH`, `_GIT_REPO`, `_GIT_BRANCH`, `_GIT_PATH`) and **`CHIEF_CFG_USER`** always come from each host's own config. The repo can't redirect itself. Other `CHIEF_CFG_PLUGINS_*` settings, such as the disabled-plugin lists, can be shared.
- **`CHIEF_CFG_BASH_WARN`** is read before the shared settings apply (Chief checks the Bash version first), so set it in each host's own config.
- `chief.config set` warns when the setting you change is also set in the shared layers, since those take precedence.
- `chief.config` warns after a save when a setting you changed has no effect because a shared layer sets it to something else; it shows the value in effect and where to change it. `chief.config shared` warns the same way when your personal settings override a shared one.
- **Settings no layer sets** get the template's default, as on a fresh install. So a host config can leave out what the shared settings set: if the shared file isn't there yet (a new host, or before a pull), those settings behave like a fresh install rather than empty. On/off settings such as `CHIEF_CFG_CHECK_UPDATES` used to count an empty value as on. Not filled in this way: where the repo is, `CHIEF_CFG_USER`, and `CHIEF_CFG_SSH_LOAD_KEYS`, which keeps its older rule (a set `CHIEF_CFG_SSH_KEYS_PATH` means load).
- `chief.config update` doesn't add an option that the shared settings set. It lists it as "Set in the shared settings", and on a rewrite keeps the template's line commented, with a note saying so. So a host config can leave out what the shared file covers.

To see what's in effect and where each value comes from, run `chief.config list` (or `chief.config set --list`). Settings are sorted A-Z (`--file-order` lists them in the config file's order, grouped by topic). Each line shows the layer that set it (host, shared, personal, or default when none does) and, when a later layer wins, the value it overrides:

```
  PROMPT                       shared   "true"  (overrides host: "false")
  PROMPT_CLOCK                 default  "24"
```

### Profile: a shared `~/.bash_profile`

`.chief_shared-profile.sh` (shared) and `users/<you>/profile.sh` (yours, in a team repo) hold start-up code: exports, `PATH`, aliases, functions. Edit them with `chief.config profile` and `chief.config profile --personal`.

- **Syntax is checked before the file is kept.** On save, and again before a commit, Chief runs `bash -n`. A syntax error (an empty `if`, a missing `fi`) is printed, the previous copy is put back, and nothing is committed. The same check runs at start-up for this host's config, the shared and personal settings, and both profiles: a file that does not parse is skipped, with the error, and the rest of Chief still starts. An `if` body needs a command; a comment alone is not one (`:` is a command that does nothing).

- They run **once per shell, before plugins load**, so plugins see their exports (for example variables a plugin reads while loading). `chief.reload` doesn't re-run them.
- Order: shared, then yours, then each host's `~/.bash_profile`. Lines after `source …/chief.sh` there can override both.
- **Commands that should run after the banner** are not ready in the profile. The profile runs before plugins load and before the banner, so a plugin command or anything that prints (a forecast, a status line) would show up first. Queue it with `chief.on_startup`. Chief runs that queue once, at the end of start-up, after the banner, SSH keys, and the update checks. `chief.reload` does not run it again. An `if` around the call decides whether to queue it. One argument is shell code. Several arguments are one command.
  ```bash
  chief.on_startup my_plugin.connect --quiet
  if [[ $- == *i* ]]; then
    chief.on_startup "curl -s -m 3 'wttr.in/?0uq'"
  fi
  ```
  For secrets you don't need this: set `CHIEF_CFG_SECRETS_LOAD` (see [Load secrets at start-up](#load-secrets-at-start-up)).
- **Host- or login-specific lines** go in a `chief.host_is` block. See [Host and login checks](#host-and-login-checks) below.

**What stays in `~/.bash_profile`:** Chief's own lines (`CHIEF_PATH`, `CHIEF_CONFIG`, `source …/chief.sh`), anything Chief needs before it starts (such as `CHIEF_HOST`), and anything you don't want in git. Host-specific lines can live either there or in the shared profile under `chief.host_is`. In the repo they're versioned and come back automatically on a replacement machine.

**Trust:** shared profiles are code that runs as you on every host. Anyone who can push to the repo can change them, the same as plugins.

### Host and login checks

`chief.host_is <pattern> [pattern...]` is true when this shell matches any of the patterns. A pattern **without `@` is a host name**; a pattern **with `@` is `login@host`**, so you can target a machine, an account, or both:

| Pattern | Matches |
|---|---|
| `my-laptop` | the host my-laptop, any login |
| `'build-*'` | any host whose name starts with `build-` |
| `build-01 build-02` | either host (several patterns: any one matching is enough) |
| `'deploy@*'` | the login `deploy`, on any host |
| `'deploy@build-01'` | the login `deploy`, only on build-01 |
| `'root@*'` | root shells, on any host |
| `'*@build-01'` | any login on build-01 (same as `build-01`) |
| `! chief.host_is build-01` | everywhere **except** build-01 (`!` negates) |
| `! chief.host_is 'build-*' 'root@*'` | on **none** of these: not a build host, and not as root |

- **Host name:** `$CHIEF_HOST` if it's set, otherwise the short `hostname`. Set `CHIEF_HOST` in a host's `~/.bash_profile`, before Chief loads, when the real hostname isn't the name you want to write (a laptop called `MacBook-Pro-3`, for example).
- **Login:** `$USER`, the account the shell runs as. It's the login on that host, not `CHIEF_CFG_USER`.
- **Wildcards** `*` and `?` work on both sides of the `@`. Quote patterns that use them, so the shell doesn't expand them as file names.
- **Which to use:** check the host for anything tied to a machine (paths, mounts, hardware). Check the login for anything tied to the account, on whichever host it is (for example tools only a service account uses, or keeping something out of root's shell).
- **Not on a host:** put `!` before the call: `if ! chief.host_is build-01; then ...; fi`. With several patterns it's true only when none of them match.
- **The OS** isn't a host check: test `$PLATFORM` (`MacOS` or `Linux`) instead.
- Run `chief.host_is -?` on a host to see what it calls itself, shown as `login@host`.

```bash
if chief.host_is my-laptop; then export BACKUP_DIR=~/backups; fi          # one machine
if chief.host_is 'build-*' build-db; then alias ll='ls -alF'; fi           # a group of machines
if chief.host_is 'deploy@*'; then export PATH="/opt/deploy/bin:$PATH"; fi  # one account, any host
if ! chief.host_is build-01; then export PROXY=off; fi                     # everywhere except build-01
if ! chief.host_is 'root@*'; then CHIEF_CFG_SECRETS_LOAD=true; fi                # (shared settings) not as root
```

### Secrets: shared AND personal AND this host

`chief.secrets edit` and `chief.secrets load` with no arguments use the only secrets file and do not ask. When that file is `.chief_shared-secrets` in the plugins repo, the same secrets are on every host that uses the repo. Edit asks only when more than one file exists. Load with no arguments loads every secrets file that exists, which in that case is the same one. `--shared`, `--personal`, `--local`, and a custom path are only for a different file.

`chief.secrets load` with no file loads **every** secrets file that exists, in this order (later files override earlier ones that set the same variable):

| Layer | File | Follows you? |
|-------|------|--------------|
| `--shared` | `.chief_shared-secrets` | Yes, to every host (everyone's, in a team repo) |
| `--personal` | `users/<you>/secrets` (team repo) | Yes; only your password opens it |
| `--local` | `~/.chief_user-secrets` | No; never leaves the host |

- A failing file (wrong password, say) doesn't stop the others; Chief says which one it skipped.
- **No flag is the usual edit.** `chief.secrets edit` opens the only secrets file that exists and does not ask. If more than one exists, or none do, it asks. `--shared`, `--personal`, and `--local` name a file when you do not want that one. Editing a shared or personal file offers to commit and push it.
- **Personal secrets in a team repo:** teammates hold a copy of your encrypted file and could try to guess the password offline, so make it long and unique. Anything too sensitive for that belongs in `--local`.
- Saved passwords (`chief.secrets save --personal`, etc.) are per file and per host.

---

## 👥 Team Collaboration

The remote plugins feature enables powerful **team collaboration**:

Chief is designed with teams in mind. Share your bash functions, aliases, and tools across your entire team for consistent development environments.

> **Key Concept**: Chief automatically loads any file ending with `_chief-plugin.sh` from your configured plugin directory. The prefix before `_chief-plugin.sh` becomes the **plugin name** (e.g., `devops_chief-plugin.sh` → plugin name "devops"). This makes it perfect for both existing repositories and new team setups, with easy plugin management via `chief.plugin <name>`.

#### A plugin that lives in its own repo

`chief.plugin link <dir-or-file>` loads a plugin that is not in the plugins checkout. Pass a package folder that holds `<name>_chief-plugin.sh`, or a bare `<name>_chief-plugin.sh` file. Chief records that path in `CHIEF_CFG_PLUGINS_EXTRA_PATHS` on this host and reloads. `chief.plugin unlink <name>` removes that entry and leaves the files where they are. `chief.plugin delete` refuses a linked plugin and points at `unlink`. `chief.plugin status` shows `plugins dir` or the extra path for each user plugin.

```bash
chief.plugin link ~/code/mytools
chief.plugin link ~/code/team_chief-plugin.sh
chief.plugin unlink chiefbb
```

A missing path, or a path that is not a package and not a `<name>_chief-plugin.sh` file, is skipped. Chief prints one short warning per shell, and loading continues.

#### Symlinks in the plugins directory

A symlink in the plugins directory is not loaded (since v3.3.1). Chief warns once per shell, and `chief.plugin status` marks it "not loaded (symlink; use chief.plugin link)". Run `chief.plugin link` on the package folder or the bare `<name>_chief-plugin.sh` file, then remove the symlink. A link whose target is missing is skipped, with no error. `chief.plugin <name> <existing-file>` no longer creates a symlink; it points at `chief.plugin link`.

Use `chief.plugin -?` for full help, including enable/disable and editor options.

### Two Setup Scenarios

Choose the approach that fits your team's situation:

- **🔄 Scenario A**: Use Existing Repository - Add Chief plugins to your current team repo
- **🆕 Scenario B**: Create New Repository - Start fresh with a dedicated plugins repo

---

## 🔄 Scenario A: Existing Repository

Perfect when you already have a team repository and want to add Chief plugins alongside your existing code.

### 1. Add Plugins to Existing Repo

```bash
# Navigate to your existing team repository
cd ~/your-existing-team-repo

# Create plugins in any subdirectory (or repo root)
mkdir -p tools/bash-plugins  # or scripts/, devops/, etc.

# Create your first team plugin - MUST end with _chief-plugin.sh
# Plugin name will be "devops" (prefix before _chief-plugin.sh)
cat > tools/bash-plugins/devops_chief-plugin.sh << 'EOF'
#!/usr/bin/env bash
# Team DevOps Tools - loaded automatically by Chief

# Prevent direct execution
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: $(basename "${BASH_SOURCE[0]}") must be sourced, not executed."
  exit 1
fi

echo "Team DevOps plugin loaded"

function devops.deploy() {
    echo "Deploying with team standards..."
    # Your existing deployment scripts/logic
    ./scripts/deploy.sh "$@"
}

function devops.logs() {
    echo "Fetching application logs..."
    kubectl logs -f deployment/app --tail=100
}

function devops.status() {
    echo "📊 System status check..."
    # Check your services, databases, etc.
}
EOF

# Add more plugins as needed - each must end with _chief-plugin.sh
# Plugin name will be "testing" (prefix before _chief-plugin.sh)
cat > tools/bash-plugins/testing_chief-plugin.sh << 'EOF'
#!/usr/bin/env bash
# Team Testing Tools

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: $(basename "${BASH_SOURCE[0]}") must be sourced, not executed."
  exit 1
fi

echo "Team Testing plugin loaded"

function testing.unit() {
    echo "🧪 Running unit tests..."
    npm test
}

function testing.integration() {
    echo "Running integration tests..."
    ./scripts/integration-tests.sh
}

alias testing.watch='npm run test:watch'
EOF

# Commit to your existing repo
git add tools/bash-plugins/
git commit -m "Add Chief plugins for team automation"
git push origin main
```

### 2. Team Member Configuration

Each team member points Chief to your existing repository:

```bash
# Configure Chief to use your existing team repo
chief.config set plugins_git_repo "git@github.com:yourteam/existing-repo.git"
chief.config set plugins_git_branch "main"
chief.config set plugins_path "$HOME/team-repo"
chief.config set plugins_git_path "tools/bash-plugins"  # Relative path to plugin files
chief.config set plugins_check_updates true

# Set to remote LAST - Chief will offer to update plugins when git config is ready
chief.config set plugins_type remote

# Restart terminal or reload Chief
chief.reload

# Your team functions are now available!
devops.deploy
testing.unit
```

### 3. Plugin File Discovery Rules

Chief automatically discovers and loads files with specific naming:

```bash
# ✓ These files WILL be loaded:
devops_chief-plugin.sh       # Plugin name: "devops"
testing_chief-plugin.sh      # Plugin name: "testing"
monitoring_chief-plugin.sh   # Plugin name: "monitoring"  
k8s_chief-plugin.sh         # Plugin name: "k8s"

# ✗ These files will NOT be loaded:
devops.sh                   # Missing _chief-plugin.sh suffix
testing_plugin.sh           # Missing chief- prefix  
readme.md                   # Not a shell script
utilities.bash              # Wrong file extension
```

**Important**: The prefix before `_chief-plugin.sh` becomes the **plugin name**.

---

## 🆕 Scenario B: New Repository

Perfect when starting fresh with a dedicated plugins repository.

### 1. Create New Team Plugins Repository

```bash
# Create and set up new repository
mkdir my-team-bash-plugins
cd my-team-bash-plugins

# Initialize git
git init
git remote add origin git@github.com:yourteam/team-bash-plugins.git

# Create team plugins
cat > devops_chief-plugin.sh << 'EOF'
#!/usr/bin/env bash
# Team DevOps Tools

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: $(basename "${BASH_SOURCE[0]}") must be sourced, not executed."
  exit 1
fi

echo "Team DevOps plugin loaded"

function devops.deploy() {
    local environment="${1:-staging}"
    echo "Deploying to ${environment}..."
    # Team deployment logic
}

function devops.logs() {
    local service="${1:-app}"
    echo "Fetching logs for ${service}..."
    kubectl logs -f "deployment/${service}" --tail=100
}
EOF

# Add team secrets (encrypted)
chief.secrets edit .chief_shared-secrets
# Add shared environment variables, API keys, etc.

# Commit and push
git add .
git commit -m "Initial team plugins and secrets"
git push -u origin main
```

### 2. Team Member Setup

```bash
# Configure Chief for team repository
chief.config set plugins_git_repo "git@github.com:yourteam/team-bash-plugins.git"
chief.config set plugins_path "$HOME/team_plugins"
chief.config set plugins_check_updates true
chief.config set plugins_type remote

# Team functions and vault are now available
devops.deploy production
```

---

## Secrets and Vault Configuration

Chief provides two separate mechanisms:

- **Secrets plugin** – Encrypted Bash secrets file (env vars, functions) that you edit and load into your shell. Backends: Ansible Vault or GPG.
- **Vault plugin** – HashiCorp Vault KV: read, write, and list secrets via the Vault CLI. Requires `vault`, `VAULT_ADDR`, and `VAULT_TOKEN` (or `VAULT_TOKEN_FILE`).

### Secrets plugin: creating and loading encrypted files

`chief.secrets edit` and `chief.secrets load` with no arguments use the only secrets file and do not ask. When that file is `.chief_shared-secrets` in the plugins repo, the same secrets are on every host that uses the repo. Edit asks only when more than one file exists. Load with no arguments loads every secrets file that exists, which in that case is the same one. `--shared`, `--personal`, `--local`, and a custom path are only for a different file.

```bash
# Usual: the only secrets file. A path is only when you want a different file.
chief.secrets edit
chief.secrets load

# Create the shared secrets file by path (encrypted; backend: gpg or ansible)
chief.secrets edit .chief_shared-secrets

# Create personal secrets file
chief.secrets edit ~/.my-personal-secrets

# Load secrets into shell (decrypt and source)
chief.secrets load .chief_shared-secrets
# ...without the "Success" line (errors still show)
chief.secrets load --quiet

# Load them in every new terminal (instead of a line in ~/.bash_profile)
chief.config set secrets_load true

# See what this shell loaded, how (manually / at start-up / by a start-up file) and whether silently
chief.status
chief.secrets status
chief.secrets load ~/.my-personal-secrets
```

- **Backends**: Ansible Vault (`ansible-vault`) or GPG (symmetric AES256). Use `--backend=gpg` or `--backend=ansible` when creating; backend is auto-detected when editing or loading.
- **Password**: Chief takes the first of these that's available. Password file env vars (Ansible: `ANSIBLE_VAULT_PASSWORD_FILE`; GPG: `CHIEF_SECRETS_PASSWORD_FILE`), then a saved password, then a prompt.
- **Saved password (no prompts, no clear-text file)**: `chief.secrets save [file]` asks for the file's password at a prompt (never as an argument, environment variable or piped input), checks that it opens the file, and saves it:
  - **macOS**: in your login Keychain.
  - **Linux desktop**: in the keyring through `secret-tool` (libsecret), when a keyring service is running. That's a Linux desktop session, where GNOME Keyring or KWallet runs and unlocks when you log in. It needs `secret-tool`: package `libsecret-tools` on Debian/Ubuntu, `libsecret` on Fedora and Arch.
  - **Linux servers** (you SSH in, no desktop): usually no keyring service runs, so Chief uses the file store below, and `chief.secrets save` and `chief.secrets status` say why. A keyring can be set up on a server (for example `gnome-keyring` unlocked through PAM at login), but it's only open while you're logged in and is rarely worth it. Otherwise, don't save the password there and type it when you load.
  - **Elsewhere** (for example headless servers): in `~/.chief_secrets-store/` (folder 700), encrypted with a random key kept beside it (600). This is **obfuscation, not protection**: it keeps the password out of casual reads, backups and git, but anyone who can read your account can recover it. Force a store with `--store=keychain` or `--store=file`.
  - **Already saved?** It says where, and whether that password still opens the file, then asks before replacing it. The default is to keep a working one and replace one that no longer works; `-y` replaces without asking. A replaced password in the other store (Keychain vs. file) is removed, so the new one is the one used.
  - `chief.secrets status [file]` shows where the password will come from; `chief.secrets forget [file]` forgets it. A saved Keychain item stays tied to the secrets file's path. When that file has moved and the old path is gone, load uses the one saved `chief-secrets` item for that filename instead of asking again, and does not create a second item. Two old items for the same filename are left alone, and load asks. `--rekey` updates a saved GPG password automatically; for Ansible Vault (which asks for the new password itself) it removes the outdated one and tells you to save the new one.
- **Changing the password (re-key)**: `chief.secrets edit <file> --rekey` changes the password of an existing file without opening the editor, for both backends. It asks for the current password (or reads the password file above), then the new one twice; `--new-password-file=PATH` reads the new one from a file instead. If anything fails, the file is left as it was. Afterwards, update any password file that still holds the old password. For a shared team file, tell your team the new password.
- **Layers**: with a shared repo there are shared, personal (team repo) and host secrets, and `chief.secrets load` loads all that exist. See [Shared repo: Secrets](#secrets-shared-and-personal-and-this-host).
- **Shared secrets**: `CHIEF_CFG_PLUGINS_PATH/.chief_shared-secrets`. Legacy name `.chief_shared-vault` is deprecated.
- **Personal secrets**: `~/.chief_user-secrets` (or legacy `~/.chief_user-vault`).

### Load secrets at start-up

Instead of a `chief.secrets load` line in `~/.bash_profile`, let Chief load them. It loads every secrets file that exists (shared, personal, this host), quietly, after plugins load and before the banner, so the banner's secrets indicator shows `loaded`.

| Setting | Values | Shells |
|---|---|---|
| `CHIEF_CFG_SECRETS_LOAD` | `false` (default) · `true`: the saved password, else a prompt · `saved`: only files with a saved password; never prompts | interactive (a terminal you type in) |
| `CHIEF_CFG_SECRETS_LOAD_NONINTERACTIVE` | `false` (default) · `true`: files with a saved password only, never prompts, no output | non-interactive (scripts, editors, AI tools) |

```bash
chief.secrets save        # once per host, so start-up doesn't prompt
chief.config set secrets_load true # then remove any chief.secrets load line from ~/.bash_profile
```

- **Why two settings:** loading in non-interactive shells puts your secrets in the environment of every script and tool that starts Chief, AI tools included. Keep it off unless scripts on that host need them.
- **`saved`** never stops a new terminal at a password prompt: a file with no saved password gets a one-line note saying how to load it, and the others still load.
- **Per host:** they're ordinary settings, so they can go in shared settings with `chief.host_is`, for example `if chief.host_is 'build-*'; then CHIEF_CFG_SECRETS_LOAD_NONINTERACTIVE=true; fi`.
- **Visible:** it loads quietly; with `CHIEF_CFG_VERBOSE=true`, start-up prints `Secrets loaded: shared (…), this host (…)`. Either way the banner says `secrets: loaded`, and `chief.status` lists each file as loaded `at start-up (CHIEF_CFG_SECRETS_LOAD)`.
- They apply when a terminal starts. After changing them, open a new terminal, or run `chief.secrets load` in this one.

### Vault plugin: HashiCorp Vault KV

```bash
# Read a secret (or one key)
chief.vault_read-secret secret/data/myapp
chief.vault_read-secret secret/data/myapp password

# Write a secret
chief.vault_write-secret secret/data/myapp api_key=xxx user=admin

# List keys in a secret or paths in a folder
chief.vault_list-secrets secret/myapp
chief.vault_list-secrets secret/
```

- **Requirements**: `vault` CLI, `VAULT_ADDR`, `VAULT_TOKEN` (or `VAULT_TOKEN_FILE`). Use `chief.vault_read-secret -?`, `chief.vault_write-secret -?`, `chief.vault_list-secrets -?` for full help.

---

## Configuration Examples

### Developer Workstation

```bash
# Enable all productivity features
chief.config set prompt true
chief.config set git_prompt true
chief.config set multiline_prompt true
chief.config set colored_ls true
chief.config set ssh_keys_path "$HOME/.ssh"
chief.config set alias "cf"
```

### Server/CI Environment

```bash
# Minimal configuration for automation
chief.config set banner false
chief.config set hints false
chief.config set prompt false
chief.config set config_set_interactive false
chief.config set plugins_check_updates true
```

### Team Lead Setup

```bash
# Full team collaboration features
chief.config set plugins_type "remote"
chief.config set plugins_git_repo "git@github.com:yourteam/plugins.git"
chief.config set plugins_check_updates true
chief.config set check_updates true
```

---

## Troubleshooting Configuration

### Common Configuration Issues

```bash
# Show the settings in your config
grep "^CHIEF_CFG_" ~/.chief_config.sh

# Reset configuration to defaults
cp ~/.chief/templates/chief_config_template.sh ~/.chief_config.sh

# Validate configuration syntax
bash -n ~/.chief_config.sh

# Update configuration after upgrade
chief.config update
```

### Plugin Sync Issues

```bash
# Check plugin repository status
cd "$CHIEF_CFG_PLUGINS_PATH"
git status

# Force update plugins
chief.plugin update --force

# Reset plugin repository
rm -rf "$CHIEF_CFG_PLUGINS_PATH"
chief.reload  # Will re-clone repository
```

---

## Next Steps

- **[Plugin Development](plugin-development.html)** - Create custom team plugins
- **[User Guide](user-guide.html)** - Learn core Chief features
- **[Reference](reference.html)** - Complete command reference

---

[← Back to Home](https://chief.randyo.dev/)
