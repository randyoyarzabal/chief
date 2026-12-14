# Chief backlog

Planned work for Chief, not yet scheduled. Open items are `- [ ]`; when one ships, log it in
`release-notes/vX.Y.Z-dev.md` and remove it here.

- [ ] Idea: record plugin load failures (which plugin, and the error) where other tools can read them, e.g. a
  `chief.status` field or a small file. Today a failed load is only printed in the shell that hit it, so bb's Chief
  page on the BUSY Bar can only run `bash -n` on plugin files. Noted 2026-12-11.
