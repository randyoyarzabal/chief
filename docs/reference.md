---
layout: default
title: Reference
description: "Complete command reference, examples, and additional resources"
---

[← Back to Home](https://chief.randyo.dev/)

# Reference

Complete command reference, examples, tutorials, and additional resources.
{: .fs-6 .fw-300 }

## Table of contents
{: .no_toc .text-delta }

1. TOC
{:toc}

---

## Complete Command Reference

### Core Chief Commands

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
# Every setting: the value in effect and the layer it came from (host, shared, personal, default)
chief.config list                   # sorted A-Z; same as chief.config set --list
chief.config list --file-order      # in config-file order, grouped by topic

# Set configuration values
chief.config set PROMPT true
chief.config set default_editor_path "vim"
chief.config set --shared prompt_right true    # in the shared repo's settings (every host)
chief.config set --personal banner_style compact  # in your settings in the shared repo

# Tab completion for chief.* commands (Bash 4+); plugins add words with chief.complete
chief.config set completion true
chief.complete mytools.vm start stop status

# This host's config. Shared settings: chief.config shared
chief.config [--code]

# Update config with new features (after upgrade)
chief.config update
chief.config update --dry-run

# Reload Chief after changes
chief.reload

# Show banner and stats (functions, core/user plugins, enabled/disabled, secrets loaded in this shell)
chief.status
```

**Terminal colors:** Chief emits ANSI colors only when stdout is a capable TTY, so piped output and CI logs stay plain. Set `NO_COLOR=1` to disable colors, or `CHIEF_FORCE_COLOR=1` to force them.

### Plugin Management

```bash
# Create/edit plugins
chief.plugin mytools          # Create or edit 'mytools' plugin
chief.plugin list             # List all available plugins

# Enable/disable plugins (updates config; chief.reload to apply)
chief.plugin disable core.ssl # Disable core (built-in) plugin
chief.plugin enable core.ssl  # Re-enable core plugin
chief.plugin disable team    # Disable user plugin "team"
chief.plugin status          # Show enabled/disabled state

# Plugin discovery
chief.whereis chief.git_commit # Find where a function is defined
chief.help plugins            # Show plugin-provided commands

# Plugin management
chief.plugin update           # Update remote plugins (if configured)
chief.plugin root             # Navigate to plugins directory

# Share a user plugin (one-level package, or a flat <name>_chief-plugin.sh)
chief.plugin init weather
chief.plugin delete weather   # asks first; removes the package or the flat file
chief.plugin pack weather
chief.plugin install ./weather-chief-plugin.tgz
chief.plugin install https://github.com/example/tools --path plugins/weather
```

#### `chief.plugin link`

`chief.plugin link <dir-or-file>` adds a package folder, or a bare `<name>_chief-plugin.sh` file, outside the plugins directory to `CHIEF_CFG_PLUGINS_EXTRA_PATHS` and reloads. `chief.plugin unlink <name>` removes that entry. `chief.plugin delete` refuses a linked plugin. `chief.plugin status` shows `plugins dir` or the extra path.

#### Symlinks in the plugins directory

A symlink in the plugins directory is not loaded (since v3.3.1). Chief warns once per shell, and `chief.plugin status` marks it "not loaded (symlink; use chief.plugin link)". Run `chief.plugin link` on the package folder or the bare `<name>_chief-plugin.sh` file, then remove the symlink. A link whose target is missing is skipped, with no error. `chief.plugin <name> <existing-file>` no longer creates a symlink; it refuses and points at `chief.plugin link`.

### System Management

```bash
# Update Chief
chief.update

# Check for updates
chief.update --check

# Version, plugins and their enabled state
chief.status

# Uninstall Chief
chief.uninstall
```

---

## Built-in Plugin Command Reference

### Shared Repo (solo or team)

```bash
# Adopt a shared plugins repo on this host (clone, point the config, set your user)
chief.plugin repo <git-url> [--path <folder>] [--user <name>] [--branch <b>] [--dir <clone-dir>]

# Shared start-up code and Chief settings. A save offers to commit and push.
chief.config profile
chief.config profile --personal
chief.config shared
chief.config shared --personal

# In shared files: is this host/login one of these? (no @ = host; login@host; wildcards * ?)
chief.host_is <pattern> [pattern...]

# In a shared profile: queue a command for after the banner (once; not on chief.reload)
chief.on_startup <command> [args...]
```

New installs: `tools/install.sh --repo <url> [--user <name>]` (`--user` only for a team repo). `--repo-path` is optional and defaults to the repo root; pass it only when Chief's files are a subfolder of a repo that also holds other things. See [Shared repo](configuration.html#shared-repo-the-same-chief-everywhere).

### Secrets Plugin (encrypted file)

Encrypted Bash secrets file (env vars, functions). Backends: Ansible Vault or GPG. Use `chief.secrets edit -?` and `chief.secrets load -?` for full help.

```bash
# Edit or create encrypted secrets file
chief.secrets edit [secrets-file] [--load] [--backend=gpg|ansible] [-q]
  Arguments:
    [secrets-file]  Optional. With no file and no flag: the only secrets file that exists, or Chief asks
    --load          Load (source) secrets after editing
    --backend=...   For new files only: gpg or ansible
    -q, --quiet     No success or progress messages (errors and warnings still show)

# Change the password of an existing file (Ansible Vault or GPG), no editing
chief.secrets edit [secrets-file] --rekey [--new-password-file=PATH] [--load]
    --rekey         Asks for the current password, then the new one twice
    --new-password-file=PATH  Read the new password from PATH instead of prompting

# Load secrets (no file: shared AND personal AND this host, all that exist; -q: no success message)
chief.secrets load [--shared|--personal|--local|<file>] [-q|--quiet]

# Load them at start-up instead: true (saved password, else prompt) | saved (never prompts)
chief.config set secrets_load true
```

Where the password comes from (first match wins):
1. A password file: Ansible Vault → `ANSIBLE_VAULT_PASSWORD_FILE`; GPG → `CHIEF_SECRETS_PASSWORD_FILE`.
2. A saved password: `chief.secrets save` (see below).
3. A prompt.

```bash
# Save a file's password so load/edit/--rekey don't prompt (typed at a prompt only; checked first)
chief.secrets save [secrets-file] [--store=auto|keychain|file]
# Where Chief will get the password from, and which keychain is available
chief.secrets status [secrets-file]
# Forget a saved password (the secrets file is not touched)
chief.secrets forget [secrets-file]
```

Stores: the **keychain** (macOS Keychain, or the Linux desktop keyring via `secret-tool`) is encrypted by the OS and unlocked by your login. The **file** store (`~/.chief_secrets-store/`, used where there's no keychain, such as headless servers) is obfuscation only: anyone who can read your account can recover the password. Saved passwords are tied to the secrets file's path.

### Vault Plugin (HashiCorp Vault KV)

Read, write, and list secrets in HashiCorp Vault KV. Requires `vault` CLI, `VAULT_ADDR`, `VAULT_TOKEN` (or `VAULT_TOKEN_FILE`). Use `chief.vault_read-secret -?`, etc., for full help.

```bash
# Read secret (full JSON or one key)
chief.vault_read-secret <path> [key] [-n|--no-newline]

# Write key=value pairs to a path
chief.vault_write-secret <path> <key>=<value> [key2=value2 ...] [-format=json]

# List keys in a secret or paths in a folder
chief.vault_list-secrets <path> [-format=table|json|yaml]
```

### SSL/TLS Certificate Management

```bash
# Certificate Authority Operations
chief.ssl_create-ca [ca_name] [options]
  Options:
    -c, --country CODE      Country code (default: US)
    -s, --state STATE       State/province (default: CA)
    -l, --city CITY         City/locality (default: San Francisco)
    -o, --org NAME          Organization name (default: ${ca_name} CA)
    -u, --unit NAME         Organizational unit (default: Certificate Authority)
    -e, --email EMAIL       Email address (optional)
    -d, --days DAYS         Validity period in days (default: 3650)
    -k, --keysize SIZE      Key size in bits (default: 4096)
    -f, --force             Force overwrite existing files

# TLS Certificate Creation
chief.ssl_create-tls-cert <cert_name> [ca_name] [options]
  Options:
    -c, --country CODE      Country code (inherit from CA if not specified)
    -s, --state STATE       State/province (inherit from CA)
    -l, --city CITY         City/locality (inherit from CA)
    -o, --org NAME          Organization name (inherit from CA)
    -u, --unit NAME         Organizational unit (default: IT Department)
    -e, --email EMAIL       Email address (optional)
    --san DOMAINS           Subject Alternative Names (comma-separated)
    --ip IPS                IP addresses for SAN (comma-separated)
    -d, --days DAYS         Validity period in days (default: 365)
    -k, --keysize SIZE      Key size in bits (default: 2048)
    -t, --type TYPE         Certificate type: server, client, email (default: server)
    -f, --force             Force overwrite existing files

# Certificate Analysis
chief.ssl_view-cert [options] <certificate_file>
  Options:
    -s, --subject           Show only certificate subject information
    -i, --issuer            Show only certificate issuer information
    -d, --dates             Show only validity dates
    -c, --chain             Show certificate chain if available
    -r, --raw               Show raw certificate text without parsing

# Certificate Download
chief.ssl_get-cert [options] <hostname> [port] [output_file]
  Options:
    -c, --chain             Download full certificate chain
    -r, --raw               Save raw certificate without text analysis
    -t, --timeout SECONDS  Connection timeout (default: 10)
    -v, --verify            Verify certificate chain
    -i, --info              Display certificate info after download
```

### System Administration Tools

```bash
# File Permission Management
chief.etc_chmod-f <permissions> [directory]
  Options:
    -v, --verbose           Show each file being processed
    -n, --dry-run          Show what would be changed without making changes
    
chief.etc_chmod-d <permissions> [directory]
  Options:
    -v, --verbose           Show each directory being processed
    -n, --dry-run          Show what would be changed without making changes

# Dotfiles Management
chief.etc_copy-dotfiles <source_directory> <destination_directory> [options]
  Options:
    -v, --verbose           Show each file being copied
    -n, --dry-run          Show what would be copied without making changes
    -f, --force            Overwrite existing files without confirmation
    -b, --backup           Create backups of existing files (.bak extension)

# Bootable Media Creation
chief.etc_create-bootusb <iso_file> <disk_number> [options]
  Options:
    -f, --force             Skip confirmations (use with extreme caution)
    -k, --keep              Keep temporary conversion file

# Network and Storage
chief.etc_mount-share <share_path> <mount_path> <username>

# Scheduling and Automation
chief.etc_at-run <time> <command>
chief.etc_broadcast <message>

# Terminal Collaboration
chief.etc_shared-term-create <session_name>
chief.etc_shared-term-connect <session_name>

# Utilities
chief.etc_create-cipher [file_path] [--force]
chief.etc_folder-diff <folder1> <folder2>
chief.etc_isvalid-ip <ip_address>
chief.etc_ask-yes-or-no <message>
chief.etc_prompt <prompt_message>
chief.type-writer <message> [delay_seconds]
chief.etc_spinner <message> <command> <output_variable>
```

### Kubernetes and OpenShift (k8s plugin)

Commands use `kubectl` on any Kubernetes cluster, or `oc` when `kubectl` is not installed. Those marked OpenShift only need `oc`. The old `chief.oc_*` names still work.

```bash
# Where you are
chief.k8s_whoami [-q|-j]                 # User, API server, context (console on OpenShift)
chief.k8s_status --current [-q] [-t SEC] # Nodes, pods not running, recent warnings (+ cluster operators on OpenShift)

# Network debugging (default image nicolaka/netshoot:latest)
chief.k8s_debug-pod [-n ns] [--image IMG] [--node NODE] [--shell SH] [--keep]
  Without --node: kubectl run --rm -it --restart=Never (pod deleted on exit)
  With --node:    kubectl debug node/NODE -it (oc debug node/NODE); node files at /host

# Certificate Management
chief.k8s_approve-csrs [options]
  Options:
    -a, --all               Approve all pending CSRs without confirmation
    -l, --list              List pending CSRs without approving
    -f, --filter PATTERN   Only approve CSRs matching pattern
    -n, --dry-run          Show what would be approved without making changes

# Resource Management
chief.k8s_show-stuck-resources <namespace> [options]
  Options:
    -b, --before-delete [TYPE/NAME]  Read-only: finalizers, stuck terminating objects,
                                     namespace conditions (exit 2 when something might block)
    --fix                   Delete resources; remove finalizers from stuck ones
    -n, --dry-run          Show what --fix would do without making changes

# Namespace Management
chief.k8s_delete-stuck-ns <namespace> [options]
  Options:
    -n, --dry-run          Show what would be done without making changes
    --no-confirm           Skip confirmation prompts (dangerous)

# OpenShift only
chief.k8s_login <cluster_name> [options]
  Options:
    -kc                     Use kubeconfig authentication
    -ka                     Use kubeadmin authentication
    -i                      Skip TLS verification (insecure)
chief.k8s_vault-kubeadmin <cluster_name>|-l
chief.k8s_clean-olm [-n] [-s marketplace|lifecycle-manager|catalog]
chief.k8s_status [-f PATTERN] [-o table|json|yaml]   # Vault cluster report
```

---

## Installation Methods

### Method 1: Quick Install (Recommended)

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"
```

> **Note:** This installation only affects your Bash environment. Your current shell (Zsh, Fish, etc.) and any custom configurations remain completely untouched.

To carry a dedicated plugins repo's settings and start-up profile: a host with no Chief uses `install.sh --repo <url>`. A host that already has Chief uses `chief.plugin repo <url>`. `--repo-path` and `--path` are optional and default to the repo root; pass them only when Chief's files are a subfolder of a repo that also holds other things. Create the shared files once with `chief.config profile` and `chief.config shared`. See [Shared repo](configuration.html#shared-repo-the-same-chief-everywhere).

### Method 2: Manual Install

```bash
# 1. Clone the repository
git clone --depth=1 https://github.com/randyoyarzabal/chief.git ~/.chief

# 2. Copy configuration template
cp ~/.chief/templates/chief_config_template.sh ~/.chief_config.sh

# 3. Add to shell config file
echo 'export CHIEF_CONFIG="$HOME/.chief_config.sh"' >> ~/.bash_profile
echo 'export CHIEF_PATH="$HOME/.chief"' >> ~/.bash_profile
echo 'source ${CHIEF_PATH}/chief.sh' >> ~/.bash_profile

# Also load Chief when you type "bash" in another shell, such as zsh (that reads ~/.bashrc)
cat >> ~/.bashrc <<'EOF'
if [[ $- == *i* ]] && ! shopt -q login_shell && ! declare -F chief.help >/dev/null; then
  export CHIEF_CONFIG="$HOME/.chief_config.sh"
  export CHIEF_PATH="$HOME/.chief"
  source "${CHIEF_PATH}/chief.sh"
fi
EOF

# 4. Restart terminal
```

### Method 3: Library-Only Usage

```bash
# Use Chief's functions without full setup
source ~/.chief/chief.sh --lib-only
```

---

## Advanced Examples & Tutorials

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

function devops.deploy() {
    local environment="${1:-staging}"
    echo "Deploying to $environment..."
    
    case "$environment" in
        staging)
            kubectl apply -f k8s/staging/
            ;;
        production)
            if chief.etc_ask-yes-or-no "Deploy to PRODUCTION?"; then
                kubectl apply -f k8s/production/
            fi
            ;;
        *)
            echo "Unknown environment: $environment"
            return 1
            ;;
    esac
}
```

### Example 2: Project Management Plugin

```bash
# Create project-specific plugin
chief.plugin myapp

