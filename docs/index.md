---
layout: default
title: Chief
description: "Transform your terminal experience with organized bash functions, aliases, and a powerful plugin system."
permalink: /
---

# Chief

[![GitHub release](https://badgen.net/static/Download%20Release/v3.4.0/green)](https://github.com/randyoyarzabal/chief/releases/latest) [![CI](https://badgen.net/github/checks/randyoyarzabal/chief/main/test?label=CI&cache=300)](https://github.com/randyoyarzabal/chief/actions/workflows/test.yml?query=branch%3Amain)

**Bash Plugin Manager & Terminal Enhancement Tool**

Chief is a Bash library for your functions, aliases, and tools. One command installs it. A dedicated plugins repo is optional: add `--repo` to that same install, or run `chief.plugin repo` on a host that already has Chief. Shared settings and the start-up profile are `chief.config shared` and `chief.config profile`. Restart the terminal and the other hosts pick them up.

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
<input id="chief-demo-prompt" name="chief-demo" type="radio">
<input id="chief-demo-update" name="chief-demo" type="radio">
<input id="chief-demo-plugins" name="chief-demo" type="radio">
<input id="chief-demo-help" name="chief-demo" type="radio">
<input id="chief-demo-commands" name="chief-demo" type="radio">
<input id="chief-demo-secrets" name="chief-demo" type="radio">
<input id="chief-demo-profile" name="chief-demo" type="radio">
<input id="chief-demo-list" name="chief-demo" type="radio">
<input id="chief-demo-repo" name="chief-demo" type="radio">
<div class="chief-tabs" role="tablist" aria-label="Demo features">
<label for="chief-demo-install">Install</label>
<label for="chief-demo-banner">Banner</label>
<label for="chief-demo-prompt">Prompt</label>
<label for="chief-demo-update">Updates</label>
<label for="chief-demo-plugins">Plugins</label>
<label for="chief-demo-help">Help</label>
<label for="chief-demo-commands">Commands</label>
<label for="chief-demo-secrets">Secrets</label>
<label for="chief-demo-profile">Profile and config</label>
<label for="chief-demo-list">Settings</label>
<label for="chief-demo-repo">Plugin repo</label>
</div>
<div class="chief-panel chief-panel-install">
<h2>Install</h2>
<p>One command installs Chief. It downloads the installer and runs it.</p>
<pre><code>bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"</code></pre>
<p><img src="{{ '/assets/chief-demo-install.gif' | relative_url }}?v=9" alt="Quick install from the plain shell, before Chief is loaded"></p>
<div class="chief-note">
<p class="chief-note-label">Note. Optional, not part of this demo.</p>
<p>Add <code>--repo</code> and <code>--user</code> on that same install when you already have a plugins repo. Use <code>refs/heads/dev</code> for the development branch. Without git, copy Chief over and run <code>./tools/install.sh --local</code>. Destructive commands take <code>-n</code> to preview. <code>chief.uninstall</code> removes Chief and leaves the rest of the shell.</p>
</div>
</div>
<div class="chief-panel chief-panel-banner">
<h2>Banner</h2>
<p><code>chief.banner</code> prints the Chief logo, the version, and a short status line.</p>
<pre><code>chief.banner</code></pre>
<p>Switch to the shorter logo with <code>chief.config set</code>.</p>
<pre><code>chief.config set banner_style compact</code></pre>
<p><img src="{{ '/assets/chief-demo-banner.gif' | relative_url }}?v=10" alt="Chief banner in the full style, chief.config set banner_style compact, then the compact banner"></p>
<p>Pick the status items: alias, plugins, tracking (the branch Chief updates from) and secrets, which says whether your secrets file is loaded in this shell.</p>
<pre><code>chief.config set banner_indicators "alias plugins secrets"</code></pre>
<p><img src="{{ '/assets/chief-demo-indicators.gif' | relative_url }}?v=4" alt="The compact banner gains a secrets indicator: not loaded, then loaded after chief.secrets load"></p>
<div class="chief-note">
<p class="chief-note-label">Hide the banner when a terminal starts.</p>
<pre><code>chief.config set banner false</code></pre>
</div>
</div>
<div class="chief-panel chief-panel-prompt">
<h2>Prompt</h2>
<p>Chief's prompt shows who and where you are and, in a git checkout, the branch and its status (from git's own <code>git-prompt.sh</code>). It comes in two styles, neither needing a special font: chief (the default), colored text in brackets, and legacy, Chief's original. For themes and icons, keep it off and use any prompt manager: Chief doesn't touch your prompt then.</p>
<pre><code>[riley@devbox][~/project][main *%] ❯</code></pre>
<p>Put the command on its own line, and add the right side: the last command's status, how long it took and the clock.</p>
<pre><code>chief.config set multiline_prompt true
chief.config set prompt_right true</code></pre>
<p>The git marks change as you work: <code>%</code> for a new file, <code>+</code> once it's staged. A failed command turns the arrow red and shows its exit code on the right, and one that takes more than 2 seconds shows how long it took.</p>
<p><img src="{{ '/assets/chief-demo-prompt.gif' | relative_url }}?v=1" alt="In a git checkout, the branch shows % after a new file and + after git add; ls of a missing file shows ✘ 1 on the right; sleep 3 shows 3s"></p>
<p>With Tab completion on, <code>chief.config set</code> completes the setting and its values, and the prompt changes right away.</p>
<pre><code>chief.config set completion true</code></pre>
<p><img src="{{ '/assets/chief-demo-styles.gif' | relative_url }}?v=6" alt="Tab completion offers chief and legacy; the prompt switches from chief to legacy and back"></p>
<p>Both styles side by side, in a git checkout. This one is a picture; it doesn't animate.</p>
<p><img src="{{ '/assets/chief-prompt-styles.png' | relative_url }}?v=2" alt="The chief and legacy prompt styles in a git checkout, each on two lines"></p>
<p>The git marks: <code>*</code> changed, <code>+</code> staged, <code>$</code> stashed, <code>%</code> untracked, and <code>&lt;</code> <code>&gt;</code> <code>=</code> behind, ahead or even with upstream. <code>chief.git_legend</code> explains them for whatever draws your prompt: Chief's <code>chief</code> or <code>legacy</code> style in the colors it draws them, Starship's symbols from your Starship config (tested), or, for Oh My Bash (tested), your theme and where its marks are set.</p>
<p><img src="{{ '/assets/chief-demo-legend.gif' | relative_url }}?v=13" alt="chief.git_legend explaining git prompt colors and symbols"></p>
<div class="chief-note">
<p class="chief-note-label">A 12-hour clock (3:07p), and the host and user only over SSH or as root.</p>
<pre><code>chief.config set prompt_clock 12
chief.config set prompt_host auto
chief.config set prompt_user auto</code></pre>
</div>
<div class="chief-note">
<p class="chief-note-label">Only the folder's name, no git status, no colors, or Chief's prompt off.</p>
<pre><code>chief.config set short_path true
chief.config set git_prompt false
chief.config set colored_prompt false
chief.config set prompt false</code></pre>
</div>
</div>
<div class="chief-panel chief-panel-update">
<h2>Updates</h2>
<p>Turn on the start-up checks once. Each new terminal then looks for Chief and shared plugin updates after the banner, says when it finds one, and asks before it pulls. A checkout that is already current stays quiet.</p>
<pre><code>chief.config set check_updates true
chief.config set plugins_check_updates true</code></pre>
<p><img src="{{ '/assets/chief-demo-update.gif' | relative_url }}?v=11" alt="Turning on the start-up checks, then a new terminal finding plugin and Chief updates and asking before each pull"></p>
<div class="chief-note">
<p class="chief-note-label">Optional: check and update by hand, any time.</p>
<pre><code>chief.update
chief.plugin update</code></pre>
</div>
</div>
<div class="chief-panel chief-panel-plugins">
<h2>Plugins</h2>
<p><code>chief.plugin status</code> lists what is on and what is off. It does not enable or disable anything.</p>
<pre><code>chief.plugin status</code></pre>
<p><img src="{{ '/assets/chief-demo-plugins.gif' | relative_url }}?v=9" alt="chief.plugin status listing enabled and disabled plugins"></p>
<div class="chief-note">
<p class="chief-note-label">Turn the AWS plugin on, or off again. Contrib plugins use contrib.&lt;name&gt;.</p>
<pre><code>chief.plugin enable core.aws
chief.plugin disable core.aws</code></pre>
</div>
</div>
<div class="chief-panel chief-panel-help">
<h2>Command help</h2>
<p>Search for a command by part of its name, let Tab list a command's subcommands, and read any command's help with <code>-?</code> or <code>--help</code>: the usage, what it does, and examples.</p>
<pre><code>chief.help --search secret
chief.plugin [Tab][Tab]
chief.config -?</code></pre>
<p><img src="{{ '/assets/chief-demo-help.gif' | relative_url }}?v=13" alt="chief.help --search, Tab completion of chief.plugin subcommands, and the help for chief.config"></p>
</div>
<div class="chief-panel chief-panel-commands">
<h2>Commands</h2>
<p><code>chief.help commands</code> lists the built-in commands, each with a one-line description.</p>
<pre><code>chief.help commands</code></pre>
<p><img src="{{ '/assets/chief-demo-commands.gif' | relative_url }}?v=11" alt="chief.help commands listing built-in Chief commands"></p>
</div>
<div class="chief-panel chief-panel-secrets">
<h2>Secrets</h2>
<p><code>chief.secrets edit</code> and <code>chief.secrets load</code> with no arguments use the only secrets file and do not ask. When that file is <code>.chief_shared-secrets</code> in the plugins repo, the same secrets are on every host that uses the repo.</p>
<pre><code>chief.secrets edit
chief.secrets load</code></pre>
<p>The first load asks for the password. Save it once in the macOS Keychain or Linux keyring, and later loads do not ask. <code>chief.secrets status</code> shows where the password comes from and what this shell loaded.</p>
<pre><code>chief.secrets save
chief.secrets status</code></pre>
<p><img src="{{ '/assets/chief-demo-secrets.gif' | relative_url }}?v=16" alt="Loading secrets asks for the password, saving it, checking status, then loading again with no prompt"></p>
<div class="chief-note">
<p class="chief-note-label">Edit a different secrets file, or load secrets when a terminal starts.</p>
<pre><code>chief.secrets edit --personal
chief.secrets edit --local
chief.config set secrets_load true</code></pre>
</div>
</div>
<div class="chief-panel chief-panel-profile">
<h2>Profile and config</h2>
<p>A shared plugins repo can hold two files that every host using it picks up, so one edit reaches all your machines.</p>
<ul>
<li><strong>Shared profile</strong> (<code>.chief_shared-profile.sh</code>): start-up code, the kind you would put in <code>~/.bash_profile</code>: exports, <code>PATH</code>, aliases, and functions.</li>
<li><strong>Shared config</strong> (<code>.chief_shared-config.sh</code>): Chief settings (<code>CHIEF_CFG_*</code>), the same ones <code>chief.config set</code> changes.</li>
</ul>
<p>Config/profile helpers such as <code>chief.host_is</code> make a block run only on some hosts or logins, so one shared file can still differ per machine. A save offers to commit and push.</p>
<pre><code>chief.config profile
chief.config shared</code></pre>
<p><img src="{{ '/assets/chief-demo-profile.gif' | relative_url }}?v=18" alt="A shared profile with chief.host_is blocks, two chief.host_is checks, then the shared config"></p>
<p class="chief-note-label">Runs only on my-laptop, or on a host whose name matches build-*. A name with no @ is a host. * is a wildcard.</p>
<pre><code>if chief.host_is my-laptop 'build-*'; then
  alias k=kubectl
fi</code></pre>
<p class="chief-note-label">Runs when the user is riley. riley@* is user@host, and * stands for the host name, so this matches riley on every machine.</p>
<pre><code>if chief.host_is 'riley@*'; then
  export EDITOR=vim
fi</code></pre>
<p class="chief-note-label">Runs on every machine except the host my-laptop. The ! means not.</p>
<pre><code>if ! chief.host_is my-laptop; then
  export PATH="$HOME/bin:$PATH"
fi</code></pre>
<p class="chief-note-label">Queues a command. The profile runs before the banner. Chief runs the command once after the banner, not on chief.reload.</p>
<pre><code>chief.on_startup "chief.plugin status"</code></pre>
<p class="chief-note-label">These stay in each host's own config. The shared config cannot set where the repo is, or CHIEF_CFG_USER.</p>
<pre><code>CHIEF_CFG_PLUGINS_TYPE
CHIEF_CFG_PLUGINS_PATH
CHIEF_CFG_PLUGINS_GIT_REPO
CHIEF_CFG_PLUGINS_GIT_BRANCH
CHIEF_CFG_PLUGINS_GIT_PATH
CHIEF_CFG_USER</code></pre>
<div class="chief-note">
<p class="chief-note-label">Edits your profile and settings in the repo, instead of the shared files.</p>
<pre><code>chief.config profile --personal
chief.config shared --personal</code></pre>
</div>
</div>
<div class="chief-panel chief-panel-list">
<h2>Settings</h2>
<p>Every setting with the value in effect, the layer it came from (host, shared, personal or default), and what a later layer overrides.</p>
<pre><code>chief.config list</code></pre>
<p><img src="{{ '/assets/chief-demo-list.gif' | relative_url }}?v=5" alt="chief.config list showing prompt settings from the host and shared layers, with the host values the shared ones override"></p>
</div>
<div class="chief-panel chief-panel-repo">
<h2>Plugin repo</h2>
<p><code>chief.plugin repo</code> points this host at a plugins repository. A dedicated repo keeps the shared files at the root.</p>
<pre><code>chief.plugin repo git@github.com:yourusername/my-plugins.git</code></pre>
<p><img src="{{ '/assets/chief-demo-repo.gif' | relative_url }}?v=10" alt="chief.plugin repo adopting a local repository with shared settings and a shared profile"></p>
<div class="chief-note">
<p class="chief-note-label">Pass --path only when Chief's files are a subfolder of a repo that also holds other things.</p>
<pre><code>chief.plugin repo git@github.com:yourusername/my-plugins.git --path bash/plugins</code></pre>
</div>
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

# Find any function, alias or variable
chief.whereis chief.git_commit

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
<li><strong>Any prompt manager, or your own prompt.</strong> Chief leaves the prompt alone. Opt in to Chief's with <code>chief.config set prompt true</code>, or keep the one you have.</li>
<li><strong>Easy removal.</strong> <code>chief.uninstall</code> removes Chief and leaves the rest of your shell setup.</li>
<li><strong>Dry-run.</strong> Destructive commands take <code>--dry-run</code> or <code>-n</code>, so you can preview them first.</li>
<li><strong>Updates.</strong> <code>chief.update</code> and <code>chief.plugin update</code> offer to pull. They do not update silently. A new terminal can do the same check. It is off until you turn it on.</li>
<li><strong>Opt-in extras.</strong> AWS, Kubernetes/OpenShift, Vault, and contrib plugins stay off until you enable them. SSH keys stay unloaded until you turn that on.</li>
</ul>
</div>
<div class="chief-panel chief-panel-shared">
<h2>Shared repo</h2>
<h3>The same Chief on every host</h3>
<p>This is the setup that travels. Best practice is a dedicated Chief plugins repo: plugins, Chief settings, the start-up profile, and the shared secrets file live at the repo root. Do not pass <code>--path</code> or <code>--repo-path</code>. Turn an opt-in feature on once in the shared settings, such as the <code>kvm</code> or <code>ddc</code> contrib plugins, and every host that uses the repo has it. A line that belongs on one machine goes in <code>if chief.host_is my-laptop; then ...; fi</code>.</p>
<p><strong>A host that has no Chief.</strong> Leave <code>--repo-path</code> out when the files sit at the repo root. The <code>--</code> gives <code>--repo</code> to the installer. <code>--repo</code> is new in v3.2.1; until that release, the install line uses the dev branch.</p>
<pre><code>bash -c "$(curl -fsSL \
  https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/dev/tools/install.sh)" -- \
  --repo git@github.com:yourusername/my-plugins.git</code></pre>
<p><strong>A host that already has Chief.</strong> Same repo. This switches it onto the shared settings and profile.</p>
<pre><code>chief.plugin repo git@github.com:yourusername/my-plugins.git</code></pre>
<p>A plugins folder that is not already a clone of that repo is moved to <code>&lt;dir&gt;_backup_&lt;timestamp&gt;</code> first. Running it again with the same repo and user reports <strong>Already using …</strong> and changes nothing.</p>
<p><strong>Once, if the repo has no shared files yet</strong> (on a host that already uses it):</p>
<pre><code>chief.config profile    # start-up code for every host; offers to commit and push
chief.config shared     # Chief settings for every host; offers to commit and push</code></pre>
<p>Closing the editor with no changes asks nothing. Open a new terminal. The other hosts pick up the shared settings and the profile after that push. A team repo (its plugins folder has a <code>users/</code> folder) adds <code>--user &lt;name&gt;</code> to either command, the same name on every host. One person, one repo, skips <code>--user</code>. <code>--personal</code> edits your copy in <code>users/&lt;you&gt;/</code>. <code>chief.update</code> and <code>chief.plugin update</code> offer to pull. They do not update silently.</p>
<p>Pass <code>--path</code> or <code>--repo-path</code> only when Chief's files are a subfolder of a repo that also holds other things, for example <code>--path bash/plugins</code>.</p>
<table>
<thead><tr><th>In the plugins folder</th><th>What it is</th></tr></thead>
<tbody>
<tr><td><code>*_chief-plugin.sh</code></td><td>your plugins</td></tr>
<tr><td><code>.chief_shared-config.sh</code></td><td>Chief settings for every host</td></tr>
<tr><td><code>.chief_shared-profile.sh</code></td><td>start-up code, a shared <code>~/.bash_profile</code></td></tr>
<tr><td><code>.chief_shared-secrets</code></td><td>encrypted secrets. <code>chief.secrets edit</code> opens this file when it is the only one</td></tr>
</tbody>
</table>
<p>A line that should differ on one machine goes in <code>if chief.host_is my-laptop; then ...; fi</code>. The rest is in <a href="configuration.html#shared-repo-the-same-chief-everywhere">Shared repo</a>.</p>
</div>
<div class="chief-panel chief-panel-secrets">
<h2>Secrets</h2>
<p><code>chief.secrets edit</code> and <code>chief.secrets load</code> with no arguments use the only secrets file and do not ask. When that file is <code>.chief_shared-secrets</code> in the plugins repo, the same secrets are on every host that uses the repo. Edit asks only when more than one file exists. Load with no arguments loads every secrets file that exists, which in that case is the same one. <code>--shared</code>, <code>--personal</code>, <code>--local</code>, and a custom path are only for a different file. Secrets are encrypted.</p>
<pre><code>chief.secrets edit
chief.secrets load</code></pre>
<ul>
<li><code>--shared</code> names <code>.chief_shared-secrets</code>. Use it when more than one file exists, or when you want that file named.</li>
<li><code>--personal</code> is <code>users/&lt;you&gt;/secrets</code> in that repo. Your copy, on every host.</li>
<li><code>--local</code> is <code>~/.chief_user-secrets</code>. This host only. It never enters the repo.</li>
<li>A custom path is only when you pass a file name that is not one of those.</li>
</ul>
<p>The password comes from a password file, else the saved keychain or keyring password, else a prompt. <code>chief.secrets save</code> stores it. <code>chief.secrets status</code> shows where it will come from. <code>chief.secrets forget</code> forgets the saved one.</p>
<p>Anyone with the repo and the password can open the shared file. Anything that must not leave the host belongs in <code>--local</code>. More is in <a href="configuration.html#secrets-shared-and-personal-and-this-host">Secrets</a>.</p>
</div>
<div class="chief-panel chief-panel-docs">
<h2>Docs</h2>
<h3>Key Features</h3>
<ul>
<li><strong>Same Chief on every host.</strong> Shared settings and start-up profile, plus the opt-in features you enable, follow you from one git repo.</li>
<li><strong>Tab completion everywhere.</strong> Every Chief command completes its subcommands and <code>--options</code>, setting names and their values, plugin names, git branches and tags, SSH hosts and keys, and Kubernetes contexts and namespaces. Anywhere else, Tab completes file paths as usual. Your own plugin commands get the same with one line, <code>chief.complete mytools.vm start stop status</code>, and their options come from their help. Turn it on with <code>chief.config set completion true</code>.</li>
<li><strong>Vault System.</strong> Encrypt sensitive environment variables.</li>
<li><strong>Enterprise-Ready Tools.</strong> Built-in Kubernetes/OpenShift, SSL/TLS, SSH, AWS, Git, and Python utilities.</li>
<li><strong>Git-Aware Prompts.</strong> Git branch and status in the prompt, when you turn it on, in two styles that need no special font: chief and legacy.</li>
<li><strong>Instant Discovery.</strong> Find any function with <code>chief.whereis</code>.</li>
<li><strong>Zero Disruption.</strong> Only affects Bash, and does not interfere with existing setups.</li>
<li><strong>Plugin Architecture.</strong> Organize tools into reusable, shareable plugins.</li>
</ul>
<p>A plugin can be one file, <code>&lt;name&gt;_chief-plugin.sh</code>, in the plugins directory. Chief sources it. Nothing else is required. When the plugin needs extra files, use a directory: <code>&lt;name&gt;/&lt;name&gt;_chief-plugin.sh</code>, an optional README, and optional <code>files/</code>, <code>scripts/</code>, and <code>templates/</code>. Chief sources the plugin file and does not load plugins from those three directories. <code>chief.plugin &lt;name&gt;</code> and <code>chief.plugin init &lt;name&gt;</code> create that directory. An existing flat file stays a flat file. <code>chief.plugin delete &lt;name&gt;</code> removes either form, and it asks first. <code>chief.plugin link &lt;dir-or-file&gt;</code> loads a package folder, or a bare <code>&lt;name&gt;_chief-plugin.sh</code> file, that lives outside the plugins directory. A symlink in the plugins directory is not loaded: use <code>chief.plugin link</code> instead.</p>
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
<li><code>chief.secrets edit</code> — edit an encrypted secrets file (Ansible Vault or GPG)</li>
<li><code>chief.secrets load</code> — load encrypted environment variables into the shell</li>
<li><code>chief.secrets save</code> — save a file's password in the macOS Keychain or Linux keyring (or an obfuscated file) so loading does not prompt</li>
<li><code>chief.secrets status</code> / <code>chief.secrets forget</code> — see where the password comes from; forget a saved one</li>
</ul>
<p><strong>Vault Plugin (HashiCorp)</strong> (3 functions, off by default)</p>
<ul>
<li><code>chief.vault_read-secret</code> — read a secret from HashiCorp Vault KV</li>
<li><code>chief.vault_write-secret</code> — write a secret to HashiCorp Vault KV</li>
<li><code>chief.vault_list-secrets</code> — list keys or paths in HashiCorp Vault KV</li>
</ul>
<p><strong>Kubernetes/OpenShift Plugin</strong> (17 functions, off by default)</p>
<p>Uses <code>kubectl</code> on any Kubernetes cluster, or <code>oc</code> when <code>kubectl</code> is not installed. Commands marked OpenShift only need <code>oc</code>. The old <code>chief.oc_*</code> names still work.</p>
<ul>
<li><code>chief.k8s_ctx</code>, <code>chief.k8s_use</code>, <code>chief.k8s_current</code> — list, switch, and show kubeconfig contexts</li>
<li><code>chief.k8s_ns</code>, <code>chief.k8s_pods</code>, <code>chief.k8s_k</code> — namespace on the context, pods, kubectl</li>
<li><code>chief.k8s_whoami</code> — current user, API server, context (console on OpenShift)</li>
<li><code>chief.k8s_status --current</code> — health of the current cluster: nodes, failing pods, recent warnings</li>
<li><code>chief.k8s_debug-pod</code> — throwaway pod with network tools; <code>--node</code> debugs a node</li>
<li><code>chief.k8s_get-all-objects</code> — every object in a namespace</li>
<li><code>chief.k8s_show-stuck-resources</code> — what keeps a namespace from deleting (<code>--before-delete</code>), cleanup with <code>--fix</code></li>
<li><code>chief.k8s_delete-stuck-ns</code> — force delete terminating namespaces</li>
<li><code>chief.k8s_clean-replicasets</code> — clean up zero-replica ReplicaSets with safety checks</li>
<li><code>chief.k8s_approve-csrs</code> — batch CSR approval with interactive mode</li>
<li><code>chief.k8s_login</code> — OpenShift only: <code>oc login</code> with credentials from Vault</li>
<li><code>chief.k8s_vault-kubeadmin</code> — OpenShift only: kubeadmin credentials from Vault</li>
<li><code>chief.k8s_clean-olm</code> — OpenShift only: OLM cleanup with selective targeting</li>
<li><code>chief.k8s_status</code> — OpenShift only: status report across the clusters found in Vault</li>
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
<li><code>chief.ssh_terminfo</code> — copy your terminal type to a host that doesn't know it</li>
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
<p>The AWS, Kubernetes/OpenShift (k8s), and Vault plugins need extra tools or accounts, so new installs start with them off. Turn one on with <code>chief.plugin enable core.aws</code> (or <code>core.k8s</code>, <code>core.vault</code>). Optional contrib plugins (such as <code>ddc</code> and <code>kvm</code>) ship with Chief and stay off until <code>chief.plugin enable contrib.&lt;name&gt;</code>.</p>
<h3>Safety First: Dry-Run Examples</h3>
<p>Preview potentially destructive operations safely:</p>
<pre><code># SAFE: Preview what a USB creation would do (before potentially erasing a drive)
chief.etc_create-bootusb -n ubuntu.iso 2

# SAFE: See what files git reset --hard would affect
chief.git_reset-hard -n

# SAFE: Preview file permission changes
chief.etc_chmod-f -n 644 ~/scripts/

# SAFE: See what would keep a namespace from deleting (read-only)
chief.k8s_show-stuck-resources my-namespace --before-delete</code></pre>
<h3>Complete Documentation</h3>
<ul>
<li><a href="getting-started.html">Getting Started</a> — installation, setup, and first steps</li>
<li><a href="user-guide.html">User Guide</a> — commands and daily workflows</li>
<li><a href="configuration.html">Configuration</a> — settings and shared repos</li>
<li><a href="reference.html">Reference</a> — command reference and troubleshooting</li>
<li><a href="plugin-development.html">Plugin Development</a> — create and share a plugin (in short at the prompt: <code>chief.help plugin-dev</code>)</li>
<li><a href="conventions.html">Conventions</a> — name, command prefix, and package layout</li>
</ul>
<h3>Coming</h3>
<p><a href="https://github.com/randyoyarzabal/chief-bb">Chief-BB</a> is an upcoming app for the <a href="https://busy.app">BUSY Bar</a>. It shows, on the bar, what Chief's <code>bb</code> commands know: the current task, the next meeting, the session, and pages from Chief plugins. It is in development and not released. The <code>bb</code> plugin it needs is not published yet either.</p>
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
