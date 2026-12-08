# Chief backlog

Planned work for Chief, not yet scheduled. Open items are `- [ ]`; when one ships, log it in
`release-notes/vX.Y.Z-dev.md` and remove it here.

- [ ] **Turn the core `openshift` plugin into a generic Kubernetes plugin (`k8s`).** Make every command
  work with `kubectl` against any cluster (fix what's OpenShift-only, add what's missing), keep an
  OpenShift-specific command only if it ports to plain Kubernetes, and remove the rest. Plan the rename:
  commands `chief.oc_*` to the k8s prefix, `CHIEF_CFG_PLUGINS_DISABLED_CORE` entries, docs, release
  notes, and a deprecation window for the old names.
- [ ] **Complete values, not just words and options.** Today Tab completes subcommands, plugin names,
  settings and `--options`; free-form values fall back to file names. Add:
  - **Versions** for `chief.release publish --next` / `prepare --next`: the next patch, minor and
    major after the current version (e.g. `v3.3.2 v3.4.0 v4.0.0`).
  - **SSH hosts** for `chief.ssh_host-key <host> <key>` (from `~/.ssh/config` `Host` entries and
    `known_hosts`), and its key argument from the keys `chief.ssh_load-keys` would load.
  - **Git branches and tags** for the `chief.git_*` commands that take one: `chief.git_delete-branch`,
    `chief.git_rename-branch` (branches), `chief.git_delete-tag` (tags); and remotes where a command
    takes a remote.
  Keep it fast (no network calls on Tab) and quiet outside a git checkout.