function myapp.setup() {
    cd ~/projects/myapp
    npm install
    docker-compose up -d
}

function myapp.deploy() {
    cd ~/projects/myapp
    ./deploy.sh production
}

function myapp.logs() {
    tail -f ~/projects/myapp/logs/app.log
}

function myapp.test() {
    cd ~/projects/myapp
    npm test
}
```

### Example 3: Git Workflow Plugin

```bash
# Create git workflow plugin
chief.plugin gitflow

function gitflow.feature_start() {
    local feature_name="$1"
    if [[ -z "$feature_name" ]]; then
        echo "Usage: gitflow.feature_start <feature-name>"
        return 1
    fi
    
    git checkout develop
    git pull origin develop
    git checkout -b "feature/${feature_name}"
    echo "Started feature: ${feature_name}"
}

function gitflow.feature_finish() {
    local current_branch=$(git branch --show-current)
    
    if [[ ! "$current_branch" =~ ^feature/ ]]; then
        echo "Not on a feature branch"
        return 1
    fi
    
    git checkout develop
    git merge "${current_branch}"
    git branch -d "${current_branch}"
    echo "Finished feature: ${current_branch}"
}

function gitflow.hotfix() {
    local version="$1"
    if [[ -z "$version" ]]; then
        echo "Usage: gitflow.hotfix <version>"
        return 1
    fi
    
    git checkout main
    git pull origin main
    git checkout -b "hotfix/${version}"
    echo "Started hotfix: ${version}"
}
```

### Example 4: Team Collaboration Plugin

```bash
# Create team plugin with shared utilities
chief.plugin team

