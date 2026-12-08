# Chief backlog

Planned work for Chief, not yet scheduled. Open items are `- [ ]`; when one ships, log it in
`release-notes/vX.Y.Z-dev.md` and remove it here.

- [ ] **Finish the core `k8s` plugin** (rename from `openshift` / `chief.oc_*` → `chief.k8s_*` shipped
  in v3.3.2-dev, with `chief.oc_*` wrappers that warn once; portable `chief.k8s_ctx` / `use` /
  `current` / `ns` / `pods` / `k` also shipped). Still open:
  - Make remaining OpenShift-oriented commands work with `kubectl` against any cluster; drop or
    isolate OpenShift-only flows; prefer `kubectl` when both are present.
  - **Leave no related GitHub issue open.** Search open issues (`openshift`, `oc_`, `kubectl`, `k8s`,
    `kubernetes`) and settle each: build it, or close it with the reason and a link to the release.
    - #58 "Add Openshift functions": debug pod, stale-resource check → `k8s`; agent-based install is
      OpenShift-only or close it.
    - #141: comment that the `chief.oc_*` → `chief.k8s_*` rename landed (wrappers warn once per shell).
- [ ] **Finish the `chief.reload` / SSH polish** (the steps screen and smarter key loading shipped in
  v3.3.2-dev). Still open:
  - **Secrets step:** shorten to which file, when loaded, cipher, password source — not the long
    "auto-detected… Run chief.secrets load" line.
  - **Key-limit warning from how ssh is set up here,** not only the agent count (`CHIEF_SSH_KEYS_WARN_AT`):
    skip when `Host *` sets `IdentitiesOnly yes`; count agent keys plus default identity files; say the
    server sets the limit ("may", not "will"); let the user turn the warning off once hosts are pinned.
  - **Start-up screen:** optionally use the same step UI only for slow parts (ssh, secrets), keep the
    default start-up as short as it is now.
