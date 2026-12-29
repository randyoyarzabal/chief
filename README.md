# Chief (Development Version)

**Bash Plugin Manager & Terminal Enhancement Tool**


> ⚠️ **Warning**: This is the development branch. Features may be unstable. For stable releases, use the [main branch](https://github.com/randyoyarzabal/chief/tree/main).




[![GitHub release](https://badgen.net/static/Download%20Release/v3.4.0/blue)](https://github.com/randyoyarzabal/chief/releases/latest) [![Dev Branch](https://badgen.net/static/Dev%20Branch/v3.4.1-dev/orange)](https://github.com/randyoyarzabal/chief/tree/dev) [![Main Branch](https://badgen.net/static/Stable/v3.4.0/green)](https://github.com/randyoyarzabal/chief) [![Documentation](https://badgen.net/static/Documentation/chief.randyo.dev/blue)](https://chief.randyo.dev) [![CI](https://badgen.net/github/checks/randyoyarzabal/chief/main/test?label=CI&cache=300)](https://github.com/randyoyarzabal/chief/actions/workflows/test.yml?query=branch%3Amain)

Chief is a Bash library for your functions, aliases, and tools. One command sets it up on a single machine. A git repo keeps the settings, the start-up profile, and the opt-in features you turn on in sync on every other machine.

![Chief in 30 seconds: start-up with the banner and shared secrets loaded; the secrets file is encrypted on disk, decrypted in the shell, edited and pushed to the shared repo; a plugin's commands under its own namespace; chief.git_commit pushing the plugins repo](docs/assets/chief-demo-hero.gif)

**More demos:** install, banner, prompt styles, updates, plugins, help, secrets, the shared profile and settings, each a short animated demo on the [Chief home page](https://chief.randyo.dev/).

## One host

```bash
# Install stable version
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"
```

**For development version**, use:

```bash
# Install development version (may be unstable)  
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/dev/tools/install.sh)"
```

**That's it.** Restart your terminal.

**Switching an existing install** between stable and development is just a checkout; Chief follows the branch it's on (`auto`, the default) and the banner's `tracking:` line shows it:

```bash
git -C ~/.chief switch dev    # or: main
chief.reload                  # load the switched files into this shell
chief.update                  # optional: pull the latest of that branch
```

If you forget to reload, the banner (start-up, `chief.help`, `chief.status`) points it out.

### Disconnected Installation

For environments without git connectivity:

```bash
# Download Chief, transfer to target system, then:
./tools/install.sh --local
```

## The same Chief on every host

This is the setup that travels. Best practice is a dedicated Chief plugins repo: plugins, shared settings, and the start-up profile, and nothing else. `--path` and `--repo-path` are optional. The default is the repo root, so that repo does not pass them. Pass the flag only when Chief's files are a subfolder of a repo that also holds other things. Turn an opt-in feature on once in the shared settings, such as the `kvm` or `ddc` contrib plugins, and every host that uses the repo has it. A line that belongs on one machine goes in `if chief.host_is my-laptop; then ...; fi`.

**A host that has no Chief.**

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)" -- \
  --repo git@github.com:yourusername/my-plugins.git
```

**A host that already has Chief.** Same repo. This switches it onto the shared settings and profile.

```bash
chief.plugin repo git@github.com:yourusername/my-plugins.git
```

**Subfolder.** Only when the repo is not dedicated to Chief and the files live in a folder such as `bash/plugins`:

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)" -- \
  --repo git@github.com:yourusername/dotfiles.git \
  --repo-path bash/plugins

chief.plugin repo git@github.com:yourusername/dotfiles.git --path bash/plugins
```

A plugins folder that is not already a clone of that repo is moved to `<dir>_backup_<timestamp>` first. Running it again with the same repo, path, and user reports **Already using …** and changes nothing.

**Once, if the repo has no shared files yet** (on a host that already uses it):

```bash
chief.config profile    # start-up code for every host
chief.config shared     # Chief settings for every host
```

Open a new terminal. A team repo (its plugins folder has a `users/` folder) adds `--user <name>` to either command, the same name on every host. One person, one repo, skips `--user`. `--repo` on a host with no Chief, and `chief.plugin repo` on a host that already has it, is how you adopt a shared repo.

| In the plugins folder | What it is |
|---|---|
| `*_chief-plugin.sh` | your plugins |
| `.chief_shared-config.sh` | Chief settings for every host |
| `.chief_shared-profile.sh` | start-up code, a shared `~/.bash_profile` |
| `.chief_shared-secrets` | encrypted secrets, when you want them (`chief.secrets edit --shared`) |

A line that should differ on one machine goes in `if chief.host_is my-laptop; then ...; fi`. The rest is in [Shared repo](https://chief.randyo.dev/configuration.html#shared-repo-the-same-chief-everywhere).

## 30-Second Demo

```bash
# See what's available
chief.help

# See available user and core plugin tools
chief.help plugins

# Find any function, alias or variable
chief.whereis chief.git_commit

# Create a custom function
chief.plugin mytools
```

## Key Features

- **Same Chief on every host** - Shared settings and start-up profile, plus the opt-in features you enable, follow you from one git repo
- **Tab completion everywhere** - Every Chief command completes its subcommands and `--options`, setting names and their values, plugin names, git branches and tags, SSH hosts and keys, and Kubernetes contexts and namespaces. Anywhere else, Tab completes file paths as usual. Your own plugin commands get the same with one line ([below](#tab-completion))
- **Vault System** - Encrypt sensitive environment variables
- **Enterprise-Ready Tools** - Built-in Kubernetes/OpenShift, SSL/TLS, SSH, AWS, Git, and Python utilities 
- **Git-Aware Prompts** - Branch and status in the prompt, in two styles that need no special font: chief and legacy ([see them](https://chief.randyo.dev/configuration.html#prompt-styles))
- **Instant Discovery** - Find any function with `chief.whereis`
- **Zero Disruption** - Only affects Bash, won't interfere with existing setups
- **Plugin Architecture** - Organize tools into reusable, shareable plugins

## Tab completion

Turn it on once (Bash 4+):

```bash
chief.config set completion true
```

Then Tab completes what each command takes: `chief.config set <Tab>` lists the settings and `chief.config set prompt_style <Tab>` their values, `chief.plugin <Tab>` its subcommands, `chief.git_delete-branch <Tab>` your branches, `chief.k8s_use <Tab>` your contexts. Typing `-` first lists a command's options, read from its own help, so they never drift from it. Where Chief has nothing to offer, Tab completes file paths as usual. It works with your alias too (`cf.*`), and survives `chief.reload`.

**In your own plugins**, one line after the function does the same:

```bash
function mytools.vm() { ... }
chief.complete mytools.vm start stop status
```

Its `--options` complete from its help on `-`, and words already on the line aren't offered again. A plugin made with `chief.plugin <name>` has this already. See [Tab completion for your commands](https://chief.randyo.dev/plugin-development#tab-completion-for-your-commands).

## A plugin in its own repo

`chief.plugin link <dir-or-file>` loads a plugin that is not in the plugins checkout. Pass a `<name>/` package folder, or a bare `<name>_chief-plugin.sh` file, the same flat file the plugins directory still loads. The path is stored in `CHIEF_CFG_PLUGINS_EXTRA_PATHS` on this host only, so a shared config cannot point every machine at a checkout it does not have. `chief.plugin unlink <name>` removes it. `chief.plugin status` shows whether a user plugin came from the plugins directory or an extra path.

```bash
chief.plugin link ~/code/weather
chief.plugin link ~/code/team_chief-plugin.sh
```

A symlink in the plugins directory is not loaded (since v3.4.1-dev). Chief warns once per shell, and `chief.plugin status` marks it "not loaded (symlink; use chief.plugin link)". Run `chief.plugin link` on the package folder or the bare `<name>_chief-plugin.sh` file, then remove the symlink. A link whose target is missing is skipped, with no error.

## Available Plugins

Chief comes with **8 powerful plugins** providing **58+ functions** for your daily workflow:

### Discovery & Help

- `chief.help` - Interactive help system with plugin browsing
- `chief.whereis <function>` - Find any function across all plugins
- `chief.plugin repo|update|root` - Adopt a shared plugins repo, update it, and open its directory
- `chief.plugin enable|disable [core.|contrib.]<name>` - Enable or disable core, contrib or user plugins; `chief.plugin status` shows state

### Secrets Plugin (5 functions)

- `chief.secrets edit` - Edit encrypted secrets file (Ansible Vault or GPG)
- `chief.secrets load` - Load encrypted environment variables into shell
- `chief.secrets save` - Save a file's password in the macOS Keychain / Linux keyring (or an obfuscated file) so loading doesn't prompt
- `chief.secrets status` / `chief.secrets forget` - See where the password comes from; forget a saved one

### Vault Plugin (HashiCorp) (3 functions) — opt-in

Off by default; enable with `chief.plugin enable core.vault`.

- `chief.vault_read-secret` - Read secret from HashiCorp Vault KV
- `chief.vault_write-secret` - Write secret to HashiCorp Vault KV
- `chief.vault_list-secrets` - List keys or paths in HashiCorp Vault KV

### Kubernetes/OpenShift Plugin (17 functions) — opt-in

Off by default; enable with `chief.plugin enable core.k8s`. Commands use `kubectl` against any Kubernetes cluster (kind, minikube, k3d, a lab cluster, EKS, OpenShift), or `oc` when `kubectl` is not installed. The ones marked *OpenShift only* need `oc` and stop with one error on other clusters. The old `chief.oc_*` names still work and print a one-time rename note.

- `chief.k8s_ctx` / `chief.k8s_use` / `chief.k8s_current` - List, switch, and show kubeconfig contexts (local clusters tagged)
- `chief.k8s_ns` / `chief.k8s_pods` / `chief.k8s_k` - Namespace on the context, list pods, run kubectl
- `chief.k8s_whoami` - Current user, API server, context (and console on OpenShift)
- `chief.k8s_status --current` - Health of the current cluster: nodes, pods not running, recent warnings (plus cluster operators on OpenShift)
- `chief.k8s_debug-pod` - Throwaway pod with network tools and a shell; `--node` debugs a node (`kubectl debug node/…`, node files at `/host`)
- `chief.k8s_get-all-objects` - Every object in a namespace, across all listable resource types
- `chief.k8s_show-stuck-resources` - What keeps a namespace or resource from deleting (`--before-delete`, read-only), and cleanup with `--fix`
- `chief.k8s_delete-stuck-ns` - Force delete a namespace stuck in Terminating
- `chief.k8s_clean-replicasets` - Clean up zero-replica ReplicaSets with safety checks
- `chief.k8s_approve-csrs` - Approve pending CSRs, interactively or in batch
- `chief.k8s_login` - *OpenShift only:* `oc login` with credentials from Vault
- `chief.k8s_vault-kubeadmin` - *OpenShift only:* kubeadmin credentials from Vault
- `chief.k8s_clean-olm` - *OpenShift only:* OLM cleanup with selective targeting
- `chief.k8s_status` - *OpenShift only:* status report across the clusters found in Vault

### SSL/TLS Plugin (5 functions)

- `chief.ssl_create-ca` - Create certificate authorities with minimal setup
- `chief.ssl_create-tls-cert` - Generate TLS certificates signed by your CA
- `chief.ssl_renew-tls-cert` - Renew existing certificates with smart parameter extraction
- `chief.ssl_view-cert` - Analyze certificates with multiple display options
- `chief.ssl_get-cert` - Download certificates from remote servers

### SSH Plugin (3 functions)

- `chief.ssh_create-keypair` - Generate SSH key pairs with best practices
- `chief.ssh_get-publickey` - Extract and display public keys
- `chief.ssh_rm-host` - Clean known_hosts entries safely
- `chief.ssh_terminfo` - Copy your terminal type to a host that doesn't know it

Core SSH helpers (always available):

- `chief.ssh_load-keys` - Load your keys into ssh-agent
- `chief.ssh_status` - Show agent keys; with 3 or more keys loaded, lists hosts that don't pin a key
- `chief.ssh_host-key <host> <key>` - Pin one key to a host in `~/.ssh/config` (`IdentityFile` + `IdentitiesOnly yes`), so many loaded keys don't trigger "Too many authentication failures"

### System Utilities Plugin (17 functions)

- `chief.etc_create-bootusb` - Create bootable USB drives safely
- `chief.etc_folder-sync` - Professional rsync-based directory synchronization  
- `chief.etc_copy-dotfiles` - Copy configuration files with backup support
- `chief.etc_shared-term-create` / `-connect` - Create and join shared tmux sessions
- `chief.etc_chmod-f` / `-d` - Enhanced file permission management
- `chief.etc_mount-share` - Network share mounting utilities
- File comparison, IP validation, system prompts, and more...

### Git Plugin (17 functions)

- `chief.git_init` - Initially commit current directory to a repository
- `chief.git_clone` - Enhanced git cloning with safety checks
- `chief.git_commit` - Streamlined pull, commit, and push workflow (large-file warning; pull failures warn and continue)
- `chief.git_reset-soft` / `-hard` - Safe reset operations with dry-run support
- `chief.git_branch` - Advanced branch management
- `chief.git_config-user` - Quick user configuration setup
- Complete workflow support: tagging, amending, credential caching, URL management

### Chainguard helpers `cg` (not shipped)

Chief does not ship `cg`. Copy the `cg` package into your plugins repo. On a host that uses it, put the helper-file path in `~/.config/cg/helper-path`. `cg.help` lists the commands.

### Monitor inputs `ddc` (contrib, off by default)

Enable with `chief.plugin enable contrib.ddc`. You number each external monitor. The numbers stay on that machine.

- `ddc.setup` - Install the host tool, then number the monitors. `ddc.setup --reset` warns, then deletes the saved numbers only after yes
- `ddc.status` - Current input, brightness, contrast, and color
- `ddc.input` - List, read, or switch one monitor
- `ddc.sync` - Copy one monitor's brightness and color onto another
- `ddc.help` - Commands, the tool each host uses, and which hosts are not supported

You need an external monitor with DDC/CI on. The built-in display is ignored. `ddc.setup` installs the tool for this host, detects those monitors, and asks you to number them. Apple Silicon gets m1ddc, which needs git and clang (`xcode-select --install`). WSL, a Linux shell on Windows, downloads winddcutil with curl. A monitor that does not answer is shown as no reply. Native Linux is not available yet. Fully tested on macOS with a Dell P2725QE and a Dell S2725QC.

### Desk switch `kvm` (contrib, off by default)

Enable with `chief.plugin enable contrib.kvm`. Setup asks you to name each computer, which monitor inputs change, and whether an Easy-Switch mouse, keyboard, both, or neither should move. Enable `contrib.ddc` and run `ddc.setup` first when monitors change. `ddc.setup` installs the monitor tool for that host.

Answering mouse, keyboard, or both makes `kvm.setup` install [mxswitch](https://github.com/marcocosta97/mxswitch) (marcocosta97, MIT). A Mac needs git and clang (`xcode-select --install`); setup then opens Input Monitoring. Linux needs git. Windows and WSL need PowerShell. Setup copies the script shipped with Chief into the Windows user profile and refreshes it the next time you run `kvm.setup`. That script pairs a receiver's short and long reports. You do not name the receiver. Answering none installs nothing. Fully tested on macOS and from WSL with a Logitech MX Keys S Combo for Mac (wireless keyboard and mouse), a Dell P2725QE, and a Dell S2725QC. Native Linux has not been tested.

- `kvm.setup` - Ask for computers, inputs, and devices, then install mxswitch if a device moves. When a computer names a Windows layout, a Mac is also asked for the PC SSH login, port, and private key. Run it again to rename a computer: Enter keeps the name, a new name keeps its channel and inputs, and `-` removes it. `kvm.setup --reset` warns, then deletes the saved computers only after yes
- `kvm.status` - Show the saved map. It does not switch anything
- `kvm.switch <name>` - Monitors first, then the devices you chose. `kvm.<name>` does the same thing. `kvm.switch -?` lists the computers saved on this machine
- `kvm.layout` - On Windows and WSL, list the displays Windows is using, or apply `pc` / `pc_pm` from `~/.config/kvm/layout.conf`. `kvm.pc` and `kvm.pc_pm` apply those layouts after the monitor inputs, locally on the PC and over SSH from a Mac
- `kvm.help` - Commands, the mxswitch credit, and the limits of a switch

### Python Plugin (4 functions)

- `chief.python_create-ve` - Virtual environment creation and setup
- `chief.python_start-ve` - Activate virtual environments
- `chief.python_stop-ve` - Deactivate environments
- `chief.python_ve-dep` - Install dependencies from requirements.txt

### AWS Plugin (2 functions) — opt-in

Off by default; enable with `chief.plugin enable core.aws`.

- `chief.aws_set-role` - Switch between AWS IAM roles
- `chief.aws_export-creds` - Export AWS credentials to environment

## Safe for Everyone

- **Zsh and Oh My Zsh**: Chief loads only in Bash, so that setup stays as it is
- **Any prompt manager, or your own prompt**: Chief leaves the prompt alone. Opt in to Chief's with `chief.config set PROMPT true`, or keep the one you have
- **Easy removal**: `chief.uninstall` removes Chief and leaves the rest of your shell setup
- **Dry-run**: Destructive commands take `--dry-run` or `-n`, so you can preview them first
- **Opt-in extras**: AWS, Kubernetes/OpenShift, Vault, and contrib plugins stay off until you enable them. SSH keys stay unloaded until you turn that on

## Bug Reports & Support

Found a bug or need help? We're here to help! Please create an issue on GitHub:

**[Report an Issue](https://github.com/randyoyarzabal/chief/issues)**

When reporting issues, please include:

- **OS version**: Run `uname -a` to get your system details
- **Chief version**: Run `chief.help` to see the current version
- **Steps to reproduce**: Clear, step-by-step instructions
- **Error messages**: Copy the exact error output
- **Expected vs actual behavior**: What you expected vs what happened

This helps us quickly identify and fix issues!

## Coming

[Chief-BB](https://github.com/randyoyarzabal/chief-bb) is an upcoming app for the [BUSY Bar](https://busy.app). It shows, on the bar, what Chief's `bb` commands know: the current task, the next meeting, the session, and pages from Chief plugins. It is in development and not released. The `bb` plugin it needs is not published yet either.

## Learn More

**[Complete Documentation](https://chief.randyo.dev)** - Installation, tutorials, examples, and advanced features

**[Quick Start Guide](https://chief.randyo.dev/getting-started)** - Get productive in 5 minutes

**[Plugin Development](https://chief.randyo.dev/plugin-development)** - Create and share your own plugins (in short at the prompt: `chief.help plugin-dev`)

**[AGENTS.md](AGENTS.md)** - Conventions for agents and contributors: user, contrib, core, and dev plugins. Attach this file when the workspace is not the Chief repo.

## Contributing

Contributions welcome! See our [documentation](https://chief.randyo.dev/reference#contributing) for guidelines.

People writing a plugin follow [Conventions](docs/conventions.md). An agent changing Chief, a plugin, or `.chief_shared-config.sh` should read [AGENTS.md](AGENTS.md) first.

## Acknowledgments

Chief is designed, written, and maintained by [Randy E. Oyarzabal](https://github.com/randyoyarzabal).

**AI-assisted development.** Portions of this project were developed and maintained with the help of AI coding assistants, specifically [Cursor](https://cursor.com) and [Claude](https://claude.com) (Anthropic). AI assistance was used for tasks such as refactoring, test authoring, bug-fixing, and documentation. All AI-generated changes are reviewed, tested, and approved by the maintainer before release, and the maintainer remains responsible for the code. Where an AI tool contributed to a commit, it is credited with a `Co-authored-by` trailer in the commit message.

## License

GNU General Public License v3.0 - see [LICENSE](LICENSE) file for details.