function team.standup() {
    echo "📅 Daily Standup - $(date)"
    echo "Yesterday:"
    git log --oneline --since="yesterday" --author="$(git config user.email)"
    echo ""
    echo "Today's Plan:"
    echo "  • Check JIRA tickets"
    echo "  • Review PRs"
    echo "  • Continue feature development"
}

function team.pr_review() {
    local pr_number="$1"
    if [[ -z "$pr_number" ]]; then
        echo "Usage: team.pr_review <pr-number>"
        return 1
    fi
    
    gh pr checkout "$pr_number"
    git log --oneline main..HEAD
    echo "Ready to review PR #${pr_number}"
}

function team.deploy_status() {
    echo "Deployment Status:"
    echo "Staging: $(curl -s https://staging.myapp.com/health | jq -r .status)"
    echo "Production: $(curl -s https://myapp.com/health | jq -r .status)"
}
```

---

## Comprehensive Troubleshooting

### Installation Issues

#### Q: Chief commands not found after installation

```bash
# Solution: Restart terminal or source config file
source ~/.bash_profile

# Check if Chief is loaded
echo $CHIEF_PATH
chief.help
```

#### Q: "Bad substitution" or "Syntax error" messages

```bash
# Check bash version - Chief requires Bash 4.0+
bash --version

