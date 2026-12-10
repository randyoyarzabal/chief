---
layout: default
title: Plugin Development
description: "Complete guide to creating, managing, and sharing Chief plugins"
---

# Plugin Development

Complete guide to creating custom plugins, best practices, and advanced plugin features.
{: .fs-6 .fw-300 }

The short rules are [Conventions](conventions.html): the name and command prefix, the package skeleton, and where secrets live (outside the plugin).

## In short

The same list prints at the prompt with `chief.help plugin-dev`.

- **Start one:** `chief.plugin <name>` creates it from the template; `chief.reload` after a change.
- **Names:** commands are `<name>.<verb>`, helpers are `__<name>_*` (not commands), and `<name>.help` lists the commands.
- **Quiet and safe:** nothing prints while the file loads, no `set -e` or `shopt` at the top, and no secrets or personal paths (secrets go in `chief.secrets`).
- **Help:** a `local USAGE` in each command, printed on `-?` and `--help` with `__chief_help_print`. Errors: a red `Error:` on stderr, then `return 1`.
- **Tab completion:** `chief.complete <command> <word>...` on its own line right after the function. Chief's setting turns it on (`chief.config set completion true`), so the plugin needs no switch of its own. See [Tab completion for your commands](#tab-completion-for-your-commands).
- **Helpers for a plugin file:** `chief.on_startup <command>` runs it once after all plugins load; `chief.host_is <pattern>` for per-host blocks.
- **Share it:** `chief.plugin pack <name>` (needs a `README.md`).
- **Works without Chief:** sourced from `~/.bashrc`, a plugin still loads and runs. Chief is the best experience, not a requirement. See [Using a plugin without Chief](#using-a-plugin-without-chief).

## Table of contents
{: .no_toc .text-delta }

1. TOC
{:toc}

---

## Agents

Writing or moving a plugin: follow [AGENTS.md](https://github.com/randyoyarzabal/chief/blob/dev/AGENTS.md) at the root of the Chief repo. Attach that file when your workspace is a private plugins repo, not Chief. It defines user, contrib, core, and dev plugins, and how a user plugin is written so it can become contrib later without renaming commands. When a plugin shells out to another program, that file also says the help must credit the program and name the platforms the commands run on. This guide is the longer tutorial. `AGENTS.md` wins on tier, command names, and that credit.

`ddc` and `kvm` in `libs/contrib/plugins/` are opt-in examples of that move. They stay off until `chief.plugin enable contrib.ddc` or `chief.plugin enable contrib.kvm`. Their help names the external tool and the hosts it runs on.

Names, commands, the package skeleton, and where secrets go are in [Conventions](conventions.html).

## Built-in Plugins

Chief comes with several comprehensive plugins ready to use:

| Plugin | Commands Available | Purpose |
|--------|-------------------|---------|
| **SSL** | `chief.ssl_*` | SSL/TLS certificate management and operations |
| **ETC** | `chief.etc_*` | System administration and miscellaneous utilities |
| **Kubernetes/OpenShift** | `chief.k8s_*` | Cluster operations with `kubectl` (or `oc`); a few commands are OpenShift only |
| **Git** | `chief.git_*` | Enhanced git operations, branch management |
| **SSH** | `chief.ssh_*` | SSH key management, connection helpers |
| **AWS** | `chief.aws_*` | AWS credential management, S3 operations |
| **Secrets** | `chief.secrets` (edit, load, save, status, forget) | Encrypted secrets file (Ansible Vault or GPG) |
| **Vault** | `chief.vault_*` | HashiCorp Vault read/write |
| **Python** | `chief.python_*` | Python environment and tool helpers |

### SSL/TLS Certificate Management Plugin

The SSL plugin provides comprehensive certificate management capabilities:

```bash
# Certificate Authority Operations
chief.ssl_create-ca                    # Create CA with defaults
chief.ssl_create-ca mycompany          # Named CA
chief.ssl_create-ca production \       # Full customization
  -c US -s CA -l "San Francisco" \
  -o "Production CA" -e admin@company.com

# TLS Certificate Creation  
chief.ssl_create-tls-cert webserver    # Basic server certificate
chief.ssl_create-tls-cert api \        # Multi-domain certificate
  --san "api.example.com,api.test.com"
chief.ssl_create-tls-cert server \     # Certificate with IP SANs
  --ip "192.168.1.10,10.0.0.5"

# Certificate Analysis and Management
chief.ssl_view-cert cert.pem           # View certificate details
chief.ssl_view-cert -s cert.pem        # Subject information only
chief.ssl_view-cert -r cert.pem        # Raw certificate text

# Certificate Download from Servers  
chief.ssl_get-cert google.com          # Download from HTTPS
chief.ssl_get-cert mail.example.com 993 # Download from IMAPS
chief.ssl_get-cert -c example.com      # Download full certificate chain
```

### System Administration Plugin (ETC)

The ETC plugin provides essential system administration tools:

```bash
# File and Directory Permission Management
chief.etc_chmod-f 644                  # Recursive file permissions
chief.etc_chmod-f 755 /path/to/scripts # Executable scripts
chief.etc_chmod-d 755                  # Directory permissions
chief.etc_chmod-f -n 644               # Dry-run preview

# Dotfiles and Configuration Management
chief.etc_copy-dotfiles ~/backup ~/    # Copy hidden files
chief.etc_copy-dotfiles -v /etc/skel ~/newuser # Verbose copy
chief.etc_copy-dotfiles -b -f ~/old ~/current  # Force with backup

# System Utilities
chief.etc_create-bootusb ubuntu.iso 2  # Create bootable USB drive
chief.etc_mount-share //server/shared /mnt/shared john # Mount SMB share
chief.etc_create-cipher ~/.cipher_key  # Generate encryption key

# Network and Collaboration Tools
chief.etc_shared-term-create dev-session    # Create shared terminal
chief.etc_shared-term-connect dev-session   # Connect to shared terminal
chief.etc_at-run "now + 10 minutes" "backup.sh" # Schedule commands

# Interactive Utilities
chief.etc_ask-yes-or-no "Continue?"    # Yes/no prompts
chief.etc_prompt "Enter username"      # Input prompts
chief.etc_spinner "Processing..." "long_command" result_var # Progress spinner
chief.type-writer "Hello World!" 0.1   # Typewriter effect

# System Information and Validation
chief.etc_isvalid-ip "192.168.1.1"     # IP address validation
chief.etc_folder-diff ~/v1.0 ~/v2.0    # Directory comparison
chief.etc_broadcast "System maintenance starting" # Broadcast message
```

### Kubernetes/OpenShift (k8s) Plugin

The k8s plugin works on any Kubernetes cluster with `kubectl` (or `oc`); Vault login is OpenShift only:

```bash
# Cluster Authentication (Vault Integration, OpenShift only)
chief.k8s_login hub                     # User credentials from Vault
chief.k8s_login hub -kc                 # Kubeconfig from Vault  
chief.k8s_login hub -ka                 # Kubeadmin password from Vault
chief.k8s_login hub -i                  # Skip TLS verification

# Certificate Signing Request Management
chief.k8s_approve-csrs                  # Interactive CSR approval
chief.k8s_approve-csrs -l               # List pending CSRs
chief.k8s_approve-csrs -a               # Approve all pending CSRs
chief.k8s_approve-csrs -f "node-"       # Filter CSRs by pattern
chief.k8s_approve-csrs -n               # Dry-run mode

# Resource Troubleshooting
chief.k8s_show-stuck-resources my-namespace --before-delete  # What would block a delete (read-only)
chief.k8s_show-stuck-resources my-namespace           # Show stuck resources
chief.k8s_show-stuck-resources production --dry-run   # Preview fixes
chief.k8s_show-stuck-resources dev-environment --fix  # Fix stuck resources

# Namespace Management
chief.k8s_delete-stuck-ns stuck-namespace --dry-run   # Preview namespace deletion
chief.k8s_delete-stuck-ns broken-ns                   # Force delete stuck namespace
```

### Traditional Plugin Examples

```bash
# Git operations
chief.git_update           # Pull, push and sync tags
chief.git_delete-branch    # Delete a branch locally and on the remote

# SSH management
chief.ssh_load-keys        # Load SSH keys
chief.ssh_status           # Agent keys and hosts that need a pinned key

# AWS helpers  
chief.aws_set-role         # Switch AWS IAM roles (plugin off by default)
chief.aws_export-creds     # Export AWS credentials to the environment

# Secrets plugin (encrypted file)
chief.secrets edit         # Create/edit encrypted secrets file (Ansible Vault or GPG)
chief.secrets edit --load  # Create/edit and auto-load secrets
chief.secrets load         # Load secrets into environment
chief.secrets save     # Save the password so loading does not prompt

# Vault plugin (HashiCorp Vault KV)
chief.vault_read-secret         # Read secret from Vault
chief.vault_write-secret        # Write secret to Vault
chief.vault_list-secrets        # List keys or paths in Vault
```

---

## 📚 Creating Your First Plugin

### Basic Plugin Creation

A plugin can be one file, `<name>_chief-plugin.sh`, in the plugins directory. Chief sources it. Nothing else is required.

`chief.plugin <name>` and `chief.plugin init <name>` create a directory package when that name does not exist yet. An existing flat file stays a flat file and is opened for edit. `chief.plugin delete <name>` removes either form, and it asks first.

```bash
# One file is enough. Chief sources it.
# myproject_chief-plugin.sh

# A new name becomes a directory package, then the editor opens the plugin file.
chief.plugin myproject
chief.plugin init weather
```

### A plugin outside the plugins directory

`chief.plugin link <dir-or-file>` loads a plugin that is not in the plugins checkout. Pass a `<name>/` package, or a bare `<name>_chief-plugin.sh` file, the same flat file the plugins directory still loads. The file stays where it is, so `BASH_SOURCE` still points at it. The path is recorded in `CHIEF_CFG_PLUGINS_EXTRA_PATHS` on this host only. `chief.plugin unlink <name>` removes the entry. `chief.plugin delete` does not remove a linked plugin.

```bash
chief.plugin link ~/code/weather
chief.plugin link ~/code/team_chief-plugin.sh
```

A path that is missing, or that is not a package and not a `<name>_chief-plugin.sh` file, is skipped with one warning per shell. Chief still loads.

### Symlinks in the plugins directory

A symlink in the plugins directory is not loaded (since v3.3.1). Chief warns once per shell, and `chief.plugin status` marks it "not loaded (symlink; use chief.plugin link)". Run `chief.plugin link` on the package folder or the bare `<name>_chief-plugin.sh` file, then remove the symlink. A link whose target is missing is skipped, with no error. `chief.plugin <name> <existing-script>` no longer creates a symlink; it refuses and points at `chief.plugin link`.

### Plugin Template

`chief.plugin <name>` starts the plugin from `templates/chief_plugin_template.sh`: a sourced-only guard, the stand-ins below, a sample alias, a sample command with color-coded help and Tab completion, and `<name>.help`. Nothing prints while it loads.

### Using a plugin without Chief

A plugin is a Bash file that is sourced. It does not need Chief to run. Source it from `~/.bashrc` and its commands work:

```bash
source ~/code/weather/weather_chief-plugin.sh
```

Chief is the best experience. It loads every plugin in every shell, turns each on and off (`chief.plugin enable|disable <name>`), reloads them (`chief.reload`), completes their commands with Tab, and packs and installs them for sharing (`chief.plugin pack`, `chief.plugin install`). Install Chief:

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"
```

Then add the plugin with `chief.plugin install <name>-chief-plugin.tgz`, or `chief.plugin link <folder>` for a checkout.

To keep a plugin working on its own:

- Without Chief, `CHIEF_COLOR_*` are unset, so help prints in plain text. Nothing to do.
- Every Chief helper the file calls must exist without Chief. The template defines stand-ins for `__chief_help_print` (prints the help as written) and `chief.complete` (does nothing: Tab completion comes with Chief), only when Chief has not defined them:

```bash
if ! declare -F __chief_help_print >/dev/null 2>&1; then
  function __chief_help_print() { printf '%b\n' "$*"; }
fi
if ! declare -F chief.complete >/dev/null 2>&1; then
  function chief.complete() { return 0; }
fi
```

- Calls to anything else from Chief (`chief.on_startup`, `chief.host_is`, `chief.config`, `__chief_*`) go behind `declare -F <name> >/dev/null 2>&1 &&`, with a plain fallback. For `chief.on_startup <cmd>`, the fallback is to run `<cmd>` directly.
- Say in the plugin's `README.md` how to use it both ways. `chief.plugin init` writes that section for you.

---

## Plugin Best Practices

### Naming Convention

- **File name**: `{plugin-name}_chief-plugin.sh`
- **Functions**: `{plugin-name}.function_name`
- **Location**: `~/chief_plugins/` directory

### Function Naming

```bash
# ✓ Good - Namespaced with plugin name
function myproject.deploy() { ... }
function myproject.test() { ... }
function myproject.status() { ... }

# ✗ Avoid - Global namespace pollution
function deploy() { ... }
function test() { ... }
function status() { ... }
```

### Error Handling

```bash
function myproject.deploy() {
    local environment="${1:-staging}"
    
    # Validate parameters
    if [[ -z "$environment" ]]; then
        echo "Error: Environment required"
        echo "Usage: myproject.deploy <environment>"
        return 1
    fi
    
    # Check prerequisites
    if ! command -v docker &> /dev/null; then
        echo "Error: Docker not found"
        return 1
    fi
    
    echo "Deploying to ${environment}..."
    # Your deployment logic
}
```

### Help Documentation

Add help support to your functions:

```bash
function myproject.deploy() {
    # Handle help flag
    if [[ "$1" == "-?" || "$1" == "--help" ]]; then
        cat << 'EOF'
Deploy application to specified environment

Usage: myproject.deploy <environment> [options]

Arguments:
  environment    Target environment (staging, production)

Options:
  -f, --force    Force deployment without confirmation
  -v, --verbose  Enable verbose output
  -?, --help     Show this help

Examples:
  myproject.deploy staging
  myproject.deploy production --force
EOF
        return 0
    fi
    
    # Your function logic
    local environment="${1:-staging}"
    echo "Deploying to ${environment}..."
}
```

---

## Advanced Plugin Features

### Configuration Variables

Use plugin-specific configuration variables:

```bash
# In your plugin
function myproject.setup() {
    # Define default configuration
    export MYPROJECT_DOCKER_IMAGE="${MYPROJECT_DOCKER_IMAGE:-myapp:latest}"
    export MYPROJECT_DEPLOY_DIR="${MYPROJECT_DEPLOY_DIR:-/opt/myproject}"
    
    echo "Configuration:"
    echo "  Docker Image: $MYPROJECT_DOCKER_IMAGE"
    echo "  Deploy Directory: $MYPROJECT_DEPLOY_DIR"
}

# Users can override in their chief config
# MYPROJECT_DOCKER_IMAGE="myapp:v2.0"
# MYPROJECT_DEPLOY_DIR="/custom/path"
```

### Tab completion for your commands

`chief.complete <command> <word>...` makes Tab offer those words after your command. Call it in the plugin file, after the function:

```bash
function mytools.vm() { ... }
chief.complete mytools.vm start stop status
```

The `--options` in its help text (or in its `case` patterns) complete too when you type `-`, and so do the words you give that start with `-` (use that for short options, or ones a helper function handles). The words are offered at every position after the command, except ones already typed on the line, so Tab never repeats a word. It only takes effect when completion is on (`chief.config set completion true`, Bash 4+); that's Chief's setting, so your plugin needs no switch of its own. It still applies after `chief.reload`.

### Interactive Features

Create interactive functions using Chief's built-in utilities:

```bash
function myproject.interactive_deploy() {
    # Use Chief's confirmation utility
    if chief.etc_ask-yes-or-no "Deploy to production?"; then
        echo "Deploying..."
        myproject.deploy production
    else
        echo "Deployment cancelled"
    fi
}

function myproject.select_environment() {
    echo "Select environment:"
    select env in staging production development; do
        case $env in
            staging|production|development)
                myproject.deploy "$env"
                break
                ;;
            *)
                echo "Invalid selection"
                ;;
        esac
    done
}
```

### Progress Indicators

Chief has two progress helpers, both in the core library (always loaded), and both behave well everywhere: no animation when output goes to a pipe, a file or CI (or `NO_COLOR` is set), lines fit the terminal width, and no `[1] 12345` job notices.

#### One command: `chief.etc_spinner` / `__chief_spin`

Runs a command with a spinner, then clears the line. Arguments: the message to show, the command (as one string), and the **name** of a variable, without `$`, that receives everything the command printed (read it afterwards as `$name`). `chief.etc_spinner` is the documented command (in the `etc` plugin); `__chief_spin` is the core function behind it, with the same arguments. Use `__chief_spin` in a plugin that must work even when someone turns the `etc` plugin off. Everything the command printed (stdout and stderr) goes into the variable you name, and the command's exit code is returned.

```bash
function myproject.sync() {
    local output
    if chief.etc_spinner "Syncing files..." "rsync -a src/ dst/" output; then
        echo "Synced."
    else
        echo "Sync failed:"; echo "$output"
        return 1
    fi
}
```

`--legacy` gives the original look, `Syncing files... [|]` turning through `| / - \`:

```bash
chief.etc_spinner --legacy "Syncing files..." "rsync -a src/ dst/" output   # then: echo "$output"
```

The command runs in a subshell, so variables it sets don't reach your function; read what you need from its output.

#### Several steps: the step progress helpers

For a command made of named steps, show each one as it happens: `✓` done, a spinner while running, `↷` skipped, `✗` failed with the reason, then a summary. Finished steps print once and are never redrawn.

```bash
function myproject.deploy() {
    __chief_steps_begin "Deploying myproject" "Build" "Run tests" "Upload" "Restart service"

    __chief_steps_exec make build || { __chief_steps_fail "build failed"; __chief_steps_show_log; return 1; }
    __chief_steps_done "ok"

    __chief_steps_exec make test || { __chief_steps_fail "tests failed"; __chief_steps_show_log; return 1; }
    __chief_steps_done "all passed"

    __chief_steps_start
    if ! __chief_steps_ask "Upload to production?"; then
        __chief_steps_fail "stopped" "Nothing was uploaded."; return 1
    fi
    __chief_steps_exec scp build/app.tar.gz prod:/srv/ || { __chief_steps_fail "upload failed"; __chief_steps_show_log; return 1; }
    __chief_steps_done "app.tar.gz"

    __chief_steps_start
    __chief_steps_skip "already running the new build"

    __chief_steps_end "Deployed" "Host  prod" "Build $(git rev-parse --short HEAD)"
}
```

| Call | What it does |
|------|--------------|
| `__chief_steps_begin "Title" "Step 1" "Step 2" ...` | Prints the title; declares the steps in order |
| `__chief_steps_start [detail]` | Starts the next step (spinner in a terminal) |
| `__chief_steps_exec <command> [args...]` | Starts the next step if needed and runs the command with a spinner; its output goes to a log. Returns the command's exit code |
| `__chief_steps_done [detail]` / `__chief_steps_skip [reason]` | Finishes the current step with `✓` / `↷` |
| `__chief_steps_fail "reason" [hint...]` | Finishes it with `✗`, prints the hints, returns 1 |
| `__chief_steps_show_log [lines]` | Prints the end of the last command's output (after a failure) |
| `__chief_steps_ask "Question?" [preview]` | Asks y/N on the current step; returns 0 for yes. `CHIEF_STEPS_ASSUME_YES=1` (for example from a `--yes` option) answers yes |
| `__chief_steps_tick [detail]` | Advances the spinner and updates the detail, for your own polling loops |
| `__chief_steps_would [detail]` | Marks the next step `○ Would:` for a `--dry-run` |
| `__chief_steps_note "text"` | Prints a line that stays, such as a problem found |
| `__chief_steps_end ["Summary title" [line...]]` | Finishes and prints a summary |
| `__chief_steps_cleanup` | Removes the run's log. `__chief_steps_end` does this; call it yourself when you stop early (after `__chief_steps_fail` and `__chief_steps_show_log`) |

Commands given to `__chief_steps_exec` run without the terminal (so stray output can't disturb the display); shell functions keep it, so password prompts inside them still work. Ctrl+C during a run (or during `chief.etc_spinner` / `__chief_spin`) stops the running command, marks the step interrupted, removes the temp files and restores the shell's previous Ctrl+C handling; you don't need to handle it yourself. `chief.release publish` (maintainers) is a full example.

---

## Team Plugin Development

### Plugin Repository Structure

For team collaboration, organize plugins in a Git repository:

```
my-team-plugins/
├── README.md
├── devops_chief-plugin.sh      # DevOps tools
├── frontend_chief-plugin.sh    # Frontend workflows
├── backend_chief-plugin.sh     # Backend utilities
├── testing_chief-plugin.sh     # Testing helpers
└── shared/
    ├── .chief_shared-vault     # Team secrets (encrypted)
    └── common.sh               # Shared utilities
