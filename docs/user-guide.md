---
layout: default
title: User Guide
description: "Complete guide to using Chief's core features and commands"
---

[← Back to Home](https://chief.randyo.dev/)

# User Guide

Complete guide to using Chief's core features, commands, and workflows.
{: .fs-6 .fw-300 }

## Table of contents

{: .no_toc .text-delta }

1. TOC
{:toc}

---

## Help System

Chief provides a comprehensive, multi-layered help system to help you discover and use commands effectively.

### `chief.help` - Comprehensive Help

The main help system with categorized, searchable documentation:

```bash
chief.help                    # Full help with banner and categories  
chief.help commands           # Core Chief commands reference
chief.help plugins            # Plugin management and available commands
chief.help config             # Configuration options and current settings
chief.help --compact          # Quick command reference
chief.help --search <term>    # Search for commands containing term
```

**Features:**

- **Dynamic content** - Shows your actual loaded plugins and current settings
- **Categorized help** - Organized by commands, plugins, configuration
- **Search functionality** - Find commands by keyword
- **Status information** - Current Chief status, plugin count, configuration
- **Quick reference mode** - Compact view for experienced users

### `chief.hints` - Quick Tips

Compact workflow tips and essential command reference:

```bash
chief.hints                   # Quick tips and workflow hints
chief.hints --banner          # Show tips with Chief banner
```

**Perfect for:**

- Daily workflow reminders
- Essential command quick reference  
- New user onboarding
- Plugin status at-a-glance

### Command-Specific Help

Every Chief command has detailed help documentation:

```bash
chief.config -?               # Help for any command
chief.plugin -?               # Detailed usage and examples
chief.whereis -?              # Function-specific documentation
```

### Discovery Methods

Multiple ways to explore available commands:

| Method | Purpose | Example |
|--------|---------|---------|
| `chief.[tab][tab]` | Bash completion | See all available commands |
| `chief.help --search git` | Search commands | Find git-related functions |
| `chief.help plugins` | Plugin commands | See what plugins provide |
| `chief.whereis <name>` | Find definitions | Locate where functions are defined |

---

## Core Features

### Plugin Management

```bash
# Create your first plugin
chief.plugin mytools

# List all plugins
chief.plugin -?

# Enable or disable plugins (core = built-in, user = your plugins)
chief.plugin disable core.ssl     # Disable core SSL plugin
chief.plugin enable core.ssl      # Re-enable it
chief.plugin disable team        # Disable user plugin "team"
chief.plugin status              # Show enabled/disabled state

# Find where a function is defined
chief.whereis chief.git_commit

# Reload all plugins after changes
chief.reload

# Show banner and stats (function count, core/user plugins, enabled/disabled, secrets loaded in this shell)
chief.status
```

### Configuration Management

```bash
# Every setting: the value in effect and where it comes from
chief.config list

# Set configuration options
chief.config set PROMPT true
chief.config set default_editor_path "code --wait"
chief.config set completion true      # Tab completion (Bash 4+)

# Customize prompt hostname (environment variable)
export CHIEF_HOST="my-server"  # Override hostname in prompt

# Interactive configuration editor
chief.config

# Update configuration with new features
chief.config update
```

### Discovery and Navigation

```bash
# Find any function, alias, or variable
chief.whereis chief.git_commit

# Edit your bash profile with auto-reload
chief.bash_profile

# Edit your bashrc with auto-reload  
chief.bashrc

# Quick command exploration
chief.[tab][tab]
```

---

## Common Use Cases

### 1. Organize Your Functions

**Before:** Functions scattered across multiple files

```bash
# Hard to find, no organization
function deploy() { ... }
function backup() { ... }
function cleanup() { ... }
```

**After:** Clean plugin-based organization

```bash
# ~/chief_plugins/devops_chief-plugin.sh
function devops.deploy() { ... }
function devops.backup() { ... }
function devops.cleanup() { ... }
```

### 2. Enhanced Development Workflow

```bash
# Create project-specific environments
chief.plugin myproject

# Auto-reload configurations when files change
chief.bash_profile  # Edit and auto-reloads

# Find any function or command instantly
chief.whereis deploy  # Shows all deploy functions across plugins
```

### 3. Team Collaboration

```bash
# Set up remote plugin sync
chief.config
# Set CHIEF_CFG_PLUGINS_TYPE="remote"
# Set CHIEF_CFG_PLUGINS_GIT_REPO="git@github.com:youruser/bash-plugins.git"

# Now your plugins sync across all your machines!
```

---

## What You Get Out of the Box

### Plugin Management

```bash
# Create your first plugin
chief.plugin mytools

# List all plugins
chief.plugin -?

# Find where a function is defined
chief.whereis chief.git_commit
```

### Configuration Editor

```bash
# Interactive configuration (opens in your editor)
chief.config

# Quick config changes
chief.config set PROMPT true
chief.config set MULTILINE_PROMPT true
```

### Enhanced Terminal

```bash
# Git-aware prompts (when enabled)
# Shows: [user@host][~/project][main *] ❯
# Styles: chief.config set prompt_style chief|legacy
# Two lines: chief.config set multiline_prompt true
# Right side (status, time taken, clock): chief.config set prompt_right true

# SSH key auto-loading (opt-in: chief.config set ssh_load_keys true)
# Loads *.key files from ~/.ssh (or CHIEF_CFG_SSH_KEYS_PATH) at start-up

# Better colors and formatting
# Consistent color scheme across tools
```

![The chief and legacy prompt styles](assets/chief-prompt-styles.png)

### Built-in Tools

```bash
# Git utilities (git_chief-plugin.sh)
chief.git_init <repo_url>     # First commit of the current directory to a new repo
chief.git_commit              # Pull, commit, push (warns on large files; -f skips)
chief.git_reset-hard -n       # Preview a hard reset (dry run)

# Secrets. No arguments: the only secrets file, and Chief does not ask.
# When that file is .chief_shared-secrets in the plugins repo, it is on every host.
# Edit asks only when more than one file exists. Load loads every file that exists.
# --shared, --personal, --local, and a path are only for a different file.
chief.secrets edit
chief.secrets load
chief.secrets edit --rekey # Change its password (both backends), without editing
chief.config set secrets_load true  # Load them in every new terminal (no ~/.bash_profile line)
chief.secrets save     # Save its password (Keychain / keyring / obfuscated file); no more prompts
chief.secrets edit --shared    # name the shared file when more than one exists (also --personal, --local)

# Shared repo (solo or team): same plugins, settings, profile and secrets on every host
chief.plugin repo <url> [--user <name>]                 # dedicated repo (files at the root)
chief.plugin repo <url> --path bash/plugins            # only if Chief is a subfolder
chief.config profile                 # start-up code for every host
chief.config profile --personal      # your start-up code, on every host
chief.config shared                  # Chief settings for every host
chief.config shared --personal       # your settings, on every host
chief.host_is my-laptop 'deploy@*'  # in shared files: this host, or this login on any host
chief.secrets status   # Where the password will come from

# Vault plugin (HashiCorp Vault; off by default): read/write/list KV secrets
chief.vault_read-secret         # Read secret from HashiCorp Vault KV
chief.vault_write-secret        # Write secret to HashiCorp Vault KV
chief.vault_list-secrets        # List keys or paths in Vault KV

# SSH utilities
chief.ssh_load-keys           # Load your keys into ssh-agent
chief.ssh_status              # Agent keys; with 3+ keys, hosts that don't pin a key
chief.ssh_host-key <host> <key>  # Pin one key to a host in ~/.ssh/config
chief.ssh_create-keypair      # Generate an SSH key pair
chief.ssh_get-publickey       # Show a key's public key
chief.ssh_rm-host             # Remove a host from known_hosts
chief.ssh_terminfo            # Copy your terminal type to a host that doesn't know it

# SSL/TLS utilities (ssl_chief-plugin.sh)
chief.ssl_create-ca           # Create Certificate Authority
chief.ssl_create-tls-cert     # Create TLS certificates
chief.ssl_renew-tls-cert      # Renew a TLS certificate
chief.ssl_view-cert           # View/analyze certificates
chief.ssl_get-cert            # Download certificates from servers

# System utilities (etc_chief-plugin.sh)
chief.etc_chmod-f             # Recursive file permission changes
chief.etc_chmod-d             # Recursive directory permission changes
chief.etc_create-bootusb      # Create bootable USB drives
chief.etc_copy-dotfiles       # Copy hidden files between directories
chief.etc_create-cipher       # Generate random cipher keys
chief.etc_mount-share         # Mount SMB/CIFS network shares
chief.etc_shared-term-create  # Start a shared tmux session
chief.etc_shared-term-connect # Join a shared tmux session
chief.etc_spinner             # Progress spinner for long operations
chief.etc_ask-yes-or-no       # Interactive yes/no prompts

# Kubernetes / OpenShift utilities (k8s_chief-plugin.sh; off by default; was openshift)
# kubectl on any cluster (oc if kubectl is missing); chief.oc_* names still work
chief.k8s_use                 # Switch kubeconfig context (and namespace)
chief.k8s_whoami              # User, API server, context (console on OpenShift)
chief.k8s_status --current    # Health of the current cluster
chief.k8s_debug-pod           # Shell in a throwaway network-tools pod (--node for a node)
chief.k8s_approve-csrs        # Approve Certificate Signing Requests
chief.k8s_show-stuck-resources # Show stuck resources; --before-delete is a read-only check; --fix cleans up
chief.k8s_delete-stuck-ns     # Force delete stuck namespaces
chief.k8s_login               # OpenShift only: login with Vault integration
chief.k8s_status              # OpenShift only: status report across clusters found in Vault
```

---

## Advanced Plugin Features

### SSL/TLS Certificate Management

Chief includes comprehensive SSL/TLS certificate management tools for creating, analyzing, and downloading certificates.

#### Create Certificate Authority

```bash
# Create a basic CA with defaults
chief.ssl_create-ca

# Create a named CA with custom organization
chief.ssl_create-ca mycompany -o "ACME Corp" -d 7300

# Create CA with full customization
chief.ssl_create-ca production \
  -c US -s CA -l "San Francisco" \
  -o "Production CA" -e admin@company.com \
  -d 3650 -k 4096
```

#### Create TLS Certificates

```bash
# Create basic server certificate
chief.ssl_create-tls-cert webserver

# Create certificate with Subject Alternative Names
chief.ssl_create-tls-cert api --san "api.example.com,api.test.com"

# Create certificate with IP addresses
chief.ssl_create-tls-cert server --ip "192.168.1.10,10.0.0.5"

# Create wildcard certificate
chief.ssl_create-tls-cert web --san "*.example.com" -d 730 -k 4096
```

#### Certificate Analysis and Download

```bash
# View certificate details
chief.ssl_view-cert cert.pem
chief.ssl_view-cert -s cert.pem          # Subject only
chief.ssl_view-cert -d cert.pem          # Dates only

# Download certificates from servers
chief.ssl_get-cert google.com
chief.ssl_get-cert mail.example.com 993  # IMAPS
chief.ssl_get-cert -c example.com        # Full certificate chain
```

### System Administration Tools

The ETC plugin provides essential system administration utilities for common tasks.

#### File and Directory Management

```bash
# Recursively change file permissions
chief.etc_chmod-f 644                    # All files to 644
chief.etc_chmod-f 755 /path/to/scripts   # Executable scripts
chief.etc_chmod-f -v 644                 # Verbose output
chief.etc_chmod-f -n 644                 # Dry run preview

# Recursively change directory permissions
chief.etc_chmod-d 755                    # Standard directory permissions
chief.etc_chmod-d 750 /secure/path       # Restricted access
```

#### Dotfiles Management

```bash
# Copy hidden files between directories
chief.etc_copy-dotfiles ~/backup ~/
chief.etc_copy-dotfiles -v /etc/skel ~/newuser  # Verbose
chief.etc_copy-dotfiles -b -f ~/old ~/current   # Force with backup
```

#### Bootable Media Creation

```bash
# Create bootable USB drive (macOS/Linux)
chief.etc_create-bootusb ubuntu.iso 2          # disk2 on macOS
chief.etc_create-bootusb -n ubuntu.iso 2       # Dry-run: SAFE preview
chief.etc_create-bootusb -k installer.iso 3    # Keep temp files
```

**⚠ Safety First**: Always use `-n` flag first to preview what will happen before creating bootable media, as this operation completely erases the target drive.

#### Network and Collaboration Tools

```bash
# Mount SMB/CIFS network shares
chief.etc_mount-share //server/shared /mnt/shared john

# Create shared terminal sessions
chief.etc_shared-term-create dev-session
chief.etc_shared-term-connect dev-session

# Schedule commands to run later
chief.etc_at-run "now + 10 minutes" "echo 'Reminder!'"
chief.etc_at-run "2:30pm" "backup_script.sh"
```

### Kubernetes and OpenShift Management

The k8s plugin works on any Kubernetes cluster with `kubectl` (or `oc` when `kubectl` is not installed). Logging in through Vault is OpenShift only.

#### Cluster Authentication (OpenShift only)

```bash
# Login with Vault-stored credentials
chief.k8s_login hub                # User credentials from Vault
chief.k8s_login hub -kc            # Kubeconfig from Vault
chief.k8s_login hub -ka            # Kubeadmin password from Vault
chief.k8s_login hub -i             # Skip TLS verification
```

#### Network Debugging

```bash
chief.k8s_debug-pod                       # Shell in a netshoot pod; deleted on exit
chief.k8s_debug-pod -n my-app             # Same, in my-app (test its network policies)
chief.k8s_debug-pod --node worker-1       # On worker-1's network; node files at /host
chief.k8s_debug-pod --image cgr.dev/chainguard/curl:latest-dev
```

#### Certificate and Resource Management

```bash
# Approve pending Certificate Signing Requests
chief.k8s_approve-csrs             # Interactive approval
chief.k8s_approve-csrs -l          # List pending CSRs
chief.k8s_approve-csrs -a          # Approve all pending
chief.k8s_approve-csrs -f "node-"  # Filter by pattern

# Diagnose stuck resources
chief.k8s_show-stuck-resources my-namespace
chief.k8s_show-stuck-resources my-namespace --before-delete   # What would block a delete (read-only)
chief.k8s_show-stuck-resources production --dry-run
chief.k8s_show-stuck-resources dev-environment --fix

# Force delete stuck namespaces
chief.k8s_delete-stuck-ns stuck-namespace --dry-run
chief.k8s_delete-stuck-ns broken-ns
```

#### Vault Integration Configuration

For seamless OpenShift authentication, configure Vault secrets:

```bash
# Set up environment variables
export VAULT_ADDR="https://vault.company.com"
export VAULT_TOKEN="your-vault-token"
export CHIEF_VAULT_OC_PATH="secrets/openshift"

# Store cluster credentials in Vault
vault kv put secrets/openshift/hub \
  api="https://api.hub.cluster.com:6443" \
  kubeconfig="$(cat ~/.kube/config)" \
  kubeadmin="password123"
```

---

## Command Reference

### Core Commands

```bash
# Get comprehensive help system
chief.help                    # Full help with categories
chief.help commands           # Core commands only
chief.help plugins            # Plugin management  
chief.help config             # Configuration options
chief.help --compact          # Quick reference
chief.help --search git       # Search for git commands

# Quick tips and workflow hints
chief.hints                   # Compact tips
chief.hints --banner          # Tips with banner

# Explore all commands
chief.[tab][tab]

# Get help for any command
chief.update -?

# Find where any function/alias is defined
chief.whereis chief.git_commit

# Edit and auto-reload your bashrc
chief.bashrc

# Edit and auto-reload your bash_profile
chief.bash_profile

# Create/edit plugins instantly
chief.plugin mytools

# Set a shorter alias for Chief commands
# In chief.config: CHIEF_CFG_ALIAS="cf"
# Now use: cf.config, cf.plugin, etc.
```

### Configuration Commands

```bash
# View current configuration
grep "^CHIEF_CFG_" "$CHIEF_CONFIG"

# Set configuration values
chief.config set PROMPT true
chief.config set default_editor_path "vim"

# Interactive configuration editor
chief.config

# Update config with new features (after upgrade)
chief.config update
chief.config update --dry-run

# Reload Chief after changes
chief.reload
```

### Plugin Commands

```bash
# Create/edit plugins
chief.plugin mytools          # Create or edit 'mytools' plugin
chief.plugin list             # List all available plugins

# Enable/disable plugins (config is updated; use chief.reload to apply)
chief.plugin disable core.ssl # Disable built-in SSL plugin
chief.plugin enable core.ssl  # Re-enable built-in SSL plugin
chief.plugin disable team     # Disable user plugin "team"
chief.plugin status           # Show which plugins are enabled vs disabled

# Plugin discovery
chief.whereis chief.git_commit # Find where a function is defined
chief.help plugins            # Show plugin-provided commands

# Plugin management
chief.plugin update           # Update remote plugins (if configured)
chief.plugin root             # Navigate to plugins directory
```

#### `chief.plugin link`

`chief.plugin link <dir-or-file>` loads a `<name>/` package, or a bare `<name>_chief-plugin.sh` file, that is not in the plugins directory. `chief.plugin unlink <name>` removes it from this host. The files stay where they are.

```bash
chief.plugin link ~/code/weather
chief.plugin link ~/code/team_chief-plugin.sh
```

A symlink in the plugins directory is not loaded (since v3.3.1). Chief warns once per shell, and `chief.plugin status` marks it "not loaded (symlink; use chief.plugin link)". Run `chief.plugin link` on the package folder or the bare `<name>_chief-plugin.sh` file, then remove the symlink. A link whose target is missing is skipped, with no error. `chief.plugin <name> <path-to-script>` no longer creates a symlink.

---

## Examples & Tutorials

### Example 1: DevOps Plugin

```bash
# Create a DevOps plugin
chief.plugin devops

# Add functions like:
function devops.docker_cleanup() {
    docker system prune -f
    docker volume prune -f
}

function devops.k8s_pods() {
    kubectl get pods --all-namespaces
}
```

### Example 2: Project Plugin

```bash
# Create project-specific plugin
chief.plugin myapp

function myapp.deploy() {
    cd ~/projects/myapp
    ./deploy.sh production
}

function myapp.logs() {
    tail -f ~/projects/myapp/logs/app.log
}
```

### Example 3: Git Workflow Plugin

```bash
# Create git workflow plugin
chief.plugin gitflow

function gitflow.feature_start() {
    local feature_name="$1"
    git checkout develop
    git pull origin develop
    git checkout -b "feature/${feature_name}"
}

function gitflow.feature_finish() {
    local current_branch=$(git branch --show-current)
    git checkout develop
    git merge "${current_branch}"
    git branch -d "${current_branch}"
}
```

### Git Safety: Dry-Run Operations

Chief's Git functions include dry-run capabilities for potentially destructive operations:

```bash
# SAFE: Preview what git reset --hard would affect
chief.git_reset-hard -n

# Example output shows:
# Modified files that would be reset:
#   - src/config.js
#   - README.md
# Staged files that would be reset:
#   - package.json
# ⚠ WARNING: This would permanently discard the above changes!

# Only run without -n after reviewing the changes
chief.git_reset-hard
```

**Best Practice**: Always run Git operations with `-n` first to understand what will be affected.
---

## Shell Compatibility

Chief is designed specifically for **Bash** and won't interfere with other shells:

### Bash Integration

- **Isolated to Bash only** - No impact on Zsh, Fish, or other shell environments
- Full compatibility with existing `.bash_profile` files
- Git-aware prompts using `__git_ps1` (when enabled)
- Tab completion for Chief's commands, off until you turn it on: `chief.config set completion true` (Bash 4+; see [Tab completion](configuration.md#tab-completion))
- **Any prompt manager, or your own prompt** - Chief leaves the prompt alone until you opt in with `chief.config set PROMPT true`

### Shell Isolation

- **Chief only loads in Bash sessions** - Your default shell remains unchanged
- **Zsh users safe** - Oh My Zsh, custom prompts, and plugins remain untouched
- **Per-shell activation** - Switch to bash when you want Chief features
- **Clean separation** - No cross-shell pollution or conflicts

### Features

- Function introspection uses Bash methods
- Prompt systems use shell-native features
- Colors and escaping adjust automatically
- Cross-shell execution prevention works everywhere

---

## Troubleshooting

### Common Issues

#### Q: Chief commands not found after installation

```bash
# Solution: Restart terminal or source config file
source ~/.bash_profile
```

#### Q: "Bad substitution", "Syntax error", or "declare: -A: invalid option" messages

```bash
# Check bash version - Chief requires Bash 4.0+
bash --version

# If using older bash (like macOS default), upgrade:
# macOS: brew install bash
# Linux: Update your package manager
```

On macOS the terminal usually still starts `/bin/bash` (3.2) after installing a newer one. Set your terminal's
command to `/opt/homebrew/bin/bash -l`, or add a re-exec snippet to the top of `~/.bash_profile`. Full steps:
[macOS: install a newer Bash](getting-started.md#macos-install-a-newer-bash). Chief prints these steps at start-up when it
detects Bash older than 4.0 (disable with `CHIEF_CFG_BASH_WARN=false`).

#### Q: Vault functions not working

```bash
# Check if ansible is installed (optional dependency)
ansible-vault --version

# Install if needed:
# macOS: brew install ansible
# Linux: pip3 install ansible-core
```

#### Q: OpenShift functions not working

```bash
# Check if OpenShift CLI is installed (optional dependency)
oc version --client

# Install if needed:
# macOS: brew install openshift-cli
# Linux: Download from https://mirror.openshift.com/pub/openshift-v4/clients/ocp/
# Windows: Download from Red Hat or use package manager

# Verify oc is in PATH
which oc
```

#### Q: Plugins not loading

```bash
# Check plugin directory and file naming
ls ~/chief_plugins/*_chief-plugin.sh

# Verify plugin syntax
bash -n ~/chief_plugins/myplugin_chief-plugin.sh

# Check plugin path configuration
grep PLUGINS_PATH "$CHIEF_CONFIG"
```

#### Q: SSH keys not auto-loading

```bash
# Verify key naming (must end in .key) and path
ls ~/.ssh/*.key
chief.config  # Check CHIEF_CFG_SSH_LOAD_KEYS (and CHIEF_CFG_SSH_KEYS_PATH if you use a non-default directory)
```

#### Q: Git prompt not working

```bash
# Enable git prompt in config
chief.config
# Set CHIEF_CFG_PROMPT=true and CHIEF_CFG_GIT_PROMPT=true
```

### Getting Help

- Run `chief.help` for the built-in help system
- Use `chief.help --search <term>` to find specific commands
- Check configuration with `chief.status` (summary) or `chief.config` (edit)
- Find function definitions with `chief.whereis <function>`
- [Open an issue](https://github.com/randyoyarzabal/chief/issues) on GitHub for bugs

### Debug Mode

```bash
# Print each loading step (plugins loaded and turned off, settings layers) in new terminals
chief.config set verbose true

# Or trace every line of start-up
bash -lixc exit 2> /tmp/chief-trace.txt
```

Slow start-up, especially on a Raspberry Pi or a small VM: see [Chief loading slowly](reference.html#q-chief-loading-slowly).

---

## Next Steps

- **[Plugin Development](plugin-development.html)** - Create custom plugins
- **[Configuration](configuration.html)** - Advanced setup and team sharing
- **[Reference](reference.html)** - Complete command and feature reference

---

[← Back to Home](https://chief.randyo.dev/)
