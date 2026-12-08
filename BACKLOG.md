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
- [ ] **Finish the `chief.reload` / SSH polish** (the steps screen and smarter key loading shipped in
  v3.3.2-dev). Still open:
  - **Secrets step:** shorten to which file, when loaded, cipher, password source — not the long
    "auto-detected… Run chief.secrets load" line.
  - **Key-limit warning from how ssh is set up here,** not only the agent count (`CHIEF_SSH_KEYS_WARN_AT`):
    skip when `Host *` sets `IdentitiesOnly yes`; count agent keys plus default identity files; say the
    server sets the limit ("may", not "will"); let the user turn the warning off once hosts are pinned.
  - **Start-up screen:** optionally use the same step UI only for slow parts (ssh, secrets), keep the
    default start-up as short as it is now.
