---
layout: default
title: Conventions
description: "Plugin names, commands, the package skeleton, and where secrets go"
---

[← Back to Home](https://chief.randyo.dev/)

# Conventions

These are the plugin conventions: the name and command prefix, the package skeleton, and where secrets live (outside the plugin).

The longer tutorial is [Plugin Development](plugin-development.html). Agents also read [AGENTS.md](https://github.com/randyoyarzabal/chief/blob/dev/AGENTS.md).

## Name

Name the plugin with a lowercase letter, then lowercase letters and digits. The file is `<name>_chief-plugin.sh`. Every public command is `<name>.<verb>`. `<name>.help` lists the commands. Helpers are `__<name>_*` and are not commands.

The default plugin is the one exception: directory `df/`, file `df_chief-plugin.sh`, commands `df.*`.

## Secrets

Secrets do not live in the plugin file, in `files/`, or in the repo README. They live in Chief's secrets layers:

| Layer | File | Who has it |
|-------|------|------------|
| `--shared` | `.chief_shared-secrets` | Every host that uses the plugins repo |
| `--personal` | `users/<name>/secrets` | When the repo is a team repo |
| `--local` | `~/.chief_user-secrets` | This host |

Edit and load them with `chief.secrets_file-edit` and `chief.secrets_file-load`. With no file and no flag, edit opens the only secrets file that exists and does not ask. Load with no flag loads every secrets file that exists. `--shared`, `--personal`, and `--local` name one when more than one exists, or when you do not want that file. A plugin reads environment variables those files set. It does not embed tokens, passwords, or key material.

## Shared repo

Best practice is a dedicated Chief plugins repo. Its job is Chief: plugins, the shared settings, and the shared profile. `--path` and `--repo-path` are optional. The default is the repo root, so a dedicated repo does not pass them.

```bash
chief.plugin repo git@github.com:yourusername/my-plugins.git
```

Pass `--path` (or `--repo-path` on a new install) only when Chief's files are a subfolder of a repo that also holds other things, for example `bash/plugins`.

## Package

The simple form is one file, `<name>_chief-plugin.sh`, in the plugins directory. Chief sources it. Nothing else is required. That layout still loads.

When the plugin needs extra files, use a directory. The plugin file is sourced, not executed. `files/`, `scripts/`, and `templates/` are optional. Chief does not load plugins from those three directories.

```
<name>/
  <name>_chief-plugin.sh
  README.md
  files/
  scripts/
  templates/
```

`chief.plugin <name>` and `chief.plugin init <name>` create that directory. An existing flat file stays a flat file. `chief.plugin delete <name>` removes either form, and it asks first. It refuses a package added with `chief.plugin link` and points at `chief.plugin unlink`. `README.md` is the usage. `files/` holds static dependencies. `scripts/` holds helper programs. `templates/` holds templates. Empty directories stay, with `.gitkeep`. Pack and install are in [Plugin Development](plugin-development.html#package-layout).

`chief.plugin link <dir-or-file>` loads a package folder or a bare `<name>_chief-plugin.sh` that lives outside the plugins directory. The setting is `CHIEF_CFG_PLUGINS_EXTRA_PATHS`, on this host only. A symlink in the plugins directory still loads and is deprecated; it will be removed in v3.5.0.

---

[← Back to Home](https://chief.randyo.dev/)