# If using older bash (like macOS default), upgrade (also fixes "declare: -A: invalid option"):
# macOS: brew install bash   (then set your terminal's command to /opt/homebrew/bin/bash -l)
# Linux: Update your package manager

# Ensure you're running bash
echo $SHELL
bash  # Switch to bash if needed
```

#### Q: Permission denied during installation

```bash
# Ensure write access to home directory
ls -la ~ | grep chief

# Fix permissions if needed
chmod 755 ~/.chief
chmod 644 ~/.chief_config.sh
```

### Configuration Issues

#### Q: Configuration changes not taking effect

```bash
# Reload Chief
chief.reload

# Check configuration syntax
bash -n ~/.chief_config.sh

# View current configuration
grep "^CHIEF_CFG_" "$CHIEF_CONFIG"
```

#### Q: Secrets file or Vault functions not working

**Secrets plugin** (encrypted file with `chief.secrets edit` / `chief.secrets load`):

```bash
# Ansible backend: check ansible-vault
ansible-vault --version

# Install if needed: macOS: brew install ansible; Linux: pip3 install ansible-core

# Check secrets file permissions
ls -la ~/.chief_*secrets ~/.chief_*vault 2>/dev/null || true
```

**Vault plugin** (HashiCorp Vault with `chief.vault_read-secret` / `chief.vault_write-secret`):

```bash
# Check Vault CLI and auth
vault version
echo "VAULT_ADDR=$VAULT_ADDR" "VAULT_TOKEN set=$([ -n \"$VAULT_TOKEN\" ] && echo yes || echo no)"
```

#### Q: Kubernetes / OpenShift (k8s) functions not working

```bash
# The k8s plugin uses kubectl, or oc when kubectl is missing (optional dependency)
kubectl version --client
kubectl config current-context    # chief.k8s_current shows the same
# OpenShift-only commands (chief.k8s_login, chief.k8s_vault-kubeadmin, chief.k8s_clean-olm,
# and chief.k8s_status without --current) also need oc:
oc version --client

