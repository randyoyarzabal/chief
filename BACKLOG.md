# Chief backlog

Planned work for Chief, not yet scheduled. Open items are `- [ ]`; when one ships, log it in
`release-notes/vX.Y.Z-dev.md` and remove it here.

- [ ] **Help text without hard line breaks** (cosmetic). Many `-?`/`--help` descriptions are wrapped at
  about 80 columns in the source (for example `chief.plugin link`), so they don't reflow to the
  terminal's width. Rejoin prose lines across Chief; keep the breaks that are formatting (usage lines,
  option and example columns, lists).
- [ ] **Turn the core `openshift` plugin into a generic Kubernetes plugin (`k8s`).** Make every command
  work with `kubectl` against any cluster (fix what's OpenShift-only, add what's missing), keep an
  OpenShift-specific command only if it ports to plain Kubernetes, and remove the rest. Plan the rename:
  commands `chief.oc_*` to the k8s prefix, `CHIEF_CFG_PLUGINS_DISABLED_CORE` entries, docs, release
  notes, and a deprecation window for the old names.