```

### Team Plugin Example

```bash
#!/usr/bin/env bash
# DevOps Team Plugin

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: $(basename "${BASH_SOURCE[0]}") must be sourced, not executed."
  exit 1
fi

echo "Team DevOps plugin loaded"

# Load shared utilities if available
if [[ -f "${CHIEF_CFG_PLUGINS_PATH}/shared/common.sh" ]]; then
    source "${CHIEF_CFG_PLUGINS_PATH}/shared/common.sh"
fi

function devops.deploy() {
    local environment="${1:-staging}"
    local app_name="${2:-main-app}"
    
    echo "Deploying ${app_name} to ${environment}..."
    
    # Use team-specific deployment logic
    case "$environment" in
        staging)
            kubectl apply -f "k8s/staging/${app_name}.yaml"
            ;;
        production)
            if chief.etc_ask-yes-or-no "Deploy ${app_name} to PRODUCTION?"; then
                kubectl apply -f "k8s/production/${app_name}.yaml"
            fi
            ;;
        *)
            echo "Unknown environment: $environment"
            return 1
            ;;
    esac
}

function devops.logs() {
    local app_name="${1:-main-app}"
    local environment="${2:-staging}"
    
    echo "Fetching logs for ${app_name} in ${environment}..."
    kubectl logs -f "deployment/${app_name}" -n "${environment}"
}