# Install if needed:
# macOS: brew install openshift-cli
# Linux: Download from https://mirror.openshift.com/pub/openshift-v4/clients/ocp/
# Windows: Download from Red Hat or use package manager

# Verify oc is in PATH
which oc
```

### Plugin Issues

#### Q: Plugins not loading

```bash
# Check plugin directory and file naming
ls ~/chief_plugins/*_chief-plugin.sh

# Verify plugin syntax
bash -n ~/chief_plugins/myplugin_chief-plugin.sh

# Check plugin path configuration
grep PLUGINS_PATH "$CHIEF_CONFIG"

# Reload plugins
chief.reload
```

#### Q: Remote plugin sync not working

```bash
# Check Git configuration
cd "$CHIEF_CFG_PLUGINS_PATH"
git status
git remote -v

# Force update
chief.plugin update --force

# Reset repository
rm -rf "$CHIEF_CFG_PLUGINS_PATH"
chief.reload  # Will re-clone
```

#### Q: SSH keys not auto-loading

```bash
# Verify key naming (must end in .key) and path
ls ~/.ssh/*.key

# Check configuration
chief.config | grep SSH_   # CHIEF_CFG_SSH_LOAD_KEYS=true? keys path (default ~/.ssh)?

# Manually load keys
ssh-add ~/.ssh/id_rsa
```

#### Q: "Too many authentication failures" with many keys loaded

ssh offers every agent key in turn, and servers stop after a few rejected ones (`MaxAuthTries`). Pin the right key to each host:

```bash
chief.ssh_status                          # with 3+ keys loaded, lists hosts that don't pin a key
chief.ssh_host-key github.com github      # adds IdentityFile + IdentitiesOnly yes for that host
chief.ssh_host-key myserver work --dry-run  # preview the change first
```

`chief.ssh_host-key` backs up `~/.ssh/config` before writing. Chief only shows the many-keys note when 3 or more keys are in the agent.

### Built-in Plugin Issues

#### Q: SSL plugin functions not working

```bash
# Check if OpenSSL is installed
openssl version

# Install OpenSSL if missing:
# macOS: brew install openssl
# Linux: Use your package manager (apt install openssl, yum install openssl, etc.)

# Verify SSL functions are available
chief.whereis chief.ssl_create-ca

# Test with help option
chief.ssl_create-ca -?
```

#### Q: ETC plugin permission functions fail

```bash
# Check if you have permission to modify files/directories
ls -la /path/to/target

# For system directories, use sudo:
sudo chief.etc_chmod-f 644 /system/path

# Verify target directory exists
ls -d /path/to/directory

# Use dry-run to preview changes
chief.etc_chmod-f -n 644 /path
```

#### Q: Kubernetes / OpenShift (k8s) functions not working

```bash
# The k8s plugin uses kubectl, or oc when kubectl is missing
kubectl version --client
# OpenShift-only commands also need oc:
oc version --client

# Install if needed:
# macOS: brew install openshift-cli
# Linux: Download from https://mirror.openshift.com/pub/openshift-v4/clients/ocp/
# Windows: Download from Red Hat or use package manager

# Verify oc is in PATH
which oc

# Check if logged into cluster
oc whoami

# Login to cluster first
oc login https://api.cluster.example.com:6443
```

#### Q: Vault integration not working for OpenShift

```bash
# Check Vault CLI is installed
vault version

# Verify environment variables are set
echo $VAULT_ADDR
echo $VAULT_TOKEN
echo $CHIEF_VAULT_OC_PATH

# Test Vault connectivity
vault auth -method=token

# Check if cluster secret exists in Vault
vault kv get secrets/openshift/cluster-name

# Verify secret contains required fields
vault kv get -format=json secrets/openshift/cluster-name | jq '.data'
```

#### Q: Bootable USB creation fails

```bash
# macOS troubleshooting
diskutil list  # Verify disk number
sudo diskutil unmountDisk /dev/diskN  # Unmount first if needed

# Linux troubleshooting  
lsblk  # Verify disk device
sudo umount /dev/sdX*  # Unmount all partitions

# Check ISO file integrity
file your-image.iso
md5sum your-image.iso  # Compare with known hash

# Verify sufficient privileges
sudo -v  # Test sudo access
```

#### Q: Network share mounting fails

```bash
# Check if CIFS utilities are installed
mount.cifs --help

# Install if needed:
# Ubuntu/Debian: sudo apt install cifs-utils
# CentOS/RHEL: sudo yum install cifs-utils

# Test network connectivity
ping server-name-or-ip
telnet server-ip 445  # Test SMB port

# Check mount point exists
sudo mkdir -p /mnt/share

# Manual mount with debugging
sudo mount -t cifs -v //server/share /mnt/share -o username=user
```

### Performance Issues

#### Q: Chief loading slowly

**Known issue: small machines.** Every program a shell starts (`git`, `curl`, even `tr`) costs a few milliseconds on a Raspberry Pi or a small VM, against well under one on a laptop. Chief's own loading avoids that since v3.3.2 (it starts almost no programs while loading), so most of what's left is what start-up is set to do. A Raspberry Pi 3 loads Chief in about 3 seconds; a current laptop in well under one.

Measure first. A new login shell, start to prompt:

```bash
time bash -lic exit
```

Then turn off what you don't need on that machine. Each one is a setting (`chief.config set <name> false`):

| Setting | What it costs at start-up |
|---------|---------------------------|
| `check_updates` | A network check of Chief's repository |
| `plugins_check_updates` | A network check of your plugins repository |
| `ssh_load_keys` | Starting `ssh-agent` and loading keys |
| `secrets_load` | Decrypting your secrets file |
| `git_prompt` | Reading git's prompt and completion scripts (and running `git` before every prompt) |
| `alias` (set it empty) | Copying every `chief.*` command under the alias name (about 0.35 s on a Raspberry Pi 3) |
| `completion` | Registering Tab completion for every command |
| `banner` | Drawing the banner and its indicators |

Commands in your shared profile or queued with `chief.on_startup` (a weather report, `neofetch`) run on every new terminal too.

For one slow machine only, put the setting in the shared settings under a host check, so every other host keeps it:

```bash
# .chief_shared-config.sh (chief.config --shared)
if chief.host_is rackpi; then
  CHIEF_CFG_CHECK_UPDATES=false
  CHIEF_CFG_ALIAS=""
fi
```

To see where the time goes, line by line:

```bash
PS4='+ $EPOCHREALTIME ${BASH_SOURCE##*/}:$LINENO ' bash -lixc exit 2> /tmp/chief-trace.txt
```

Each line starts with the time it ran; a big jump between two lines is the slow one.

### Advanced Debugging

#### See what Chief loads

```bash
# Print each loading step (plugins loaded and turned off, settings layers) in new terminals
chief.config set verbose true

