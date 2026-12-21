# Chief backlog

Planned work for Chief, not yet scheduled. Open items are `- [ ]`; when one ships, log it in
`release-notes/vX.Y.Z-dev.md` and remove it here.

- [ ] Idea: record plugin load failures (which plugin, and the error) where other tools can read them, e.g. a
  `chief.status` field or a small file. Today a failed load is only printed in the shell that hit it, so bb's Chief
  page on the BUSY Bar can only run `bash -n` on plugin files. Noted 2026-12-11.
- [ ] Dependency updates in CI, Dependabot-style (Dependabot itself where it fits). A scheduled workflow that finds
  what Chief bundles, pins or assumes, and opens a PR (or an issue, where a person has to look) when upstream moves:
  - **GitHub Actions** in `.github/workflows/` (`actions/checkout@v4`, `upload-artifact@v4`, the pinned
    `cache-apt-pkgs-action` SHA): Dependabot's `github-actions` ecosystem covers these.
  - **git's prompt and completion scripts** copied into `libs/extras/git/` (`git-prompt.sh`,
    `git-completion.bash`, from git/git `contrib/completion`, per its README): compare with upstream, PR the new copy.
  - **ble.sh**: Chief installs the nightly, so nothing is pinned. Check that the download URL, the `--install`
    layout and the options Chief uses (`prompt_rps1`, `ble-face auto_complete`, the `auto_complete` keymap and
    widgets, `blehook/eval-after-load complete`) still exist in the latest release; open an issue if one is gone.
  - **Starship and Oh My Bash**: not bundled, but `chief.git_legend` reads Starship's git settings and Oh My
    Bash's theme files. Check their newest release still uses those names, and the docs links still resolve.
  - **Anything else**: list every outside URL, version or tool Chief downloads or links (install script, contrib
    plugins such as m1ddc, mxswitch, winddcutil, glow) and decide per item: PR, issue, or nothing.
  Noted 2026-12-14.