function devops.status() {
    echo "📊 Team infrastructure status:"
    echo "Staging:"
    kubectl get pods -n staging
    echo "Production:"
    kubectl get pods -n production
}
```

### Shared Vault Integration

Include encrypted team secrets:

```bash
function devops.load_secrets() {
    local secrets_file="${CHIEF_CFG_PLUGINS_PATH}/.chief_shared-secrets"
    
    if [[ -f "$secrets_file" ]]; then
        echo "Loading team secrets..."
        chief.secrets load "$secrets_file"
    else
        echo "Team secrets file not found: $secrets_file"
    fi
}

# Auto-load secrets when plugin loads
devops.load_secrets
```

---

## Plugin Development Examples

### Example 1: Docker Workflow Plugin

```bash
#!/usr/bin/env bash
# Docker workflow plugin

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: $(basename "${BASH_SOURCE[0]}") must be sourced, not executed."
  exit 1
fi

echo "Docker workflow plugin loaded"

function docker.build() {
    local tag="${1:-latest}"
    local dockerfile="${2:-Dockerfile}"
    
    if [[ ! -f "$dockerfile" ]]; then
        echo "Error: Dockerfile not found: $dockerfile"
        return 1
    fi
    
    echo "Building Docker image with tag: $tag"
    docker build -t "$tag" -f "$dockerfile" .
}