# Or trace every line of start-up
bash -lixc exit 2> /tmp/chief-trace.txt
```

#### Check Dependencies

```bash
# Verify all requirements
bash --version     # Should be 4.0+
git --version      # Should be 2.0+
ansible-vault --version 2>/dev/null || echo "Ansible not installed (optional)"
oc version --client 2>/dev/null || echo "OpenShift CLI not installed (optional)"
```

#### Reset Chief Completely

```bash
# Backup configuration
cp ~/.chief_config.sh ~/.chief_config.sh.backup

# Remove Chief
chief.uninstall

# Clean install
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"

# Restore configuration
cp ~/.chief_config.sh.backup ~/.chief_config.sh
chief.reload
```

---

## Contributing

We welcome contributions! Here's how to get involved:

People writing a plugin follow [Conventions](conventions.html). An agent changing Chief, a plugin, or `.chief_shared-config.sh` should read [AGENTS.md](https://github.com/randyoyarzabal/chief/blob/dev/AGENTS.md) first.

Report bugs in a [GitHub issue](https://github.com/randyoyarzabal/chief/issues). Include the OS (`uname -a`), the Chief version (`chief.help`), the steps, the error text, and what you expected.

### Getting Started

1. **Fork** the repository on GitHub
2. **Clone** your fork locally
3. **Create** a feature branch (`git checkout -b feature/amazing-feature`)
4. **Make** your changes
5. **Test** thoroughly
6. **Commit** your changes (`git commit -m 'Add amazing feature'`)
7. **Push** to the branch (`git push origin feature/amazing-feature`)
8. **Open** a Pull Request

### Development Setup

```bash
# Clone your fork
git clone git@github.com:yourusername/chief.git
cd chief

