# WSL handoff — Chief only

Investigate and fix **only** these three WSL failures. Do not change prompt fonts, the plugins-repo move, k8s context helpers, migrate, SSH key loading, or anything else that is not required to make these three work on WSL.

Branch: `dev`. Changelog: `release-notes/v3.3.2-dev.md` (Keep a Changelog; one entry in the same commit). Reproduce on this WSL shell before editing. When the three are fixed, commit and push `dev`.

## 1. `chief.config` hangs

`chief.config` with no args edits this host's `~/.chief_config.sh` (`__chief_open_in_editor` in `libs/core/chief_library.sh`). On WSL that can sit forever if `$EDITOR` / the GUI editor never returns, or if a later `read` is waiting on a non-TTY.

Find which call blocks (`bash -x` or a trace around the editor and any `read`). Fix the WSL case so it returns: a missing editor should say so, not hang. Do not change the macOS editor path except where the same bug would hang there too.

## 2. `chief.config shared` — `-bash: /tmp/… cannot overwrite existing file`

That message is bash `noclobber`: `>` into a file `mktemp` already created. WSL shells often have `set -o noclobber`.

Prime suspect: `__chief_shared_settings_refresh` in `libs/core/chief_library.sh` does `mktemp` then `__chief_shared_settings_skeleton > "$skel"`. `>|` is the pattern already used in `__chief_config_write` (comment there: noclobber blocks `>`, not `cp`). Search the shared-config edit path for other `>` into an existing `/tmp` file (`chief.config shared` → `__chief_shared_config_edit`).

Confirm on WSL that `chief.config shared` gets past that redirect. Keep the write noclobber-safe. Do not rewrite shared-settings behavior beyond that.

## 3. Tab completion is very slow

Completion is `__chief_complete` / `__chief_complete_register` in `libs/core/chief_library.sh`. On WSL, time a single Tab (`TIMEFORMAT` around `__chief_complete`) and see which helper dominates.

Known expensive calls, only if a trace shows they run on that Tab:

- `__chief_complete_k8s_namespaces` runs `kubectl get ns` (or `oc`) with no timeout. An unreachable API makes Tab wait. Context names (`__chief_complete_k8s_contexts`) are local kubeconfig only.
- `__chief_complete_options` runs `declare -f` and awk over the command.
- Plugin and git helpers that walk the plugins repo or `/mnt` are slow on WSL's filesystem.

Make the slow path fast on WSL (timeout, cache, or skip a call that needs the network). Do not redesign completion.

## Done when

- `chief.config` returns on WSL (editor missing or closed is an error or a no-op, not a hang).
- `chief.config shared` does not print `cannot overwrite existing file`.
- Tab on a normal `chief.*` command returns without a multi-second stall. Say what you timed.
- Changelog entry in `release-notes/v3.3.2-dev.md`. Commit and push `dev`.