function docker.cleanup() {
    echo "Cleaning up Docker resources..."
    docker system prune -f
    docker volume prune -f
    docker image prune -a -f
}

function docker.logs() {
    local container="${1}"
    
    if [[ -z "$container" ]]; then
        echo "Available containers:"
        docker ps --format "table {% raw %}{{.Names}}\t{{.Image}}\t{{.Status}}{% endraw %}"
        return 1
    fi
    
    docker logs -f "$container"
}

function docker.shell() {
    local container="${1}"
    local shell="${2:-bash}"
    
    if [[ -z "$container" ]]; then
        echo "Available containers:"
        docker ps --format "table {% raw %}{{.Names}}\t{{.Image}}\t{{.Status}}{% endraw %}"
        return 1
    fi
    
    docker exec -it "$container" "$shell"
}
```

### Example 2: Project Management Plugin

```bash
#!/usr/bin/env bash
# Project management plugin

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: $(basename "${BASH_SOURCE[0]}") must be sourced, not executed."
  exit 1
fi

echo "Project management plugin loaded"

# Configuration
PROJECT_BASE_DIR="${PROJECT_BASE_DIR:-$HOME/projects}"

function project.new() {
    local name="${1}"
    
    if [[ -z "$name" ]]; then
        echo "Usage: project.new <project-name>"
        return 1
    fi
    
    local project_dir="${PROJECT_BASE_DIR}/${name}"
    
    if [[ -d "$project_dir" ]]; then
        echo "Project already exists: $project_dir"
        return 1
    fi
    
    echo "Creating new project: $name"
    mkdir -p "$project_dir"
    cd "$project_dir"
    
    # Initialize git
    git init
    
    # Create basic structure
    mkdir -p {src,tests,docs}
    echo "# $name" > README.md
    echo "node_modules/" > .gitignore
    
    echo "Project created: $project_dir"
}