# Install in development mode
./tools/install.sh

# Make changes and test
chief.reload

# Run tests (if available)
bash tests/run_tests.sh
```

### Contribution Guidelines

- **Code Style**: Follow existing bash scripting conventions
- **Documentation**: Update docs for new features
- **Testing**: Test on multiple bash versions and platforms
- **Commits**: Use clear, descriptive commit messages
- **Pull Requests**: Include description of changes and testing done

### Areas for Contribution

- **New Plugins**: Create useful plugins for common workflows
- **Bug Fixes**: Fix issues and improve stability
- **Documentation**: Improve guides and examples
- **Testing**: Add test coverage and CI/CD improvements
- **Performance**: Optimize loading times and memory usage

### Development Resources

- [Bash Reference Manual](https://www.gnu.org/software/bash/manual/bash.html)
- [Google Shell Style Guide](https://google.github.io/styleguide/shellguide.html)
- [ShellCheck](https://www.shellcheck.net/) - Static analysis tool
- [Chief Plugin Template](https://github.com/randyoyarzabal/chief/blob/main/templates/chief_plugin_template.sh)

---

## License

This project is licensed under the **GNU General Public License v3.0** - see the [LICENSE](https://github.com/randyoyarzabal/chief/blob/main/LICENSE) file for details.

### License Summary

- ✓ **Commercial use**
- ✓ **Modification**
- ✓ **Distribution**
- ✓ **Private use**
- ✗ **Liability**
- ✗ **Warranty**

---

## Acknowledgments

- **Git Project** - Git completion and prompt scripts
- **Bash Community** - Inspiration from various Bash framework projects
- **Contributors** - Everyone who has contributed to Chief's development
- **Users** - Feedback and bug reports that make Chief better

### Special Thanks

- Built with love for the terminal-loving community
- Inspired by the need for clean, organized shell environments
- Designed to enhance productivity without breaking existing setups

---

## External Resources

### Official Links

- **[GitHub Repository](https://github.com/randyoyarzabal/chief)** - Source code and issue tracking
- **[Latest Release](https://github.com/randyoyarzabal/chief/releases/latest)** - Download latest version
- **[Issues](https://github.com/randyoyarzabal/chief/issues)** - Bug reports and feature requests
- **[Discussions](https://github.com/randyoyarzabal/chief/discussions)** - Community discussions

### Documentation

- **[Version Management](version-management.html)** - Technical version information
- **[Plugin Template](https://github.com/randyoyarzabal/chief/blob/main/templates/chief_plugin_template.sh)** - Starting point for new plugins
- **[Configuration Template](https://github.com/randyoyarzabal/chief/blob/main/templates/chief_config_template.sh)** - Default configuration

### Community Resources

- **Bash Learning**: [Bash Guide for Beginners](https://tldp.org/LDP/Bash-Beginners-Guide/html/)
- **Advanced Bash**: [Advanced Bash-Scripting Guide](https://tldp.org/LDP/abs/html/)
- **Shell Scripting**: [ShellCheck](https://www.shellcheck.net/) for script analysis

---

*Need help? Each page has detailed guides and examples. Still stuck? Check our [troubleshooting section](#-comprehensive-troubleshooting) or [open an issue](https://github.com/randyoyarzabal/chief/issues).*

---

[← Back to Home](https://chief.randyo.dev/)
