---
layout: default
title: Chief
description: "Transform your terminal experience with organized bash functions, aliases, and a powerful plugin system."
permalink: /
---

# Chief

**Bash Plugin Manager & Terminal Enhancement Tool**

[![GitHub release](https://img.shields.io/badge/Download-Release%20v3.2.0-green.svg?style=social)](https://github.com/randyoyarzabal/chief/releases/latest) [![Documentation](https://img.shields.io/badge/Documentation-blue)](https://chief.randyo.dev)

Chief is a Bash library for your functions, aliases, and tools. One command sets it up on a single machine. A git repo keeps the settings, the start-up profile, and the opt-in features you turn on in sync on every other machine.

## One host

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"
```

For the development version (may be unstable), use `refs/heads/dev` instead of `refs/heads/main`.

**That's it.** Restart your terminal.

### Disconnected Installation

For environments without git connectivity:

```bash
# Download Chief, transfer to target system, then:
./tools/install.sh --local
```

## The same Chief on every host

This is the setup that travels. Plugins, Chief settings, and the start-up profile live in a git repo you already have. Turn an opt-in feature on once in the shared settings, such as the `kvm` or `ddc` contrib plugins, and every host that uses the repo has it. A line that belongs on one machine goes in `if chief.host_is my-laptop; then ...; fi`.

**This host has no Chief.** Leave `--repo-path` out when the files sit at the repo root.

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/dev/tools/install.sh)" -- \
  --repo git@github.com:yourusername/my-plugins.git \
  --repo-path bash/plugins
```

**This host already has Chief.** Same repo. This switches it onto the shared settings and profile.

```bash
chief.plugin repo git@github.com:yourusername/my-plugins.git --path bash/plugins
```

A plugins folder that is not already a clone of that repo is moved to `<dir>_backup_<timestamp>` first. Running it again with the same repo, path, and user reports **Already using …** and changes nothing.

**Once, if the repo has no shared files yet** (on a host that already uses it):

```bash
chief.shared-profile      # start-up code for every host; offers to commit and push
chief.config --shared     # Chief settings for every host; offers to commit and push
```

Open a new terminal. A team repo (its plugins folder has a `users/` folder) adds `--user <name>` to either command, the same name on every host. One person, one repo, skips `--user`. (`--repo` is new in v3.2.1; until that release, the install line uses the dev branch.)

| In the plugins folder | What it is |
|---|---|
| `*_chief-plugin.sh` | your plugins |
| `.chief_shared-config.sh` | Chief settings for every host |
| `.chief_shared-profile.sh` | start-up code, a shared `~/.bash_profile` |
| `.chief_shared-secrets` | encrypted secrets, when you want them (`chief.secrets_file-edit --shared`) |

A line that should differ on one machine goes in `if chief.host_is my-laptop; then ...; fi`. The rest is in [Shared repo](configuration.html#shared-repo-the-same-chief-everywhere).

## 30-Second Demo

```bash
# See what's available
chief.help

# See available user and core plugin tools
chief.help plugins

# Find any function, alias or environment variable
chief.whereis git_status

# Create a custom function
chief.plugin mytools
```

## Key Features

- **Same Chief on every host** - Shared settings and start-up profile, plus the opt-in features you enable, follow you from one git repo
- **Vault System** - Encrypt sensitive environment variables
- **Enterprise-Ready Tools** - Built-in OpenShift, SSL/TLS, SSH, AWS, Git, and Python utilities 
- **Git-Aware Prompts** - Beautiful, intelligent terminal prompts
- **Instant Discovery** - Find any function with `chief.whereis`
- **Zero Disruption** - Only affects Bash, won't interfere with existing setups
- **Plugin Architecture** - Organize tools into reusable, shareable plugins

## Available Plugins

Chief comes with **8 powerful plugins** providing **58+ functions** for your daily workflow:

### **Discovery & Help**

- `chief.help` - Interactive help system with plugin browsing
- `chief.whereis <function>` - Find any function across all plugins
- `chief.status` - Banner plus a health summary (functions, plugins, enabled/disabled, secrets loaded in this shell and how)
- `chief.plugin enable|disable|status` - Turn core, user and contrib plugins on or off
- `chief.plugin repo` - Adopt your shared repo on a host in one step (or `install.sh --repo` on a new one): same plugins, settings, start-up profile and secrets everywhere, whether it's just you across hosts or a whole team
- `chief.plugin update|root` - Update remote plugins, or open the plugins directory

### **Secrets Plugin** (5 functions)

- `chief.secrets_file-edit` - Edit encrypted secrets file (Ansible Vault or GPG)
- `chief.secrets_file-load` - Load encrypted environment variables into shell
- `chief.secrets_password-save` - Save a file's password in the macOS Keychain / Linux keyring (or an obfuscated file) so loading doesn't prompt
- `chief.secrets_password-status` / `chief.secrets_password-remove` - See where the password comes from; forget a saved one

### **Vault Plugin (HashiCorp)** (3 functions, off by default)

- `chief.vault_read-secret` - Read secret from HashiCorp Vault KV
- `chief.vault_write-secret` - Write secret to HashiCorp Vault KV
- `chief.vault_list-secrets` - List keys or paths in HashiCorp Vault KV

### **OpenShift/Kubernetes Plugin** (10 functions, off by default)

- `chief.oc_get-all-objects` - Comprehensive resource discovery with filtering
- `chief.oc_clean-olm` - OLM cleanup with selective targeting
- `chief.oc_clean-replicasets` - Clean up old replica sets with safety checks
- `chief.oc_show-stuck-resources` - Troubleshoot stuck resources with auto-fix
- `chief.oc_delete-stuck-ns` - Force delete terminating namespaces
- `chief.oc_approve-csrs` - Batch CSR approval with interactive mode
- `chief.oc_login` - Enhanced login with context management
- `chief.oc_vault-kubeadmin` - Display kubeadmin credentials from Vault
- `chief.oc_whoami` - Show current user, API server, and console information
- `chief.oc_status` - Status report across the clusters found in Vault

### **SSL/TLS Plugin** (5 functions)

- `chief.ssl_create-ca` - Create certificate authorities with minimal setup
- `chief.ssl_create-tls-cert` - Generate TLS certificates signed by your CA
- `chief.ssl_renew-tls-cert` - Renew existing certificates with smart parameter extraction
- `chief.ssl_view-cert` - Analyze certificates with multiple display options
- `chief.ssl_get-cert` - Download certificates from remote servers

### **SSH Plugin**

- `chief.ssh_load-keys` - Load your keys into ssh-agent (auto-load at start-up is opt-in)
- `chief.ssh_status` - Agent keys; with 3 or more loaded, lists hosts that don't pin a key
- `chief.ssh_host-key` - Pin one key to a host so many loaded keys don't cause "Too many authentication failures"
- `chief.ssh_create-keypair` - Generate SSH key pairs with best practices
- `chief.ssh_get-publickey` - Extract and display public keys
- `chief.ssh_rm-host` - Clean known_hosts entries safely

### **System Utilities Plugin** (17 functions)

- `chief.etc_create-bootusb` - Create bootable USB drives safely
- `chief.etc_folder-sync` - Professional rsync-based directory synchronization  
- `chief.etc_copy-dotfiles` - Copy configuration files with backup support
- `chief.etc_shared-term-create` / `-connect` - Create and join shared tmux sessions
- `chief.etc_chmod-f` / `-d` - Enhanced file permission management
- `chief.etc_mount-share` - Network share mounting utilities
- File comparison, IP validation, system prompts, and more...

### **Git Plugin** (17 functions)

- `chief.git_init` - Initially commit current directory to a repository
- `chief.git_clone` - Enhanced git cloning with safety checks
- `chief.git_commit` - Streamlined pull, commit, and push (warns on large files)
- `chief.git_reset-soft` / `-hard` - Safe reset operations with dry-run support
- `chief.git_branch` - Advanced branch management
- `chief.git_config-user` - Quick user configuration setup
- Complete workflow support: tagging, amending, credential caching, URL management

### **Python Plugin** (4 functions)

- `chief.python_create-ve` - Virtual environment creation and setup
- `chief.python_start-ve` - Activate virtual environments
- `chief.python_stop-ve` - Deactivate environments
- `chief.python_ve-dep` - Install dependencies from requirements.txt

### **AWS Plugin** (2 functions, off by default)

- `chief.aws_set-role` - Switch between AWS IAM roles
- `chief.aws_export-creds` - Export AWS credentials to environment

The AWS, OpenShift and Vault plugins need extra tools or accounts, so new installs start with them off. Turn one on with `chief.plugin enable core.aws` (or `core.openshift`, `core.vault`). Optional **contrib** plugins (such as `cg`, `ddc`, and `kvm`) ship with Chief and are also off until you run `chief.plugin enable contrib.<name>`.

## Safety First: Dry-Run Examples

Preview potentially destructive operations safely:

```bash
# SAFE: Preview what a USB creation would do (before potentially erasing a drive)
chief.etc_create-bootusb -n ubuntu.iso 2

# SAFE: See what files git reset --hard would affect
chief.git_reset-hard -n

# SAFE: Preview file permission changes
chief.etc_chmod-f -n 644 ~/scripts/

# SAFE: Preview OpenShift resource cleanup
chief.oc_clean-olm -n
```

## Safe for Everyone

- **Zsh and Oh My Zsh**: Chief loads only in Bash, so that setup stays as it is
- **Oh My Bash, Starship, or your own prompt**: Chief leaves the prompt alone. Opt in to Chief's with `chief.config-set PROMPT true`, or keep the one you have
- **Easy removal**: `chief.uninstall` removes Chief and leaves the rest of your shell setup
- **Dry-run**: Destructive commands take `--dry-run` or `-n`, so you can preview them first
- **Opt-in extras**: AWS, OpenShift, Vault, and contrib plugins stay off until you enable them. SSH keys stay unloaded until you turn that on

## Complete Documentation

Ready to dive deeper? Explore our comprehensive guides:

**[Getting Started](getting-started.html)** - Installation, setup, and first steps

**[User Guide](user-guide.html)** - Core features, commands, and daily workflows  

**[Plugin Development](plugin-development.html)** - Create and share your own plugins

**[Configuration](configuration.html)** - Advanced setup and team collaboration

**[Reference](reference.html)** - Complete command reference and troubleshooting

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

## Contributing

Contributions welcome! See our [reference documentation](reference.html#contributing) for guidelines.

## Acknowledgments

Chief is designed, written, and maintained by [Randy E. Oyarzabal](https://github.com/randyoyarzabal).

**AI-assisted development.** Portions of this project were developed and maintained with the help of AI coding assistants, specifically [Cursor](https://cursor.com) and [Claude](https://claude.com) (Anthropic), for tasks such as refactoring, test authoring, bug-fixing, and documentation. All AI-generated changes are reviewed, tested, and approved by the maintainer before release. Where an AI tool contributed to a commit, it is credited with a `Co-authored-by` trailer.

## License

GNU General Public License v3.0 - see [LICENSE](https://github.com/randyoyarzabal/chief/blob/main/LICENSE) file for details.