function project.list() {
    echo "Available projects:"
    if [[ -d "$PROJECT_BASE_DIR" ]]; then
        find "$PROJECT_BASE_DIR" -maxdepth 1 -type d -not -path "$PROJECT_BASE_DIR" | sort
    else
        echo "No projects directory found: $PROJECT_BASE_DIR"
    fi
}

function project.go() {
    local name="${1}"
    
    if [[ -z "$name" ]]; then
        project.list
        return 1
    fi
    
    local project_dir="${PROJECT_BASE_DIR}/${name}"
    
    if [[ ! -d "$project_dir" ]]; then
        echo "Project not found: $name"
        project.list
        return 1
    fi
    
    cd "$project_dir"
    echo "Switched to project: $name"
}
```

---

## Package layout

Naming and secrets are in [Conventions](conventions.html). The simple form is one file, `<name>_chief-plugin.sh`, in the plugins directory. Chief sources it. Nothing else is required. That layout still loads.

When the plugin needs extra files, use a directory. The plugin file is sourced, not executed. `files/`, `scripts/`, and `templates/` are optional. The loader reads the flat file and `<name>/<name>_chief-plugin.sh`, one level only. It does not walk `files/`, `scripts/`, or `templates/`, and it does not load plugins from those three directories. When the same id exists as both, the package is the one that loads. The plugin id is the text before the first `_` in the filename.

`chief.plugin <name>` and `chief.plugin init <name>` create the directory. An existing flat file stays a flat file. `chief.plugin delete <name>` removes either form, and it asks first.

```
<name>/
  <name>_chief-plugin.sh
  README.md
  files/
  scripts/
  templates/
