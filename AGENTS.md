# Chief agent conventions

**For AI assistants.** This is the convention for Chief plugins, for a repo's shared settings file, and for Chief's changelog. Read it before creating, editing, or moving a plugin, before editing `.chief_shared-config.sh`, and before any change to Chief itself. Search: user plugin, contrib plugin, core plugin, dev plugin, shared settings, changelog, `AGENTS.md`.

**Backlog:** planned Chief work is in `BACKLOG.md` at the repo root. Read it when asked what's next.

Attach this file as context when the workspace is not the Chief repo (`github.com/randyoyarzabal/chief`). A private plugins repo does not get its own copy.

The plugin docs are the guide (`docs/plugin-development.md`) and the conventions (`docs/conventions.md`): the name and command prefix, the package skeleton, and secrets live outside the plugin. This file wins on which tier a plugin belongs to, what its commands are called, how help credits an external tool, and what has to be true before a user plugin can ship as contrib.

## Facts

| Item | Value |
|------|--------|
| Plugin file | `<name>/<name>_chief-plugin.sh`, or a flat `<name>_chief-plugin.sh` in the plugins directory |
| Package | `<name>/` holds the plugin file, `README.md`, and `files/`, `scripts/`, `templates/`. The loader does not walk those three directories |
| Name | The text before the first `_`. `weather_chief-plugin.sh` is `weather`. A name with an underscore is the wrong name at load time (`my_tool_chief-plugin.sh` loads as `my`) |
| Allowed name | Lowercase letters and digits, starting with a letter. No underscore, no hyphen |
| Must be sourced | If `$0` is the file, print an error and exit. Never run it as a script |
| Tests that ship with Chief | `tests/plugin-tests.sh` checks core and contrib only. A user plugin is not in that run until it moves into this repo |

Chief has four tiers. Do not invent another.

| Tier | Path | When it loads | Turn it on or off | Command prefix |
|------|------|----------------|-------------------|----------------|
| core | `libs/core/plugins/` | On, unless listed in `CHIEF_CFG_PLUGINS_DISABLED_CORE` | `chief.plugin disable <name>` | `chief.<name>_<verb>` |
| contrib | `libs/contrib/plugins/` | Off, until listed in `CHIEF_CFG_PLUGINS_ENABLED_CONTRIB` | `chief.plugin enable contrib.<name>` | `<name>.<verb>` |
| user | The plugins folder in the user's config (`CHIEF_CFG_PLUGINS_PATH`, plus `CHIEF_CFG_PLUGINS_GIT_PATH` when plugins come from git), and any package folder or bare plugin file in `CHIEF_CFG_PLUGINS_EXTRA_PATHS` | On, unless listed in `CHIEF_CFG_PLUGINS_DISABLED_USER` | `chief.plugin disable <name>` | `<name>.<verb>` |
| dev | `libs/dev/plugins/` | Only when Chief's own checkout is on `dev` and `CHIEF_CFG_DEV_TOOLS=true` | Not a user setting to grow | `chief.release <verb>` |

`tests/plugin-tests.sh` accepts a shipped function or alias whose name starts with `chief.`, `<name>.`, or `__` (internal). Those are the only prefixes.

## Which tier

- One person, one team, or one machine's hardware and paths: **user**. The file stays in that plugins repo. It is not committed to Chief.
- Useful to many Chief users, and needs a tool, an account, or an opt-in: **contrib**. Ships with Chief, off until `chief.plugin enable contrib.<name>`.
- Every Chief user, no extra account, part of the default shell: **core**. Only when a maintainer asks for core. A few core plugins (`aws`, `k8s`, `vault`) ship off via `CHIEF_CFG_PLUGINS_DISABLED_CORE`. New core plugins are not the default choice.
- Releasing Chief itself: **dev**. Do not add product features there.

A private plugin does not become contrib because it is useful on one desk. It becomes contrib when it has no personal paths, the commands below, and a reason for Chief to ship it turned off.

## Write a user plugin so it can become contrib later

Use the contrib prefix now: `<name>.<verb>`, the same prefix as `ddc.` in `libs/contrib/plugins/ddc_chief-plugin.sh`. Moving the file into contrib does not rename commands.

`chief.<name>_<verb>` is the core prefix. A user plugin written that way has to be renamed to enter core, and it does not match contrib. Do not use it for a plugin that might be contributed.

Rules:

