---
layout: default
title: Chief
description: "Transform your terminal experience with organized bash functions, aliases, and a powerful plugin system."
permalink: /
---

# Chief

[![GitHub release](https://img.shields.io/badge/Download-Release%20v3.3.0-green.svg?style=social)](https://github.com/randyoyarzabal/chief/releases/latest) [![Documentation](https://img.shields.io/badge/Documentation-blue)](https://chief.randyo.dev)

**Bash Plugin Manager & Terminal Enhancement Tool**

Chief is a Bash library for your functions, aliases, and tools. One command installs it. A dedicated plugins repo is optional: add `--repo` to that same install, or run `chief.plugin repo` on a host that already has Chief. Shared settings and the start-up profile are `chief.shared config` and `chief.shared profile`. Restart the terminal and the other hosts pick them up.

It loads only in Bash, so zsh and the rest of your shell setup stay as they are. The prompt, extra plugins, and shared secrets are opt-in. Destructive commands take `-n` to preview. `chief.uninstall` removes Chief and leaves the rest of the shell. Updates offer to pull. They do not update silently.

<div class="chief-switch">
<input checked id="chief-show-demos" name="chief-show" type="radio">
<input id="chief-show-install" name="chief-show" type="radio">
<input id="chief-show-shared" name="chief-show" type="radio">
<input id="chief-show-secrets" name="chief-show" type="radio">
<input id="chief-show-docs" name="chief-show" type="radio">
<div class="chief-tabs" role="tablist" aria-label="Topics">
<label for="chief-show-demos">Demos</label>
<label for="chief-show-install">Install</label>
<label for="chief-show-shared">Shared repo</label>
<label for="chief-show-secrets">Secrets</label>
<label for="chief-show-docs">Docs</label>
</div>
<div class="chief-panel chief-panel-demos">
<p>Pick a feature.</p>
<div class="chief-switch chief-demos">
<input checked id="chief-demo-install" name="chief-demo" type="radio">
<input id="chief-demo-banner" name="chief-demo" type="radio">
<input id="chief-demo-multiline" name="chief-demo" type="radio">
<input id="chief-demo-prompt" name="chief-demo" type="radio">
<input id="chief-demo-update" name="chief-demo" type="radio">
<input id="chief-demo-plugins" name="chief-demo" type="radio">
<input id="chief-demo-help" name="chief-demo" type="radio">
<input id="chief-demo-commands" name="chief-demo" type="radio">
<input id="chief-demo-secrets" name="chief-demo" type="radio">
<input id="chief-demo-profile" name="chief-demo" type="radio">
<input id="chief-demo-repo" name="chief-demo" type="radio">
<div class="chief-tabs" role="tablist" aria-label="Demo features">
<label for="chief-demo-install">Install</label>
<label for="chief-demo-banner">Banner</label>
<label for="chief-demo-multiline">Prompt</label>
<label for="chief-demo-prompt">Git prompt</label>
<label for="chief-demo-update">Updates</label>
<label for="chief-demo-plugins">Plugins</label>
<label for="chief-demo-help">Help</label>
<label for="chief-demo-commands">Commands</label>
<label for="chief-demo-secrets">Secrets</label>
<label for="chief-demo-profile">Profile and config</label>
<label for="chief-demo-repo">Plugin repo</label>
</div>
<div class="chief-panel chief-panel-install">
<h2>Install</h2>
<p>One command installs Chief. It downloads the installer and runs it. The git-aware prompt is already on in the template, so the installer does not ask about it.</p>
<pre><code>bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"</code></pre>
<p><img src="{{ '/assets/chief-demo-install.gif' | relative_url }}?v=6" alt="Quick install from the plain shell, before Chief is loaded"></p>
</div>
<div class="chief-panel chief-panel-banner">
<h2>Banner</h2>
<p><code>chief.banner</code> prints the Chief logo, the version, and a short status line. The full logo is the default. Compact is the shorter logo. The status names the command alias and how many plugins are on.</p>
<pre><code>chief.banner
chief.config-set banner_style compact
chief.config-set banner_style full</code></pre>
<p><img src="{{ '/assets/chief-demo-banner.gif' | relative_url }}?v=7" alt="Chief banner in the full style, then the compact style"></p>
<div class="chief-note">
<p class="chief-note-label">Note. Optional, not part of this clip.</p>
<p>The banner also prints by itself when a terminal starts, and that is on by default. <code>banner false</code> hides it there, and <code>banner_indicators</code> chooses the status items (alias, plugins, tracking, and secrets; an empty value leaves the logo and version).</p>
<pre><code>chief.config-set banner false
chief.config-set banner_indicators "alias plugins tracking secrets"</code></pre>
</div>
</div>
<div class="chief-panel chief-panel-multiline">
<h2>Prompt</h2>
<p>Turn Chief's prompt on, then put the prompt character on its own line. It starts as one line and becomes two.</p>
<pre><code>chief.config-set prompt true
chief.config-set multiline_prompt true</code></pre>
<p><img src="{{ '/assets/chief-demo-multiline.gif' | relative_url }}?v=7" alt="Single-line Chief prompt, then the two-line prompt after multiline is enabled"></p>
<div class="chief-note">
<p class="chief-note-label">Note. Optional, not part of this clip.</p>
<p>The prompt is on by default, in color, and it shows the full path. <code>short_path true</code> shows only the current directory name, and <code>colored_prompt false</code> turns the colors off; both take effect in the next terminal.</p>
<pre><code>chief.config-set short_path true
chief.config-set colored_prompt false</code></pre>
</div>
</div>
<div class="chief-panel chief-panel-prompt">
<h2>Git prompt</h2>
<p>Chief can put the git branch and a short status in your prompt. The colors are the same ones Chief uses for help and status. <code>chief.git_legend</code> explains the marks: whether the branch matches the remote, and whether files are staged, changed, stashed, or untracked.</p>
<pre><code>chief.config-set git_prompt true
chief.git_legend</code></pre>
<p><img src="{{ '/assets/chief-demo-prompt.gif' | relative_url }}?v=5" alt="Colored prompt in the home directory, then in the Chief checkout with the git branch"></p>
<p>Outside a git checkout the prompt has no branch. After you change into the Chief checkout, the prompt shows the branch.</p>
<p><img src="{{ '/assets/chief-demo-legend.gif' | relative_url }}?v=5" alt="chief.git_legend explaining git prompt colors and symbols"></p>
<div class="chief-note">
<p class="chief-note-label">Note. Optional, not part of this clip.</p>
<p>Branch status is on by default. Its colors are a separate switch, <code>colored_prompt</code>, also on by default. Set that to false and the branch marks stay, in plain text, starting in the next terminal.</p>
<pre><code>chief.config-set colored_prompt false</code></pre>
</div>
</div>
<div class="chief-panel chief-panel-update">
<h2>Updates</h2>
<p><code>chief.update</code> checks the Chief checkout and pulls when its branch is behind. <code>chief.plugin update</code> does the same for a shared plugins repo.</p>
<pre><code>chief.update
chief.plugin update</code></pre>
<p><img src="{{ '/assets/chief-demo-update.gif' | relative_url }}?v=6" alt="chief.update and chief.plugin update"></p>
<div class="chief-note">
<p class="chief-note-label">Note. Optional, not part of this clip.</p>
<p>Both automatic checks are off by default. Turn one on and a new terminal looks for updates and offers to pull, without updating silently; a current checkout stays quiet, and the plugin check runs only when plugins come from a git repo.</p>
<pre><code>chief.config-set check_updates true
chief.config-set plugins_check_updates true</code></pre>
</div>
</div>
<div class="chief-panel chief-panel-plugins">
<h2>Plugins</h2>
<p>Plugins group commands. Core plugins ship with Chief. AWS, OpenShift, and Vault stay off until you enable them. Contrib plugins, such as <code>ddc</code> and <code>kvm</code>, stay off until <code>chief.plugin enable contrib.&lt;name&gt;</code>. Your own plugins live in the plugins directory.</p>
<pre><code>chief.plugin status</code></pre>
<p><img src="{{ '/assets/chief-demo-plugins.gif' | relative_url }}?v=5" alt="chief.plugin status listing enabled and disabled plugins"></p>
<p><code>chief.plugin status</code> lists what is on and what is off for core, contrib, and user plugins. It does not enable or disable anything.</p>
</div>
<div class="chief-panel chief-panel-help">
<h2>Command help</h2>
<p>Every command prints its own help. <code>-?</code> and <code>--help</code> show the usage, what the command does, and an example, with the same color-coded labels: usage, description, arguments, options, and examples. Help wraps on spaces so a line stays inside the terminal.</p>
<pre><code>chief.plugin repo --help</code></pre>
<p><img src="{{ '/assets/chief-demo-help.gif' | relative_url }}?v=7" alt="Color-coded help for chief.plugin repo, wrapped to the terminal width"></p>
</div>
<div class="chief-panel chief-panel-commands">
<h2>Commands</h2>
<p><code>chief.help commands</code> lists the built-in commands, each with a one-line description.</p>
<pre><code>chief.help commands</code></pre>
<p><img src="{{ '/assets/chief-demo-commands.gif' | relative_url }}?v=5" alt="chief.help commands listing built-in Chief commands"></p>
</div>
<div class="chief-panel chief-panel-secrets">
<h2>Secrets</h2>
<p><code>chief.secrets_file-edit</code> and <code>chief.secrets_file-load</code> with no arguments use the only secrets file and do not ask. When that file is <code>.chief_shared-secrets</code> in the plugins repo, the same secrets are on every host that uses the repo. Edit asks only when more than one file exists. The clip names <code>--shared</code>.</p>
<pre><code>chief.secrets_file-edit
chief.secrets_file-load</code></pre>
<p><code>chief.secrets_password-status --shared</code> shows where the password will come from. <code>chief.secrets_file-load --shared</code> loads the file.</p>
<p><img src="{{ '/assets/chief-demo-secrets.gif' | relative_url }}?v=10" alt="Password status for .chief_shared-secrets, then loading that shared file"></p>
<div class="chief-note">
<p class="chief-note-label">Note. Optional, not part of this clip.</p>
<p>Loading at start-up is off by default. <code>secrets_load true</code> loads every secrets file when an interactive terminal starts (a saved password, or it asks), <code>saved</code> loads only files that already have a saved password and never asks, and <code>secrets_load_noninteractive true</code> does that for scripts, also off and never asking. Personal is <code>users/&lt;you&gt;/secrets</code> in that repo, local is <code>~/.chief_user-secrets</code> and stays on this host, and any other path is a name you pass yourself.</p>
<pre><code>chief.config-set secrets_load true
chief.config-set secrets_load saved
chief.config-set secrets_load_noninteractive true</code></pre>
</div>
</div>
<div class="chief-panel chief-panel-profile">
<h2>Profile and config</h2>
<p>A <code>chief.host_is</code> test goes in either shared file. <code>!</code> negates. A name with no <code>@</code> is a host. <code>login@host</code>, <code>*</code>, and <code>?</code> match a login or a pattern. This shell is devbox, so the clip uses that name.</p>
<pre><code>chief.host_is devbox &amp;&amp; echo "this host's block runs"
chief.host_is 'build-*' || echo "build hosts are skipped"
if ! chief.host_is 'build-*'; then echo "every other host would run this"; fi</code></pre>
<p><img src="{{ '/assets/chief-demo-profile.gif' | relative_url }}?v=6" alt="chief.host_is running a block on this host, skipping build hosts, and running everywhere else"></p>
<p><code>.chief_shared-profile.sh</code> is start-up code: exports, PATH, aliases, and functions. <code>chief.shared profile</code> edits it. The file runs before the banner. <code>chief.on_startup</code> queues a command, and Chief runs it after the banner.</p>
<p><code>.chief_shared-config.sh</code> is settings. <code>chief.shared config</code> edits it. Where the repo is, and <code>CHIEF_CFG_USER</code>, stay in each host's own config.</p>
<p>Closing the editor with no changes asks nothing.</p>
<pre><code>chief.shared profile
chief.shared config</code></pre>
</div>
<div class="chief-panel chief-panel-repo">
<h2>Plugin repo</h2>
<p><code>chief.plugin repo</code> clones a plugins repository and points this host's config at the shared settings and the shared profile inside it. A dedicated Chief plugins repo keeps those files at the repo root, so this command does not pass <code>--path</code>.</p>
<pre><code>chief.plugin repo git@github.com:yourusername/my-plugins.git --user riley</code></pre>
<p><img src="{{ '/assets/chief-demo-repo.gif' | relative_url }}?v=5" alt="chief.plugin repo adopting a local repository with shared settings and a shared profile"></p>
<p>Pass <code>--path</code> only when Chief's files are a subfolder of a repo that also holds other things, for example <code>--path bash/plugins</code>.</p>
</div>
</div>
</div>
<div class="chief-panel chief-panel-install">
<h2>Install</h2>
<h3>One host</h3>
<pre><code>bash -c "$(curl -fsSL \
  https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"</code></pre>
<p>For the development version (may be unstable), use <code>refs/heads/dev</code> instead of <code>refs/heads/main</code>.</p>
<p><strong>That's it.</strong> Restart your terminal.</p>
<h3>30-Second Demo</h3>
<pre><code># See what's available
chief.help

# See available user and core plugin tools
chief.help plugins

# Find any function, alias or environment variable
chief.whereis git_status

# Create a custom function
chief.plugin mytools</code></pre>
<h3>Disconnected Installation</h3>
<p>For environments without git connectivity, you can install Chief from local files:</p>
<pre><code># 1. Download Chief manually (on a connected machine)
git clone https://github.com/randyoyarzabal/chief.git
cd chief

# 2. Transfer the entire directory to your disconnected system

# 3. Install from local files
./tools/install.sh --local

# 4. Optional: Install to custom location
./tools/install.sh --local --path /opt/chief</code></pre>
<p>Benefits of disconnected installation:</p>
<ul>
<li>No internet required during installation</li>
<li>Complete transparency. All files are visible before installation</li>
<li>Security compliant. Suitable for restricted environments</li>
<li>Manual update control. Updates require explicit file replacement</li>
</ul>
<p>The <code>--branch</code> option is ignored with <code>--local</code> installations, since the files come from the local directory, not Git.</p>
<h3>Safe for Everyone</h3>
<ul>
<li><strong>Zsh and Oh My Zsh.</strong> Chief loads only in Bash, so that setup stays as it is.</li>
<li><strong>Oh My Bash, Starship, or your own prompt.</strong> Chief leaves the prompt alone. Opt in to Chief's with <code>chief.config-set prompt true</code>, or keep the one you have.</li>
<li><strong>Easy removal.</strong> <code>chief.uninstall</code> removes Chief and leaves the rest of your shell setup.</li>
<li><strong>Dry-run.</strong> Destructive commands take <code>--dry-run</code> or <code>-n</code>, so you can preview them first.</li>
<li><strong>Updates.</strong> <code>chief.update</code> and <code>chief.plugin update</code> offer to pull. They do not update silently. A new terminal can do the same check. It is off until you turn it on.</li>
<li><strong>Opt-in extras.</strong> AWS, OpenShift, Vault, and contrib plugins stay off until you enable them. SSH keys stay unloaded until you turn that on.</li>
</ul>
</div>
<div class="chief-panel chief-panel-shared">
<h2>Shared repo</h2>
<h3>The same Chief on every host</h3>
<p>This is the setup that travels. Best practice is a dedicated Chief plugins repo: plugins, Chief settings, the start-up profile, and the shared secrets file live at the repo root. Do not pass <code>--path</code> or <code>--repo-path</code>. Turn an opt-in feature on once in the shared settings, such as the <code>kvm</code> or <code>ddc</code> contrib plugins, and every host that uses the repo has it. A line that belongs on one machine goes in <code>if chief.host_is my-laptop; then ...; fi</code>.</p>
<p><strong>This host has no Chief.</strong> Leave <code>--repo-path</code> out when the files sit at the repo root. The <code>--</code> gives <code>--repo</code> to the installer. <code>--repo</code> is new in v3.2.1; until that release, the install line uses the dev branch.</p>
<pre><code>bash -c "$(curl -fsSL \
  https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/dev/tools/install.sh)" -- \
  --repo git@github.com:yourusername/my-plugins.git</code></pre>
<p><strong>This host already has Chief.</strong> Same repo. This switches it onto the shared settings and profile.</p>
<pre><code>chief.plugin repo git@github.com:yourusername/my-plugins.git</code></pre>
<p>A plugins folder that is not already a clone of that repo is moved to <code>&lt;dir&gt;_backup_&lt;timestamp&gt;</code> first. Running it again with the same repo and user reports <strong>Already using …</strong> and changes nothing.</p>
<p><strong>Once, if the repo has no shared files yet</strong> (on a host that already uses it):</p>
<pre><code>chief.shared profile    # start-up code for every host; offers to commit and push
chief.shared config     # Chief settings for every host; offers to commit and push</code></pre>
<p>Closing the editor with no changes asks nothing. Open a new terminal. The other hosts pick up the shared settings and the profile after that push. A team repo (its plugins folder has a <code>users/</code> folder) adds <code>--user &lt;name&gt;</code> to either command, the same name on every host. One person, one repo, skips <code>--user</code>. <code>--personal</code> edits your copy in <code>users/&lt;you&gt;/</code>. <code>chief.update</code> and <code>chief.plugin update</code> offer to pull. They do not update silently.</p>
<p>Pass <code>--path</code> or <code>--repo-path</code> only when Chief's files are a subfolder of a repo that also holds other things, for example <code>--path bash/plugins</code>.</p>
<table>
<thead><tr><th>In the plugins folder</th><th>What it is</th></tr></thead>
<tbody>
<tr><td><code>*_chief-plugin.sh</code></td><td>your plugins</td></tr>
<tr><td><code>.chief_shared-config.sh</code></td><td>Chief settings for every host</td></tr>
<tr><td><code>.chief_shared-profile.sh</code></td><td>start-up code, a shared <code>~/.bash_profile</code></td></tr>
<tr><td><code>.chief_shared-secrets</code></td><td>encrypted secrets. <code>chief.secrets_file-edit</code> opens this file when it is the only one</td></tr>
</tbody>
</table>
<p>A line that should differ on one machine goes in <code>if chief.host_is my-laptop; then ...; fi</code>. The rest is in <a href="configuration.html#shared-repo-the-same-chief-everywhere">Shared repo</a>.</p>
</div>
<div class="chief-panel chief-panel-secrets">
<h2>Secrets</h2>
<p><code>chief.secrets_file-edit</code> and <code>chief.secrets_file-load</code> with no arguments use the only secrets file and do not ask. When that file is <code>.chief_shared-secrets</code> in the plugins repo, the same secrets are on every host that uses the repo. Edit asks only when more than one file exists. Load with no arguments loads every secrets file that exists, which in that case is the same one. <code>--shared</code>, <code>--personal</code>, <code>--local</code>, and a custom path are only for a different file. Secrets are encrypted.</p>
<pre><code>chief.secrets_file-edit
chief.secrets_file-load</code></pre>
<ul>
<li><code>--shared</code> names <code>.chief_shared-secrets</code>. Use it when more than one file exists, or when you want that file named.</li>
<li><code>--personal</code> is <code>users/&lt;you&gt;/secrets</code> in that repo. Your copy, on every host.</li>
<li><code>--local</code> is <code>~/.chief_user-secrets</code>. This host only. It never enters the repo.</li>
<li>A custom path is only when you pass a file name that is not one of those.</li>
</ul>
<p>The password comes from a password file, else the saved keychain or keyring password, else a prompt. <code>chief.secrets_password-save</code> stores it. <code>chief.secrets_password-status</code> shows where it will come from. <code>chief.secrets_password-remove</code> forgets the saved one.</p>
<p>Anyone with the repo and the password can open the shared file. Anything that must not leave the host belongs in <code>--local</code>. More is in <a href="configuration.html#secrets-shared-and-personal-and-this-host">Secrets</a>.</p>
</div>
<div class="chief-panel chief-panel-docs">
<h2>Docs</h2>
<h3>Key Features</h3>
<ul>
<li><strong>Same Chief on every host.</strong> Shared settings and start-up profile, plus the opt-in features you enable, follow you from one git repo.</li>
<li><strong>Vault System.</strong> Encrypt sensitive environment variables.</li>
<li><strong>Enterprise-Ready Tools.</strong> Built-in OpenShift, SSL/TLS, SSH, AWS, Git, and Python utilities.</li>
<li><strong>Git-Aware Prompts.</strong> Git branch and status in the prompt, when you turn the prompt on.</li>
<li><strong>Instant Discovery.</strong> Find any function with <code>chief.whereis</code>.</li>
<li><strong>Zero Disruption.</strong> Only affects Bash, and does not interfere with existing setups.</li>
<li><strong>Plugin Architecture.</strong> Organize tools into reusable, shareable plugins.</li>
</ul>
<p>A plugin can be one file, <code>&lt;name&gt;_chief-plugin.sh</code>, in the plugins directory. Chief sources it. Nothing else is required. When the plugin needs extra files, use a directory: <code>&lt;name&gt;/&lt;name&gt;_chief-plugin.sh</code>, an optional README, and optional <code>files/</code>, <code>scripts/</code>, and <code>templates/</code>. Chief sources the plugin file and does not load plugins from those three directories. <code>chief.plugin &lt;name&gt;</code> and <code>chief.plugin init &lt;name&gt;</code> create that directory. An existing flat file stays a flat file. <code>chief.plugin delete &lt;name&gt;</code> removes either form, and it asks first.</p>
<h3>Available Plugins</h3>
<p><strong>Discovery &amp; Help</strong></p>
<ul>
<li><code>chief.help</code> — interactive help system with plugin browsing</li>
<li><code>chief.whereis &lt;function&gt;</code> — find any function across all plugins</li>
<li><code>chief.status</code> — banner plus a health summary (functions, plugins, enabled/disabled, secrets loaded in this shell and how)</li>
<li><code>chief.plugin enable|disable|status</code> — turn core, user, and contrib plugins on or off</li>
<li><code>chief.plugin repo</code> — adopt your shared repo on a host in one step (or <code>install.sh --repo</code> on a new one): same plugins, settings, start-up profile, and secrets everywhere, whether it's just you across hosts or a whole team</li>
<li><code>chief.plugin update|root</code> — update remote plugins, or open the plugins directory</li>
</ul>
<p><strong>Secrets Plugin</strong> (5 functions)</p>
<ul>
<li><code>chief.secrets_file-edit</code> — edit an encrypted secrets file (Ansible Vault or GPG)</li>
<li><code>chief.secrets_file-load</code> — load encrypted environment variables into the shell</li>
<li><code>chief.secrets_password-save</code> — save a file's password in the macOS Keychain or Linux keyring (or an obfuscated file) so loading does not prompt</li>
<li><code>chief.secrets_password-status</code> / <code>chief.secrets_password-remove</code> — see where the password comes from; forget a saved one</li>
</ul>
<p><strong>Vault Plugin (HashiCorp)</strong> (3 functions, off by default)</p>
<ul>
<li><code>chief.vault_read-secret</code> — read a secret from HashiCorp Vault KV</li>
<li><code>chief.vault_write-secret</code> — write a secret to HashiCorp Vault KV</li>
<li><code>chief.vault_list-secrets</code> — list keys or paths in HashiCorp Vault KV</li>
</ul>
<p><strong>OpenShift/Kubernetes Plugin</strong> (10 functions, off by default)</p>
<ul>
<li><code>chief.oc_get-all-objects</code> — resource discovery with filtering</li>
<li><code>chief.oc_clean-olm</code> — OLM cleanup with selective targeting</li>
<li><code>chief.oc_clean-replicasets</code> — clean up old replica sets with safety checks</li>
<li><code>chief.oc_show-stuck-resources</code> — troubleshoot stuck resources with auto-fix</li>
<li><code>chief.oc_delete-stuck-ns</code> — force delete terminating namespaces</li>
<li><code>chief.oc_approve-csrs</code> — batch CSR approval with interactive mode</li>
<li><code>chief.oc_login</code> — login with context management</li>
<li><code>chief.oc_vault-kubeadmin</code> — display kubeadmin credentials from Vault</li>
<li><code>chief.oc_whoami</code> — show current user, API server, and console information</li>
<li><code>chief.oc_status</code> — status report across the clusters found in Vault</li>
</ul>
<p><strong>SSL/TLS Plugin</strong> (5 functions)</p>
<ul>
<li><code>chief.ssl_create-ca</code> — create certificate authorities with minimal setup</li>
<li><code>chief.ssl_create-tls-cert</code> — generate TLS certificates signed by your CA</li>
<li><code>chief.ssl_renew-tls-cert</code> — renew existing certificates with smart parameter extraction</li>
<li><code>chief.ssl_view-cert</code> — analyze certificates with multiple display options</li>
<li><code>chief.ssl_get-cert</code> — download certificates from remote servers</li>
</ul>
<p><strong>SSH Plugin</strong></p>
<ul>
<li><code>chief.ssh_load-keys</code> — load your keys into ssh-agent (auto-load at start-up is opt-in)</li>
<li><code>chief.ssh_status</code> — agent keys; with 3 or more loaded, lists hosts that don't pin a key</li>
<li><code>chief.ssh_host-key</code> — pin one key to a host so many loaded keys don't cause "Too many authentication failures"</li>
<li><code>chief.ssh_create-keypair</code> — generate SSH key pairs</li>
<li><code>chief.ssh_get-publickey</code> — extract and display public keys</li>
<li><code>chief.ssh_rm-host</code> — clean known_hosts entries safely</li>
</ul>
<p><strong>System Utilities Plugin</strong> (17 functions)</p>
<ul>
<li><code>chief.etc_create-bootusb</code> — create bootable USB drives safely</li>
<li><code>chief.etc_folder-sync</code> — rsync-based directory synchronization</li>
<li><code>chief.etc_copy-dotfiles</code> — copy configuration files with backup support</li>
<li><code>chief.etc_shared-term-create</code> / <code>-connect</code> — create and join shared tmux sessions</li>
<li><code>chief.etc_chmod-f</code> / <code>-d</code> — file permission management</li>
<li><code>chief.etc_mount-share</code> — network share mounting utilities</li>
<li>File comparison, IP validation, system prompts, and more</li>
</ul>
<p><strong>Git Plugin</strong> (17 functions)</p>
<ul>
<li><code>chief.git_init</code> — initially commit the current directory to a repository</li>
<li><code>chief.git_clone</code> — git cloning with safety checks</li>
<li><code>chief.git_commit</code> — pull, commit, and push (warns on large files)</li>
<li><code>chief.git_reset-soft</code> / <code>-hard</code> — reset operations with dry-run support</li>
<li><code>chief.git_branch</code> — branch management</li>
<li><code>chief.git_config-user</code> — user configuration setup</li>
<li>Tagging, amending, credential caching, and URL management</li>
</ul>
<p><strong>Python Plugin</strong> (4 functions)</p>
<ul>
<li><code>chief.python_create-ve</code> — virtual environment creation and setup</li>
<li><code>chief.python_start-ve</code> — activate virtual environments</li>
<li><code>chief.python_stop-ve</code> — deactivate environments</li>
<li><code>chief.python_ve-dep</code> — install dependencies from requirements.txt</li>
</ul>
<p><strong>AWS Plugin</strong> (2 functions, off by default)</p>
<ul>
<li><code>chief.aws_set-role</code> — switch between AWS IAM roles</li>
<li><code>chief.aws_export-creds</code> — export AWS credentials to the environment</li>
</ul>
<p>The AWS, OpenShift, and Vault plugins need extra tools or accounts, so new installs start with them off. Turn one on with <code>chief.plugin enable core.aws</code> (or <code>core.openshift</code>, <code>core.vault</code>). Optional contrib plugins (such as <code>ddc</code> and <code>kvm</code>) ship with Chief and stay off until <code>chief.plugin enable contrib.&lt;name&gt;</code>.</p>
<h3>Safety First: Dry-Run Examples</h3>
<p>Preview potentially destructive operations safely:</p>
<pre><code># SAFE: Preview what a USB creation would do (before potentially erasing a drive)
chief.etc_create-bootusb -n ubuntu.iso 2

# SAFE: See what files git reset --hard would affect
chief.git_reset-hard -n

# SAFE: Preview file permission changes
chief.etc_chmod-f -n 644 ~/scripts/

# SAFE: Preview OpenShift resource cleanup
chief.oc_clean-olm -n</code></pre>
<h3>Complete Documentation</h3>
<ul>
<li><a href="getting-started.html">Getting Started</a> — installation, setup, and first steps</li>
<li><a href="user-guide.html">User Guide</a> — commands and daily workflows</li>
<li><a href="configuration.html">Configuration</a> — settings and shared repos</li>
<li><a href="reference.html">Reference</a> — command reference and troubleshooting</li>
<li><a href="plugin-development.html">Plugin Development</a> — create and share a plugin</li>
<li><a href="conventions.html">Conventions</a> — name, command prefix, and package layout</li>
</ul>
<h3>Bug Reports &amp; Support</h3>
<p>Found a bug or need help? Create an issue on GitHub: <a href="https://github.com/randyoyarzabal/chief/issues">Report an Issue</a>. When reporting issues, please include:</p>
<ul>
<li>OS version, from <code>uname -a</code></li>
<li>Chief version, from <code>chief.help</code></li>
<li>Steps to reproduce</li>
<li>The error text</li>
<li>What you expected and what happened</li>
</ul>
<h3>Contributing</h3>
<p>Contributions are welcome. Fork the repo, work on a branch, and open a pull request. The steps are in <a href="reference.html#contributing">Contributing</a>. People writing a plugin follow <a href="conventions.html">Conventions</a>. An agent changing Chief, a plugin, or <code>.chief_shared-config.sh</code> should read <a href="https://github.com/randyoyarzabal/chief/blob/dev/AGENTS.md">AGENTS.md</a> first.</p>
<h3>Acknowledgments</h3>
<p>Chief is designed, written, and maintained by <a href="https://github.com/randyoyarzabal">Randy E. Oyarzabal</a>.</p>
<p><strong>AI-assisted development.</strong> Portions of this project were developed and maintained with the help of AI coding assistants, specifically <a href="https://cursor.com">Cursor</a> and <a href="https://claude.com">Claude</a> (Anthropic), for tasks such as refactoring, test authoring, bug-fixing, and documentation. All AI-generated changes are reviewed, tested, and approved by the maintainer before release. Where an AI tool contributed to a commit, it is credited with a <code>Co-authored-by</code> trailer.</p>
<h3>License</h3>
<p>GNU General Public License v3.0. See the <a href="https://github.com/randyoyarzabal/chief/blob/main/LICENSE">LICENSE</a>.</p>
</div>
</div>
