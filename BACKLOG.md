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
- [ ] **Clearer SSH key loading output, and a key-limit warning that reads `~/.ssh/config`.** Today
  `chief.ssh_load-keys` prints the keys directory, a "Loading key:" line with each full path, then the
  same names again in a summary. Instead:
  - One line per key with what happened: added, already in the agent, needs a passphrase, or failed.
    Show paths with `~`, and name each key once.
  - A one-line summary: "N added, M already loaded, K in the agent".
  - Say when a key uses the legacy `.private` name and how to rename it to `.key`. The key-limit
    hint's "Your keys:" line lists only `*.key`, so a `.private` key is loaded but never named there.
  - Base the "Too many authentication failures" warning on how ssh is set up here, not only on the
    agent's key count (`CHIEF_SSH_KEYS_WARN_AT=3`). The limit is the server's `MaxAuthTries`
    (OpenSSH default 6). The client can't see that value, so it offers every agent key, plus the
    default `IdentityFile`s, until one works or the server disconnects. The warning should:
    - Skip the warning when `Host *` sets `IdentitiesOnly yes`, and name only the hosts that don't
      pin a key (the check `chief.ssh_status` already does).
    - Count what ssh would offer (agent keys plus the default identity files that exist), not just
      `ssh-add -l`.
    - Say plainly that the server sets the limit and that 6 is only the default: "may", not "will".
    - Let the user turn it off once they've pinned their hosts, instead of only once per machine.