1. The file sources cleanly when its tool is missing. The command prints one error and returns 1. Sourcing the file must not return an error. `tests/plugin-tests.sh` fails a shipped plugin whose source fails.
2. No output while the file is being sourced. Every new shell would print it.
3. No secrets, usernames, hostnames, or absolute personal paths in the file. Per-machine state goes in `~/.config/<name>/`. A setting every user might set goes in `CHIEF_CFG_<NAME>_*` and `chief.config set`, with no default that points at one person's checkout. Chief does not ship `cg`. That package lives in a plugins repo and reads the helper-file path from `~/.config/cg/helper-path` on that host.
4. `<name>.setup` does onboarding in one command and is safe to run twice. It installs what it can and says the one next step when it cannot (for example `xcode-select --install`, then run `<name>.setup` again).
5. Help uses the color-coded block below. `<name>.help` lists the commands. `<name>.<command> -?` and `--help` print that command's usage.
6. Helpers are functions named `__<name>_*`. They are not commands.
7. Do not change shell options at top level (`set -e`, `shopt`). The file is sourced into the user's shell.
8. A platform limit is checked inside the command, not by refusing to source the file. Linux and Intel Macs still load the file.
9. Interactive Chief uses Bash 4 or newer. Do not require Bash 4 at source time under macOS `/bin/bash` 3.2. Non-interactive Bash 3.2 never loads plugins.
10. Use `CHIEF_COLOR_*` and `CHIEF_NO_COLOR` when they are set. Plain text when they are not.
11. The plugin's own help is its documentation while it is a user plugin. Do not add it to Chief's README, website, or changelog until it is actually in this repo.
12. If the plugin runs another program, follow [Backend tools](#backend-tools). The file still sources when that program is missing.
13. A user plugin works without Chief. Sourced from `~/.bashrc` with no Chief loaded, it sources quietly and its commands and help run. Chief helpers it calls either have the template's stand-ins (`__chief_help_print`, `chief.complete`) or sit behind `declare -F <name>` with a plain fallback. Its `README.md` says Chief is the best experience, how to install Chief and add the plugin, and how to source it without Chief. `tests/plugin-tests.sh` checks the template this way. Core and contrib plugins ship inside Chief and may use any Chief helper.

`chief.plugin init <name>` creates the package from `templates/chief_plugin_template.sh`: `<name>/<name>_chief-plugin.sh`, `README.md`, and empty `files/`, `scripts/`, and `templates/`. That is the starting point. `chief.plugin <name>` edits the plugin file and offers to create the same package when it is missing. A flat `<name>_chief-plugin.sh` in the plugins directory still loads. The template already follows the rules above: color-coded help, `<name>.help`, a `chief.complete` line, and no output while it loads. `chief.help plugin-dev` and the "In short" list in `docs/plugin-development.md` are the short version of these rules for plugin authors; keep both in step with this section.

## Share a user plugin

A user plugin leaves the machine as `<name>-chief-plugin.tgz`. It is not copied into Chief to be shared.

`README.md` inside the package is the usage. `chief.plugin pack <name>` refuses to run without it (a flat plugin may keep the usage beside the file as `<name>.md`; pack stores that as `README.md`). The archive is the package: `<name>_chief-plugin.sh`, `README.md`, and `files/`, `scripts/`, and `templates/` when they are present. `--with <file>` adds another file at the archive root under its own name. A symlink is stored as a regular file.

`chief.plugin install <file.tgz>` places the package at `<plugins-dir>/<name>/`. `chief.plugin install https://github.com/<owner>/<repo> --path <dir>` clones that public repository over https (no SSH keys) and installs the one plugin in `<dir>`. That directory holds the plugin file and `README.md` or `<name>.md`. `--ref` selects a branch or tag. `--force` replaces a plugin of the same name. Chief does not commit the installed files. Run `chief.reload` to load them.

The same rules as a plugin that might become contrib apply to a shared tarball: no secrets, no personal paths, it sources cleanly, and help uses the color-coded block.

## Color-coded help

Every command stores its help in `local USAGE` and prints it with `__chief_help_print "${USAGE}"`, which joins prose lines into paragraphs and wraps them to the terminal's width. Indent anything that is formatting (option and example columns), or start it with `- `, `1.` or `Usage:`; those lines print as written. Write prose without worrying about line length. `-?` and `--help` print it and return 0. This is the same block as `chief.etc_chmod-f` and `chief.plugin repo`.

Section labels, in this order. Skip a section that has nothing to say.

| Label | Color |
|-------|--------|
| `Usage:` | `CHIEF_COLOR_CYAN` |
| `Description:` | `CHIEF_COLOR_YELLOW` |
| `Arguments:` | `CHIEF_COLOR_BLUE` |
| `Options:` | `CHIEF_COLOR_BLUE` |
| A named list (`Commands:`, `Features:`, `Files:`) | `CHIEF_COLOR_GREEN` |
| `Examples:` | `CHIEF_COLOR_YELLOW` |

`Options:` includes `-?, --help`. Errors use `${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR}` on stderr. When the color variables are unset, the labels still print.

Put `USAGE` in the command function so `$FUNCNAME` is the command name. The first line is the cyan `Usage:` label, then the command. Then yellow `Description:`, blue `Arguments:` and `Options:` when they exist, a green list when you need one (`Commands:`, `Features:`, `Files:`, `Requires:`), and yellow `Examples:`. Print with `__chief_help_print "${USAGE}"`. Do not invent a second help layout.

## Backend tools

Many plugins shell out to a CLI, a compiler, or some other program Chief does not ship. Help has to say so. A reader should not have to run a command, or read the source, to learn what the plugin depends on or where it runs.

`<name>.help` does all of this:

- Names the program, credits it (the author or the project URL), and says what the plugin uses it for.
- Says which platforms the commands run on, and names the ones they do not (for example Apple Silicon only, not Linux, not an Intel Mac).
- When setup installs the program, `<name>.setup -?` names it too, with the same credit.

Put that in the yellow `Description:`. When you want a line someone can scan, add a green `Requires:` list. The command that needs the program checks for it and says the one next step (`<name>.setup`, or the install command). Sourcing the file still succeeds when the program is missing, and still succeeds on a platform the commands do not support. The platform check stays inside the command.

## Promotion checklist (user → contrib)

Do this only when the maintainer wants it shipped.

- Name has no underscore or hyphen, and the filename is `libs/contrib/plugins/<name>_chief-plugin.sh`.
- Every command is `<name>.<verb>`. Nothing is renamed in the move.
- The file sources with the tool absent, and prints nothing when sourced.
- No secrets, personal paths, or hostnames.
- `<name>.setup` is idempotent. Help uses the color-coded block. Helpers are `__<name>_*`.
- If it runs another program, `<name>.help` credits that program and names the platforms it runs on and the ones it does not.
- Add the GPL header used by `libs/contrib/plugins/ddc_chief-plugin.sh`.
- The header comment says the plugin is off by default and gives `chief.plugin enable contrib.<name>`.
- Do not add the name to the default `CHIEF_CFG_PLUGINS_ENABLED_CONTRIB`. Contrib stays opt-in.
- Delete or stop shipping the copy in the private plugins repo. Two copies define the same functions twice.
- `tests/plugin-tests.sh` will syntax-check it, check the prefixes, and source it. Run that test.

User → core is a different change: every command becomes `chief.<name>_<verb>`, and the plugin loads unless disabled. Do not do that unless a maintainer asks.

## Shared settings

`.chief_shared-config.sh` in a plugins repo lists every `CHIEF_CFG_` name from `templates/chief_config_template.sh`.

- A setting this file sets is a real assignment, including one inside `if chief.host_is`.
- A setting it does not set is a commented line (`#CHIEF_CFG_...=`). Each host's own config still applies for that name.
- Keep that list in parity with the template, in the template's order. When the template adds, renames, drops, or moves a setting, change these lines in the same work. `chief.config update` writes a host config in that same order.
- Do not assign the local-only names: `CHIEF_CFG_PLUGINS_TYPE`, `CHIEF_CFG_PLUGINS_PATH`, `CHIEF_CFG_PLUGINS_EXTRA_PATHS`, `CHIEF_CFG_PLUGINS_GIT_REPO`, `CHIEF_CFG_PLUGINS_GIT_BRANCH`, `CHIEF_CFG_PLUGINS_GIT_PATH`, and `CHIEF_CFG_USER`. `CHIEF_CFG_BASH_WARN` is read before this file. `CHIEF_CFG_VERBOSE` stays per host. Those stay comments that say they are host only.
- Do not copy the list into `.chief_shared-profile.sh`. The profile is start-up code. It points at the settings file.

## Changelog

Every improvement, change, or fix to Chief is logged in the changelog **in the same commit** as the change. No change lands without its entry.

- The changelog for work in progress is `release-notes/vX.Y.Z-dev.md`, the file for the current `VERSION` on `dev`. `chief.release publish` creates it when a dev cycle starts and turns it into `vX.Y.Z.md` at release.
- Use the [Keep a Changelog](https://keepachangelog.com) sections, in this order: **Added** (new features), **Changed** (changes to existing behavior), **Deprecated** (still works, removed later), **Removed**, **Fixed** (bug fixes), **Security**, then **Upgrade notes** (anything users must do). The dev file starts with all of them; leave a section empty when nothing applies. At release, empty sections and the template's `<!-- ... -->` guidance comments are removed.
- One entry per change, starting with `- `. Lead with what the user notices, in bold when it helps scanning, then what changed and why. Name commands, settings and files in backticks.
- Log changes users never run but maintainers rely on (release tooling, tests, CI) too, and say so (for example "(Maintainers.)").
- A behavior change someone might trip over (a new default, a different exit code, a renamed setting) also gets an **Upgrade notes** entry saying what to do.
- Docs-only changes go under **Changed**.
- Don't log changes to work that hasn't been released yet. When a change revises, fixes or documents something added earlier in the same dev cycle, update that feature's entry (or drop it if the feature is gone) instead of adding a new one. Entries describe the difference from the last release.
- Exception: a private user plugin is not in Chief's changelog (see rule 11 above).

## Do / don't

- **Do** keep personal and hardware-specific plugins as user plugins.
- **Do** follow the contrib prefix, the color-coded help block, and the rules above when a user plugin is a candidate to ship later.
- **Do** credit an external program in `<name>.help`, and name the platforms the commands run on.
- **Do** attach this file when working in a private plugins repo.
- **Don't** commit a user plugin into `libs/core` or `libs/contrib` as part of writing it.
- **Don't** document a private plugin in Chief's public docs.
- **Don't** enable a new contrib plugin by default.
- **Don't** add a dev plugin unless the task is releasing Chief.
- **Do** add a changelog entry (Added, Changed, Fixed, ...) in `release-notes/vX.Y.Z-dev.md` in the same commit as every change to Chief.