```

## Share a plugin

A user plugin is shared as `<name>-chief-plugin.tgz`. `README.md` inside the package is the usage. Pack archives the whole package directory. A flat plugin may keep the usage beside the file as `<name>.md`; pack stores that as `README.md`.

```bash
chief.plugin pack weather
chief.plugin pack weather -o /tmp/weather-chief-plugin.tgz
chief.plugin pack weather --with ./weather-notes.txt
```

Install from the archive, or from a public GitHub directory that holds one `<name>_chief-plugin.sh` and a `README.md` (or `<name>.md`), plus `files/`, `scripts/`, and `templates/` when the plugin has them. The GitHub clone uses https and does not use your SSH keys. `--path` is the directory inside the repository. Install places the package at `<plugins-dir>/<name>/`.

```bash
chief.plugin install ./weather-chief-plugin.tgz
chief.plugin install https://github.com/example/tools --path plugins/weather
chief.plugin install https://github.com/example/tools/tree/main/plugins/weather
chief.reload
```

Install copies the package into `<plugins-dir>/<name>/` and keeps the usage as `README.md`. It does not commit the files. `--force` replaces a plugin that is already there.

## 🔄 Plugin Management Commands

### Development Workflow

```bash
# Create/edit plugin
chief.plugin myproject

# Reload plugins after changes
chief.reload

# Test your plugin
myproject.deploy staging

# Find where functions are defined
chief.whereis myproject.deploy

# List all plugins
chief.plugin list
```

### Remote Plugin Sync

For team development, set up remote plugin synchronization:

```bash
# Configure remote plugins in chief.config
chief.config set PLUGINS_TYPE "remote"
chief.config set PLUGINS_GIT_REPO "git@github.com:yourteam/bash-plugins.git"
chief.config set PLUGINS_PATH "$HOME/team_plugins"

# Update plugins from remote repository
chief.plugin update
```

---

## 🧪 Testing Your Plugins

### Basic Testing

```bash
# Test plugin syntax
bash -n ~/chief_plugins/myproject_chief-plugin.sh

# Test plugin loading
source ~/chief_plugins/myproject_chief-plugin.sh
```

### Function Testing

```bash
function test_myproject_deploy() {
    echo "Testing myproject.deploy..."
    
    # Test with valid input
    if myproject.deploy staging; then
        echo "✓ Deploy test passed"
    else
        echo "✗ Deploy test failed"
    fi
    
    # Test with invalid input
    if ! myproject.deploy invalid_env; then
        echo "✓ Error handling test passed"
    else
        echo "✗ Error handling test failed"
    fi
}

