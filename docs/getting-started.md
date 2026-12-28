---
layout: default
title: Getting Started
description: "Installation, setup, and first steps with Chief"
---

[← Back to Home](https://chief.randyo.dev/)

# Getting Started with Chief

*Complete guide to installing, configuring, and taking your first steps with Chief.*

## Table of Contents

- [Installation](#installation)
- [Requirements](#requirements)
- [Quick Start Tutorial](#quick-start-tutorial)
- [Next Steps](#next-steps)
- [Upgrading Chief](#upgrading-chief)
- [Uninstalling Chief](#uninstalling-chief)
- [Installation Troubleshooting](#installation-troubleshooting)

---

## Installation

### One host

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"
```

**That's it.** Restart your terminal.

### The same Chief on every host

This is the setup that travels. Best practice is a dedicated Chief plugins repo: your plugins, `.chief_shared-config.sh` (settings on every host), `.chief_shared-profile.sh` (start-up code on every host), and `.chief_shared-secrets` (the shared secrets file). Nothing else. `--path` and `--repo-path` are optional. The default is the repo root, so that repo does not pass them. Pass the flag only when Chief's files are a subfolder of a repo that also holds other things. Turn an opt-in feature on once in the shared settings, such as the `kvm` or `ddc` contrib plugins, and every host that uses the repo has it. A line that belongs on one machine goes in `if chief.host_is my-laptop; then ...; fi`.

**A host that has no Chief.** Leave `--repo-path` out when the files sit at the repo root. `--repo` is new in v3.2.1; until that release, the install line uses the dev branch.

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/dev/tools/install.sh)" -- \
  --repo git@github.com:yourusername/my-plugins.git
```

**A host that already has Chief.** Same repo. This switches it onto the shared settings and profile.

```bash
chief.plugin repo git@github.com:yourusername/my-plugins.git
```

**Subfolder.** Only when the repo is not dedicated to Chief and the files live in a folder such as `bash/plugins`:

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/dev/tools/install.sh)" -- \
  --repo git@github.com:yourusername/dotfiles.git \
  --repo-path bash/plugins

chief.plugin repo git@github.com:yourusername/dotfiles.git --path bash/plugins
```

**Once, if the repo has no shared files yet** (on a host that already uses it):

```bash
chief.config profile    # start-up code for every host
chief.config shared     # Chief settings for every host
```

| Option | Meaning |
|--------|---------|
| `--repo URL` | Your git repo |
| `--repo-path DIR` | Optional. Default is the repo root. Pass it only when Chief's files are a subfolder of a repo that also holds other things |
| `--user NAME` | Your Chief identity, the same on every host even when your login differs. For a team repo (its plugins folder has a `users/` folder). A repo only you use skips this |
| `--repo-branch B` / `--repo-dir DIR` | Branch to use / where to clone it (default `~/chief_plugins`) |

A save offers to commit and push. Closing the editor with no changes asks nothing. Restart the terminal and the other hosts pick up the shared settings and the profile. Running `chief.plugin repo` again with the same repo and user changes nothing. `chief.update` and `chief.plugin update` offer to pull. They do not update silently.

A team repo adds `--user <name>` to either command, the same name on every host. `--repo` on a host with no Chief, and `chief.plugin repo` on a host that already has it, is how you adopt a shared repo. More in [Shared repo](configuration.html#shared-repo-the-same-chief-everywhere).

### Alternative Installation Methods

```bash
# Install to custom directory (same as --path "$HOME/my-chief")
CHIEF_PATH="$HOME/my-chief" bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"

# Use a custom config file (same as --config "$HOME/my-chief-config.sh")
CHIEF_CONFIG="$HOME/my-chief-config.sh" bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"

# Install from specific branch, for testing (same as --branch dev)
CHIEF_INSTALL_GIT_BRANCH="dev" bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"
```

These variables set the defaults; `--path`, `--config` and `--branch` override them. The uninstaller reads `CHIEF_PATH` and `CHIEF_CONFIG` the same way, so a custom install is removed from a Chief terminal (where both are set) without passing `--path`.

### Disconnected Installation

For environments without git connectivity, you can install Chief from local files:

```bash
# 1. Download Chief manually (on a connected machine)
git clone https://github.com/randyoyarzabal/chief.git
cd chief

# 2. Transfer the entire directory to your disconnected system

# 3. Install from local files
./tools/install.sh --local

# 4. Optional: Install to custom location
./tools/install.sh --local --path /opt/chief
```

**Benefits of disconnected installation:**

- ✓ **No internet required** during installation
- ✓ **Complete transparency** - all files visible before installation
- ✓ **Security compliant** - suitable for restricted environments
- ✓ **Manual update control** - updates require explicit file replacement

> **Note:** The `--branch` option is ignored with `--local` installations since files come from the local directory, not Git.

### What Gets Installed

- **Chief Library** (`~/.chief/`) - Core functionality and plugins
- **Configuration File** (`~/.chief_config.sh`) - Your personal settings
- **Bash Integration** - Automatic loading in `~/.bash_profile` (login shells) and `~/.bashrc` (when you type `bash`, from zsh for example)

---

## Requirements

### System Requirements

- **Bash 4.0+** - Chief requires modern bash features (associative arrays, etc.)
- **Git** - Required for installation and plugin management
- **Unix-like OS** - Linux, macOS, WSL, or Cygwin

### Optional Dependencies

- **Ansible Core 2.9+** or **GPG** - Required only for Secrets plugin encrypted file backend (`chief.secrets_file-*`). HashiCorp Vault plugin (`chief.vault_*`) requires the `vault` CLI.
  - `ansible-vault` command must be in PATH
  - Used for encrypting/decrypting secrets in Chief configurations
  - If not installed, vault functions will show helpful error messages

- **kubectl** (or the **OpenShift CLI, oc**) - Required only for the k8s plugin (`chief.k8s_*`)
  - Commands use `kubectl` against any Kubernetes cluster, or `oc` when `kubectl` is not installed
  - `oc` is needed only for the OpenShift-only commands (`chief.k8s_login`, `chief.k8s_vault-kubeadmin`, `chief.k8s_clean-olm`, and the Vault report in `chief.k8s_status`)
  - If neither is installed, the commands print one error and return 1

### Version Compatibility

| Component | Minimum Version | Recommended | Notes |
|-----------|----------------|-------------|-------|
| Bash | 4.0 | 5.0+ | Associative arrays, process substitution |
| Git | 2.0 | Latest | Clone, fetch, submodules |
| Ansible Core | 2.9 | Latest | Optional - vault functions only |
| kubectl | 1.20 | Latest | Optional - k8s plugin only (`chief.k8s_debug-pod --node` needs 1.20+) |
| OpenShift CLI (oc) | 4.0 | Latest | Optional - OpenShift-only k8s commands |

### macOS: install a newer Bash

macOS ships **Bash 3.2** (`/bin/bash`), which is too old for Chief. Symptoms are errors such as
`declare: -A: invalid option` and `declare: -g: invalid option` when your terminal starts, and some
plugins not working. Chief now prints a warning with these steps at start-up when it detects Bash older than 4.0.

Once Homebrew's Bash is installed, Chief uses it: when you type `bash` and get the old one, Chief switches to the new one as it starts. Scripts and `bash -c` commands are never switched. To stay on the old Bash, run `chief.config set -y BASH_WARN=false`.

```bash
# 0. No Homebrew yet ("brew: command not found")? Install it first: https://brew.sh

# 1. Install a current Bash (Apple Silicon: /opt/homebrew/bin/bash, Intel: /usr/local/bin/bash)
brew install bash

# 2. Keep zsh, and type "bash" in a new terminal when you want Chief. That's enough.
#    Or make your terminal use the new Bash. Either set the terminal app's command / shell to:
/opt/homebrew/bin/bash -l

#    ...or add this to the TOP of ~/.bash_profile so any terminal switches over automatically:
if [[ $- == *i* ]] && (( BASH_VERSINFO[0] < 4 )) && [[ -x /opt/homebrew/bin/bash ]]; then
  exec /opt/homebrew/bin/bash -l
fi

# 3. Open a new terminal and confirm
bash --version        # should report 4.x or 5.x
echo $BASH_VERSION
```

Changing your login shell with `chsh -s /opt/homebrew/bin/bash` also works, but requires adding that path to `/etc/shells` first.
To silence the start-up warning: `chief.config set -y BASH_WARN=false`.

**Non-interactive shells** (scripts, editors and AI coding tools that run `/bin/bash -c ...`) can't switch Bash: re-running a newer Bash would drop the command they were asked to run. So when Chief is loaded by Bash older than 4.0 in a non-interactive shell, it loads only its core library, quietly: no warning, banner, plugins or SSH keys, and no `declare` errors. Scripts that need Chief's plugins should start with `#!/usr/bin/env bash` and have Homebrew's Bash first in `PATH` (`brew shellenv` does this).

### Check Your Environment

```bash
# Check bash version
bash --version

# Check if git is available
git --version

# Check ansible (optional)
ansible-vault --version 2>/dev/null || echo "Ansible not installed (optional)"

# Check kubectl / OpenShift CLI (optional, k8s plugin)
kubectl version --client 2>/dev/null || echo "kubectl not installed (optional)"
oc version --client 2>/dev/null || echo "OpenShift CLI not installed (optional, OpenShift-only commands)"
```

---

## Safety First

### Safe for Everyone

- **Zsh and Oh My Zsh** - Chief loads only in Bash, so that setup stays as it is
- **Any prompt manager, or your own prompt** - Chief leaves the prompt alone. Opt in to Chief's with `chief.config set PROMPT true`, or keep the one you have
- **Easy removal** - `chief.uninstall` removes Chief and leaves the rest of your shell setup
- **Dry-run** - Destructive commands take `--dry-run` or `-n`, so you can preview them first
- **Opt-in extras** - AWS, Kubernetes/OpenShift, Vault, and contrib plugins stay off until you enable them. SSH keys stay unloaded until you turn that on

### Compatibility Notes

> **Other shells:** Chief loads from Bash. Zsh, Oh My Zsh, Fish, and your login shell stay as they are. Chief starts when that session is Bash: type `bash` in zsh and it loads. To have new terminals open in Bash instead, say yes when the installer asks, or run it with `--default-shell`. It's optional; go back with `chsh -s /bin/zsh`.

> **Your prompt:** Chief leaves it alone: it works with any prompt manager, or a prompt of your own. Chief's own prompt is off until you opt in: `chief.config set PROMPT true`.

---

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

---

## Quick Start Tutorial

### 1. Verify Installation

After restarting your terminal:

```bash
# Check Chief is loaded
chief.help

# See your current configuration
grep "^CHIEF_CFG_" "$CHIEF_CONFIG"
```

### 2. Explore Basic Commands

```bash
# Get help for any command
chief.help search

# Find where functions are defined
chief.whereis chief.git_commit

# List all available plugins
chief.plugin -?
```

### 3. Create Your First Plugin

```bash
# Create a custom plugin
chief.plugin mytools

# This opens your plugin file in your default editor
# Add some custom functions, save, and exit
```

Example plugin content:
```bash
#!/usr/bin/env bash
# My custom tools

# Quick directory navigation
alias ll='ls -la'
alias ..='cd ..'

# Custom function
my_status() {
    echo "System: $(uname -s)"
    echo "User: $(whoami)"
    echo "Directory: $(pwd)"
}
```

### 4. Test Your Plugin

```bash
# After saving your plugin, reload Chief
chief.reload

# Your new function is now available
my_status

# Find where it's defined
chief.whereis my_status
```

### 5. Enable Git Prompts (Optional)

```bash
# Enable beautiful git-aware prompts
chief.config set PROMPT true

# Reload to see changes
chief.reload
```

---

## Next Steps

### Essential Configuration

```bash
# Set up your preferred editor (for plugin editing)
chief.config set default_editor_path "code --wait"  # VS Code
# or
chief.config set default_editor_path "vim"   # Vim

# Configure multiline prompts (recommended)
chief.config set MULTILINE_PROMPT true

# Show full paths in prompt
chief.config set SHORT_PATH false
```

### Learn More

- **[User Guide](user-guide.html)** - Core features and commands
- **[Plugin Development](plugin-development.html)** - Create advanced plugins
- **[Configuration](configuration.html)** - Advanced setup and team sharing

---

## Upgrading Chief

### Automatic Update (Recommended)

```bash
# Update Chief with automatic config reconciliation
chief.config update                   # Updates config with new options
chief.config update --dry-run         # Preview changes before applying
```

### Manual Reinstall

```bash
# Reinstall over existing installation
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"
```

### Branch Tracking

By default (`auto`), Chief updates from whatever branch its own checkout is on, so switching between stable and development is just a checkout. The banner's `tracking:` line shows which branch, marked `auto`.

```bash
# Switch to development features (⚠ may be unstable), load them, then update
git -C ~/.chief switch dev
chief.reload
chief.update

# Back to stable releases
git -C ~/.chief switch main
chief.reload
chief.update
```

Switching the checkout changes the files, not what's loaded in a running shell, so run `chief.reload` (or open a new terminal). If Chief's files changed since your shell loaded them (a branch switch, a `git pull`, an update from another terminal), the banner says so: *"~/.chief is now v3.2.0, but this shell loaded v3.2.1-dev. Run: chief.reload"*.

To pin a branch instead, so `chief.update` offers to move the checkout back to it if it ever differs:

```bash
chief.config set update_branch main   # or dev, or any branch
chief.config set update_branch auto   # back to following the checkout
```

**What `chief.config update` does:**

- ✓ **Adds new features** - Automatically adds new configuration options
- ✓ **Handles renames** - Seamlessly migrates renamed variables
- ✓ **Preserves customizations** - Keeps your values for settings the template still has
- ✓ **Drops retired settings** - A `CHIEF_CFG_` name the template no longer has is left out
- ✓ **Creates backup** - Makes timestamped backup before changes
- ✓ **Validates syntax** - Ensures new config is valid before applying

---

## Uninstalling Chief

### Quick Uninstall

```bash
# Method 1: Using Chief command (easiest if Chief is working)
chief.uninstall

# Method 2: One-liner (works from anywhere)
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/uninstall.sh)"
```

### What Happens During Uninstall

- ✓ **Installation directory** (`~/.chief`) is completely removed
- ✓ **Configuration file** is backed up as `~/.chief_config.sh.backup` then removed
- ✓ **Shell configuration** (`~/.bash_profile` and `~/.bashrc`) is cleaned up automatically
- ✓ **Environment variables** are removed from shell
- ✓ **Custom plugins directory** remains untouched (if different from `~/.chief`)

> **Safe Uninstall**: Your personal plugins, shell customizations outside Chief, and other configurations remain completely untouched.

---

## 🛟 Installation Troubleshooting

### Common Issues

**Problem:** Command not found after installation
```bash
# Solution: Source your bash profile manually
source ~/.bash_profile

# Or restart your terminal
```

**Problem:** Your terminal opens zsh (the macOS default), and Chief isn't there after you type `bash`
```bash
# "bash" typed in zsh reads ~/.bashrc, not ~/.bash_profile. Chief v3.4.0 and older only set up
# ~/.bash_profile. Start Bash as a login shell:
bash -l

# Or run the current installer again: it adds a line to ~/.bashrc, and then "bash" is enough
```

**Problem:** Permission denied during installation
```bash
# Solution: Ensure you have write access to home directory
ls -la ~ | grep chief

# If needed, fix permissions
chmod 755 ~/.chief
```

**Problem:** Git clone fails
```bash
# Solution: Check internet connection and Git configuration
git config --global user.name "Your Name"
git config --global user.email "your@email.com"
```

### Getting Help

- Check our [User Guide troubleshooting section](user-guide.html#troubleshooting)
- [Open an issue](https://github.com/randyoyarzabal/chief/issues) on GitHub
- Run `chief.help` for built-in help system

---

[← Back to Home](https://chief.randyo.dev/)
