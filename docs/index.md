---
layout: default
title: Chief
description: "Transform your terminal experience with organized bash functions, aliases, and a powerful plugin system."
permalink: /
---

# Chief

Chief is a Bash library for your functions, aliases, and tools. One command sets it up on a single machine. A git repo keeps the settings, the start-up profile, and the opt-in features you turn on in sync on every other machine.

It loads only in Bash, so zsh and the rest of your shell setup stay as they are. The prompt, extra plugins, and shared secrets are opt-in.

[Download the latest release](https://github.com/randyoyarzabal/chief/releases/latest).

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
<p>The clips use one type size. Install shows the plain shell, <code>devbox:~ riley$</code>, from before Chief loads. The others use a made-up Chief prompt, <code>riley@devbox</code>. Pick a feature.</p>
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
<label for="chief-demo-profile">Shared profile</label>
<label for="chief-demo-repo">Plugin repo</label>
</div>
<div class="chief-panel chief-panel-install">
<h2>Install</h2>
<p>One command installs Chief. It downloads the installer and runs it. The prompt in this clip is the plain shell, <code>devbox:~ riley$</code>, because Chief is not loaded yet. The git-aware prompt is already on in the template, so the installer does not ask about it.</p>
<pre><code>bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"</code></pre>
<p><img src="{{ '/assets/chief-demo-install.gif' | relative_url }}?v=6" alt="Quick install from the plain shell into a throwaway home directory"></p>
<p>The clip sets <code>HOME</code> to a throwaway directory before that command, so the clone and the new config land there. It does not change this machine's <code>~/.chief</code>, <code>~/.bash_profile</code>, or <code>~/.chief_config.sh</code>.</p>
</div>
<div class="chief-panel chief-panel-banner">
<h2>Banner</h2>
<p><code>chief.banner</code> prints the Chief logo, the version, and a short status line. The clip shows the full logo, then the compact logo. The status names the command alias and how many plugins are on.</p>
<pre><code>chief.banner
chief.config-set banner_style compact
chief.config-set banner_style full</code></pre>
<p><img src="{{ '/assets/chief-demo-banner.gif' | relative_url }}?v=7" alt="Chief banner in the full style, then the compact style"></p>
<p>The clip switches the style in that shell only. It does not write this machine's config or turn a plugin on.</p>
</div>
<div class="chief-panel chief-panel-multiline">
<h2>Prompt</h2>
<p>Turn Chief's prompt on, then put the prompt character on its own line. The clip starts with a single-line <code>riley@devbox</code> prompt and ends on two lines.</p>
<pre><code>chief.config-set prompt true
chief.config-set multiline_prompt true</code></pre>
<p><img src="{{ '/assets/chief-demo-multiline.gif' | relative_url }}?v=7" alt="Single-line Chief prompt, then the two-line prompt after multiline is enabled"></p>
<p>The recording answers yes for you and writes a throwaway config, so it does not change this machine's <code>~/.chief_config.sh</code>.</p>
</div>
<div class="chief-panel chief-panel-prompt">
<h2>Git prompt</h2>
<p>Chief can put the git branch and a short status in your prompt. The colors are the same ones Chief uses for help and status. <code>chief.git_legend</code> explains the marks: whether the branch matches the remote, and whether files are staged, changed, stashed, or untracked.</p>
<pre><code>chief.config-set git_prompt true
chief.git_legend</code></pre>
<p><img src="{{ '/assets/chief-demo-prompt.gif' | relative_url }}?v=5" alt="Colored prompt in the home directory, then in the Chief checkout with the git branch"></p>
<p>The first clip starts in the home directory. After <code>cd ~/.chief</code>, the prompt shows the branch because that directory is the Chief checkout.</p>
<p><img src="{{ '/assets/chief-demo-legend.gif' | relative_url }}?v=5" alt="chief.git_legend explaining git prompt colors and symbols"></p>
<p>The second clip only prints that legend. It does not change the prompt or the repository.</p>
</div>
<div class="chief-panel chief-panel-update">
<h2>Updates</h2>
<p><code>chief.update</code> checks the Chief checkout and pulls when its branch is behind. <code>chief.plugin update</code> does the same for a shared plugins repo.</p>
<pre><code>chief.update
chief.plugin update</code></pre>
<p><img src="{{ '/assets/chief-demo-update.gif' | relative_url }}?v=6" alt="chief.update and chief.plugin update against throwaway local remotes"></p>
<p>The clip uses a throwaway checkout and a throwaway plugins repo, each one commit behind a local remote. It does not fetch or pull this machine's Chief checkout or plugins.</p>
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
<p><code>chief.plugin repo --help</code> is help only. It does not clone a repository or change this machine's config.</p>
</div>
<div class="chief-panel chief-panel-commands">
<h2>Commands</h2>
<p><code>chief.help commands</code> lists the built-in commands, each with a one-line description.</p>
<pre><code>chief.help commands</code></pre>
<p><img src="{{ '/assets/chief-demo-commands.gif' | relative_url }}?v=5" alt="chief.help commands listing built-in Chief commands"></p>
<p>The clip only prints that list. It does not run those commands or change this machine.</p>
</div>
<div class="chief-panel chief-panel-secrets">
<h2>Secrets</h2>
<p><code>chief.secrets_password-status</code> shows where the password for one secrets file will come from. <code>chief.secrets_file-load</code> decrypts that file and loads its variables into the shell.</p>
<pre><code>chief.secrets_file-edit --local
chief.secrets_file-load
chief.secrets_password-save
chief.secrets_password-status</code></pre>
<p><img src="{{ '/assets/chief-demo-secrets.gif' | relative_url }}?v=5" alt="Password status for a throwaway secrets file, then loading it"></p>
<p>The clip uses a throwaway directory and a password file there. It does not read this machine's secrets, save a keychain password, or open an editor.</p>
</div>
<div class="chief-panel chief-panel-profile">
<h2>Shared profile</h2>
<p><code>chief.host_is</code> is how a shared profile runs a block on one machine and skips it on others. A plain name matches this host. A pattern such as <code>build-*</code> matches a group of other hosts.</p>
<pre><code>if chief.host_is my-laptop; then
  # this machine only
fi</code></pre>
<p><img src="{{ '/assets/chief-demo-profile.gif' | relative_url }}?v=5" alt="chief.host_is matching devbox and skipping build hosts"></p>
<p>The clip checks this machine (<code>devbox</code>) and a build-host pattern. It does not edit a profile or print the login name.</p>
</div>
<div class="chief-panel chief-panel-repo">
<h2>Plugin repo</h2>
<p><code>chief.plugin repo</code> clones a plugins repository and points this host's config at the shared settings and the shared profile inside it. A dedicated Chief plugins repo keeps those files at the repo root, so this command does not pass <code>--path</code>.</p>
<pre><code>chief.plugin repo git@github.com:yourusername/my-plugins.git --user riley</code></pre>
<p><img src="{{ '/assets/chief-demo-repo.gif' | relative_url }}?v=5" alt="chief.plugin repo adopting a local repository with shared settings and a shared profile"></p>
<p>Pass <code>--path</code> only when Chief's files are a subfolder of a repo that also holds other things, for example <code>--path bash/plugins</code>. The clip adopts a throwaway local repository. It does not change this machine's <code>~/.chief_config.sh</code> or reload the real Chief library.</p>
</div>
</div>
</div>
<div class="chief-panel chief-panel-install">
<h2>Install</h2>
<p>One host, then restart the terminal:</p>
<pre><code>bash -c "$(curl -fsSL https://raw.githubusercontent.com/randyoyarzabal/chief/refs/heads/main/tools/install.sh)"</code></pre>
<p>For the development branch, use <code>refs/heads/dev</code> instead of <code>refs/heads/main</code>. Without git, copy Chief over and run <code>./tools/install.sh --local</code>.</p>
<p>Destructive commands take <code>-n</code> to preview. <code>chief.uninstall</code> removes Chief and leaves the rest of the shell setup. The walkthrough is in <a href="getting-started.html">Getting Started</a>.</p>
</div>
<div class="chief-panel chief-panel-shared">
<h2>Shared repo</h2>
<p>A git repo can hold the plugins, the shared settings, and the start-up profile, so every host runs the same Chief. A line that belongs on one machine goes in <code>if chief.host_is my-laptop; then ...; fi</code>.</p>
<p>This host already has Chief:</p>
<pre><code>chief.plugin repo git@github.com:yourusername/my-plugins.git</code></pre>
<p><code>--path</code> and <code>--repo-path</code> are optional. The default is the repo root, which is what a dedicated Chief plugins repo uses. Pass the flag only when Chief's files are a subfolder of a repo that also holds other things. A new machine uses the installer with <code>--repo</code> and no <code>--repo-path</code>. Running it again with the same repo and user reports that it is already in use and changes nothing. The rest is in <a href="configuration.html#shared-repo-the-same-chief-everywhere">Shared repo</a>.</p>
</div>
<div class="chief-panel chief-panel-secrets">
<h2>Secrets</h2>
<p><code>chief.secrets_file-edit</code> edits an encrypted secrets file (Ansible Vault or GPG). <code>chief.secrets_file-load</code> loads those variables into the shell. <code>chief.secrets_password-save</code> stores that file's password in the macOS Keychain or the Linux keyring so loading does not prompt. <code>chief.secrets_password-status</code> and <code>chief.secrets_password-remove</code> show where the password comes from, or forget a saved one.</p>
<p>Shared secrets live in the plugins repo as <code>.chief_shared-secrets</code>. They are encrypted, and anyone with the repo and the password can open them.</p>
</div>
<div class="chief-panel chief-panel-docs">
<h2>Docs</h2>
<ul>
<li><a href="getting-started.html">Getting Started</a> — installation, setup, and first steps</li>
<li><a href="user-guide.html">User Guide</a> — commands and daily workflows</li>
<li><a href="configuration.html">Configuration</a> — settings and shared repos</li>
<li><a href="reference.html">Reference</a> — command reference and troubleshooting</li>
<li><a href="plugin-development.html">Plugin Development</a> — create and share a plugin</li>
<li><a href="conventions.html">Conventions</a> — name, command prefix, and package layout</li>
</ul>
<p>Bugs and questions go in a <a href="https://github.com/randyoyarzabal/chief/issues">GitHub issue</a>. Include the OS (<code>uname -a</code>), the Chief version (<code>chief.help</code>), the steps, and the error text. Contributions are welcome; see <a href="reference.html#contributing">Contributing</a>.</p>
<p>Chief is designed, written, and maintained by <a href="https://github.com/randyoyarzabal">Randy E. Oyarzabal</a>. Portions of the project were developed with AI coding assistants, <a href="https://cursor.com">Cursor</a> and <a href="https://claude.com">Claude</a> (Anthropic). Those changes are reviewed by the maintainer before release.</p>
<p>GNU General Public License v3.0. See the <a href="https://github.com/randyoyarzabal/chief/blob/main/LICENSE">LICENSE</a>.</p>
</div>
</div>
