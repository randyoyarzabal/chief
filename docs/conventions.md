---
layout: default
title: Conventions
description: "Plugin names, commands, the package skeleton, and where secrets go"
---

[← Back to Home](https://chief.randyo.dev/)

# Conventions

Short rules for a plugin. The longer tutorial is [Plugin Development](plugin-development.html). Agents also read [AGENTS.md](https://github.com/randyoyarzabal/chief/blob/dev/AGENTS.md).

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

Load and edit them with `chief.secrets_file-load` and `chief.secrets_file-edit` (`--shared`, `--personal`, `--local`). A plugin reads environment variables those files set. It does not embed tokens, passwords, or key material.

## Package

A plugin is a directory:

```
<name>/
  <name>_chief-plugin.sh
  README.md
  files/
  scripts/
  templates/
```

`chief.plugin init <name>` creates it. `README.md` is the usage. `files/` holds static dependencies. `scripts/` holds helper programs. `templates/` holds templates. Empty directories stay, with `.gitkeep`.

---

[← Back to Home](https://chief.randyo.dev/)
