#!/usr/bin/env bash
# Copyright (C) 2025 Randy E. Oyarzabal <github@randyoyarzabal.com>
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.
########################################################################

# Chief Plugin File: git_chief-plugin.sh
# Author: Randy E. Oyarzabal
# Functions and aliases for Git (e.g. chief.git_init, chief.git_clone, chief.git_commit).

# Block interactive execution
if [[ $0 == "${BASH_SOURCE[0]}" ]]; then
  echo "Error: $0 (Chief plugin) must be sourced; not executed interactively."
  exit 1
fi

alias chief.git_url='git config --get remote.origin.url'

function chief.git_init() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <repo_url>

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Initially commit the current directory to a repository. Initializes a new Git repo,
adds the remote, creates an initial commit on main, and pushes (with rebase to sync
with existing remote content if present). Refuses a directory that is already inside
a Git repository (including a worktree or submodule), and stops at the first step that fails.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  repo_url     Git repository URL to use as origin (e.g. https://... or git@...)

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git init (initialize repository, on branch main)
2. git remote add origin <repo_url> (add remote origin)
3. git add . (stage all files)
4. git commit -m \"Initial commit\" (create initial commit)
5. git pull origin main --rebase (only when origin already has a main branch)
6. git push -u origin main (push and set upstream)

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME https://github.com/user/repo.git
  $FUNCNAME git@github.com:user/repo.git
"

  if [[ $1 == "-?" || $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  if [[ -z "$1" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Repository URL is required"
    __chief_help_print "${USAGE}"
    return 1
  fi

  # -d .git misses a worktree or submodule (.git is a file there) and any subdirectory of a repo,
  # where git init would create a nested repository.
  if git rev-parse --git-dir >/dev/null 2>&1; then
    local top
    top="$(git rev-parse --show-toplevel 2>/dev/null)"
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Current directory is already inside a Git repository${top:+: $top}"
    return 1
  fi

  local repo_url="$1"
  local stop_msg="${CHIEF_COLOR_YELLOW}The new repository in $PWD was left as it is; finish by hand, or remove its .git directory and run $FUNCNAME again.${CHIEF_NO_COLOR}"
  echo -e "${CHIEF_COLOR_BLUE}Initializing repository and linking to origin...${CHIEF_NO_COLOR}"
  if ! git init; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git init failed."
    return 1
  fi
  # Name the branch before the first commit (works on any Git version, unlike init -b).
  if ! git symbolic-ref HEAD refs/heads/main || ! git remote add origin "$repo_url"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Could not set up branch main and remote origin."
    echo -e "$stop_msg"
    return 1
  fi
  echo -e "${CHIEF_COLOR_BLUE}Staging all files...${CHIEF_NO_COLOR}"
  if ! git add .; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git add failed."
    echo -e "$stop_msg"
    return 1
  fi
  echo -e "${CHIEF_COLOR_BLUE}Creating initial commit...${CHIEF_NO_COLOR}"
  if ! git commit -m "Initial commit"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git commit failed (nothing to commit, no user.name/user.email, or a hook refused it)."
    echo -e "$stop_msg"
    return 1
  fi

  local rc=0
  git ls-remote --exit-code --heads origin main >/dev/null 2>&1 || rc=$?
  if (( rc == 0 )); then
    echo -e "${CHIEF_COLOR_BLUE}Pulling origin main (rebase)...${CHIEF_NO_COLOR}"
    if ! git pull origin main --rebase; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git pull --rebase from origin main failed; nothing was pushed."
      echo -e "${CHIEF_COLOR_BLUE}Resolve it (git status), or undo it:${CHIEF_NO_COLOR} git rebase --abort"
      return 1
    fi
  elif (( rc != 2 )); then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Could not reach origin ($repo_url); nothing was pushed."
    echo -e "${CHIEF_COLOR_BLUE}When it is reachable, push with:${CHIEF_NO_COLOR} git push -u origin main"
    return 1
  fi
  echo -e "${CHIEF_COLOR_BLUE}Pushing...${CHIEF_NO_COLOR}"
  if ! git push -u origin main; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git push failed. The commit exists locally; fix remote access and run ${CHIEF_COLOR_CYAN}git push -u origin main${CHIEF_NO_COLOR}."
    return 1
  fi
  echo -e "${CHIEF_COLOR_GREEN}Repository initialized and pushed to origin${CHIEF_NO_COLOR}"
}

function chief.git_clone() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <repo_url>

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Clone a Git repository with automatic submodule initialization and updates.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  repo_url     Git repository URL to clone

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git clone --recurse-submodules --remote-submodules <repo_url> (clone repository with submodules)
2. (part of clone) Initialize and update submodules from remote

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME https://github.com/user/repo.git
  $FUNCNAME git@github.com:user/repo.git
"

  if [[ $1 == "-?" || $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  if [[ -z "$1" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Repository URL is required"
    __chief_help_print "${USAGE}"
    return 1
  fi

  echo -e "${CHIEF_COLOR_BLUE}Cloning repository with submodules...${CHIEF_NO_COLOR}"
  if ! git clone --recurse-submodules --remote-submodules "$1"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git clone failed (see the message above)."
    return 1
  fi
  echo -e "${CHIEF_COLOR_GREEN}Repository cloned${CHIEF_NO_COLOR}"
}

function chief.git_update() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [options]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Perform a full Git repository update including pull, push, and tag synchronization.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -p           Pull-only mode (skip push and tag operations)
  -?, --help      Show this help

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git config --get remote.origin.url (show current remote URL)
2. git pull (pull changes into current branch; stops here if it fails, so nothing is pushed)
3. (Unless -p) git push (push local commits to remote)
4. (Unless -p) git fetch origin --tags --force; git pull --prune --tags (fetch and update tags)
Stops at the first step that fails and returns 1.

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME        # Full update (pull + push + tags)
  $FUNCNAME -p     # Pull-only update
"

  if [[ $1 == "-?" || $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi
  if [[ -n "$1" && "$1" != "-p" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $1"
    __chief_help_print "${USAGE}"
    return 1
  fi

  git config --get remote.origin.url
  if ! git pull; then
    # Same check as chief.git_commit: a pull stopped by conflicts leaves a merge or rebase in progress.
    local git_dir
    git_dir="$(git rev-parse --git-dir 2>/dev/null)"
    if [[ -n "$(git ls-files -u 2>/dev/null)" ]] || git rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1 \
      || [[ -n "$git_dir" && ( -d "$git_dir/rebase-merge" || -d "$git_dir/rebase-apply" ) ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git pull stopped on conflicts; nothing was pushed."
      echo -e "${CHIEF_COLOR_BLUE}Resolve them (git status), or undo the pull:${CHIEF_NO_COLOR} git merge --abort (or git rebase --abort)"
    else
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git pull failed; nothing was pushed."
    fi
    return 1
  fi
  if [[ $1 != "-p" ]]; then
    if ! git push; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git push failed; tags were not updated."
      return 1
    fi
    # Get any new tags from origin, then any renamed tags
    if ! git fetch origin --tags --force || ! git pull --prune --tags; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Updating tags failed; the pull and push worked."
      return 1
    fi
  fi
  echo -e "${CHIEF_COLOR_GREEN}Repository updated${CHIEF_NO_COLOR}"
}

# Internal: format a byte count as a human-readable string.
function __chief_git_human_size() {
  awk -v s="$1" 'BEGIN{
    if (s >= 1073741824)      printf "%.2f GB", s/1073741824
    else if (s >= 1048576)    printf "%.2f MB", s/1048576
    else if (s >= 1024)       printf "%.2f KB", s/1024
    else                      printf "%d B",   s
  }'
}

# Internal: return on-disk size (in bytes) of a file, portably between macOS and Linux.
function __chief_git_file_size() {
  local file="$1"
  if [[ "$OSTYPE" == "darwin"* || "$OSTYPE" == "freebsd"* ]]; then
    stat -f%z -- "$file" 2>/dev/null
  else
    stat -c%s -- "$file" 2>/dev/null
  fi
}

# Internal: scan staged files for sizes exceeding the warning threshold and prompt
# the user to either commit anyway, unstage + add to .gitignore, or abort.
# Returns 0 to continue with the commit, non-zero to abort.
function __chief_git_check_large_files() {
  local threshold_mb="${CHIEF_CFG_GIT_COMMIT_WARN_MB:-50}"
  # Guard against bad config values.
  if ! [[ "$threshold_mb" =~ ^[0-9]+$ ]] || (( threshold_mb <= 0 )); then
    threshold_mb=50
  fi
  local threshold_bytes=$(( threshold_mb * 1024 * 1024 ))

  # git diff prints paths relative to the repository root, not the current directory, so test
  # them under the root (from a subdirectory they would otherwise all be missed).
  local top
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  [[ -z "$top" ]] && return 0

  # Only inspect newly added or modified staged files (ignore deletions/renames).
  local large_paths=() large_sizes=()
  local file size
  while IFS= read -r -d '' file; do
    [[ -z "$file" ]] && continue
    [[ ! -f "$top/$file" ]] && continue
    size=$(__chief_git_file_size "$top/$file")
    [[ -z "$size" ]] && continue
    if (( size > threshold_bytes )); then
      large_paths+=("$file")
      large_sizes+=("$size")
    fi
  done < <(git diff --cached --name-only -z --diff-filter=AM 2>/dev/null)

  (( ${#large_paths[@]} == 0 )) && return 0

  local i human
  echo
  echo -e "${CHIEF_COLOR_YELLOW}⚠  Warning:${CHIEF_NO_COLOR} ${CHIEF_COLOR_RED}${#large_paths[@]} large file(s) staged${CHIEF_NO_COLOR} ${CHIEF_COLOR_YELLOW}(> ${threshold_mb} MB):${CHIEF_NO_COLOR}"
  for (( i=0; i<${#large_paths[@]}; i++ )); do
    human=$(__chief_git_human_size "${large_sizes[$i]}")
    echo -e "  ${CHIEF_COLOR_RED}●${CHIEF_NO_COLOR} ${large_paths[$i]} ${CHIEF_COLOR_YELLOW}(${human})${CHIEF_NO_COLOR}"
  done
  echo
  echo -e "${CHIEF_COLOR_MAGENTA}Note:${CHIEF_NO_COLOR} GitHub recommends files < 50 MB; pushes over 100 MB are rejected."
  echo

  # In non-interactive shells we cannot prompt — fail safe and abort.
  if [[ ! -t 0 ]]; then
    echo -e "${CHIEF_COLOR_RED}Non-interactive shell detected; aborting commit.${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_BLUE}Tip:${CHIEF_NO_COLOR} Re-run with ${CHIEF_COLOR_CYAN}-f${CHIEF_NO_COLOR} to skip this check, or with ${CHIEF_COLOR_CYAN}CHIEF_CFG_GIT_COMMIT_WARN_MB=0${CHIEF_NO_COLOR} to disable."
    return 1
  fi

  echo -e "${CHIEF_COLOR_CYAN}Options:${CHIEF_NO_COLOR}"
  echo -e "  [${CHIEF_COLOR_GREEN}c${CHIEF_NO_COLOR}] Commit these files anyway"
  echo -e "  [${CHIEF_COLOR_YELLOW}i${CHIEF_NO_COLOR}] Unstage and add to .gitignore, then continue"
  echo -e "  [${CHIEF_COLOR_RED}a${CHIEF_NO_COLOR}] Abort commit"

  local choice
  while true; do
    read -rp "$(echo -e "${CHIEF_COLOR_CYAN}Choice [c/i/a]:${CHIEF_NO_COLOR} ")" choice
    case "$(echo "${choice}" | tr '[:upper:]' '[:lower:]')" in
      c|commit)
        echo -e "${CHIEF_COLOR_YELLOW}Proceeding with large file(s) in commit.${CHIEF_NO_COLOR}"
        return 0
        ;;
      i|ignore)
        __chief_git_ignore_large_files "$top" "${large_paths[@]}" || return 1
        return 0
        ;;
      a|abort|"")
        echo -e "${CHIEF_COLOR_RED}Commit aborted.${CHIEF_NO_COLOR}"
        return 1
        ;;
      *)
        echo -e "${CHIEF_COLOR_RED}Invalid choice:${CHIEF_NO_COLOR} '$choice' — enter c, i, or a."
        ;;
    esac
  done
}

# Internal: unstage the given files and append them to the repository's top-level
# .gitignore. Usage: __chief_git_ignore_large_files <repo_root> <path>...; paths are
# relative to <repo_root>, as git diff prints them. If a file was previously tracked
# (present in HEAD), `git rm --cached` removes it from the index so the ignore takes
# effect on future commits.
function __chief_git_ignore_large_files() {
  local top="$1"
  shift
  local gitignore="$top/.gitignore"
  [[ ! -f "$gitignore" ]] && : > "$gitignore"
  # Ensure the file ends with a newline before appending.
  if [[ -s "$gitignore" ]]; then
    local last_byte
    last_byte=$(tail -c 1 "$gitignore" 2>/dev/null)
    [[ "$last_byte" != $'\n' ]] && printf '\n' >> "$gitignore"
  fi
  printf '# Added by chief.git_commit on %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" >> "$gitignore"

  local file
  for file in "$@"; do
    # Check whether the file already exists in HEAD (i.e. was previously
    # committed). If so, we must use 'git rm --cached' to stop tracking it;
    # otherwise a simple unstage is enough.
    if git cat-file -e "HEAD:$file" 2>/dev/null; then
      echo -e "${CHIEF_COLOR_YELLOW}Untracking previously tracked file:${CHIEF_NO_COLOR} $file"
      git -C "$top" rm --cached --quiet -- "$file" &>/dev/null || {
        echo -e "${CHIEF_COLOR_RED}Failed to untrack:${CHIEF_NO_COLOR} $file"
        return 1
      }
    else
      git -C "$top" restore --staged -- "$file" &>/dev/null \
        || git -C "$top" reset --quiet HEAD -- "$file" &>/dev/null \
        || {
          echo -e "${CHIEF_COLOR_RED}Failed to unstage:${CHIEF_NO_COLOR} $file"
          return 1
        }
    fi
    # Leading / anchors the entry to this exact path (a bare name would match in every directory).
    printf '/%s\n' "$file" >> "$gitignore"
    echo -e "${CHIEF_COLOR_GREEN}✓${CHIEF_NO_COLOR} Ignored: $file"
  done

  git -C "$top" add -- .gitignore
  echo -e "${CHIEF_COLOR_GREEN}.gitignore updated and staged:${CHIEF_NO_COLOR} $gitignore"
  return 0
}

function chief.git_commit() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [options] [commit_message]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Stage all changes, commit with message, and push to remote repository.
Before committing, scans staged files and warns if any exceed a size threshold,
offering to either commit anyway, unstage and add them to .gitignore, or abort.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  commit_message  Optional descriptive message for the commit
                  (default: \"Auto-commit: \$(date)\")

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -f, --force     Skip the large-file size check
  -?, --help      Show this help

${CHIEF_COLOR_BLUE}Environment:${CHIEF_NO_COLOR}
  CHIEF_CFG_GIT_COMMIT_WARN_MB   Threshold in MB for large-file warning (default: 50)

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git pull (best-effort; stops if the pull leaves conflicts, otherwise continues with commit/push)
2. git add . (stage all modified files)
3. Large-file safety check (unless -f/--force)
4. git commit -a -m \"<message>\" (skipped if there is nothing to commit after pull)
5. git push (push to remote repository)

${CHIEF_COLOR_MAGENTA}Safety Features:${CHIEF_NO_COLOR}
- Tries to pull before committing; stops if the pull leaves conflicts, continues past other pull failures
- Shows current remote URL for verification
- Uses timestamped default message if none provided
- Warns on large files (> ${CHIEF_CFG_GIT_COMMIT_WARN_MB:-50} MB) with interactive
  commit / gitignore / abort options

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME                                # Uses default timestamp message
  $FUNCNAME \"Fix user authentication bug\"  # Custom message
  $FUNCNAME -f \"Ship release assets\"       # Skip large-file check
"

  # Argument parsing: collect options and the optional message (last non-option).
  local force=false
  local commit_message=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -\?|--help)
        __chief_help_print "${USAGE}"
        return
        ;;
      -f|--force)
        force=true
        shift
        ;;
      --)
        shift
        commit_message="${1:-$commit_message}"
        break
        ;;
      *)
        commit_message="$1"
        shift
        ;;
    esac
  done

  # Use provided message or generate default with timestamp
  commit_message="${commit_message:-Auto-commit: $(date '+%Y-%m-%d %H:%M:%S')}"

  echo -e "${CHIEF_COLOR_BLUE}Repository:${CHIEF_NO_COLOR} $(git config --get remote.origin.url)"
  echo -e "${CHIEF_COLOR_BLUE}Pulling latest changes...${CHIEF_NO_COLOR}"
  if ! git pull; then
    # A pull stopped by a conflict leaves the repo mid-merge or mid-rebase with conflict markers in
    # the files; committing now would publish them. Any other failure (offline, no upstream) is
    # safe to continue past: the push below will fail if the remote has moved on.
    local git_dir
    git_dir="$(git rev-parse --git-dir 2>/dev/null)"
    if [[ -n "$(git ls-files -u 2>/dev/null)" ]] || git rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1 \
      || [[ -d "$git_dir/rebase-merge" || -d "$git_dir/rebase-apply" ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git pull stopped on conflicts; nothing was committed or pushed."
      echo -e "${CHIEF_COLOR_BLUE}Resolve them (git status), or undo the pull:${CHIEF_NO_COLOR} git merge --abort (or git rebase --abort)"
      return 1
    fi
    echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} git pull failed. Continuing with commit and push."
  fi
  echo -e "${CHIEF_COLOR_BLUE}Staging all changes...${CHIEF_NO_COLOR}"
  git add .

  if ! $force; then
    if ! __chief_git_check_large_files; then
      return 1
    fi
  fi

  local did_commit=false
  if git diff --cached --quiet; then
    echo -e "${CHIEF_COLOR_YELLOW}Nothing to commit:${CHIEF_NO_COLOR} index matches HEAD (often after pull already included your changes). Skipping commit."
  else
    echo -e "${CHIEF_COLOR_BLUE}Committing with message:${CHIEF_NO_COLOR} $commit_message"
    if ! git commit -a -m "$commit_message"; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git commit failed (pre-commit hook rejected the commit, or another git error)."
      return 1
    fi
    did_commit=true
  fi
  echo -e "${CHIEF_COLOR_BLUE}Pushing to remote...${CHIEF_NO_COLOR}"
  if ! git push; then
    if $did_commit; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git push failed. The commit exists locally; fix remote access (e.g. correct SSH key for this repo) and run ${CHIEF_COLOR_CYAN}git push${CHIEF_NO_COLOR}."
    else
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git push failed. Fix remote access (e.g. correct SSH key for this repo) and run ${CHIEF_COLOR_CYAN}git push${CHIEF_NO_COLOR}."
    fi
    return 1
  fi
  if $did_commit; then
    echo -e "${CHIEF_COLOR_GREEN}Commit and push completed.${CHIEF_NO_COLOR}"
  else
    echo -e "${CHIEF_COLOR_GREEN}Nothing to commit; branch is in sync with remote.${CHIEF_NO_COLOR}"
  fi
}

function chief.git_tag() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <version> [tag_message]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Create an annotated tag for the current repository state and push to remote.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  version       Version/tag name (e.g., v1.0.0, release-2023)
  tag_message   Optional custom tag message (default: \"Tag <version> creation.\")

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git tag -a <version> -m \"<message>\" (create annotated tag at current HEAD with message)
2. git push origin <version> (push tag to remote repository)

${CHIEF_COLOR_MAGENTA}Tag Naming Best Practices:${CHIEF_NO_COLOR}
- Semantic versioning: v1.0.0, v2.1.3
- Release names: release-2023-Q1, stable-build
- Feature tags: feature-auth, milestone-beta

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME v1.0.0                    # Tag with default message
  $FUNCNAME v1.2.0 \"Release 1.2.0\"   # Tag with custom message
  $FUNCNAME stable \"Stable release\"   # Named release
"

  if [[ -z $1 ]] || [[ $1 == "-?" ]] || [[ $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  local commit_msg="Tag $1 creation."
  if [[ -n "$2" ]]; then
    commit_msg="$2"
  fi
  
  echo -e "${CHIEF_COLOR_BLUE}Creating annotated tag:${CHIEF_NO_COLOR} $1"
  echo -e "${CHIEF_COLOR_BLUE}Tag message:${CHIEF_NO_COLOR} $commit_msg"
  if ! git tag -a "$1" -m "$commit_msg"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git tag failed."
    return 1
  fi
  echo -e "${CHIEF_COLOR_BLUE}Pushing tag to remote...${CHIEF_NO_COLOR}"
  if ! git push origin "$1"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git push failed. Tag may exist only locally."
    return 1
  fi
  echo -e "${CHIEF_COLOR_GREEN}Tag created and pushed successfully${CHIEF_NO_COLOR}"
}

function chief.git_branch() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <branch_name>

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Create a new Git branch and set up remote tracking.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  branch_name  Name for the new branch

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git checkout -b <branch_name> (create new branch from current HEAD and switch to it)
2. git push -u origin <branch_name> (push to remote with upstream tracking)

${CHIEF_COLOR_MAGENTA}Branch Naming Best Practices:${CHIEF_NO_COLOR}
- feature/feature-name (new features)
- bugfix/issue-description (bug fixes)
- hotfix/urgent-fix (production fixes)
- release/version-number (release branches)

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME feature/user-auth     # Feature branch
  $FUNCNAME bugfix/login-error    # Bug fix branch
  $FUNCNAME release/v2.0          # Release branch
"

  if [[ -z $1 ]] || [[ $1 == "-?" ]] || [[ $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  echo -e "${CHIEF_COLOR_BLUE}Creating new branch:${CHIEF_NO_COLOR} $1"
  if ! git checkout -b "$1"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git checkout -b failed."
    return 1
  fi
  echo -e "${CHIEF_COLOR_BLUE}Setting up remote tracking...${CHIEF_NO_COLOR}"
  if ! git push -u origin "$1"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git push failed. Branch exists locally only."
    return 1
  fi
  echo -e "${CHIEF_COLOR_GREEN}Branch created and tracking set up${CHIEF_NO_COLOR}"
}

function chief.git_rename-branch() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <old_name> <new_name>

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Rename a Git branch locally and update the remote repository.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  old_name  Current name of the branch
  new_name  New name for the branch

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git branch -m <old> <new> (rename branch locally; stops here if that fails)
2. git push -u origin <new> (push the new name and track it)
3. git push origin --delete <old> (only after the new name is on origin, and only if <old> is there)

${CHIEF_COLOR_MAGENTA}Branch Detection:${CHIEF_NO_COLOR}
- Automatically detects if you're on the branch being renamed
- Handles both current and non-current branch renaming
- Never deletes the old remote branch unless the rename and the push of the new name worked

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME feature-old feature/new-auth     # Rename to follow conventions
  $FUNCNAME bugfix-123 bugfix/issue-123     # Add proper namespace
  $FUNCNAME temp release/v1.0                # Rename for release
"

  if [[ -z $2 ]] || [[ $1 == "-?" ]] || [[ $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  local current_branch=$(git symbolic-ref --short -q HEAD)
  echo -e "${CHIEF_COLOR_BLUE}Renaming branch:${CHIEF_NO_COLOR} $1 → $2"

  if [[ "$current_branch" == "$1" ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Renaming current branch...${CHIEF_NO_COLOR}"
  else
    echo -e "${CHIEF_COLOR_BLUE}Renaming non-current branch...${CHIEF_NO_COLOR}"
  fi
  if ! git branch -m "$1" "$2"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Local rename failed; nothing was changed on the remote."
    return 1
  fi

  echo -e "${CHIEF_COLOR_BLUE}Pushing new branch to remote...${CHIEF_NO_COLOR}"
  if ! git push -u origin "$2"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Pushing $2 failed. The branch is renamed locally; origin still has $1 (if it had it)."
    echo -e "${CHIEF_COLOR_BLUE}Finish by hand:${CHIEF_NO_COLOR} git push -u origin $2 && git push origin --delete $1"
    return 1
  fi
  if git ls-remote --exit-code --heads origin "$1" >/dev/null 2>&1; then
    echo -e "${CHIEF_COLOR_BLUE}Deleting old branch from remote...${CHIEF_NO_COLOR}"
    if ! git push origin --delete "$1"; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} $2 is on origin, but deleting the old $1 there failed."
      echo -e "${CHIEF_COLOR_BLUE}Retry with:${CHIEF_NO_COLOR} git push origin --delete $1"
      return 1
    fi
  fi
  echo -e "${CHIEF_COLOR_GREEN}Branch renamed successfully${CHIEF_NO_COLOR}"
}

function chief.git_delete-tag() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <tag_name>

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Delete a Git tag both locally and from the remote repository.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  tag_name  Name of the tag to delete

${CHIEF_COLOR_RED}Warning:${CHIEF_NO_COLOR}
This operation permanently removes the tag from both local and remote repositories.
Use with caution, especially for published releases.

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git tag -d <tag_name> (delete tag from local repository; stops here if that fails)
2. git push origin :refs/tags/<tag_name> (only after the local delete worked, and only if origin has the tag)

${CHIEF_COLOR_MAGENTA}Common Use Cases:${CHIEF_NO_COLOR}
- Remove incorrectly created tags
- Delete test/development tags
- Clean up abandoned release candidates

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME v1.0.0-rc1      # Delete release candidate
  $FUNCNAME test-tag        # Remove test tag
  $FUNCNAME old-release     # Clean up old tag
"

  if [[ -z $1 ]] || [[ $1 == "-?" ]] || [[ $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  if ! git rev-parse -q --verify "refs/tags/$1" >/dev/null; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} No local tag named: $1; nothing was deleted."
    echo -e "${CHIEF_COLOR_BLUE}To delete it on origin only:${CHIEF_NO_COLOR} git push origin :refs/tags/$1"
    return 1
  fi

  echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} This will permanently delete tag: $1"
  echo -e "${CHIEF_COLOR_BLUE}Deleting local tag...${CHIEF_NO_COLOR}"
  if ! git tag -d "$1"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Local delete failed; the remote tag was left alone."
    return 1
  fi
  if git ls-remote --exit-code --tags origin "refs/tags/$1" >/dev/null 2>&1; then
    echo -e "${CHIEF_COLOR_BLUE}Deleting remote tag...${CHIEF_NO_COLOR}"
    if ! git push origin ":refs/tags/$1"; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Remote delete failed; the local tag is already deleted."
      echo -e "${CHIEF_COLOR_BLUE}Retry with:${CHIEF_NO_COLOR} git push origin :refs/tags/$1"
      return 1
    fi
  else
    echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} No tag $1 on origin; deleted locally only."
  fi
  echo -e "${CHIEF_COLOR_GREEN}Tag deleted successfully${CHIEF_NO_COLOR}"
}

function chief.git_amend() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [options] [commit_message]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Amend the last commit with staged changes and/or update the commit message.
Handles both local-only commits and commits that have been pushed to remote.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  commit_message  Optional new commit message (if omitted, keeps current message)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -y, --yes       Force-push without asking when the original commit was already pushed
  -?, --help      Show this help

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git add . (stage any new changes)
2. git commit --amend [-m \"<message>\"] (amend last commit; stops here if that fails)
3. git push, or git push --force-with-lease after asking (if the original commit was already pushed)

${CHIEF_COLOR_MAGENTA}Smart Push Logic:${CHIEF_NO_COLOR}
- If commit was never pushed: performs regular push
- If commit was already pushed: asks, then uses --force-with-lease against the commit you amended
- A regular push that is rejected is never turned into a force push

${CHIEF_COLOR_BLUE}Common Use Cases:${CHIEF_NO_COLOR}
- Add forgotten files to last commit
- Fix typos in commit message
- Add Jira ID required by pre-commit hooks
- Include additional changes in last commit
- Correct commit message format

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME                           # Amend with staged changes, keep message
  $FUNCNAME \"PROJ-123: Fix login bug\"  # Amend with new message
  $FUNCNAME -y \"Add missing Jira ID\"    # Amend a pushed commit, force-push without asking

${CHIEF_COLOR_RED}Safety Notes:${CHIEF_NO_COLOR}
- Only amends the most recent commit
- Rewriting a pushed commit asks first; the lease refuses if anyone pushed on top of it
- Automatically stages changes before amending
"

  local yes=false message=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -\?|--help)
        __chief_help_print "${USAGE}"
        return
        ;;
      -y|--yes)
        yes=true
        shift
        ;;
      --)
        shift
        message="${1:-$message}"
        break
        ;;
      *)
        message="$1"
        shift
        ;;
    esac
  done

  echo -e "${CHIEF_COLOR_BLUE}Repository:${CHIEF_NO_COLOR} $(git config --get remote.origin.url)"

  local current_branch orig_commit
  current_branch=$(git symbolic-ref --short -q HEAD)
  if [[ -z "$current_branch" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Not on a branch (detached HEAD); nothing to amend and push."
    return 1
  fi
  if ! orig_commit=$(git rev-parse -q --verify HEAD); then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} No commit to amend yet."
    return 1
  fi

  # Where this branch pushes: its upstream, else origin/<branch> (as before).
  local remote merge_ref upstream_ref=""
  remote=$(git config --get "branch.${current_branch}.remote")
  merge_ref=$(git config --get "branch.${current_branch}.merge")
  if [[ -n "$remote" && -n "$merge_ref" && "$remote" != "." ]]; then
    upstream_ref="refs/remotes/${remote}/${merge_ref#refs/heads/}"
  else
    remote=origin
    merge_ref="refs/heads/${current_branch}"
    upstream_ref="refs/remotes/origin/${current_branch}"
  fi
  git rev-parse -q --verify "$upstream_ref" >/dev/null || upstream_ref=""

  # Stage any new changes
  echo -e "${CHIEF_COLOR_BLUE}Staging changes...${CHIEF_NO_COLOR}"
  git add .

  # Check if there are any staged changes or if we're just changing the message
  local has_staged_changes
  has_staged_changes=$(git diff --cached --name-only | wc -l)

  # Amend the commit
  local amend_ok=true
  if [[ -n "$message" ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Amending commit with new message:${CHIEF_NO_COLOR} $message"
    git commit --amend -m "$message" || amend_ok=false
  else
    if [[ $has_staged_changes -gt 0 ]]; then
      echo -e "${CHIEF_COLOR_BLUE}Amending commit with staged changes (keeping message)...${CHIEF_NO_COLOR}"
    else
      echo -e "${CHIEF_COLOR_YELLOW}No staged changes found. Use with a message to update commit message only.${CHIEF_NO_COLOR}"
      return 1
    fi
    git commit --amend --no-edit || amend_ok=false
  fi
  if ! $amend_ok; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git commit --amend failed (a hook rejected it, or another git error); nothing was pushed."
    return 1
  fi

  # Was the commit we just replaced already on the remote? Test the original commit, not the
  # new one: the amended commit is never an ancestor of the remote branch.
  if [[ -n "$upstream_ref" ]] && git merge-base --is-ancestor "$orig_commit" "$upstream_ref" 2>/dev/null; then
    echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} The commit you amended is already on ${upstream_ref#refs/remotes/}; publishing the amend rewrites that branch's history."
    if ! $yes && ! chief.etc_ask-yes-or-no "Force-push (--force-with-lease) the amended commit?"; then
      echo -e "${CHIEF_COLOR_YELLOW}Amended locally only; nothing was pushed.${CHIEF_NO_COLOR}"
      echo -e "${CHIEF_COLOR_BLUE}Push later with:${CHIEF_NO_COLOR} git push --force-with-lease=${merge_ref}:${orig_commit} ${remote} HEAD:${merge_ref}"
      return 1
    fi
    # Lease against the commit we amended, not the tracking ref (which a fetch may have moved),
    # so the push refuses if anyone pushed on top of it.
    echo -e "${CHIEF_COLOR_BLUE}Force-pushing with lease...${CHIEF_NO_COLOR}"
    if ! git push --force-with-lease="${merge_ref}:${orig_commit}" "$remote" "HEAD:${merge_ref}"; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git push --force-with-lease failed (the remote branch changed since the commit you amended?). The amend exists locally."
      return 1
    fi
  else
    # This is a new commit or remote doesn't exist, use regular push
    echo -e "${CHIEF_COLOR_BLUE}Pushing amended commit...${CHIEF_NO_COLOR}"
    if ! git push; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git push failed. The amend exists locally; it was not force-pushed."
      return 1
    fi
  fi

  echo -e "${CHIEF_COLOR_GREEN}Commit amended and pushed successfully${CHIEF_NO_COLOR}"
}

function chief.git_delete-branch() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <branch_name>

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Delete a Git branch both locally and from the remote repository.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  branch_name  Name of the branch to delete

${CHIEF_COLOR_RED}Warning:${CHIEF_NO_COLOR}
This operation permanently removes the branch from both local and remote repositories.
Ensure the branch is merged or no longer needed.

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git branch -d <branch_name> (delete branch from local repository)
2. git push origin --delete <branch_name> (delete branch from remote repository)

${CHIEF_COLOR_MAGENTA}Safety Features:${CHIEF_NO_COLOR}
- Refuses a branch that isn't merged into the current branch (nothing is deleted)
- Deletes on the remote only after the local delete worked
- Cannot delete currently checked out branch

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME feature/completed-auth    # Delete merged feature
  $FUNCNAME bugfix/fixed-issue-123    # Remove completed bugfix
  $FUNCNAME temp-experiment           # Clean up experimental branch
"

  if [[ -z $1 ]] || [[ $1 == "-?" ]] || [[ $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  local current_branch=$(git symbolic-ref --short -q HEAD)
  if [[ "$current_branch" == "$1" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Cannot delete currently checked out branch: $1"
    echo -e "${CHIEF_COLOR_BLUE}Switch to another branch first:${CHIEF_NO_COLOR} git checkout main"
    return 1
  fi

  if ! git rev-parse -q --verify "refs/heads/$1" >/dev/null; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} No local branch named: $1"
    return 1
  fi
  # git branch -d also accepts a branch that is only merged into its own upstream, which this
  # command deletes next, so check against the current branch here.
  if ! git merge-base --is-ancestor "refs/heads/$1" HEAD; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} $1 is not merged into ${current_branch:-HEAD}; nothing was deleted."
    echo -e "${CHIEF_COLOR_BLUE}Merge it first, or delete it by hand:${CHIEF_NO_COLOR} git branch -D $1 && git push origin --delete $1"
    return 1
  fi

  echo -e "${CHIEF_COLOR_BLUE}Deleting local branch:${CHIEF_NO_COLOR} $1"
  if ! git branch -d "$1"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Local delete failed; the remote branch was left alone."
    return 1
  fi
  if git ls-remote --exit-code --heads origin "$1" >/dev/null 2>&1; then
    echo -e "${CHIEF_COLOR_BLUE}Deleting remote branch...${CHIEF_NO_COLOR}"
    if ! git push origin --delete "$1"; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Remote delete failed; the local branch is already deleted."
      return 1
    fi
  else
    echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} No branch $1 on origin; deleted locally only."
  fi
  echo -e "${CHIEF_COLOR_GREEN}Branch deleted successfully${CHIEF_NO_COLOR}"
}

# Internal: set a global credential helper key without silently replacing someone else's.
# Usage: __chief_git_set_global_helper <key> <value> <replace_ok_regex> <yes>
# Same value: nothing to do. Another value matching <replace_ok_regex> (ours): replaced.
# Any other value: asks first, unless <yes> is true. Returns 1 when nothing was set.
function __chief_git_set_global_helper() {
  local key="$1" value="$2" replace_ok="$3" yes="$4"
  local existing count
  existing="$(git config --global --get-all "$key" 2>/dev/null)"
  count=$(printf '%s' "$existing" | grep -c '' || true)
  if (( count > 1 )); then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ~/.gitconfig has $count values for $key; nothing was changed."
    echo -e "${CHIEF_COLOR_BLUE}See them with:${CHIEF_NO_COLOR} git config --global --get-all $key"
    return 1
  fi
  if [[ "$existing" == "$value" ]]; then
    echo -e "${CHIEF_COLOR_GREEN}Already configured:${CHIEF_NO_COLOR} $key"
    return 0
  fi
  if [[ -n "$existing" ]] && ! [[ "$existing" =~ $replace_ok ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} $key is already set to: $existing"
    if [[ "$yes" != true ]] && ! chief.etc_ask-yes-or-no "Replace it?"; then
      echo -e "${CHIEF_COLOR_YELLOW}Left unchanged.${CHIEF_NO_COLOR}"
      return 1
    fi
  fi
  if ! git config --global "$key" "$value"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git config --global $key failed."
    return 1
  fi
  return 0
}

function chief.git_cred-cache() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [options] [seconds]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Configure Git credential handling to avoid repeated password prompts.
Supports both cache-based and environment variable authentication.
An existing global helper that isn't Chief's own is only replaced after you say yes.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --env, -e        Use environment variables (GIT_USER, GIT_PASSWORD), for one host only
  --host <host>    Host the --env credentials are for (default: the host of origin's https URL)
  -y, --yes        Replace an existing global helper without asking
  -?, --help       Show this help

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  seconds       Cache timeout in seconds (cache mode only, default: 86400 = 1 day)

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git config --global credential.helper \"cache --timeout=<seconds>\" (cache mode: set credential cache with optional timeout)
2. git config --global credential.https://<host>.helper '<helper>' (environment mode --env: answer with GIT_USER and GIT_PASSWORD, for https://<host> only)

${CHIEF_COLOR_GREEN}Cache Mode (Default):${CHIEF_NO_COLOR}
- Stores credentials in memory with timeout
- Prompts once, then reuses cached credentials
- Automatically expires after specified time

${CHIEF_COLOR_GREEN}Environment Mode (--env):${CHIEF_NO_COLOR}
- Reads credentials from GIT_USER and GIT_PASSWORD environment variables
- Only https://<host> gets them; any other server Git talks to does not
- No caching or timeouts needed
- Ideal for CI/CD pipelines and automated environments

${CHIEF_COLOR_MAGENTA}Common Cache Timeouts:${CHIEF_NO_COLOR}
- 3600    = 1 hour
- 14400   = 4 hours
- 28800   = 8 hours
- 86400   = 1 day (default)
- 604800  = 1 week

${CHIEF_COLOR_BLUE}Security Considerations:${CHIEF_NO_COLOR}
- Cache mode: credentials stored in memory only
- Environment mode: ensure GIT_USER/GIT_PASSWORD are secure; they go to one https host only
- Use shorter timeouts on shared machines

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME                          # Cache for 1 day (default)
  $FUNCNAME 3600                     # Cache for 1 hour
  $FUNCNAME --env                    # Env credentials for origin's host
  $FUNCNAME -e --host github.com     # Env credentials for github.com only

${CHIEF_COLOR_BLUE}Environment Variable Setup:${CHIEF_NO_COLOR}
  export GIT_USER=your_username
  export GIT_PASSWORD=your_password
  $FUNCNAME --env
"

  local re='^[0-9]+$'
  local use_env_mode=false
  local timeout_value=""
  local host="" yes=false

  # Parse options
  while [[ $# -gt 0 ]]; do
    case $1 in
      --env|-e)
        use_env_mode=true
        shift
        ;;
      --host)
        if [[ -z "$2" ]]; then
          echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} --host needs a host name"
          return 1
        fi
        host="$2"
        shift 2
        ;;
      --host=*)
        host="${1#--host=}"
        shift
        ;;
      -y|--yes)
        yes=true
        shift
        ;;
      -\?|--help)
        __chief_help_print "${USAGE}"
        return
        ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $1"
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        if [[ -z "$timeout_value" ]]; then
          timeout_value="$1"
        else
          echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Multiple timeout values provided"
          __chief_help_print "${USAGE}"
          return 1
        fi
        shift
        ;;
    esac
  done

  # Environment variable mode
  if [[ "$use_env_mode" == true ]]; then
    if [[ -n "$timeout_value" ]]; then
      echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} Timeout value ignored in environment mode"
    fi

    # A global, unscoped helper would hand these credentials to any server that asks (any https
    # remote, submodule or redirect), so scope it to one host.
    if [[ -z "$host" ]]; then
      local origin_url
      origin_url="$(git config --get remote.origin.url 2>/dev/null)"
      if [[ "$origin_url" =~ ^https://([^/@]+@)?([^/]+) ]]; then
        host="${BASH_REMATCH[2]}"
      else
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} No host given, and origin is not an https URL${origin_url:+ ($origin_url)}."
        echo -e "${CHIEF_COLOR_BLUE}Name the host:${CHIEF_NO_COLOR} $FUNCNAME --env --host github.com"
        return 1
      fi
    fi
    host="${host#https://}"
    host="${host%%/*}"
    if ! [[ "$host" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]+)?$ ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Not a host name: $host"
      return 1
    fi

    local key="credential.https://${host}.helper"
    local helper='!f() { test "$1" = get || return 0; test -n "$GIT_USER" && echo "username=$GIT_USER"; test -n "$GIT_PASSWORD" && echo "password=$GIT_PASSWORD"; }; f'
    echo -e "${CHIEF_COLOR_BLUE}Configuring environment variable credential helper for:${CHIEF_NO_COLOR} https://${host}"
    # Replace without asking only a helper from this command (an earlier version of it included).
    __chief_git_set_global_helper "$key" "$helper" 'GIT_PASSWORD' "$yes" || return 1
    echo -e "${CHIEF_COLOR_GREEN}Git will use GIT_USER and GIT_PASSWORD for https://${host} only${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_YELLOW}Ensure the following variables are set:${CHIEF_NO_COLOR}"
    echo -e "  export GIT_USER=your_username"
    echo -e "  export GIT_PASSWORD=your_password"

    # Earlier versions of this command set the helper for every host.
    if git config --global --get-all credential.helper 2>/dev/null | grep -q 'GIT_PASSWORD'; then
      echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} ~/.gitconfig still has an unscoped credential.helper that sends GIT_USER/GIT_PASSWORD to every host (set by an earlier version of this command)."
      echo -e "${CHIEF_COLOR_BLUE}Remove it with:${CHIEF_NO_COLOR} git config --global --unset credential.helper GIT_PASSWORD"
    fi
    return
  fi

  # Cache mode (default behavior)
  if [[ -z "$timeout_value" ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Setting default credential cache:${CHIEF_NO_COLOR} 86400 seconds (1 day)"
    __chief_git_set_global_helper credential.helper "cache --timeout=86400" '^cache( |$)' "$yes" || return 1
    echo -e "${CHIEF_COLOR_GREEN}Git credentials will be cached for 1 day${CHIEF_NO_COLOR}"
  elif [[ $timeout_value =~ $re ]]; then
    local hours=$((${timeout_value}/3600))
    echo -e "${CHIEF_COLOR_BLUE}Setting credential cache:${CHIEF_NO_COLOR} $timeout_value seconds (~$hours hours)"
    __chief_git_set_global_helper credential.helper "cache --timeout=$timeout_value" '^cache( |$)' "$yes" || return 1
    echo -e "${CHIEF_COLOR_GREEN}Git credentials will be cached for $timeout_value seconds${CHIEF_NO_COLOR}"
  else
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Invalid timeout value. Must be a number."
    __chief_help_print "${USAGE}"
    return 1
  fi
}

function chief.git_set-url() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <new_url>

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Change the remote origin URL for the Git repository.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  new_url  New remote repository URL

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git config --get remote.origin.url (display current remote origin URL)
2. git remote set-url origin <new_url> (set remote origin to new URL)
3. git config --get remote.origin.url (display new URL for verification)

${CHIEF_COLOR_GREEN}Supported URL Formats:${CHIEF_NO_COLOR}
- HTTPS: https://github.com/user/repo.git
- SSH: git@github.com:user/repo.git
- GitHub CLI: gh:user/repo
- Local: /path/to/local/repo.git

${CHIEF_COLOR_MAGENTA}Common Use Cases:${CHIEF_NO_COLOR}
- Switch from HTTPS to SSH authentication
- Change repository ownership/organization
- Move repository to different hosting service
- Update after repository rename

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME git@github.com:user/repo.git          # Switch to SSH
  $FUNCNAME https://gitlab.com/user/repo.git      # Move to GitLab
  $FUNCNAME git@github.com:neworg/repo.git        # Change organization
"

  if [[ -z $1 ]] || [[ $1 == "-?" ]] || [[ $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  echo -e "${CHIEF_COLOR_BLUE}Current URL:${CHIEF_NO_COLOR}"
  git config --get remote.origin.url
  echo -e "${CHIEF_COLOR_BLUE}Changing to:${CHIEF_NO_COLOR} $1"
  if ! git remote set-url origin "$1"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git remote set-url failed (not in a repository, or no remote named origin)."
    return 1
  fi
  echo -e "${CHIEF_COLOR_GREEN}Remote URL updated successfully${CHIEF_NO_COLOR}"
  echo -e "${CHIEF_COLOR_BLUE}New URL:${CHIEF_NO_COLOR} $(git config --get remote.origin.url)"
}

function chief.git_config-user() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [options] <username> [email]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Configure Git username and email for the current repository or globally.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -g, --global      Apply configuration globally (all repositories)
  -l, --local       Apply to current repository only (default)
  -s, --show        Show current configuration and exit
  -?, --help        Show this help

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  username          Git username for commits
  email             Git email address (optional)

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git config [--local|--global] user.name \"<name>\"; git config ... user.email \"<email>\" (set mode: set user.name and optionally user.email)
2. git config user.name; git config user.email (show mode -s/--show: display current local and global configuration)

${CHIEF_COLOR_GREEN}Local Mode (Default):${CHIEF_NO_COLOR}
- Configuration applies to current repository only
- Overrides global settings for this repository
- Requires being inside a Git repository

${CHIEF_COLOR_GREEN}Global Mode (--global):${CHIEF_NO_COLOR}
- Configuration applies to all repositories
- Sets default values for new repositories
- Can be overridden by local repository settings

${CHIEF_COLOR_MAGENTA}Configuration Priority:${CHIEF_NO_COLOR}
1. Local repository settings (highest priority)
2. Global user settings
3. System-wide settings (lowest priority)

${CHIEF_COLOR_BLUE}Common Use Cases:${CHIEF_NO_COLOR}
- Set personal info for all repositories globally
- Use work email for specific work repositories
- Configure different identities for different projects
- Update email after changing providers

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME \"John Doe\" john@example.com        # Set both locally
  $FUNCNAME -g \"John Doe\" john@example.com     # Set both globally
  $FUNCNAME \"John Doe\"                         # Set username only (locally)
  $FUNCNAME -g \"John Doe\"                      # Set username only (globally)
  $FUNCNAME -s                                   # Show current settings
  $FUNCNAME --show                               # Show current settings

${CHIEF_COLOR_BLUE}Verification:${CHIEF_NO_COLOR}
After configuration, verify with:
  git config user.name
  git config user.email
"

  local scope="--local"
  local show_config=false
  local username=""
  local email=""
  
  # Parse options
  while [[ $# -gt 0 ]]; do
    case $1 in
      -g|--global)
        scope="--global"
        shift
        ;;
      -l|--local)
        scope="--local"
        shift
        ;;
      -s|--show)
        show_config=true
        shift
        ;;
      -\?|--help)
        __chief_help_print "${USAGE}"
        return
        ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $1"
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        if [[ -z "$username" ]]; then
          username="$1"
        elif [[ -z "$email" ]]; then
          email="$1"
        else
          echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Too many arguments"
          __chief_help_print "${USAGE}"
          return 1
        fi
        shift
        ;;
    esac
  done

  # Show configuration mode
  if [[ "$show_config" == true ]]; then
    if [[ -n "$username" || -n "$email" ]]; then
      echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} Username/email arguments ignored in show mode"
    fi
    
    echo -e "${CHIEF_COLOR_CYAN}Current Git Configuration:${CHIEF_NO_COLOR}"
    echo ""
    
    # Get effective values to determine which config is active
    local effective_name
    local effective_email
    effective_name=$(git config user.name 2>/dev/null)
    effective_email=$(git config user.email 2>/dev/null)
    
    # Show local settings if in a git repository
    if git rev-parse --git-dir >/dev/null 2>&1; then
      local local_name
      local local_email
      local_name=$(git config --local user.name 2>/dev/null)
      local_email=$(git config --local user.email 2>/dev/null)
      
      # Check if local config is being used
      local local_active=false
      if [[ -n "$local_name" && "$local_name" == "$effective_name" ]] || [[ -n "$local_email" && "$local_email" == "$effective_email" ]]; then
        local_active=true
      fi
      
      if [[ "$local_active" == true ]]; then
        echo -e "${CHIEF_COLOR_BLUE}Local (Repository) ${CHIEF_COLOR_GREEN}← ACTIVE${CHIEF_NO_COLOR}"
      else
        echo -e "${CHIEF_COLOR_BLUE}Local (Repository):${CHIEF_NO_COLOR}"
      fi
      
      echo -e "  Name:  ${local_name:-"${CHIEF_COLOR_YELLOW}(not set)${CHIEF_NO_COLOR}"}"
      echo -e "  Email: ${local_email:-"${CHIEF_COLOR_YELLOW}(not set)${CHIEF_NO_COLOR}"}"
      echo ""
    fi
    
    # Show global settings
    local global_name
    local global_email
    global_name=$(git config --global user.name 2>/dev/null)
    global_email=$(git config --global user.email 2>/dev/null)
    
    # Check if global config is being used (when local is not set or not active)
    local global_active=false
    if git rev-parse --git-dir >/dev/null 2>&1; then
      # In a repo: global is active if local is not set and global matches effective
      local local_name_set
      local local_email_set
      local_name_set=$(git config --local user.name 2>/dev/null)
      local_email_set=$(git config --local user.email 2>/dev/null)
      
      if ([[ -z "$local_name_set" ]] && [[ -n "$global_name" && "$global_name" == "$effective_name" ]]) || 
         ([[ -z "$local_email_set" ]] && [[ -n "$global_email" && "$global_email" == "$effective_email" ]]); then
        global_active=true
      fi
    else
      # Not in a repo: global is active if it matches effective
      if [[ -n "$global_name" && "$global_name" == "$effective_name" ]] || [[ -n "$global_email" && "$global_email" == "$effective_email" ]]; then
        global_active=true
      fi
    fi
    
    if [[ "$global_active" == true ]]; then
      echo -e "${CHIEF_COLOR_BLUE}Global (User) ${CHIEF_COLOR_GREEN}← ACTIVE${CHIEF_NO_COLOR}"
    else
      echo -e "${CHIEF_COLOR_BLUE}Global (User):${CHIEF_NO_COLOR}"
    fi
    
    echo -e "  Name:  ${global_name:-"${CHIEF_COLOR_YELLOW}(not set)${CHIEF_NO_COLOR}"}"
    echo -e "  Email: ${global_email:-"${CHIEF_COLOR_YELLOW}(not set)${CHIEF_NO_COLOR}"}"
    
    # Show warning if no configuration is active
    if [[ -z "$effective_name" && -z "$effective_email" ]]; then
      echo ""
      echo -e "${CHIEF_COLOR_RED}Warning: No Git user configuration found!${CHIEF_NO_COLOR}"
    fi
    
    return
  fi

  # Validate arguments
  if [[ -z "$username" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Username is required"
    __chief_help_print "${USAGE}"
    return 1
  fi

  # Check if we're in a git repository for local mode
  if [[ "$scope" == "--local" ]] && ! git rev-parse --git-dir >/dev/null 2>&1; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Not in a Git repository. Use --global or run from inside a repository."
    return 1
  fi

  # Apply configuration
  local scope_text
  if [[ "$scope" == "--global" ]]; then
    scope_text="globally"
  else
    scope_text="for current repository"
    echo -e "${CHIEF_COLOR_BLUE}Repository:${CHIEF_NO_COLOR} $(git config --get remote.origin.url 2>/dev/null || echo "$(pwd)")"
  fi

  echo -e "${CHIEF_COLOR_BLUE}Configuring Git user $scope_text...${CHIEF_NO_COLOR}"
  
  # Set username
  if ! git config $scope user.name "$username"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Could not set user.name."
    return 1
  fi
  echo -e "${CHIEF_COLOR_GREEN}Username set:${CHIEF_NO_COLOR} $username"

  # Set email if provided
  if [[ -n "$email" ]]; then
    if ! git config $scope user.email "$email"; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Could not set user.email (user.name was set)."
      return 1
    fi
    echo -e "${CHIEF_COLOR_GREEN}Email set:${CHIEF_NO_COLOR} $email"
  fi
  
  echo -e "${CHIEF_COLOR_GREEN}Git user configuration completed${CHIEF_NO_COLOR}"
  
  # Show verification info
  echo -e "${CHIEF_COLOR_YELLOW}Verify with:${CHIEF_NO_COLOR}"
  echo -e "  git config user.name"
  echo -e "  git config user.email"
}

function chief.git_reset-soft() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Undo the last commit while keeping all changes staged for re-commit.

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git reset --soft HEAD~1 (reset HEAD to previous commit, keep changes staged)
2. Working directory unchanged; all last-commit changes remain staged for re-commit

${CHIEF_COLOR_MAGENTA}Key Benefits:${CHIEF_NO_COLOR}
- Safe operation (no data loss)
- Changes remain staged for easy re-commit
- Allows fixing commit messages or adding forgotten files
- Ideal for correcting the most recent commit

${CHIEF_COLOR_BLUE}When to Use:${CHIEF_NO_COLOR}
- Fix typos in the last commit message
- Add forgotten files to the last commit
- Split the last commit into multiple commits
- Correct staging mistakes in recent commit

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME          # Undo last commit, keep changes staged
  
${CHIEF_COLOR_BLUE}After running this command:${CHIEF_NO_COLOR}
- Previous commit is removed from history
- All files from that commit remain staged
- Use 'git commit' to create new commit with same or different message
"

  if [[ $1 == "-?" || $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  echo -e "${CHIEF_COLOR_BLUE}Repository:${CHIEF_NO_COLOR} $(git config --get remote.origin.url)"
  if ! git rev-parse -q --verify 'HEAD~1' >/dev/null; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} No earlier commit to go back to (first commit, or not in a repository); nothing was changed."
    return 1
  fi
  echo -e "${CHIEF_COLOR_BLUE}Undoing last commit (keeping changes staged)...${CHIEF_NO_COLOR}"
  if ! git reset --soft HEAD~1; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git reset --soft failed; nothing was changed."
    return 1
  fi
  echo -e "${CHIEF_COLOR_GREEN}Last commit undone - changes remain staged${CHIEF_NO_COLOR}"
  echo -e "${CHIEF_COLOR_YELLOW}Tip:${CHIEF_NO_COLOR} Use 'git status' to see staged files"
}

function chief.git_reset-hard() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [options]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Reset local repository to match the latest remote version, discarding all local changes.
The current branch is reset to its upstream (for example origin/main) after a fetch, so
local commits that were never pushed are discarded too. Asks before doing it.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -n, --dry-run   Show what files would be affected without making changes
  -y, --yes       Reset without asking
  -?, --help      Show this help

${CHIEF_COLOR_RED}Warning:${CHIEF_NO_COLOR}
This operation permanently discards all uncommitted local changes and unpushed commits!
Use with extreme caution.

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git config --get remote.origin.url (display current remote URL for verification)
2. git fetch (update the upstream branch; the current branch must have one)
3. Show the unpushed commits and changed files, and ask (unless -y)
4. git reset --hard @{u} (discard all local changes, match the upstream branch)

${CHIEF_COLOR_MAGENTA}When to Use:${CHIEF_NO_COLOR}
- Local repository is in broken state
- Want to abandon all local changes
- Need clean slate matching remote
- Resolving complex merge conflicts

${CHIEF_COLOR_BLUE}Safer Alternatives:${CHIEF_NO_COLOR}
- git stash (save changes temporarily)
- git checkout -- <file> (reset specific files)
- git clean -fd (remove untracked files only)
- git reset --hard (discard uncommitted changes only, keep local commits)

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME              # Reset to the remote branch, after asking
  $FUNCNAME -n           # Dry-run: show what files would be affected (SAFE)
  $FUNCNAME -y           # Reset without asking

${CHIEF_COLOR_YELLOW}Recovery Note:${CHIEF_NO_COLOR}
Uncommitted changes reset by this command cannot be recovered. Discarded local
commits stay reachable for a while through git reflog.
"

  local dry_run=false yes=false

  # Parse options
  while [[ $# -gt 0 ]]; do
    case $1 in
      -n|--dry-run)
        dry_run=true
        shift
        ;;
      -y|--yes)
        yes=true
        shift
        ;;
      -\?|--help)
        __chief_help_print "${USAGE}"
        return
        ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $1"
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} This command takes no positional arguments"
        __chief_help_print "${USAGE}"
        return 1
        ;;
    esac
  done

  echo -e "${CHIEF_COLOR_BLUE}Repository:${CHIEF_NO_COLOR} $(git config --get remote.origin.url)"

  local current_branch upstream
  current_branch=$(git symbolic-ref --short -q HEAD)
  if [[ -z "$current_branch" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Not on a branch (detached HEAD); nothing was changed."
    return 1
  fi
  if ! upstream=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null) || [[ -z "$upstream" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} $current_branch has no upstream branch to match; nothing was changed."
    echo -e "${CHIEF_COLOR_BLUE}Set one with:${CHIEF_NO_COLOR} git branch -u origin/$current_branch ${CHIEF_COLOR_BLUE}(or discard uncommitted changes only:${CHIEF_NO_COLOR} git reset --hard${CHIEF_COLOR_BLUE})${CHIEF_NO_COLOR}"
    return 1
  fi

  echo -e "${CHIEF_COLOR_BLUE}Fetching latest from remote...${CHIEF_NO_COLOR}"
  if ! git fetch; then
    if [[ "$dry_run" == true ]]; then
      echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} git fetch failed; showing what would change against the last fetched $upstream."
    else
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git fetch failed; nothing was changed."
      return 1
    fi
  fi

  local modified_files staged_files untracked_files unpushed incoming file
  modified_files=$(git diff --name-only HEAD 2>/dev/null)
  staged_files=$(git diff --name-only --cached 2>/dev/null)
  untracked_files=$(git ls-files --others --exclude-standard 2>/dev/null)
  unpushed=$(git log --oneline '@{u}..HEAD' 2>/dev/null)
  incoming=$(git rev-list --count 'HEAD..@{u}' 2>/dev/null)
  [[ "$incoming" == 0 ]] && incoming=""

  # Dry-run mode
  if [[ "$dry_run" == true ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}DRY RUN: Analyzing what would be affected by git reset --hard $upstream${CHIEF_NO_COLOR}"
    echo ""

    if [[ -n "$unpushed" ]]; then
      echo -e "${CHIEF_COLOR_CYAN}Local commits not on $upstream that would be discarded:${CHIEF_NO_COLOR}"
      while IFS= read -r file; do
        [[ -n "$file" ]] && echo "  - $file"
      done <<< "$unpushed"
      echo ""
    fi

    # Show modified files that would be reset
    if [[ -n "$modified_files" ]]; then
      echo -e "${CHIEF_COLOR_CYAN}Modified files that would be reset:${CHIEF_NO_COLOR}"
      while IFS= read -r file; do
        [[ -n "$file" ]] && echo "  - $file"
      done <<< "$modified_files"
      echo ""
    fi

    # Show staged files that would be reset
    if [[ -n "$staged_files" ]]; then
      echo -e "${CHIEF_COLOR_CYAN}Staged files that would be reset:${CHIEF_NO_COLOR}"
      while IFS= read -r file; do
        [[ -n "$file" ]] && echo "  - $file"
      done <<< "$staged_files"
      echo ""
    fi

    # Show untracked files that would be removed (if git clean would run)
    if [[ -n "$untracked_files" ]]; then
      echo -e "${CHIEF_COLOR_CYAN}Untracked files that would remain (git reset --hard doesn't remove these):${CHIEF_NO_COLOR}"
      while IFS= read -r file; do
        [[ -n "$file" ]] && echo "  - $file"
      done <<< "$untracked_files"
      echo ""
      echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} To remove untracked files, use: git clean -fd"
    fi

    echo -e "${CHIEF_COLOR_BLUE}Current branch:${CHIEF_NO_COLOR} $current_branch"
    echo -e "${CHIEF_COLOR_BLUE}HEAD commit:${CHIEF_NO_COLOR} $(git rev-parse --short HEAD 2>/dev/null)"
    echo -e "${CHIEF_COLOR_BLUE}Reset target:${CHIEF_NO_COLOR} $upstream ($(git rev-parse --short '@{u}' 2>/dev/null))${incoming:+, $incoming new commit(s) from remote}"
    echo ""

    if [[ -z "$modified_files" && -z "$staged_files" && -z "$unpushed" ]]; then
      echo -e "${CHIEF_SYMBOL_CHECK} Nothing local would be lost - working directory is clean and nothing is unpushed"
    else
      echo -e "${CHIEF_COLOR_RED}${CHIEF_SYMBOL_WARNING}  WARNING: This would permanently discard the above changes!${CHIEF_NO_COLOR}"
    fi

    echo ""
    echo -e "${CHIEF_COLOR_GREEN}DRY RUN COMPLETE${CHIEF_NO_COLOR} - No changes were made"
    echo -e "${CHIEF_COLOR_YELLOW}Remove -n/--dry-run flag to perform actual reset${CHIEF_NO_COLOR}"
    return 0
  fi

  local n_files n_commits
  n_files=$(printf '%s\n%s\n' "$modified_files" "$staged_files" | sed '/^$/d' | sort -u | wc -l | tr -d ' ')
  n_commits=$(printf '%s' "$unpushed" | grep -c '' || true)
  echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} This resets $current_branch to $upstream and discards ALL local changes:"
  echo -e "  ${n_files} changed file(s), ${n_commits} unpushed commit(s). Untracked files are kept."
  if [[ -n "$unpushed" ]]; then
    while IFS= read -r file; do
      [[ -n "$file" ]] && echo "  - $file"
    done <<< "$unpushed"
  fi
  if ! $yes && ! chief.etc_ask-yes-or-no "Discard them and reset to $upstream?"; then
    return 1
  fi

  echo -e "${CHIEF_COLOR_BLUE}Performing hard reset...${CHIEF_NO_COLOR}"
  if ! git reset --hard '@{u}'; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git reset --hard $upstream failed."
    return 1
  fi
  echo -e "${CHIEF_COLOR_GREEN}Local repository reset to match remote${CHIEF_NO_COLOR} ($upstream)"
  if (( n_commits > 0 )); then
    echo -e "${CHIEF_COLOR_BLUE}Discarded commits are still in:${CHIEF_NO_COLOR} git reflog"
  fi
}

function chief.git_untrack() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <file_or_directory>

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Remove a file or directory from Git tracking while keeping it in the working directory.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  file_or_directory  Path to file or directory to untrack

${CHIEF_COLOR_GREEN}Operations Performed:${CHIEF_NO_COLOR}
1. git update-index --no-assume-unchanged <path> (clear assume-unchanged flag)
2. git rm -r --cached <path> (remove from Git index, keep in working directory)

${CHIEF_COLOR_MAGENTA}Common Use Cases:${CHIEF_NO_COLOR}
- Stop tracking configuration files with sensitive data
- Untrack build artifacts that were accidentally added
- Remove large files from version control
- Stop tracking IDE-specific files

${CHIEF_COLOR_BLUE}Important Notes:${CHIEF_NO_COLOR}
- File remains in working directory
- Add to .gitignore to prevent re-tracking
- Use git rm to delete file entirely

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME config/secrets.yml     # Untrack config file
  $FUNCNAME build/                 # Untrack build directory
  $FUNCNAME *.log                  # Untrack log files
"

  if [[ -z $1 ]] || [[ $1 == "-?" ]] || [[ $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  if [[ ! -e "$1" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} File or directory not found: $1"
    return 1
  fi

  echo -e "${CHIEF_COLOR_BLUE}Repository:${CHIEF_NO_COLOR} $(git config --get remote.origin.url)"
  echo -e "${CHIEF_COLOR_BLUE}Untracking:${CHIEF_NO_COLOR} $1"
  # Best effort: clears the flag on a tracked file; it always fails on a directory.
  git update-index --no-assume-unchanged "$1" 2>/dev/null
  if ! git rm -r --cached "$1"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} git rm --cached failed (is $1 tracked?); nothing was untracked."
    return 1
  fi
  echo -e "${CHIEF_COLOR_GREEN}File untracked successfully${CHIEF_NO_COLOR}"
  echo -e "${CHIEF_COLOR_YELLOW}Tip:${CHIEF_NO_COLOR} Add '$1' to .gitignore to prevent re-tracking"
}

# True when Starship draws this shell's prompt: its hook is in PROMPT_COMMAND. Not its functions
# or STARSHIP_SHELL: those outlive Chief's prompt taking over, and STARSHIP_SHELL is exported, so
# a shell started from a Starship one has it too.
function __chief_starship_active() {
  [[ "${PROMPT_COMMAND[*]:-}" == *starship_precmd* ]]
}

# True when an Oh My Bash theme draws the prompt (its init sets OSH and OSH_THEME).
function __chief_omb_active() {
  [[ -n "${OSH:-}" && -n "${OSH_THEME:-}" ]]
}

# Oh My Bash: each theme picks its own git marks, so name the theme and where to read them.
function __chief_git_legend_omb() {
  local theme="${OSH_THEME}" file
  file="${OSH}/themes/${theme}/${theme}.theme.sh"
  echo -e "${CHIEF_COLOR_CYAN}Git Prompt Legend${CHIEF_NO_COLOR}: Oh My Bash (theme ${theme}):"
  echo ""
  echo "Each Oh My Bash theme picks its own git marks, so Chief can't list them for you."
  if [[ -r "$file" ]]; then
    echo "Your theme sets them in: ${file/#$HOME/\~}"
  fi
  echo "The themes, with screenshots: https://github.com/ohmybash/oh-my-bash/wiki/Themes"
}

# True when Chief's own prompt draws this shell's prompt: it's on and PROMPT_COMMAND runs its
# builder, directly or from a function of yours that calls it.
function __chief_prompt_active() {
  __chief_true "${CHIEF_CFG_PROMPT:-true}" || return 1
  local pc="${PROMPT_COMMAND[*]:-}" word
  [[ "$pc" == *__chief_build_git_prompt* ]] && return 0
  for word in ${pc//[;&|()]/ }; do
    declare -F "$word" >/dev/null 2>&1 || continue
    [[ "$(declare -f "$word")" == *__chief_build_git_prompt* ]] && return 0
  done
  return 1
}

# The Starship config file in use: $STARSHIP_CONFIG, else ~/.config/starship.toml.
function __chief_starship_config() {
  printf '%s' "${STARSHIP_CONFIG:-$HOME/.config/starship.toml}"
}

# A Starship symbol as the prompt shows it: no $count variables, no [text](style) markup, trimmed.
function __chief_starship_symbol_clean() {
  local v="$1" re='\[([^]]*)\]\([^)]*\)'
  while [[ "$v" =~ $re ]]; do v="${v/"${BASH_REMATCH[0]}"/"${BASH_REMATCH[1]}"}"; done
  v="${v//\$\{ahead_count\}/}"; v="${v//\$\{behind_count\}/}"; v="${v//\$\{count\}/}"
  v="${v//\$ahead_count/}"; v="${v//\$behind_count/}"; v="${v//\$count/}"
  v="${v#"${v%%[![:space:]]*}"}"; v="${v%"${v##*[![:space:]]}"}"
  printf '%s' "$v"
}

# Prints "key<TAB>value" for each setting of one [section] in the Starship config (raw values).
# Usage: __chief_starship_section <section>
function __chief_starship_section() {
  local cfg line in=false key val q
  cfg="$(__chief_starship_config)"
  [[ -r "$cfg" ]] || return 0
  local head_re='^[[:space:]]*\[([^]]+)\][[:space:]]*(#.*)?$'
  local kv_re='^[[:space:]]*"?([A-Za-z_]+)"?[[:space:]]*=[[:space:]]*(.*)$'
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" =~ $head_re ]]; then
      [[ "${BASH_REMATCH[1]}" == "$1" ]] && in=true || in=false
      continue
    fi
    $in || continue
    [[ "$line" =~ $kv_re ]] || continue
    key="${BASH_REMATCH[1]}"; val="${BASH_REMATCH[2]}"
    q="${val:0:1}"
    if [[ "$q" == '"' || "$q" == "'" ]]; then
      val="${val:1}"; val="${val%%"$q"*}"
    else
      val="${val%%#*}"; val="${val%"${val##*[![:space:]]}"}"
    fi
    printf '%s\t%s\n' "$key" "$val"
  done < "$cfg"
}

# True when a Starship format string shows text of its own, not only Starship's variables
# ($all_status, ${count}...) inside [text](style) markup: then the marks may look different.
function __chief_starship_format_custom() {
  local v="$1" re='\]\([^)]*\)'
  while [[ "$v" =~ $re ]]; do v="${v/"${BASH_REMATCH[0]}"/]}"; done
  v="$(printf '%s' "$v" | sed -E 's/\$\{?[A-Za-z_]+\}?//g; s/[][()[:space:]]//g')"
  [[ -n "$v" ]]
}

# One legend row: the symbol (skipped when empty), then what it means.
function __chief_git_legend_row() {
  [[ -n "$1" ]] || return 0
  # Pad by characters, not bytes (printf's %-4s), so multi-byte symbols line up with ! + ?.
  local pad=$(( 4 - ${#1} ))
  (( pad < 1 )) && pad=1
  printf "  ${CHIEF_COLOR_YELLOW}%s${CHIEF_NO_COLOR}%*s%s\n" "$1" "$pad" "" "$2"
  return 0
}

# The Starship git legend: the symbols from your Starship config, Starship's defaults for the rest.
function __chief_git_legend_starship() {
  local -A sym=(
    [ahead]='⇡' [behind]='⇣' [diverged]='⇕' [modified]='!' [staged]='+' [untracked]='?'
    [stashed]='$' [conflicted]='=' [renamed]='»' [deleted]='✘' [typechanged]='' [up_to_date]=''
  )
  local -A state=(
    [rebase]='REBASING' [merge]='MERGING' [revert]='REVERTING' [cherry_pick]='CHERRY-PICKING'
    [bisect]='BISECTING' [am]='AM' [am_or_rebase]='AM/REBASE'
  )
  local key val off="" cfg from="Starship's defaults" custom=false
  cfg="$(__chief_starship_config)"
  while IFS=$'\t' read -r key val; do
    [[ "$key" == disabled && "$val" == true ]] && off=", turned off in your config"
    [[ "$key" == format ]] && __chief_starship_format_custom "$val" && custom=true
    [[ -n "${sym[$key]+set}" ]] && sym[$key]="$(__chief_starship_symbol_clean "$val")"
  done < <(__chief_starship_section git_status)
  while IFS=$'\t' read -r key val; do
    [[ "$key" == format ]] && __chief_starship_format_custom "$val" && custom=true
    [[ -n "${state[$key]+set}" ]] && state[$key]="$(__chief_starship_symbol_clean "$val")"
  done < <(__chief_starship_section git_state)
  [[ -r "$cfg" ]] && from="${cfg/#$HOME/\~}"

  echo -e "${CHIEF_COLOR_CYAN}Git Prompt Legend${CHIEF_NO_COLOR}: Starship (symbols from ${from}${off}):"
  echo ""
  __chief_git_legend_row "${sym[ahead]}" "Ahead: commits to push"
  __chief_git_legend_row "${sym[behind]}" "Behind: commits to pull"
  __chief_git_legend_row "${sym[diverged]}" "Diverged: pull and push both needed"
  __chief_git_legend_row "${sym[modified]}" "Modified files (not staged)"
  __chief_git_legend_row "${sym[staged]}" "Staged changes (ready to commit)"
  __chief_git_legend_row "${sym[untracked]}" "Untracked files (new, not in Git)"
  __chief_git_legend_row "${sym[stashed]}" "Stashed changes"
  __chief_git_legend_row "${sym[conflicted]}" "Merge conflicts"
  __chief_git_legend_row "${sym[renamed]}" "Renamed files"
  __chief_git_legend_row "${sym[deleted]}" "Deleted files"
  __chief_git_legend_row "${sym[typechanged]}" "Type changed (file to link or back)"
  if [[ -n "${sym[up_to_date]}" ]]; then
    __chief_git_legend_row "${sym[up_to_date]}" "Up to date with the remote"
  else
    echo "      No marks at all: clean and up to date with the remote"
  fi
  echo "  ${state[merge]}, ${state[rebase]} 1/3, ${state[cherry_pick]}, ${state[revert]}, ${state[bisect]}, ${state[am]}:"
  echo "      an operation in progress (with its step, when it has steps)"
  echo ""
  echo "A number after a symbol is a count: ${sym[modified]}2 is two modified files."
  # The symbols are what the config sets (a preset written to it included); a custom format
  # can show other text, and the colors come from your theme, so point to Starship's own docs.
  if $custom; then
    echo -e "${CHIEF_COLOR_YELLOW}Your config sets its own git format${CHIEF_NO_COLOR}, so the prompt may show these differently."
  fi
  echo "Starship's full list, with its formats and styles: https://starship.rs/config/#git-status"
}

# Chief's own git legend, for its prompt style (legacy or chief), in the colors that style draws.
# Usage: __chief_git_legend_chief <legacy|chief>
function __chief_git_legend_chief() {
  local style="$1" nc="${CHIEF_NO_COLOR}" e=$'\033' sep="|" color=false
  # The prompt is colored only with CHIEF_CFG_COLORED_PROMPT on and colors allowed (same test).
  __chief_true "${CHIEF_CFG_COLORED_PROMPT:-true}" && [[ -n "$nc" ]] && color=true
  # Per mark: = < > <> * + $ % (empty: the terminal's own text color). z resets.
  local c_eq="" c_up="" c_w="" c_i="" c_s="" c_u="" z="" ex
  $color && z="${e}[0m"
  echo -e "${CHIEF_COLOR_CYAN}Git Prompt Legend${nc}: Chief's ${style} prompt (CHIEF_CFG_PROMPT_STYLE=${style}):"
  echo ""
  if [[ "$style" == legacy ]]; then
    # git's own prompt colors (git-prompt.sh): branch green (red when detached), * and % red,
    # + green, $ bold blue; the upstream marks (= < > <>) and states aren't colored.
    local red="" green="" lblue=""
    $color && red="${e}[31m" && green="${e}[32m" && lblue="${e}[1;34m"
    c_w="$red"; c_i="$green"; c_s="$lblue"; c_u="$red"
    ex="(${green}main${z}|${red}*${z}${green}+${z}=)"
    echo -e "After the path, in ( ): the branch, a |, then the marks: ${ex}"
    if $color; then
      echo "The branch is green (red when detached); marks in the color the prompt shows."
    else
      echo "Colors are off (CHIEF_CFG_COLORED_PROMPT=false), so the prompt has none."
    fi
  else
    # The chief style colors the whole block, not each mark, and puts a space where legacy has
    # |: orange (256 color 214) when * + or % is there, else green (76); brackets dim (244).
    sep=""
    local g="" o="" dim=""
    $color && g="${e}[38;5;76m" && o="${e}[38;5;214m" && dim="${e}[38;5;244m"
    c_eq="$g"; c_up="$g"; c_s="$g"; c_w="$o"; c_i="$o"; c_u="$o"
    echo -e "In [ ] after the path: the branch, then the marks: ${dim}[${z}${g}main =${z}${dim}]${z} or ${dim}[${z}${o}main *+=${z}${dim}]${z}"
    if $color; then
      echo -e "${g}Green${z} when clean, ${o}orange${z} with changes; each mark is in the color it gives."
    else
      echo "Colors are off (CHIEF_CFG_COLORED_PROMPT=false), so the prompt has none."
    fi
  fi
  echo ""
  echo -e "  ${c_eq}=${z}  Local and remote versions match"
  echo -e "  ${c_up}<${z}  Pull needed to get remote changes"
  echo -e "  ${c_up}>${z}  Push needed to send local changes"
  echo -e "  ${c_up}<>${z} Diverged: pull and push both needed"
  echo -e "  ${c_w}*${z}  Unstaged changes (modified files, merge conflicts)"
  echo -e "  ${c_i}+${z}  Staged changes (ready to commit)"
  echo -e "  ${c_s}\$${z}  Stashed changes (temporarily saved)"
  echo -e "  ${c_u}%${z}  Untracked files (new, not in Git)"
  printf '  %-10s%s\n' "${sep}MERGING" "An operation in progress, after the marks; also ${sep}REBASE 1/3,"
  printf '  %-10s%s\n' "" "${sep}AM, ${sep}BISECTING, ${sep}CHERRY-PICKING, ${sep}REVERTING"
  printf '  %-10s%s\n' "${sep}SPARSE" "Sparse checkout"
}

function chief.git_legend() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [--chief|--legacy]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Explain the git marks in your prompt, for whatever draws it. Chief works with any prompt
manager; it recognizes these:
  Chief's prompt  The legend of your style (CHIEF_CFG_PROMPT_STYLE, chief or legacy), in the
                  colors it draws them.
  Starship        Its git symbols, read from your Starship config, with a link to its docs.
  Oh My Bash      Your theme, and where its marks are set (each theme has its own).
Any other prompt: Chief says it can't tell what the marks mean.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --chief      Show the legend of Chief's chief prompt style
  --legacy     Show the legend of Chief's legacy prompt style

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME              # The legend for the prompt you have
  $FUNCNAME --legacy     # Chief's legacy style, whatever draws your prompt
"
  local which=""
  case "${1:-}" in
    -\?|--help) __chief_help_print "${USAGE}"; return ;;
    --chief) which=chief ;;
    --legacy) which=legacy ;;
    "") ;;
    *) __chief_print_error "Unknown option: $1"; __chief_help_print "${USAGE}"; return 1 ;;
  esac

  if [[ -z "$which" ]]; then
    # Chief's prompt first: with it on, its builder runs after any other prompt hook, so it's
    # the one drawn even when a recognized tool's hook is in PROMPT_COMMAND too.
    if __chief_prompt_active; then
      which="${CHIEF_CFG_PROMPT_STYLE:-chief}"
      [[ "$which" == legacy ]] || which=chief
    elif __chief_starship_active; then
      which=starship
    elif __chief_omb_active; then
      which=omb
    else
      __chief_print_warn "Chief doesn't recognize what draws your prompt, so it can't tell what its git marks mean: see that prompt's docs."
      echo "To use Chief's prompt: chief.config set prompt true. Its legends: chief.git_legend --chief or --legacy."
      echo "Want your prompt supported? Open a Chief issue: ${CHIEF_REPO:-https://github.com/randyoyarzabal/chief}/issues"
      return 0
    fi
  fi

  case "$which" in
    starship) __chief_git_legend_starship; return 0 ;;
    omb) __chief_git_legend_omb; return 0 ;;
  esac
  __chief_git_legend_chief "$which"
  if ! __chief_true "${CHIEF_CFG_GIT_PROMPT:-false}"; then
    echo ""
    echo -e "${CHIEF_COLOR_BLUE}The git marks are off. Turn them on with:${CHIEF_NO_COLOR} chief.config set git_prompt true"
  fi
  return 0
}

