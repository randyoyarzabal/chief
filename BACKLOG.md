# Chief backlog

Planned work for Chief, not yet scheduled. Open items are `- [ ]`; when one ships, log it in
`release-notes/vX.Y.Z-dev.md` and remove it here.

- [ ] **Turn the core `openshift` plugin into a generic Kubernetes plugin (`k8s`).** Make every command
  work with `kubectl` against any cluster (fix what's OpenShift-only, add what's missing), keep an
  OpenShift-specific command only if it ports to plain Kubernetes, and remove the rest. Plan the rename:
  commands `chief.oc_*` to the k8s prefix, `CHIEF_CFG_PLUGINS_DISABLED_CORE` entries, docs, release
  notes, and a deprecation window for the old names.
  - **Leave no related GitHub issue open.** Before this ships, search the open issues (`openshift`,
    `oc_`, `kubectl`, `k8s`, `kubernetes`) and settle each one: build it, or close it with the reason
    and a link to the release. Open today:
    - #58 "Add Openshift functions": a debug pod with network tools, a check for stale resources on
      delete, and agent-based install. The first two port to plain Kubernetes and belong in `k8s`.
      Agent-based install is OpenShift-only: build it as an OpenShift-only command or close it.
    - #141 covers how to rename a command. The `chief.oc_*` rename and its deprecation window should
      follow what that issue settles (or settle it). Comment there when the rename lands.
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
- [ ] **Streamline the `chief.reload` (and start-up) screen, SSH key loading included.** Today a
  reload prints a framed list (`│ ...`), and SSH key loading then breaks out of the frame with three
  lines of its own (the keys directory, "Loading key:" with the full path, then the same names again).
  Other lines read as notes for maintainers, not status. Aim for one short line per part, as steps, in the
  order the work happens, for example:

  ```
  Chief (cf) — reloading…
    ✓ library   reloaded
    ✓ core      etc, git, python, secrets, ssh, ssl · off: aws, openshift, vault
    ✓ contrib   ddc, kvm
    ✓ user      <your plugins>
    ✓ secrets   shared file, loaded at start-up 00:25 (gpg, keychain)
    ⠋ ssh       adding keys…            (spinner while running; becomes ✓ 1 key added · 3 in the agent)
  Chief — ready (0.8s).
  ```

  - **Use Chief's step progress UI** (`__chief_steps_begin` / `_start` / `_done` / `_skip` / `_fail` /
    `_note` / `_end`, the same as `chief.release` and `ddc.setup`) instead of the hand-built `│` frame.
    That gives a spinner on the running step, ✓ / ↷ / ✗ per part, and plain output when stdout isn't a
    terminal, `NO_COLOR` is set, or `CHIEF_STEPS_PLAIN=1`. Things to solve:
    - Reloading re-sources `chief_library.sh`, which resets the `__CHIEF_STEPS_*` state at top level.
      Begin the steps after the library is reloaded, or keep the state across the re-source.
    - `ssh-add` (a key with a passphrase, see below) and the secrets password (gpg, keychain) may
      prompt. Don't run those through `__chief_steps_exec`, which captures output: end the spinner
      line before a prompt can appear, then resume.
    - Start-up must stay fast and quiet. Only use the spinner where a step can take noticeable time
      (ssh keys, secrets, a git plugin pull), and keep the default screen as short as the mock-up.

  - **Header:** fold "aliased as cf." into the title line; don't spend a line on it.
  - **Order:** "library reloaded." comes after the plugin lists today, though the library loads
    first. Print each part when it finishes, in load order.
  - **Labels:** line up `library`, `core`, `contrib`, `dev`, `user`, `secrets`, `ssh` as a column after the step mark.
  - **Secrets line:** "The core secrets plugin found a shared secrets file under your plugins tree:
    loaded at start-up (CHIEF_CFG_SECRETS_LOAD) at ... · silent (--quiet)" becomes the facts only:
    which file (shared or host), when it was loaded, the cipher, where the password comes from. Say
    whether this reload loaded it again or kept the start-up copy. Setting names and flags go in
    `chief.secrets_* --help`, not here.
  - **SSH as a step:** one `ssh` line ("N added, M already loaded, K in the agent"). With
    `--verbose` (or `chief.ssh_load-keys` run by hand), one line per key saying what happened: added,
    already in the agent, needs a passphrase, or failed. Show paths with `~`, and name each key once.
  - **Problems stand out:** a warning (key limit, a plugin that failed to load, a legacy key name) is
    one yellow `__chief_steps_note` line under its step, with the command that fixes it; a failed
    step is ✗ with its hint. Everything else stays plain.
  - **Keys with a passphrase.** Not every key is passwordless, and today the loader just runs
    `ssh-add` on each one: an encrypted key prompts in the middle of the screen. In verbose mode a
    failed key is tried a second time to show the error, which prompts again. "Already loaded" only
    means "this run", not "already in the agent". Instead, before adding, sort each key:
    - **Already in the agent:** ↷, no prompt. Compare fingerprints (`ssh-keygen -lf` on the key's
      `.pub`, or on the key itself when it has no passphrase) with `ssh-add -l`.
    - **No passphrase** (`ssh-keygen -y -P "" -f <key>` succeeds without prompting): add it under the
      spinner.
    - **Passphrase in the macOS keychain:** `ssh-add --apple-load-keychain` adds those without a
      prompt. Try it first; `--apple-use-keychain` stores the passphrase the first time one is typed.
    - **Passphrase needed, terminal attached:** stop the spinner, let `ssh-add` ask once (naming the
      key), then resume. A wrong passphrase is ✗ with "run `chief.ssh_load-keys` to try again". It
      doesn't loop, and it's not run a second time.
    - **Passphrase needed, no terminal** (start-up in a non-interactive or piped shell, or
      `SSH_ASKPASS` not set): never prompt. Mark it ↷ "needs a passphrase: run `chief.ssh_load-keys`".
    - The summary counts them apart: "2 added · 1 already loaded · 1 needs a passphrase".
  - **Legacy key names:** say when a key uses the old `.private` name and how to rename it to `.key`.
    The key-limit hint's "Your keys:" line lists only `*.key`, so a `.private` key is loaded but never
    named there.
  - **Key-limit warning from how ssh is set up here,** not only from the agent's key count
    (`CHIEF_SSH_KEYS_WARN_AT=3`). The limit is the server's `MaxAuthTries` (OpenSSH default 6). The
    client can't see that value, so it offers every agent key, plus the default `IdentityFile`s, until
    one works or the server disconnects. The warning should:
    - Skip the warning when `Host *` sets `IdentitiesOnly yes`, and name only the hosts that don't
      pin a key (the check `chief.ssh_status` already does).
    - Count what ssh would offer (agent keys plus the default identity files that exist), not just
      `ssh-add -l`.
    - Say plainly that the server sets the limit and that 6 is only the default: "may", not "will".
    - Let the user turn it off once they've pinned their hosts, instead of only once per machine.
  - Keep `CHIEF_CFG_VERBOSE` / `--verbose` as the way to see more; the default screen stays short.