# Run tests
test_myproject_deploy
```

---

## Next Steps

- **[Conventions](conventions.html)** - Plugin names, the package skeleton, and where secrets go
- **[Configuration](configuration.html)** - Advanced setup and team collaboration
- **[User Guide](user-guide.html)** - Learn core Chief features
- **[Reference](reference.html)** - Complete command reference

### Resources

- Study built-in plugins for examples: `~/.chief/libs/core/plugins/`
- Use `chief.whereis` to understand how existing functions work
- Check the [plugin template](https://github.com/randyoyarzabal/chief/blob/main/templates/chief_plugin_template.sh) for best practices

---

[← Back to Home](https://chief.randyo.dev/)

---

## Releasing Chief (maintainers)

Release tooling lives in `libs/dev/plugins/` and is **not** part of what users get: it loads only when Chief's own checkout is on the `dev` branch and `CHIEF_CFG_DEV_TOOLS=true`. Release archives leave `libs/dev` out (`.gitattributes`).

One-time setup on your machine:

```bash
chief.config set dev_tools true   # then: chief.reload
gh auth login                     # the release step uses the GitHub CLI
```

Release:

```bash
chief.release status                          # where things stand (read-only)
chief.release pages                           # preview docs/ at http://127.0.0.1:4000 and open it
chief.release notes                           # the dev changelog in less (--glow to render it)
chief.release publish --next v3.2.1 --dry-run # every step, changes nothing
chief.release publish --next v3.2.1           # do it
chief.release retarget v3.3.0                 # before preparing: this cycle releases v3.3.0 instead
```

`chief.release pages -?` points here for the home page clips. The recording steps are [Demo animations](#demo-animations) below.

`chief.release publish` runs: checks → bump VERSION, release notes and badges → commit "Release vX.Y.Z" and push dev → open the dev → main pull request → wait for CI → merge → tag → GitHub release (notes from `release-notes/vX.Y.Z.md`) → merge main back into dev → start the `--next` dev version → commit and push dev. It asks before every push, merge and publish, and shows live progress. If it stops, run the same command again; finished steps are skipped.

The test suite runs in CI on the pull request, and the release won't merge unless it passes, so it isn't run on your machine too. Add `--run-tests` to run it locally as well. With `--no-ci` (no CI to wait for) it runs locally instead. `chief.release prepare` always runs it locally.

Waiting for CI on the pull request is skipped when it can't tell you anything new: the "Release vX.Y.Z" commit only bumps the version (`VERSION`, the version in the README and docs, the release notes), the dev commit before it already passed the test workflow, main has no commits dev lacks, and main's branch rules (classic or ruleset) don't require status checks. The step then reads `↷ Wait for CI (not needed: dev's CI passed on <sha>…)`. If any of those doesn't hold, it waits as before. `--wait-ci` always waits.

To review the release commit before going public, run `chief.release prepare` first, then `chief.release publish` when ready.

If `main` requires an approving review and you maintain the repo alone, the merge step stops and says so. Re-run with `--admin` to merge with your admin rights: `chief.release publish --next v3.2.1 --admin`.

**Changing the version a cycle releases.** `--next` sets the next dev version (for example `v3.2.1-dev`). If you later decide that cycle should be `v3.3.0`, run `chief.release retarget v3.3.0` before preparing the release (`chief.release status` names it). It renames the release notes (keeping what you wrote), updates `VERSION` and the Dev Branch badge, then commits only those files and pushes dev, asking first:

```bash
chief.release retarget v3.3.0 --dry-run   # what it would change
chief.release retarget v3.3.0             # do it
```

### Demo animations

The home page clips are [VHS](https://github.com/charmbracelet/vhs) tapes. The tapes, the demo shell, and the gifs live in `docs/assets/`:

| Clip | Tape | Gif |
|------|------|-----|
| Install | `chief-demo-install.tape` | `chief-demo-install.gif` |
| Banner | `chief-demo-banner.tape`, then `chief-demo-indicators.tape` | `chief-demo-banner.gif`, then `chief-demo-indicators.gif` |
| Prompt | `chief-demo-prompt.tape`, `chief-demo-styles.tape`, `chief-demo-gallery.tape` (a still: its last frame is `chief-prompt-styles.png`), then `chief-demo-legend.tape` | `chief-demo-prompt.gif`, `chief-demo-styles.gif`, `chief-prompt-styles.png`, then `chief-demo-legend.gif` |
| Settings | `chief-demo-list.tape` | `chief-demo-list.gif` |
| README | `chief-demo-hero.tape` | `chief-demo-hero.gif` |
| Updates | `chief-demo-update.tape` | `chief-demo-update.gif` |
| Plugins | `chief-demo-plugins.tape` | `chief-demo-plugins.gif` |
| Help | `chief-demo-help.tape` | `chief-demo-help.gif` |
| Commands | `chief-demo-commands.tape` | `chief-demo-commands.gif` |
| Secrets | `chief-demo-secrets.tape` | `chief-demo-secrets.gif` |
| Profile and config | `chief-demo-profile.tape` | `chief-demo-profile.gif` |
| Plugin repo | `chief-demo-repo.tape` | `chief-demo-repo.gif` |

`chief-demo-shell.sh` is the Chief prompt for every clip except Install: the chief style on two lines, as a made-up login (`CHIEF_DEMO_STYLE` picks another style). The Install clip ends by starting Chief and setting the chief style; it clones `main`, so render it only when `main` has the chief style. `chief-demo-update-setup.sh` builds the throwaway checkout for the Updates clip. `chief-demo-secrets-setup.sh` builds a throwaway plugins repo with `.chief_shared-secrets`. `chief-demo-shared-setup.sh` points `chief.config profile` and `chief.config shared` at a throwaway plugins directory and prints each file with `cat`. `chief-demo-styles-setup.sh` (README, Prompt, Settings) sets a made-up login, the right side, the PS0 timer, Tab completion, and a throwaway config copy for `chief.config set`. `chief-demo-prompt-setup.sh` (Prompt features) makes a throwaway git checkout, shown as `~/project`, under `/tmp/riley-home`, so the clip can make the git marks, an exit code and the time taken appear. `chief-demo-list-setup.sh` adds a throwaway shared settings file for `chief.config list`. `chief-demo-gallery.sh` prints each style's prompt once for the still. `chief-demo-hero-setup.sh` (README) adds made-up secrets, a made-up `ship` plugin and a local remote to the Secrets sandbox, so the clip can edit and push the secrets and run `chief.git_commit`. `chief-demo-banner-setup.sh` uses a throwaway config copy so the clip can run `chief.config set banner_style compact`.  Those scripts are sourced inside `Hide`. Every tape sets `Set FontFamily "MesloLGLDZ Nerd Font Mono"` and `Env LANG "en_US.UTF-8"`; without UTF-8, ✓/✘ and ❯ fall back to ASCII.

The Help tape is Rows 42 after help wraps to 80 columns. The Banner tape is Rows 28 (full logo, the `chief.config set` output, then the compact logo). The Secrets tape is Rows 14: status for `.chief_shared-secrets`, then a load of that file. The Profile and config tape is Rows 54: `chief.config profile`, then `chief.config shared`. Each prints the file and leaves it unchanged.

Preview with `chief.release pages` at http://127.0.0.1:4000; it opens the browser, and stops a preview already running first (`--no-open` keeps the browser closed). Jekyll does not need a restart for a new gif or a markdown edit. The browser does. After you replace a gif, change the `?v=` on that image in `docs/index.md` so the browser loads the new file.

Do not commit `docs/Gemfile`, `docs/Gemfile.lock`, `docs/vendor`, or `docs/.bundle`. `chief.release pages` writes those for the preview.

**Re-render.** Run this from the repo root. Homebrew `ffmpeg` must be on that `PATH` (VHS reports that ffmpeg is missing when it is not). VHS 2.0 only accepts `Set Shell bash`. The shell is already `--noprofile --norc`, so each tape sources its setup inside `Hide`, then `clear`, then `Show`.

One tape:

```bash
env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" /opt/homebrew/bin/vhs docs/assets/chief-demo-styles.tape
```

Every tape, same command:

```bash
env -u NO_COLOR PATH="/opt/homebrew/bin:$PATH" bash -c '
  for tape in docs/assets/chief-demo-*.tape; do
    /opt/homebrew/bin/vhs "$tape" || exit 1
  done
'
```

`Sleep` is wall-clock from when it is issued. It does not wait for the command to finish. A clone that outlasts the sleep is cut off. The Install tape waits for `Installation script finished` and then sleeps 8 seconds so the summary stays on screen.

**Shared recording rules.** MesloLGLDZ Nerd Font Mono 16, Columns 80, Padding 16 (the prompt clips: 18, 72, 20). Set `Rows` to the text plus the prompt: the Chief prompt is two lines, the Install prompt is one. Leave a `Sleep` at the end so the result can be read. Words wrap on spaces. Do not widen `Columns` to avoid a wrap. A command longer than 80 columns wraps on a space. A token with no space, such as the install URL, breaks at column 80. Public commands only. No `__` functions on screen. `env -u NO_COLOR` keeps the Chief colors. Quote a tape string that contains an apostrophe with backticks (`Type \`...\``). A double-quoted tape string ends at the apostrophe.

**Identity.** Chief-prompt clips use login `riley`, host `devbox`, prompt `riley@devbox`. The demo shell sets `CHIEF_HOST=devbox` and replaces `\u` with `riley`. User plugins enabled: `tf`, `helm`, `ship`, `logs`. Disabled: `scan` (`CHIEF_CFG_PLUGINS_DISABLED_USER=scan`). The demo alias is `c`, so the personal prefix is not on screen. Never the real login, the real hostname, or this machine's user plugins.

**Install.** This clip only. Do not source the demo shell. The prompt is the plain Mac prompt `devbox:~ riley$`, with no git status. Hide exports `HOME=/tmp/ada-install`, creates `.bash_profile` there, removes any previous sandbox install, `cd`s there, unsets `PROMPT_COMMAND`, and sets `PS1='devbox:\W riley\$ '`. The visible command is the quick-install one-liner, with no `HOME=` prefix and no `--local`: After rendering, re-encode it (the install output scrolls, so the raw gif is large): `ffmpeg -i docs/assets/chief-demo-install.gif -vf "fps=8,split[a][b];[a]palettegen=max_colors=64:stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" /tmp/small.gif`, then copy it back. That keeps it near 300 KB.

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"
```

That command needs the network. It clones Chief from GitHub main into the throwaway home. Rows 24, so the last frame is the installation summary. Confirm the real `~/.bash_profile`, `~/.chief`, and `~/.chief_config.sh` are unchanged after a render.

**Updates.** Throwaway checkout only. The setup script clones this repo under `/tmp/cu` and points that clone's origin at a local bare repo one commit ahead. It does the same for a plugins repo of the demo plugin names. Never fetch or pull the real `~/.chief` checkout or the real plugins repo. The visible commands are `chief.update` (answer `y`) and `chief.plugin update`. The setup stubs `chief.reload` so the pull does not reload this machine's config, and it `cd`s to the sandbox twice so `chief.update` does not `cd` back to the real checkout (that path would show in the prompt). The clip is 52 rows: the banner, both pulls (including git's progress lines), and the prompts. The load line lists the demo plugins in alphabetical order (`helm`, `logs`, `ship`, `tf`, with `scan` off). After `chief.plugin update` the prompt is in the throwaway plugins directory, `/tmp/cu/plug`.

**Secrets.** Only the throwaway file under `/tmp/riley`. Never call `chief.secrets status` or `chief.secrets load` with no file argument. With no file, those commands use this machine's secrets.

---

[← Back to Home](https://chief.randyo.dev/)
