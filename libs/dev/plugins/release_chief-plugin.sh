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

# Block interactive execution
if [[ $0 == "${BASH_SOURCE[0]}" ]]; then
  echo "Error: $0 (Chief plugin) must be sourced; not executed interactively."
  exit 1
fi

# Chief Plugin File: release_chief-plugin.sh
# Author: Randy E. Oyarzabal
#
# DEV plugin: release tooling for Chief maintainers. It is NOT a user feature.
# Chief loads libs/dev/plugins only when BOTH are true (see __chief_dev_tools_state):
#   1. Chief's own checkout ($CHIEF_PATH) is on the "dev" branch, and
#   2. CHIEF_CFG_DEV_TOOLS=true in the config   (chief.config set dev_tools true)
# On main or any release checkout it never loads, and release archives leave libs/dev out
# (.gitattributes export-ignore).
#
# Commands:
#   chief.release status                       Where the release stands and what to run next
#   chief.release prepare                      Optional: stage the release on dev (tests, bump, commit, push)
#   chief.release publish --next vX.Y.Z        The whole release, resuming wherever it stands
#   chief.release pages                        Preview docs/ the way GitHub Pages will build it
#
# Overridable for tests: CHIEF_RELEASE_REMOTE (default origin), CHIEF_RELEASE_REPO (owner/name),
# CHIEF_RELEASE_CI_INTERVAL (seconds, default 10), CHIEF_RELEASE_CI_TIMEOUT (seconds, default 1800),
# CHIEF_RELEASE_TEST_CMD (command for the test step, default tests/run-tests.sh).


# Tidy release notes for publishing (stdin -> stdout): drop HTML comments (the starter
# template's guidance: whole-line, inline, or spanning lines), drop any "## " section with no
# entries left (a "### " heading alone is not an entry), and squeeze runs of blank lines.
# Fenced code (``` or ~~~) is kept exactly as written: no comment stripping, no section
# headings, no squeezing. Text before the first section and after a "---" line is kept.
function __chief_release_tidy_notes() {
  awk '
    function flush() { if (insec && has) printf "%s", buf; insec = 0; buf = ""; has = 0 }
    function out(s) {
      if (insec) { buf = buf s "\n"; if (s ~ /[^[:space:]]/ && s !~ /^###/) has = 1 }
      else print s
    }
    {
      line = $0
      if (infence) {
        if (line ~ /^[[:space:]]*(```|~~~)/) infence = 0
        if (insec) has = 1
        out(line); next
      }
      # Strip comments; one can close and another open on the same line.
      raw = line; text = ""
      if (incomment) {
        p = index(line, "-->"); if (!p) next
        line = substr(line, p + 3); incomment = 0
      }
      while ((p = index(line, "<!--")) > 0) {
        text = text substr(line, 1, p - 1); rest = substr(line, p + 4)
        q = index(rest, "-->")
        if (!q) { incomment = 1; line = ""; break }
        line = substr(rest, q + 3)
      }
      line = text line
      if (raw ~ /<!--|-->/ && line ~ /^[[:space:]]*$/) next
      if (raw ~ /^[[:space:]]*<!--/) sub(/^[[:space:]]+/, "", line)
      if (line ~ /^[[:space:]]*(```|~~~)/) { infence = 1; if (insec) has = 1; out(line); next }
      if (line ~ /^---[[:space:]]*$/) { flush(); tail = 1; print line; next }
      if (tail) { print line; next }
      if (line ~ /^## /) { flush(); buf = line "\n"; insec = 1; has = 0; next }
      out(line)
    }
    END { flush() }
  ' | awk '
    /^[[:space:]]*(```|~~~)/ { fence = !fence; blank = 0; print; next }
    fence { print; next }
    /^[[:space:]]*$/ { if (blank) next; blank = 1; print; next }
    { blank = 0; print }
  '
}

# VERSION BUMP (moved from the core library; was __chief.bump)
########################################################################

# --backup: put every file __chief_release_bump changed back from its backup. Reads the
# caller's backed_up/backups arrays (backups[i] is the copy of backed_up[i]).
function __chief_release_restore_backups() {
  local i
  for ((i = 0; i < ${#backups[@]}; i++)); do
    if [[ -f "${backups[i]}" ]] && mv -f "${backups[i]}" "${backed_up[i]}" 2>/dev/null; then
      __chief_print_info "$(basename "${backed_up[i]}"): restored from backup"
    else
      __chief_print_error "$(basename "${backed_up[i]}"): could not restore ${backups[i]}"
    fi
  done
}

function __chief_release_bump() {
  local usage="Usage: $FUNCNAME release|next-dev <vX.Y.Z>|<vX.Y.Z> [--dry-run] [--backup] [--skip-tests]

Internal: rewrites VERSION, release notes and README/docs badges for a release or a new
dev cycle. Called by chief.release prepare / chief.release publish; it never commits,
pushes, or touches your config.
  release [--next vA.B.C]  vX.Y.Z-dev -> vX.Y.Z (renames release-notes/vX.Y.Z-dev.md);
                      --next sets the Dev Branch badge to vA.B.C-dev
  next-dev vA.B.C     vX.Y.Z -> vA.B.C-dev (creates release-notes/vA.B.C-dev.md)"

  # Parse arguments
  local new_version=""
  local target_version=""
  local dry_run=false
  local create_backups=false
  local skip_tests=false
  local dev_badge_next=""
  local positional_args=()
  
  while [[ $# -gt 0 ]]; do
    case $1 in
      --help|-h)
        echo -e "$usage"
        return 0
        ;;
      --dry-run)
        dry_run=true
        shift
        ;;
      --backup)
        create_backups=true
        shift
        ;;
      --skip-tests)
        skip_tests=true
        shift
        ;;
      --next)
        # release mode: the next dev version, for main's Dev Branch badge
        dev_badge_next="${2:-}"
        shift 2
        ;;
      -*)
        __chief_print_error "Unknown option: $1"
        echo -e "$usage"
        return 1
        ;;
      *)
        positional_args+=("$1")
        shift
        ;;
    esac
  done
  
  # Handle positional arguments
  if [[ ${#positional_args[@]} -eq 0 ]]; then
    __chief_print_error "New version is required"
    echo -e "$usage"
    return 1
  elif [[ ${#positional_args[@]} -eq 1 ]]; then
    new_version="${positional_args[0]}"
  elif [[ ${#positional_args[@]} -eq 2 && "${positional_args[0]}" == "next-dev" ]]; then
    new_version="${positional_args[0]}"
    target_version="${positional_args[1]}"
  else
    __chief_print_error "Too many arguments"
    echo -e "$usage"
    return 1
  fi
  
  
  # Get current version early for keyword processing
  # Read the file, not $CHIEF_VERSION: the loaded value goes stale during a release.
  local current_version
  current_version="$(__chief_release_version)"
  
  # Handle special keywords
  if [[ "$new_version" == "release" ]]; then
    if [[ "$current_version" =~ ^(v[0-9]+\.[0-9]+(\.[0-9]+)?)-dev$ ]]; then
      new_version="${BASH_REMATCH[1]}"
      __chief_print_info "Release mode: Converting $current_version → $new_version"
    else
      __chief_print_error "Current version ($current_version) is not a -dev version"
      return 1
    fi
  elif [[ "$new_version" == "next-dev" ]]; then
    # Allow both release versions (v3.1.1) and dev versions (v3.1.1-dev) for next-dev workflow
    if [[ "$current_version" =~ ^v([0-9]+)\.([0-9]+)(\.([0-9]+))?(-dev)?$ ]]; then
      local major="${BASH_REMATCH[1]}"
      local minor="${BASH_REMATCH[2]}"
      local patch="${BASH_REMATCH[4]:-0}"
      
      if [[ -n "$target_version" ]]; then
        # Use provided target version
        if [[ ! "$target_version" =~ ^v[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
          __chief_print_error "Invalid target version format: $target_version"
          __chief_print_error "Expected format: v4.0 or v4.0.0 (must be prefixed with 'v')"
          return 1
        fi
        new_version="${target_version}-dev"
        __chief_print_info "Next dev mode: Converting $current_version → $new_version (custom target)"
      else
        # Auto-increment minor version for next development cycle
        ((minor++))
        new_version="v${major}.${minor}.0-dev"
        __chief_print_info "Next dev mode: Converting $current_version → $new_version (auto-increment)"
      fi
    else
      __chief_print_error "Current version ($current_version) is not a valid release version"
      return 1
    fi
  fi
  
  # Validate version format (MUST be prefixed with 'v')
  # Accept v4.0, v4.0.0 formats, and -dev versions for development workflow
  if [[ ! "$new_version" =~ ^v[0-9]+\.[0-9]+(\.[0-9]+)?(-dev)?$ ]]; then
    __chief_print_error "Invalid version format: $new_version"
    __chief_print_error "Expected format: v4.0 or v4.0.0 (must be prefixed with 'v'), optionally with -dev suffix"
    return 1
  fi
  
  # Normalize to full semantic version (add .0 if missing patch version)
  if [[ "$new_version" =~ ^v[0-9]+\.[0-9]+$ ]]; then
    new_version="${new_version}.0"
  fi
  
  # Test validation for releases only
  local is_release_workflow=false
  local is_next_dev_workflow=false
  
  if [[ "${positional_args[0]}" == "release" ]] || [[ ! "$new_version" =~ -dev$ ]]; then
    is_release_workflow=true
  elif [[ "${positional_args[0]}" == "next-dev" ]]; then
    is_next_dev_workflow=true
  fi
  
  # Only run tests for release workflows (next-dev skips tests since it follows a successful release)
  if ! $dry_run && ! $skip_tests && $is_release_workflow; then
    local test_script="${CHIEF_PATH}/tests/run-tests.sh"
    
    if [[ -f "$test_script" ]]; then
      __chief_print_info "Running test suite (required for releases)..."
      
      if ! "$test_script"; then
        __chief_print_error "Test suite failed!"
        __chief_print_error "Cannot proceed with release while tests are failing."
        __chief_print_info "Fix failing tests or use --skip-tests (NOT recommended)"
        return 1
      else
        __chief_print_success "All tests passed! ✅"
        echo ""
      fi
    else
      __chief_print_warn "Test suite not found at: $test_script"
      __chief_print_warn "Proceeding without test validation (not recommended)"
    fi
  elif $skip_tests && $is_release_workflow; then
    __chief_print_warn "⚠️  SKIPPING TESTS FOR RELEASE - THIS IS DANGEROUS!"
    __chief_print_warn "Release versions should always pass tests before deployment."
    echo ""
  elif $is_next_dev_workflow; then
    __chief_print_info "Skipping tests for next-dev (tests passed in previous release cycle)"
    echo ""
  fi
  
  # Set version file path
  local version_file="${CHIEF_PATH}/VERSION"
  
  __chief_print_info "Chief Development Version Bump"
  __chief_print_info "Current version: $current_version"
  __chief_print_info "New version: $new_version"
  __chief_print_info "Dry run: $dry_run"
  echo ""
  
  # Check if versions are the same  
  if [[ "$current_version" == "$new_version" ]]; then
    __chief_print_warn "Version is already $new_version"
    if ! $dry_run; then
      __chief_print_info "Re-applying version to ensure consistency..."
    fi
  fi
  
  # Files to update with version references
  local files_to_update=(
    "${CHIEF_PATH}/VERSION"
    "${CHIEF_PATH}/README.md"
    "${CHIEF_PATH}/docs/index.md"
    "${CHIEF_PATH}/docs/getting-started.md"
  )
  
  # Special handling for next-dev workflow
  local is_next_dev=false
  if [[ "${positional_args[0]}" == "next-dev" ]]; then
    is_next_dev=true
    
    # Create version-specific release notes file  
    local release_notes_dir="${CHIEF_PATH}/release-notes"
    local release_notes_file="${release_notes_dir}/${new_version}.md"
    
    if ! $dry_run; then
      # Ensure release-notes directory exists
      mkdir -p "$release_notes_dir"
      
      # Create new release notes file if it doesn't exist
      if [[ ! -f "$release_notes_file" ]]; then
        __chief_print_info "Creating new release notes: release-notes/${new_version}.md"
        
        cat > "$release_notes_file" << EOF
# Chief ${new_version} Release Notes

<!-- One or two sentences on what this release is about. -->

<!-- Sections follow Keep a Changelog (https://keepachangelog.com). Add "- " entries under the
     ones that apply; at release, sections left empty and these comments are removed. -->

## Added
<!-- New features. -->

## Changed
<!-- Changes to existing behavior. -->

## Deprecated
<!-- Still works, but will be removed in a later release. -->

## Removed
<!-- Removed in this release. -->

## Fixed
<!-- Bug fixes. -->

## Security
<!-- Security fixes. -->

## Upgrade notes
<!-- Anything users need to do when upgrading. -->

---

**Full details**: See [release-notes](../release-notes/) directory for complete changelog and version history.
EOF
      else
        __chief_print_info "Release notes file already exists: release-notes/${new_version}.md"
      fi
    fi
    
    if $dry_run; then
      __chief_print_info "Would create new release notes file: release-notes/${new_version}.md"
    fi
  fi

  # Special handling for release workflow - transform dev release notes to final
  if $is_release_workflow && [[ "${positional_args[0]}" == "release" ]]; then
    local release_notes_dir="${CHIEF_PATH}/release-notes"
    local dev_release_notes="${release_notes_dir}/${new_version}-dev.md"
    local final_release_notes="${release_notes_dir}/${new_version}.md"
    
    if [[ -f "$dev_release_notes" ]]; then
      if ! $dry_run; then
        __chief_print_info "Transforming development release notes to final release..."
        __chief_print_info "  ${new_version}-dev.md → ${new_version}.md"
        
        # Transform the content: remove -dev references and update status
        # First, ensure we have content to work with
        if [[ ! -s "$dev_release_notes" ]]; then
          __chief_print_warn "Development release notes file is empty: $dev_release_notes"
          __chief_print_info "Creating basic release notes template..."
          
          cat > "$final_release_notes" << EOF
# Chief ${new_version} Release Notes

## 🚀 What's New in ${new_version}

### 🔧 Version ${new_version} Release

- Release version ${new_version}

## 📋 Upgrade Notes

### For Users

- This is a release version

---

**Status:** Released  
**Release Date:** ${new_version}  
**Breaking Changes:** TBD  
**New Features:** TBD
EOF
        else
          # Transform the content with more flexible patterns
          # Apply patterns in order that works with transformations
          sed -e 's/## 🚀 What'\''s New$/## 🚀 What'\''s New in '"${new_version}"'/g' \
              -e 's/## 🚀 What'\''s New in Development/## 🚀 What'\''s New in '"${new_version}"'/g' \
              -e 's/### 🔧 Version '"${new_version}"'-dev Development/### 🔧 Version '"${new_version}"' Release/g' \
              -e 's/- Ready for development work on '"${new_version}"'-dev/- Release version '"${new_version}"'/g' \
              -e 's/\*\*Status:\*\* Development in progress/\*\*Status:\*\* Released/g' \
              -e 's/\*\*Target Release:\*\* '"${new_version}"'/\*\*Release Date:\*\* '"${new_version}"'/g' \
              -e "1s/${new_version}-dev/${new_version}/" \
              "$dev_release_notes" | __chief_release_tidy_notes > "$final_release_notes"
        fi
        
        # Remove the development version file
        rm "$dev_release_notes"
        __chief_print_success "Release notes updated for ${new_version} release"
      else
        __chief_print_info "Would transform: ${new_version}-dev.md → ${new_version}.md"
        __chief_print_info "Would update content to reflect released status"
      fi
    elif [[ ! -f "$final_release_notes" ]]; then
      if ! $dry_run; then
        __chief_print_warn "No development release notes found at: ${dev_release_notes}"
        __chief_print_info "Creating basic release notes for ${new_version}..."
        
        mkdir -p "$release_notes_dir"
        cat > "$final_release_notes" << EOF
# Chief ${new_version} Release Notes

## 🚀 What's New in ${new_version}

### 🔧 Version ${new_version} Release

- Release version ${new_version}

## 📋 Upgrade Notes

### For Users

- This is a release version

---

**Status:** Released  
**Release Date:** ${new_version}  
**Breaking Changes:** TBD  
**New Features:** TBD
EOF
        __chief_print_info "Created basic release notes: release-notes/${new_version}.md"
      else
        __chief_print_info "Would create basic release notes: release-notes/${new_version}.md"
      fi
    else
      __chief_print_info "Final release notes already exist: release-notes/${new_version}.md"
    fi
  fi

  # Update each file. With --backup, each file is copied before it is changed, and a failure
  # puts back every file changed so far (backups[i] is the copy of backed_up[i]).
  local updated_count=0
  local backed_up=() backups=()
  for file in "${files_to_update[@]}"; do
    if [[ ! -f "$file" ]]; then
      __chief_print_warn "File not found, skipping: $(basename "$file")"
      continue
    fi
    
    # Note: No special UPDATES handling needed - using release-notes structure
    
    # Check if file already has the new version (both regular and badge formats)
    # Handle badge URL encoding with proper shields.io format: label-message-color
    local badge_current=""
    
    # For Download Release badge: should always show the latest stable version
    local download_release_version=""
    if [[ "${positional_args[0]}" == "next-dev" ]]; then
      # For next-dev: Download Release shows the current stable version (remove -dev from current)
      download_release_version="${current_version%-dev}"
    elif [[ "${positional_args[0]}" == "release" ]]; then
      # For release: Download Release shows the new release version
      download_release_version="${new_version}"
    else
      # Default case
      download_release_version="${new_version}"
    fi
    
    local badge_new_encoded="${download_release_version//-/--}"  # Double dashes for shields.io
    local badge_new="Download%20Release-${badge_new_encoded}"
    
    # For badge_current: determine what the current Download Release badge should contain
    local current_download_release_version=""
    if [[ "${positional_args[0]}" == "release" ]]; then
      # For release: current badge might show dev version, will change to release version
      current_download_release_version="${current_version%-dev}"  # Strip -dev to get stable version
    elif [[ "${positional_args[0]}" == "next-dev" ]]; then
      # For next-dev: current badge shows stable version, should continue showing stable version
      current_download_release_version="${current_version%-dev}"  # Strip -dev to get stable version
    else
      # Default case
      current_download_release_version="${current_version}"
    fi
    
    local badge_current_encoded="${current_download_release_version//-/--}"  # Double dashes for shields.io
    badge_current="Download%20Release-${badge_current_encoded}"
    
    # Handle dev badge updates for two-badge structure
    local dev_badge_current=""
    local dev_badge_new=""
    
    # For release workflow: v3.1.1-dev → v3.1.1, dev badge should show next dev version  
    if [[ "${positional_args[0]}" == "release" && "$current_version" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)-dev$ ]]; then
      local major="${BASH_REMATCH[1]}"
      local minor="${BASH_REMATCH[2]}"
      local patch="${BASH_REMATCH[3]}"
      # Next development cycle: increment minor version for next dev
      ((minor++))
      local current_encoded="${current_version//-/--}"  # Double dashes for shields.io
      dev_badge_current="Dev%20Branch-${current_encoded}"
      dev_badge_new="Dev%20Branch-v${major}.${minor}.0"
    # For next-dev workflow: v3.1.1 → v3.1.2-dev, dev badge should show the new dev version
    elif [[ "${positional_args[0]}" == "next-dev" ]]; then
      # Current version would be release version, new version would be dev version
      dev_badge_current="Dev%20Branch-.*"  # Pattern to match any current dev badge
      local dev_badge_new_encoded="${new_version//-/--}"  # Double dashes for shields.io
      dev_badge_new="Dev%20Branch-${dev_badge_new_encoded}"
    fi
    
    # Check if file already has the new version (check version first, then badges if they exist)
    local has_new_version=false
    local has_badges=false
    local badge_needs_update=false
    
    # Up to date only if the new version is present AND the old one is gone.
    # A plain substring check is not enough: "v3.2.0" matches inside "v3.2.0-dev".
    if grep -qF "$new_version" "$file" 2>/dev/null && ! grep -qF "$current_version" "$file" 2>/dev/null; then
      has_new_version=true
    fi
    
    # Check if file has badges at all
    if grep -q "shields\.io\|badge" "$file" 2>/dev/null; then
      has_badges=true
      # If it has badges, check if they need updating
      # shields.io (Download%20Release-v1.2.3-) or badgen.net (/static/Download%20Release/v1.2.3/)
      if ! grep -q "$badge_new" "$file" 2>/dev/null && \
         ! grep -qF "/static/Download%20Release/${download_release_version}/" "$file" 2>/dev/null; then
        badge_needs_update=true
      fi
      # A release with --next must also leave the Dev Branch badge on that version.
      if [[ -n "$dev_badge_next" ]] && grep -q "Dev%20Branch[-/]" "$file" 2>/dev/null && \
         ! grep -qF "Dev%20Branch-${dev_badge_next//-/--}--dev-" "$file" 2>/dev/null && \
         ! grep -qF "/static/Dev%20Branch/${dev_badge_next}-dev/" "$file" 2>/dev/null; then
        badge_needs_update=true
      fi
    fi
    
    # For README.md, also check content structure for dev vs release versions
    local readme_content_correct=true
    if [[ "$(basename "$file")" == "README.md" ]]; then
      if [[ "${positional_args[0]}" == "next-dev" ]]; then
        # For next-dev, README should have dev content structure (accept # Chief or # 🚀 Chief)
        if ! grep -qE "# (🚀 )?Chief \(Development Version\)" "$file" 2>/dev/null; then
          readme_content_correct=false
        elif ! grep -q "Warning.*development branch" "$file" 2>/dev/null; then
          readme_content_correct=false
        fi
      elif [[ "${positional_args[0]}" == "release" ]]; then
        # For release, README should have release content structure
        if ! grep -qE "^# (🚀 )?Chief$" "$file" 2>/dev/null; then
          readme_content_correct=false
        elif grep -q "Warning.*development branch" "$file" 2>/dev/null; then
          readme_content_correct=false
        fi
      fi
    fi
    
    # File is up to date if version is correct AND (no badges OR badges are correct) AND README content is correct
    if $has_new_version && (! $has_badges || ! $badge_needs_update) && $readme_content_correct; then
      __chief_print_info "$(basename "$file"): Already up to date ($new_version)"
      continue
    fi
    
    if $dry_run; then
      # Describe what the real run would touch in this file
      local changes=()
      if grep -v "img\.shields\.io/badge/" "$file" 2>/dev/null | grep -v "badgen\.net/static/" | grep -qF "$current_version"; then
        changes+=("version")
      fi
      if grep -q "img\.shields\.io/badge/" "$file" 2>/dev/null || grep -q "badgen\.net/static/" "$file" 2>/dev/null; then
        changes+=("badges")
      fi
      if [[ "$(basename "$file")" == "README.md" ]]; then
        changes+=("content structure")
      fi
      if [[ ${#changes[@]} -eq 0 ]]; then
        __chief_print_info "$(basename "$file"): No version or badge references found; nothing to change"
        continue
      fi
      local changes_str
      changes_str="$(IFS='|'; echo "${changes[*]}")"
      __chief_print_info "$(basename "$file"): Would update ${changes_str//|/ + } ($current_version → $new_version)"
      continue
    fi
    
    # Create backup if requested
    if $create_backups; then
      local backup_file="${file}.backup.$(date +%s)"
      if cp "$file" "$backup_file"; then
        backed_up+=("$file"); backups+=("$backup_file")
      else
        __chief_print_error "$(basename "$file"): could not create a backup"
        __chief_release_restore_backups
        return 1
      fi
    fi
    
    # Perform replacements (both regular version and badge URLs)
    local success=true
    
    # Badge versions. Each badge has a fixed meaning regardless of branch:
    #   Download Release / Stable  -> latest *released* (stable) version, never "-dev"
    #   Dev Branch                 -> in-progress development version, always "-dev"
    # shields.io encodes a literal "-" inside the message as "--"; badgen.net (path segments,
    # /static/<label>/<version>/<color>) doesn't.
    local stable_version="" dev_version=""
    if [[ "${positional_args[0]}" == "release" ]]; then
      stable_version="${new_version}"
      if [[ -n "$dev_badge_next" ]]; then
        dev_version="${dev_badge_next}-dev"
      elif [[ "$current_version" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)-dev$ ]]; then
        dev_version="v${BASH_REMATCH[1]}.$((BASH_REMATCH[2] + 1)).0-dev"
      fi
    elif [[ "${positional_args[0]}" == "next-dev" ]]; then
      stable_version="${current_version%-dev}"
      dev_version="${new_version}"
    else
      stable_version="${new_version%-dev}"
      [[ "$new_version" == *-dev ]] && dev_version="${new_version}"
    fi
    local stable_enc="${stable_version//-/--}"
    local dev_enc="${dev_version//-/--}"
    # Matches a badge version token such as v3.1.4 or v3.2.0--dev (portable BRE, BSD + GNU sed)
    local ver_re='v[0-9][0-9.]*\(--dev\)\{0,1\}'
    # The same for badgen.net: v3.1.4 or v3.2.0-dev
    local bver_re='v[0-9][0-9.]*\(-dev\)\{0,1\}'
    local current_version_re="${current_version//./\\.}"

    # Update regular version references everywhere EXCEPT badge lines (shields.io, badgen.net),
    # so a global replace can never turn a stable badge into a dev badge.
    if ! sed -i.tmp1 -e '/img\.shields\.io\/badge\//b' -e '/badgen\.net\/static\//b' \
        -e "s/${current_version_re}/${new_version}/g" "$file" 2>/dev/null; then
      success=false
    fi

    # Rewrite each badge explicitly from its intended meaning
    if $success && { grep -q "img\.shields\.io/badge/" "$file" 2>/dev/null || grep -q "badgen\.net/static/" "$file" 2>/dev/null; }; then
      if ! sed -i.tmp2 \
        -e "s|Download%20Release-${ver_re}-|Download%20Release-${stable_enc}-|g" \
        -e "s|Download-Release%20${ver_re}-|Download-Release%20${stable_enc}-|g" \
        -e "s|Stable-${ver_re}-|Stable-${stable_enc}-|g" \
        -e "s|/static/Download%20Release/${bver_re}/|/static/Download%20Release/${stable_version}/|g" \
        -e "s|/static/Stable/${bver_re}/|/static/Stable/${stable_version}/|g" \
        "$file" 2>/dev/null; then
        success=false
      fi

      if $success && [[ -n "$dev_enc" ]]; then
        if grep -q "Dev%20Branch[-/]" "$file" 2>/dev/null; then
          if ! sed -i.tmp_dev -e "s|Dev%20Branch-${ver_re}-|Dev%20Branch-${dev_enc}-|g" \
              -e "s|/static/Dev%20Branch/${bver_re}/|/static/Dev%20Branch/${dev_version}/|g" "$file" 2>/dev/null; then
            success=false
          fi
        elif [[ "$(basename "$file")" == "README.md" ]]; then
          # README has no Dev Branch badge yet: insert one right after the Download Release badge
          if ! sed -i.tmp_dev "s|\(\[!\[[^]]*\](https://badgen\.net/static/Download%20Release/[^)]*)\]([^)]*)\)|\1 [![Dev Branch](https://badgen.net/static/Dev%20Branch/${dev_version}/orange)](https://github.com/randyoyarzabal/chief/tree/dev)|" "$file" 2>/dev/null; then
            success=false
          fi
        fi
      fi
    fi
    
    # For release bumps (not next-dev), remove "(Unreleased)" markers
    if $success && [[ "${positional_args[0]}" == "release" ]]; then
      # Handle different unreleased patterns
      if ! sed -i.tmp3 "s/## Unreleased (${new_version})/## ${new_version}/g" "$file" 2>/dev/null; then
        success=false
      fi
      if $success && ! sed -i.tmp4 "s/# Chief ${new_version} Release Notes (Unreleased)/# Chief ${new_version} Release Notes/g" "$file" 2>/dev/null; then
        success=false
      fi
    fi
    
    # Handle README.md content changes for dev vs release versions
    if $success && [[ "$(basename "$file")" == "README.md" ]]; then
      if [[ "${positional_args[0]}" == "release" ]]; then
        # RELEASE: Remove dev-specific content from README
        # 1. Remove "(Development Version)" from title
        if ! sed -i.tmp5 -e "s/^# 🚀 Chief (Development Version)$/# 🚀 Chief/" -e "s/^# Chief (Development Version)$/# Chief/" "$file" 2>/dev/null; then
          success=false
        fi
        
        # 2. Remove warning box (multi-line pattern)
        if $success; then
          # Use perl for multi-line replacement to remove the warning block
          if ! perl -i -pe 'BEGIN{undef $/;} s/\n> ⚠️ \*\*Warning\*\*: This is the development branch.*?\[main branch\]\(.*?\)\.\n//smg' "$file" 2>/dev/null; then
            success=false
          fi
        fi
        
        # 3. Older dev READMEs renamed the heading; the install section itself is never rewritten
        #    (it lists both the stable and the dev command on every branch).
        if $success; then
          sed -i.tmp6 -e 's/^## ⚡ Quick Install (Development Version)$/## ⚡ Quick Install/' \
                      -e 's/^## Quick Install (Development Version)$/## Quick Install/' "$file" 2>/dev/null || success=false
        fi
        
      elif [[ "${positional_args[0]}" == "next-dev" ]]; then
        # NEXT-DEV: Add dev-specific content to README
        # 1. Add "(Development Version)" to title (accept "# Chief" or "# 🚀 Chief")
        if grep -q "^# Chief$" "$file" 2>/dev/null; then
          sed -i.tmp5 "s/^# Chief$/# Chief (Development Version)/g" "$file" 2>/dev/null || success=false
        elif grep -q "^# 🚀 Chief$" "$file" 2>/dev/null; then
          sed -i.tmp5 "s/# 🚀 Chief$/# 🚀 Chief (Development Version)/g" "$file" 2>/dev/null || success=false
        fi

        # 2. Add warning box after title (only if it doesn't exist)
        if $success; then
          if ! grep -q "Warning.*development branch" "$file" 2>/dev/null; then
            local warning_line="> ⚠️ **Warning**: This is the development branch. Features may be unstable. For stable releases, use the [main branch](https://github.com/randyoyarzabal/chief/tree/main)."
            if ! WARNING_LINE="$warning_line" perl -i.tmp6 -pe 'if (/^\*\*Bash Plugin Manager & Terminal Enhancement Tool\*\*$/) { $_ .= "\n\n" . $ENV{WARNING_LINE} . "\n" }' "$file" 2>/dev/null; then
              success=false
            fi
          fi
        fi

      fi
    fi
    
    if $success; then
      rm -f "${file}.tmp1" "${file}.tmp2" "${file}.tmp3" "${file}.tmp4" "${file}.tmp5" "${file}.tmp6" "${file}.tmp7" "${file}.tmp_dev" "${file}.tmp_stable" "${file}.tmp_install" 2>/dev/null
      if [[ "$(basename "$file")" == "README.md" ]]; then
        __chief_print_success "$(basename "$file"): Updated $current_version → $new_version (including badges and content structure)"
      else
        __chief_print_success "$(basename "$file"): Updated $current_version → $new_version (including badges)"
      fi
      ((updated_count++))
    else
      # Put back every file changed so far (this one and the ones before it) from its backup.
      $create_backups && __chief_release_restore_backups
      rm -f "${file}.tmp1" "${file}.tmp2" "${file}.tmp3" "${file}.tmp4" "${file}.tmp5" "${file}.tmp6" "${file}.tmp7" "${file}.tmp_dev" "${file}.tmp_stable" "${file}.tmp_install" 2>/dev/null
      __chief_print_error "$(basename "$file"): Failed to update"
      return 1
    fi
  done
  
  
  # Summary
  echo ""
  if $dry_run; then
    __chief_print_info "Dry run completed. No files were modified."
    __chief_print_info "Run without --dry-run to apply changes."
  else
    __chief_print_success "Version bump completed: $current_version → $new_version"
    __chief_print_info "Files updated: $updated_count"
    
    # Keep the 3 most recent backups of each bumped file. Only those files' own backups are
    # considered, never other *.backup.* files in the checkout.
    if $create_backups; then
      local f old i cleaned=false
      for f in "${files_to_update[@]}"; do
        local olds=()
        # Names end in the epoch seconds, so a plain sort is oldest first.
        while IFS= read -r old; do olds+=("$old"); done < <(ls -1d "${f}".backup.* 2>/dev/null | grep -E '\.backup\.[0-9]+$' | sort)
        for ((i = 0; i < ${#olds[@]} - 3; i++)); do rm -f "${olds[i]}" && cleaned=true; done
      done
      $cleaned && __chief_print_info "Cleaned up old backup files (kept the 3 most recent of each)"
    fi
  fi
}

# INTERNAL HELPERS
########################################################################

function __chief_release_git() { git -C "$CHIEF_PATH" "$@"; }
function __chief_release_remote() { echo "${CHIEF_RELEASE_REMOTE:-origin}"; }

# owner/name of the GitHub repository, from the remote URL.
function __chief_release_repo() {
  if [[ -n "${CHIEF_RELEASE_REPO:-}" ]]; then
    echo "$CHIEF_RELEASE_REPO"
    return 0
  fi
  local url
  url="$(__chief_release_git remote get-url "$(__chief_release_remote)" 2>/dev/null)"
  url="${url%.git}"
  url="${url#*github.com[:/]}"
  if [[ "$url" == */* && "$url" != *:* ]]; then echo "$url"; else echo "randyoyarzabal/chief"; fi
}

# CHIEF_VERSION from a VERSION file read on stdin.
function __chief_release_parse_version() { grep -o 'CHIEF_VERSION="[^"]*"' | head -1 | cut -d'"' -f2; }
function __chief_release_version() { __chief_release_parse_version < "${CHIEF_PATH}/VERSION"; }
function __chief_release_version_at() { __chief_release_git show "$1:VERSION" 2>/dev/null | __chief_release_parse_version; }

# Returns 0 when version $1 is newer than $2 (vX.Y.Z).
function __chief_release_ver_gt() {
  local a="${1#v}" b="${2#v}" i x y
  local IFS=.
  local -a A=($a) B=($b)
  for i in 0 1 2; do
    x="${A[i]:-0}"; y="${B[i]:-0}"
    ((10#$x > 10#$y)) && return 0
    ((10#$x < 10#$y)) && return 1
  done
  return 1
}

# The usual next versions after a release: "version|kind" lines (patch, minor, major).
function __chief_release_candidates() {
  local ma mi pa
  IFS=. read -r ma mi pa <<< "${1#v}"
  echo "v${ma}.${mi}.$((${pa:-0} + 1))|patch"
  echo "v${ma}.$((mi + 1)).0|minor"
  echo "v$((ma + 1)).0.0|major"
}

function __chief_release_print_candidates() {
  local line
  while IFS= read -r line; do
    echo -e "  ${CHIEF_COLOR_GREEN}chief.release publish --next ${line%%|*}${CHIEF_NO_COLOR}   (${line##*|})"
  done < <(__chief_release_candidates "$1")
}

# Refuse to run outside an active dev-tools checkout (dev branch + dev_tools on).
function __chief_release_ready() {
  local state
  state="$(__chief_dev_tools_state)"
  [[ "$state" == active ]] && return 0
  case "$state" in
    off)    __chief_print_error "Release tools are off. Turn them on with: chief.config set dev_tools true" ;;
    branch) __chief_print_error "Release tools only run when ${CHIEF_PATH} is on the dev branch (it is on '$(__chief_release_git symbolic-ref --short -q HEAD 2>/dev/null || echo detached)')." ;;
    *)      __chief_print_error "Release tools are not available in this checkout." ;;
  esac
  return 1
}

# Step outcomes that depend on the run mode ($mode, $dry come from __chief_release_engine).
# A step that is already done: ✓ in status, ↷ when (re)running.
function __chief_release_already() {
  __chief_steps_start
  if [[ $mode == status ]]; then __chief_steps_done "$1"; else __chief_steps_skip "$1"; fi
}

# A step that still has to happen: pending in status, "would" in a dry run.
# Returns 0 only when the caller should do the work now.
function __chief_release_todo() {
  if [[ $mode == status ]]; then
    __chief_steps_start
    __chief_steps_set pending "$1"
    return 1
  fi
  if $dry; then
    __chief_steps_would "$1"
    return 1
  fi
  __chief_steps_start "$2"
  return 0
}

# The files a version bump changes, plus the release-notes files named ($@), relative to
# CHIEF_PATH. Only these go into a release or next-dev commit; nothing else is swept in.
function __chief_release_bump_paths() {
  local n
  printf '%s\n' VERSION README.md docs/index.md docs/getting-started.md
  for n in "$@"; do printf 'release-notes/%s.md\n' "$n"; done
}

# Lines of `git status --porcelain` (stdin) for paths that are not in the list ($@).
function __chief_release_other_changes() {
  local line path p ok
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    path="${line:3}"; path="${path##* -> }"
    ok=false
    for p in "$@"; do [[ "$path" == "$p" ]] && { ok=true; break; }; done
    $ok || echo "$line"
  done
}

# `git status --porcelain` (stdin) without the untracked backups the bump's --backup keeps
# (<bump file>.backup.<epoch>). They are never committed (commits name their paths), so they
# don't count as uncommitted changes.
function __chief_release_drop_bump_backups() {
  local line path p keep
  while IFS= read -r line; do
    keep=true
    if [[ "${line:0:3}" == "?? " ]]; then
      path="${line:3}"
      while IFS= read -r p; do
        if [[ "$path" == "$p".backup.* && "${path#"$p".backup.}" =~ ^[0-9]+$ ]]; then keep=false; break; fi
      done < <(__chief_release_bump_paths)
    fi
    $keep && printf '%s\n' "$line"
  done
}

# Commit only the given paths (a version bump's files) and push dev.
function __chief_release_commit_push() { # <message> <remote> <path>...
  local message="$1" remote="$2" p add=()
  shift 2
  for p in "$@"; do
    # Skip paths that neither exist nor are tracked (git add would refuse the pathspec).
    if [[ -e "${CHIEF_PATH}/${p}" ]] || __chief_release_git ls-files --error-unmatch -- "$p" >/dev/null 2>&1; then
      add+=("$p")
    fi
  done
  ((${#add[@]} > 0)) &&
    __chief_release_git add -A -- "${add[@]}" &&
    __chief_release_git commit --quiet -m "$message" &&
    __chief_release_git push --quiet "$remote" HEAD:dev
}

# The first commit on <branch>'s first-parent line that contains <commit>: the merge that
# brought a release into main, even after main has moved on. Prints nothing if none does.
function __chief_release_merge_of() { # <commit> <branch>
  local c found=""
  while IFS= read -r c; do
    __chief_release_git merge-base --is-ancestor "$1" "$c" 2>/dev/null || break
    found="$c"
  done < <(__chief_release_git rev-list --first-parent "$2" 2>/dev/null)
  [[ -n "$found" ]] && echo "$found"
}

# In chief.release status: how to change the version this dev cycle releases.
function __chief_release_retarget_hint() {
  local rel="$1" example
  example="$(__chief_release_candidates "$rel" | sed -n 2p)"
  example="${example%%|*}"
  echo
  echo -e "  Change the version this cycle releases (e.g. ${rel} → ${example}):"
  echo -e "    ${CHIEF_COLOR_GREEN}chief.release retarget ${example}${CHIEF_NO_COLOR}"
}

# The files that name this cycle's -dev version: the release notes (renamed), VERSION, and the
# Dev Branch badge in README.md and docs/index.md. The "--dev" pattern is that badge on
# shields.io (which writes "-" as "--"), "-dev" covers badgen.net and the text; the Stable and
# Download badges show the last release and don't match. Relative to CHIEF_PATH.
function __chief_release_retarget_paths() { # <current release> <new release>
  printf '%s\n' VERSION README.md docs/index.md "release-notes/$1-dev.md" "release-notes/$2-dev.md"
}

# THE RELEASE ENGINE
########################################################################
# One engine drives status, prepare and publish so they always agree on what is done.
# Where a release stands is read from git, never from memory, so any command can be
# re-run and continues where the last run stopped:
#   unprepared  VERSION is vX.Y.Z-dev (nothing done yet)
#   bumped      VERSION was bumped to vX.Y.Z but not committed yet
#   prepared    the "Release vX.Y.Z" commit is on dev
#   nextdev     dev's last commit is "Start vA.B.C-dev development (after vX.Y.Z)", or
#               (nextdev_pending) VERSION was bumped to vA.B.C-dev but that commit wasn't made yet
function __chief_release_engine() {
  local mode="$1" dry="$2" next="$3" track="$4" admin="${5:-false}" noci="${6:-false}" runtests="${7:-false}"
  local remote repo
  remote="$(__chief_release_remote)"
  repo="$(__chief_release_repo)"

  local fetch_ok=true
  __chief_release_git fetch --quiet --tags "$remote" 2>/dev/null || fetch_ok=false

  local work_ver head_ver head_subject phase rel="" nextdev_pending=false
  work_ver="$(__chief_release_version)"
  head_ver="$(__chief_release_version_at HEAD)"
  head_subject="$(__chief_release_git log -1 --format=%s 2>/dev/null)"
  local start_re='^Start (v[0-9]+\.[0-9]+\.[0-9]+)-dev development \(after (v[0-9]+\.[0-9]+\.[0-9]+)\)$'
  if [[ "$head_subject" =~ $start_re && "$work_ver" == "${BASH_REMATCH[1]}-dev" ]]; then
    phase=nextdev
    rel="${BASH_REMATCH[2]}"
    next="${BASH_REMATCH[1]}"
  elif [[ "$work_ver" =~ ^v[0-9]+\.[0-9]+\.[0-9]+-dev$ && "$head_ver" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] \
       && __chief_release_ver_gt "${work_ver%-dev}" "$head_ver"; then
    # A run stopped after starting the next dev version (step 11) and before committing it
    # (step 12): HEAD is still the released version, the files already say the next -dev one.
    phase=nextdev
    nextdev_pending=true
    rel="$head_ver"
    next="${work_ver%-dev}"
  elif [[ "$work_ver" =~ ^v[0-9]+\.[0-9]+\.[0-9]+-dev$ ]]; then
    phase=unprepared
    rel="${work_ver%-dev}"
  elif [[ "$work_ver" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    rel="$work_ver"
    if [[ "$head_ver" == "$work_ver" ]]; then phase=prepared; else phase=bumped; fi
  else
    __chief_print_error "Unexpected version in ${CHIEF_PATH}/VERSION: '${work_ver}' (expected vX.Y.Z-dev or vX.Y.Z)."
    return 1
  fi

  # --next is required to publish (except to finish a cycle whose next version is already set).
  if [[ ($mode == publish || $mode == prepare) && $phase != nextdev ]]; then
    if [[ -z "$next" ]]; then
      __chief_print_error "--next is required. For ${rel}, the next version is usually one of:"
      __chief_release_print_candidates "$rel"
      return 1
    fi
    [[ "$next" =~ ^v[0-9]+\.[0-9]+$ ]] && next="${next}.0"
    if [[ ! "$next" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
      __chief_print_error "--next must look like vX.Y.Z (got '${next}')."
      return 1
    fi
    if ! __chief_release_ver_gt "$next" "$rel"; then
      __chief_print_error "--next ${next} must be newer than the version being released (${rel})."
      __chief_release_print_candidates "$rel"
      return 1
    fi
  fi

  # State that later steps check (all read-only).
  local ahead behind main_ver tag_sha="" release_url="" pr_num="" pr_url="" merged=false
  ahead="$(__chief_release_git rev-list --count "${remote}/dev..HEAD" 2>/dev/null || echo 0)"
  behind="$(__chief_release_git rev-list --count "HEAD..${remote}/dev" 2>/dev/null || echo 0)"
  main_ver="$(__chief_release_version_at "${remote}/main")"
  tag_sha="$(__chief_release_git ls-remote --tags "$remote" "refs/tags/${rel}^{}" 2>/dev/null | cut -c1-7)"
  [[ -z "$tag_sha" ]] && tag_sha="$(__chief_release_git ls-remote --tags "$remote" "refs/tags/${rel}" 2>/dev/null | cut -c1-7)"
  # Merged = the release is tagged, or main already contains dev's release commit. (main's
  # VERSION alone isn't enough: after a release is rewound, main can still say vX.Y.Z.)
  # An unprepared cycle whose version is already tagged is refused in the checks below.
  if [[ -n "$tag_sha" && $phase != unprepared ]]; then
    merged=true
  elif [[ $phase == prepared ]] && __chief_release_git merge-base --is-ancestor HEAD "${remote}/main" 2>/dev/null; then
    merged=true
  fi
  local gh_ok=false
  command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1 && gh_ok=true
  if [[ $mode != prepare ]] && $gh_ok; then
    release_url="$(gh release view "$rel" --repo "$repo" --json url --jq .url 2>/dev/null)"
    if ! $merged; then
      local pr_line
      pr_line="$(gh pr list --repo "$repo" --base main --head dev --state open --json number,url --jq '.[0] | "\(.number) \(.url)"' 2>/dev/null)"
      if [[ "$pr_line" =~ ^([0-9]+)\ (.+)$ ]]; then
        pr_num="${BASH_REMATCH[1]}"; pr_url="${BASH_REMATCH[2]}"
      fi
    fi
  fi

  # The step list.
  local next_label="${next:-vX.Y.Z}"
  local steps=("Checks" "Run the test suite" "Bump to ${rel}" "Commit \"Release ${rel}\" and push dev")
  if [[ $mode != prepare ]]; then
    steps+=("Open pull request dev → main" "Wait for CI" "Merge into main" "Tag ${rel}" "Create GitHub release"
            "Merge main back into dev" "Start ${next_label}-dev" "Commit and push dev")
    [[ -n "$track" ]] && steps+=("Track the ${track} branch for your own Chief updates")
  fi
  local title
  case $mode in
    publish) title="Releasing Chief ${rel} → next ${next_label}-dev" ;;
    prepare) title="Preparing Chief ${rel} on dev" ;;
    status)  title="Chief release status: ${rel}" ;;
  esac
  $dry && title+=" (dry run, nothing will change)"
  __chief_steps_begin "$title" "${steps[@]}"

  # 1. Checks
  __chief_steps_start
  local problems=() dirty p
  $fetch_ok || problems+=("Could not fetch from ${remote}.")
  ((behind > 0)) && problems+=("dev is ${behind} commit(s) behind ${remote}/dev. Run: git pull")
  dirty="$(__chief_release_git status --porcelain 2>/dev/null | __chief_release_drop_bump_backups)"
  if [[ $phase == bumped ]] || $nextdev_pending; then
    # Only the bump's own files may be uncommitted; anything else would not be committed
    # with it, so stop instead of releasing around it.
    local other bump_paths=()
    if $nextdev_pending; then
      while IFS= read -r p; do bump_paths+=("$p"); done < <(__chief_release_bump_paths "${next}-dev")
    else
      while IFS= read -r p; do bump_paths+=("$p"); done < <(__chief_release_bump_paths "$rel" "${rel}-dev")
    fi
    other="$(__chief_release_other_changes "${bump_paths[@]}" <<< "$dirty")"
    [[ -n "$other" ]] && problems+=("Uncommitted changes outside the version bump ($(echo "$other" | sed 's/^...//' | paste -sd, - | sed 's/,/, /g')). Commit or stash them first.")
  elif [[ -n "$dirty" ]]; then
    problems+=("Uncommitted changes in ${CHIEF_PATH}. Commit or stash them first.")
  fi
  if [[ $phase == unprepared && -n "$tag_sha" ]]; then
    problems+=("${rel} is already tagged on ${remote} (${tag_sha}), so this cycle can't be released as ${rel}. Move it to a new version (chief.release status shows how).")
  fi
  case $phase in
    unprepared) [[ -f "${CHIEF_PATH}/release-notes/${rel}-dev.md" ]] || problems+=("Missing release notes: release-notes/${rel}-dev.md") ;;
    bumped|prepared) [[ -f "${CHIEF_PATH}/release-notes/${rel}.md" ]] || problems+=("Missing release notes: release-notes/${rel}.md") ;;
  esac
  if [[ ($phase == prepared || $phase == bumped) && -n "$next" ]] && \
     ! grep -qF "Dev%20Branch-${next//-/--}--dev-" "${CHIEF_PATH}/README.md" 2>/dev/null && \
     ! grep -qF "/static/Dev%20Branch/${next}-dev/" "${CHIEF_PATH}/README.md" 2>/dev/null; then
    problems+=("The release commit's Dev Branch badge doesn't show ${next}-dev. Use the --next it was prepared with, or fix README.md's badge on dev.")
  fi
  if [[ $mode != prepare ]] && ! $gh_ok; then
    problems+=("GitHub CLI is not installed or not signed in. Run: gh auth login")
  fi
  if ((${#problems[@]} > 0)); then
    if [[ $mode == status ]] || $dry; then
      # Keep listing the remaining steps; show the problems under the list.
      __chief_steps_set fail "${#problems[@]} problem(s)"
      local p
      for p in "${problems[@]}"; do __chief_steps_note "    ${CHIEF_COLOR_RED}!${CHIEF_NO_COLOR} $p"; done
    else
      __chief_steps_fail "${#problems[@]} problem(s)" "${problems[@]}"
      return 1
    fi
  else
    local check_detail="on dev, clean, up to date"
    [[ $mode != prepare ]] && check_detail+=", gh signed in"
    __chief_steps_done "$check_detail"
  fi

  # 2-4. Prepare: tests, bump, commit and push
  case $phase in
    unprepared)
      # Publishing waits for CI on the pull request and won't merge if it fails, so the
      # suite runs there only. Locally it runs for prepare, --no-ci, or --run-tests.
      if [[ $mode == publish ]] && ! $noci && ! $runtests; then
        __chief_steps_start
        __chief_steps_skip "CI runs them on the pull request"
      elif __chief_release_todo; then
        # CHIEF_RELEASE_TEST_CMD overrides the suite (used by tests/release-tests.sh).
        if ! __chief_steps_exec bash -c "${CHIEF_RELEASE_TEST_CMD:-bash \"${CHIEF_PATH}/tests/run-tests.sh\"}"; then
          __chief_steps_fail "tests failed" "Fix them on dev, then re-run."
          __chief_steps_show_log 20
          return 1
        fi
        __chief_steps_done "all suites passed"
      fi
      if __chief_release_todo; then
        if ! __chief_steps_exec __chief_release_bump release --skip-tests --next "$next"; then
          __chief_steps_fail "version bump failed"
          __chief_steps_show_log 20
          return 1
        fi
        __chief_steps_done "VERSION, release notes, badges"
      fi
      ;;
    *)
      __chief_release_already "done before"
      __chief_release_already "VERSION is ${rel}"
      ;;
  esac

  # 4. Commit and push the release on dev
  if [[ $phase == nextdev ]] || { [[ $phase == prepared ]] && ((ahead == 0)); }; then
    __chief_release_already "on ${remote}/dev"
  elif __chief_release_todo; then
    if [[ $phase == unprepared || $phase == bumped ]]; then
      local preview
      preview="$(__chief_release_git status --short | sed 's/^/      /')"
      if ! __chief_steps_ask "Commit \"Release ${rel}\" and push dev to ${remote}?" "    Changes:\n${preview}"; then
        __chief_steps_fail "stopped" "Nothing was committed. The bumped files are still in ${CHIEF_PATH}; re-run to continue."
        return 1
      fi
      local release_paths=()
      while IFS= read -r p; do release_paths+=("$p"); done < <(__chief_release_bump_paths "$rel" "${rel}-dev")
      if ! __chief_steps_exec __chief_release_commit_push "Release ${rel}" "$remote" "${release_paths[@]}"; then
        __chief_steps_fail "commit or push failed"; __chief_steps_show_log; return 1
      fi
    else
      if ! __chief_steps_ask "Push dev to ${remote}?"; then
        __chief_steps_fail "stopped" "Re-run to continue."; return 1
      fi
      if ! __chief_steps_exec __chief_release_git push --quiet "$remote" HEAD:dev; then
        __chief_steps_fail "push failed"; __chief_steps_show_log; return 1
      fi
    fi
    __chief_steps_done "$(__chief_release_git rev-parse --short HEAD)"
  fi

  if [[ $mode == prepare ]]; then
    if $dry; then
      __chief_steps_end "Dry run complete. Nothing was changed."
    else
      __chief_steps_end "Prepared Chief ${rel} on dev" \
        "Publish it with: ${CHIEF_COLOR_GREEN}chief.release publish --next ${next}${CHIEF_NO_COLOR}"
    fi
    return 0
  fi

  # 5. Pull request
  if $merged; then
    __chief_release_already "merged"
  elif [[ -n "$pr_num" ]]; then
    __chief_release_already "#${pr_num} already open"
  elif __chief_release_todo; then
    if ! __chief_steps_exec gh pr create --repo "$repo" --base main --head dev --title "$rel" \
         --body "Release ${rel}. See release-notes/${rel}.md."; then
      __chief_steps_fail "could not open the pull request"; __chief_steps_show_log; return 1
    fi
    pr_url="$(grep -o 'https://[^ ]*/pull/[0-9]*' "$__CHIEF_STEPS_LOG" | tail -1)"
    pr_num="${pr_url##*/}"
    __chief_steps_done "${repo}#${pr_num}"
  fi

  # 6. CI. No checks reported is not a pass: wait for them up to the timeout, and skip CI
  # only when asked to (--no-ci).
  if $merged; then
    __chief_release_already "merged"
  elif $noci && [[ $mode != status ]]; then
    __chief_steps_start
    __chief_steps_skip "skipped (--no-ci)"
  elif __chief_release_todo; then
    local interval="${CHIEF_RELEASE_CI_INTERVAL:-10}" timeout="${CHIEF_RELEASE_CI_TIMEOUT:-1800}"
    local waited=0 out rc total passed pending failed f nochecks tick ci_why="" ci_wait=true
    # Already tested on dev (see __chief_release_ci_already_passed): don't wait again, unless
    # --wait-ci. A dry run only says what it would do.
    if ! ${waitci:-false} && ci_why="$(__chief_release_ci_already_passed "$repo")"; then
      __chief_steps_skip "$ci_why"
      ci_wait=false
    fi
    while $ci_wait; do
      out="$(gh pr checks "$pr_num" --repo "$repo" 2>&1)"; rc=$?
      total="$(echo "$out" | awk -F'\t' 'NF>1' | wc -l | tr -d ' ')"
      passed="$(echo "$out" | awk -F'\t' '$2=="pass"' | wc -l | tr -d ' ')"
      pending="$(echo "$out" | awk -F'\t' '$2=="pending"' | wc -l | tr -d ' ')"
      nochecks=false; [[ "$out" == *"no checks reported"* ]] && nochecks=true
      if ((rc == 0)) && ! $nochecks && ((total > 0)); then
        __chief_steps_done "${passed} of ${total} checks passed"
        break
      elif ((rc == 8)) || $nochecks || { ((rc == 0)) && ((total == 0)); }; then
        if ((waited >= timeout)); then
          if $nochecks || ((total == 0)); then
            __chief_steps_fail "no checks reported after ${waited}s" \
              "CI never started on ${pr_url:-${repo}#${pr_num}}. Re-run once it has: chief.release publish --next ${next}" \
              "To release without CI, add --no-ci."
          else
            __chief_steps_fail "timed out after ${waited}s" "Re-run when CI finishes: chief.release publish --next ${next}"
          fi
          return 1
        fi
        tick="${passed} of ${total} checks done, ${pending} pending"
        { $nochecks || ((total == 0)); } && tick="waiting for checks to start"
        for ((f = 0; f < interval * 10; f++)); do
          __chief_steps_tick "$tick"
          sleep 0.1
        done
        waited=$((waited + interval))
      else
        failed="$(echo "$out" | awk -F'\t' '$2=="fail" {print $1}' | paste -sd, - | sed 's/,/, /g')"
        __chief_steps_fail "failed: ${failed:-see gh pr checks ${pr_num}}" \
          "${pr_url:-https://github.com/${repo}/pull/${pr_num}}" \
          "Fix it on dev, then re-run: chief.release publish --next ${next}"
        return 1
      fi
    done
  fi

  # 7. Merge
  if $merged; then
    __chief_release_already "main is on ${rel}"
  elif __chief_release_todo; then
    local merge_args=(--merge) merge_note=""
    if $admin; then
      merge_args+=(--admin); merge_note=" (admin bypass)"
    else
      # Branch rules that need an approving review block a solo maintainer's own pull request.
      # Say so plainly instead of letting gh fail with a policy error.
      local review
      review="$(gh pr view "$pr_num" --repo "$repo" --json reviewDecision --jq .reviewDecision 2>/dev/null)"
      if [[ "$review" == REVIEW_REQUIRED ]]; then
        __chief_steps_fail "needs an approving review" \
          "main's branch rules require a review on ${pr_url:-${repo}#${pr_num}}." \
          "Get it approved, or merge with your admin rights: chief.release publish --next ${next} --admin"
        return 1
      fi
    fi
    if ! __chief_steps_ask "Merge ${repo}#${pr_num} into main${merge_note}?"; then
      __chief_steps_fail "stopped" "Nothing was merged. Re-run to continue."; return 1
    fi
    # Merge only the commit that was tested and checked: if dev moved since (a push from
    # another machine), GitHub refuses instead of releasing untested commits.
    local tested
    tested="$(__chief_release_git rev-parse HEAD)"
    if ! __chief_steps_exec gh pr merge "$pr_num" --repo "$repo" "${merge_args[@]}" --match-head-commit "$tested"; then
      if grep -qi 'head branch was modified\|match-head-commit\|expected head' "$__CHIEF_STEPS_LOG" 2>/dev/null; then
        __chief_steps_fail "dev changed after it was tested" \
          "${remote}/dev is no longer $(__chief_release_git rev-parse --short HEAD). Nothing was merged." \
          "Pull it (git pull), check the new commits, then re-run: chief.release publish --next ${next}"
        return 1
      fi
      if ! $admin && grep -q 'base branch policy prohibits' "$__CHIEF_STEPS_LOG" 2>/dev/null; then
        __chief_steps_fail "blocked by main's branch rules" \
          "Get ${pr_url:-${repo}#${pr_num}} approved, or merge with your admin rights: chief.release publish --next ${next} --admin"
        return 1
      fi
      __chief_steps_fail "merge failed"; __chief_steps_show_log; return 1
    fi
    __chief_release_git fetch --quiet --tags "$remote" 2>/dev/null
    main_ver="$(__chief_release_version_at "${remote}/main")"
    if [[ "$main_ver" != "$rel" ]]; then
      __chief_steps_fail "main is on '${main_ver}', expected ${rel}" "Check ${pr_url}, then re-run."; return 1
    fi
    merged=true
    __chief_steps_done "${repo}#${pr_num}${merge_note}"
  fi

  # 8. Tag
  local asked_publish=false
  if [[ -n "$tag_sha" ]]; then
    __chief_release_already "on ${tag_sha}"
  elif __chief_release_todo; then
    if ! __chief_steps_ask "Tag ${rel} on main and publish the GitHub release?"; then
      __chief_steps_fail "stopped" "Nothing was tagged. Re-run to continue."; return 1
    fi
    asked_publish=true
    # The tag goes on the merge that brought the release commit into main (main's first-parent
    # line), not on main's tip: main may have moved on since the merge (a hotfix between runs).
    # Before step 10 HEAD is the release commit; in the nextdev phase it is found by subject.
    local rel_commit="" target=""
    if [[ $phase == nextdev ]]; then
      rel_commit="$(__chief_release_git log --format='%H%x09%s' HEAD 2>/dev/null | awk -F'\t' -v s="Release ${rel}" '$2 == s { print $1; exit }')"
    else
      rel_commit="$(__chief_release_git rev-parse HEAD)"
    fi
    [[ -n "$rel_commit" ]] && target="$(__chief_release_merge_of "$rel_commit" "${remote}/main")"
    if [[ -z "$target" ]]; then
      __chief_steps_fail "main does not contain the release commit" "Nothing was tagged. Check ${remote}/main, then re-run."
      return 1
    fi
    if [[ "$(__chief_release_version_at "$target")" != "$rel" ]]; then
      __chief_steps_fail "main's release merge $(__chief_release_git rev-parse --short "$target") is on '$(__chief_release_version_at "$target")', expected ${rel}" \
        "Nothing was tagged. Check ${remote}/main, then re-run."
      return 1
    fi
    # Never publish a tag that isn't the release: a local tag left over from a rewound attempt
    # (fetch --tags doesn't replace it) must already point at that merge.
    if __chief_release_git rev-parse -q --verify "refs/tags/${rel}" >/dev/null; then
      if [[ "$(__chief_release_git rev-parse "refs/tags/${rel}^{}")" != "$target" ]]; then
        __chief_steps_fail "the local tag ${rel} is not this release on main" \
          "It points at $(__chief_release_git rev-parse --short "refs/tags/${rel}^{}"), the release merge is $(__chief_release_git rev-parse --short "$target"). Delete it (git tag -d ${rel}), then re-run."
        return 1
      fi
    else
      __chief_release_git tag -a "$rel" -m "Chief ${rel}" "$target" || { __chief_steps_fail "could not create the tag"; return 1; }
    fi
    if ! __chief_steps_exec __chief_release_git push --quiet "$remote" "refs/tags/${rel}"; then
      __chief_steps_fail "could not push the tag"; __chief_steps_show_log; return 1
    fi
    tag_sha="$(__chief_release_git rev-parse --short "${rel}^{}")"
    __chief_steps_done "on ${tag_sha}"
  fi

  # 9. GitHub release
  if [[ -n "$release_url" ]]; then
    __chief_release_already "$release_url"
  elif __chief_release_todo; then
    if ! $asked_publish && ! __chief_steps_ask "Publish the GitHub release for ${rel}?"; then
      __chief_steps_fail "stopped" "Re-run to continue."; return 1
    fi
    local notes="${TMPDIR:-/tmp}/chief-release-notes.$$.md"
    if ! __chief_release_git show "${remote}/main:release-notes/${rel}.md" > "$notes" 2>/dev/null || [[ ! -s "$notes" ]]; then
      rm -f "$notes"
      __chief_steps_fail "release-notes/${rel}.md is missing or empty on main" \
        "The GitHub release was not created. Add the notes to main, then re-run: chief.release publish --next ${next}"
      return 1
    fi
    if ! __chief_steps_exec gh release create "$rel" --repo "$repo" --verify-tag --title "Chief ${rel}" --notes-file "$notes"; then
      rm -f "$notes"; __chief_steps_fail "could not create the release"; __chief_steps_show_log; return 1
    fi
    rm -f "$notes"
    release_url="$(grep -o 'https://[^ ]*/releases/tag/[^ ]*' "$__CHIEF_STEPS_LOG" | tail -1)"
    __chief_steps_done "${release_url:-created}"
  fi

  # 10. Merge main back into dev
  if [[ -n "$tag_sha" ]] && __chief_release_git merge-base --is-ancestor "${remote}/main" HEAD 2>/dev/null; then
    __chief_release_already "dev has main"
  elif __chief_release_todo; then
    if ! __chief_steps_exec __chief_release_git merge --no-edit "${remote}/main"; then
      __chief_steps_fail "merge conflict" "Resolve it in ${CHIEF_PATH}, commit, then re-run: chief.release publish --next ${next}"
      __chief_steps_show_log; return 1
    fi
    __chief_steps_done "$(__chief_release_git rev-parse --short HEAD)"
  fi

  # 11. Start the next dev version
  if [[ $phase == nextdev || "$(__chief_release_version)" == "${next}-dev" ]]; then
    if $nextdev_pending; then __chief_release_already "VERSION is ${next}-dev, not committed yet"
    else __chief_release_already "VERSION is ${next}-dev"; fi
  elif __chief_release_todo; then
    if ! __chief_steps_exec __chief_release_bump next-dev "$next" --skip-tests; then
      __chief_steps_fail "version bump failed"; __chief_steps_show_log 20; return 1
    fi
    __chief_steps_done "VERSION, release notes, badges"
  fi

  # 12. Commit and push the new dev cycle
  if [[ $phase == nextdev ]] && ! $nextdev_pending && ((ahead == 0)); then
    __chief_release_already "on ${remote}/dev"
  elif __chief_release_todo; then
    if ! __chief_steps_ask "Commit \"Start ${next}-dev development\" and push dev to ${remote}?"; then
      __chief_steps_fail "stopped" "Re-run to continue: chief.release publish --next ${next}"; return 1
    fi
    if [[ "$(__chief_release_git log -1 --format=%s)" =~ $start_re ]]; then
      __chief_steps_exec __chief_release_git push --quiet "$remote" HEAD:dev
    else
      local next_paths=()
      while IFS= read -r p; do next_paths+=("$p"); done < <(__chief_release_bump_paths "${next}-dev")
      __chief_steps_exec __chief_release_commit_push "Start ${next}-dev development (after ${rel})" "$remote" "${next_paths[@]}"
    fi || { __chief_steps_fail "commit or push failed"; __chief_steps_show_log; return 1; }
    __chief_steps_done "$(__chief_release_git rev-parse --short HEAD)"
  fi

  # 13. Optional: which branch your own Chief follows
  if [[ -n "$track" ]]; then
    if [[ "${CHIEF_CFG_UPDATE_BRANCH:-}" == "$track" ]]; then
      __chief_release_already "already ${track}"
    elif __chief_release_todo; then
      chief.config set --yes update_branch "$track" >/dev/null 2>&1 || { __chief_steps_fail "could not update your config"; return 1; }
      __chief_steps_done "CHIEF_CFG_UPDATE_BRANCH=${track}"
    fi
  fi

  # Summary
  if [[ $mode == status ]]; then
    local summary=("Version       $(__chief_release_version) on dev, ${ahead} unpushed commit(s)")
    summary+=("main          ${main_ver:-unknown}")
    summary+=("Last tag      $(__chief_release_git describe --tags --abbrev=0 "${remote}/main" 2>/dev/null || echo none)")
    [[ -n "$pr_url" ]] && summary+=("Pull request  ${pr_url}")
    if $gh_ok; then summary+=("GitHub CLI    signed in"); else summary+=("GitHub CLI    not signed in (gh auth login)"); fi
    if [[ $phase == nextdev ]] && ! $nextdev_pending && ((ahead == 0)); then
      __chief_steps_end "Release ${rel} is complete; dev is on ${next}-dev." "${summary[@]}"
    elif [[ $phase == nextdev ]]; then
      __chief_steps_end "Next" "${summary[@]}"
      echo
      echo "  Release ${rel} is out; finish starting ${next}-dev with:"
      echo -e "  ${CHIEF_COLOR_GREEN}chief.release publish --next ${next}${CHIEF_NO_COLOR}"
    else
      __chief_steps_end "Next" "${summary[@]}"
      echo
      echo "  To release ${rel}, run one of:"
      __chief_release_print_candidates "$rel"
      [[ $phase == unprepared ]] && __chief_release_retarget_hint "$rel"
    fi
  elif $dry; then
    __chief_steps_end "Dry run complete. Nothing was changed."
  else
    local cfg_line="unchanged (add --track main to follow releases)"
    [[ -n "$track" ]] && cfg_line="following ${track}"
    __chief_steps_end "Released Chief ${rel}" \
      "Pull request  ${pr_url:-merged}" \
      "Tag           ${rel} → ${tag_sha} on main" \
      "Release       ${release_url:-https://github.com/${repo}/releases/tag/${rel}}" \
      "dev now on    ${next}-dev ($(__chief_release_git rev-parse --short HEAD), pushed)" \
      "Your config   ${cfg_line}"
  fi
}

# Is waiting for CI on the release pull request redundant? Yes (prints why, returns 0) only when:
# dev's head is the "Release vX.Y.Z" commit and it changes only what a version bump changes
# (__chief_release_bump_paths: VERSION, the version in README.md and two docs pages, release notes); the commit before it passed the test workflow on dev; main has no
# commits that dev lacks (so the pull request merges what dev's CI tested); and main's branch
# rules don't require status checks (GitHub would refuse the merge until they pass). Otherwise
# returns 1 and the release waits as usual. Usage: __chief_release_ci_already_passed <owner/repo>
function __chief_release_ci_already_passed() {
  local repo="$1" parent files f run req
  [[ "$(__chief_release_git log -1 --format=%s HEAD 2>/dev/null)" == "Release v"* ]] || return 1
  parent="$(__chief_release_git rev-parse HEAD~1 2>/dev/null)" || return 1
  files="$(__chief_release_git diff --name-only HEAD~1 HEAD 2>/dev/null)" || return 1
  [[ -n "$files" ]] || return 1
  while IFS= read -r f; do
    case "$f" in VERSION|README.md|docs/index.md|docs/getting-started.md|release-notes/*) ;; *) return 1 ;; esac
  done <<<"$files"
  __chief_release_git fetch -q origin main 2>/dev/null
  __chief_release_git merge-base --is-ancestor origin/main "$parent" 2>/dev/null || return 1
  run="$(gh run list --repo "$repo" --branch dev --commit "$parent" --workflow test.yml \
    --json status,conclusion --jq '.[0] | "\(.status) \(.conclusion)"' 2>/dev/null)" || return 1
  [[ "$run" == "completed success" ]] || return 1
  # Required status checks on main: any answer but "none" (or a 404: not protected) keeps the wait.
  req="$(gh api "repos/${repo}/branches/main/protection/required_status_checks" --jq '.contexts | length' 2>&1)"
  if [[ "$req" =~ ^[0-9]+$ ]]; then
    (( req == 0 )) || return 1
  elif [[ "$req" != *"Not Found"* && "$req" != *"not protected"* && "$req" != *"not enabled"* ]]; then
    return 1
  fi
  # Rulesets (GitHub's newer branch rules) can require checks too.
  req="$(gh api "repos/${repo}/rules/branches/main" --jq '[.[] | select(.type == "required_status_checks")] | length' 2>/dev/null)" || return 1
  [[ "$req" == 0 ]] || return 1
  echo "not needed: dev's CI passed on ${parent:0:7}, and the release commit only bumps the version"
}

# Shared option parsing for the release commands.
function __chief_release_parse_opts() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --next)     next="${2:-}"; shift 2 || { __chief_print_error "--next needs a version"; return 1; } ;;
      --next=*)   next="${1#--next=}"; shift ;;
      --track)    track="${2:-}"; shift 2 || { __chief_print_error "--track needs main or dev"; return 1; } ;;
      --track=*)  track="${1#--track=}"; shift ;;
      --dry-run)  dry=true; shift ;;
      --yes|-y)   yes=true; shift ;;
      --admin)    admin=true; shift ;;
      --no-ci)    noci=true; shift ;;
      --run-tests) runtests=true; shift ;;
      --wait-ci)  waitci=true; shift ;;
      *)          __chief_print_error "Unknown option: $1"; return 1 ;;
    esac
  done
  if [[ -n "$track" && "$track" != main && "$track" != dev ]]; then
    __chief_print_error "--track must be main or dev"
    return 1
  fi
}

# COMMANDS
########################################################################

# Ruby that can run the github-pages gem. System Ruby on macOS is too old.
function __chief_release_pages_ruby() {
  local candidate
  for candidate in /opt/homebrew/opt/ruby@3.3/bin /usr/local/opt/ruby@3.3/bin; do
    if [[ -x "${candidate}/bundle" && -x "${candidate}/ruby" ]]; then
      echo "$candidate"
      return 0
    fi
  done
  return 1
}

# Stop a Jekyll preview that holds <port> (from another terminal, or left behind).
# Another program on the port is named and left alone; returns 1 then.
function __chief_release_pages_free_port() {
  local port="$1" pid cmd pids i
  command -v lsof >/dev/null 2>&1 || return 0
  pids="$(lsof -nP -tiTCP:"$port" -sTCP:LISTEN 2>/dev/null)"
  [[ -z "$pids" ]] && return 0
  for pid in $pids; do
    cmd="$(ps -o command= -p "$pid" 2>/dev/null)"
    if [[ "$cmd" != *jekyll* ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} port ${port} is in use by another program (pid ${pid}: ${cmd%% *}). Stop it, then run this again." >&2
      return 1
    fi
  done
  echo -e "${CHIEF_COLOR_BLUE}Stopping the preview already running${CHIEF_NO_COLOR} (pid $(echo $pids))..."
  kill $pids 2>/dev/null
  for ((i = 0; i < 20; i++)); do
    lsof -nP -tiTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1 || return 0
    sleep 0.25
  done
  kill -9 $pids 2>/dev/null
  sleep 0.5
  return 0
}

# Open <url> in the browser once it answers (up to about a minute: the first run installs gems).
function __chief_release_pages_open_when_up() {
  local url="$1" i
  for ((i = 0; i < 120; i++)); do
    if curl -fsS -o /dev/null "$url" 2>/dev/null; then
      if command -v open >/dev/null 2>&1; then
        open "$url" >/dev/null 2>&1
      elif command -v xdg-open >/dev/null 2>&1; then
        xdg-open "$url" >/dev/null 2>&1
      fi
      return 0
    fi
    sleep 0.5
  done
}

function __chief_release_cmd_pages() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.release pages [--no-open]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
  Serves docs/ at http://127.0.0.1:4000 with the same Jekyll theme GitHub Pages uses,
  and opens it in your browser once it answers.
  This is a local preview. It does not push. The live site builds from main.
  A preview already running (another terminal, or one left behind) is stopped first.
  If another program holds port 4000, it says which and stops.
  Ctrl+C stops it.
  Needs Homebrew Ruby 3.3 (brew install ruby@3.3). The first run installs the
  Pages gems into docs/vendor, which is not committed.

${CHIEF_COLOR_GREEN}Demo animations:${CHIEF_NO_COLOR}
  docs/plugin-development.md, under Releasing Chief

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --no-open      Don't open the browser
  -?, --help     Show this help

${CHIEF_COLOR_BLUE}Maintainers only:${CHIEF_NO_COLOR} available when ${CHIEF_PATH} is on the dev branch
  and dev_tools is on (chief.config set dev_tools true)."
  local open_browser=true arg
  for arg in "$@"; do
    case "$arg" in
      -\?|--help) __chief_help_print "${USAGE}"; return 0 ;;
      --no-open) open_browser=false ;;
      *)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unknown option: $arg" >&2
        __chief_help_print "${USAGE}"
        return 1
        ;;
    esac
  done

  local rubybin docs url="http://127.0.0.1:4000"
  rubybin="$(__chief_release_pages_ruby)" || {
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Ruby 3.3 is not installed. Run: brew install ruby@3.3" >&2
    return 1
  }
  docs="${CHIEF_PATH}/docs"
  if [[ ! -f "${docs}/_config.yml" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${docs}/_config.yml was not found." >&2
    return 1
  fi

  __chief_release_pages_free_port 4000 || return 1

  export PATH="${rubybin}:/opt/homebrew/bin:${PATH}"
  if $open_browser; then
    # In a subshell, so an interactive shell prints no job number.
    ( __chief_release_pages_open_when_up "$url" & )
  fi
  (
    cd "$docs" || exit 1
    if [[ ! -f Gemfile ]]; then
      cat > Gemfile <<'EOF'
source "https://rubygems.org"

gem "github-pages", group: :jekyll_plugins
gem "liquid", ">= 4.0.4"
gem "webrick"
EOF
    fi
    bundle config set --local path vendor/bundle >/dev/null
    if ! bundle check >/dev/null 2>&1; then
      echo "Installing the GitHub Pages gems (once)..."
      bundle install || exit 1
    fi
    echo "Pages preview: ${url}  (Ctrl+C to stop)"
    exec bundle exec jekyll serve --host 127.0.0.1 --port 4000
  )
}

function __chief_release_cmd_notes() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.release notes [vX.Y.Z] [--glow]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
  Shows a changelog from release-notes/ in this checkout: by default the current one
  (release-notes/${CHIEF_VERSION:-vX.Y.Z-dev}.md), including entries not pushed yet. It opens in less,
  or rendered by glow with --glow (glow, by Charm: https://github.com/charmbracelet/glow;
  install it with brew install glow). Changes nothing.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  vX.Y.Z         Another version's notes (vX.Y.Z or vX.Y.Z-dev; the v is optional)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --glow         Render the Markdown with glow (its pager) instead of less
  -?, --help     Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.release notes                # the dev changelog, in less
  chief.release notes --glow         # the same, rendered by glow
  chief.release notes v3.3.1         # a released version's notes

${CHIEF_COLOR_BLUE}Maintainers only:${CHIEF_NO_COLOR} available when ${CHIEF_PATH} is on the dev branch
  and dev_tools is on (chief.config set dev_tools true)."
  local glow=false ver="${CHIEF_VERSION:-}" arg file
  for arg in "$@"; do
    case "$arg" in
      -\?|--help) __chief_help_print "${USAGE}"; return 0 ;;
      --glow) glow=true ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unknown option: $arg" >&2
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *) ver="v${arg#v}" ;;
    esac
  done
  file="${CHIEF_PATH}/release-notes/${ver}.md"
  if [[ ! -f "$file" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} no release notes for ${ver:-this version}: ${file} was not found." >&2
    return 1
  fi
  if $glow; then
    if ! command -v glow >/dev/null 2>&1; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} glow is not installed. Install it with: brew install glow (or leave out --glow to use less)" >&2
      return 1
    fi
    # Its pager on a terminal; plain rendered output when piped.
    if [[ -t 1 ]]; then glow -p "$file"; else glow "$file"; fi
  else
    less "$file"
  fi
}

function __chief_release_cmd_retarget() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.release retarget vX.Y.Z [--dry-run] [--yes]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
  Changes the version this dev cycle releases (for example v3.3.2 to v3.4.0), before the
  release is prepared: renames release-notes/<current>-dev.md to vX.Y.Z-dev.md (its entries
  kept), sets VERSION to vX.Y.Z-dev, and updates the Dev Branch badge in README.md and
  docs/index.md and any other mention of the old -dev version in those files. Then commits
  only those files and pushes dev, asking first.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  vX.Y.Z         The version this cycle will release. Newer than the last release, and not
                 already tagged.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --dry-run      Show what it would change; change nothing
  --yes, -y      Don't ask before committing and pushing
  -?, --help     Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  chief.release retarget v3.4.0 --dry-run
  chief.release retarget v3.4.0

${CHIEF_COLOR_BLUE}Maintainers only:${CHIEF_NO_COLOR} available when ${CHIEF_PATH} is on the dev branch
  and dev_tools is on (chief.config set dev_tools true)."
  local target="" dry=false yes=false arg
  for arg in "$@"; do
    case "$arg" in
      -\?|--help) __chief_help_print "${USAGE}"; return 0 ;;
      --dry-run) dry=true ;;
      --yes|-y) yes=true ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} unknown option: $arg" >&2
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        if [[ -n "$target" ]]; then
          echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} one version only (got $target and $arg)" >&2
          return 1
        fi
        target="v${arg#v}"
        ;;
    esac
  done
  if [[ -z "$target" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} which version should this cycle release? For example: chief.release retarget v3.4.0" >&2
    return 1
  fi
  if [[ ! "$target" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${target} is not a version like v3.4.0 (no -dev; that is added)." >&2
    return 1
  fi
  __chief_release_ready || return 1

  local cur rel remote last
  cur="$(__chief_release_version)"
  if [[ "$cur" != *-dev ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} VERSION is ${cur:-unreadable}, not a -dev version: the release is already being prepared. Finish it with chief.release publish, or undo the bump first." >&2
    return 1
  fi
  rel="${cur%-dev}"
  remote="$(__chief_release_remote)"
  if [[ "$target" == "$rel" ]]; then
    echo -e "${CHIEF_COLOR_BLUE}This cycle already releases ${rel}.${CHIEF_NO_COLOR} Nothing to change."
    return 0
  fi
  last="$(__chief_release_version_at "${remote}/main")"
  if [[ -n "$last" ]] && ! __chief_release_ver_gt "$target" "$last"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${target} is not newer than the last release (${last} on main)." >&2
    return 1
  fi
  if __chief_release_git rev-parse -q --verify "refs/tags/${target}" >/dev/null; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${target} is already tagged." >&2
    return 1
  fi
  local old_notes="release-notes/${rel}-dev.md" new_notes="release-notes/${target}-dev.md"
  if [[ ! -f "${CHIEF_PATH}/${old_notes}" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${old_notes} was not found." >&2
    return 1
  fi
  if [[ -e "${CHIEF_PATH}/${new_notes}" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} ${new_notes} already exists." >&2
    return 1
  fi
  local paths=() dirty
  mapfile -t paths < <(__chief_release_retarget_paths "$rel" "$target")
  dirty="$(__chief_release_git status --porcelain -- "${paths[@]}")"
  if [[ -n "$dirty" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} commit or stash these first; the retarget commit holds only its own changes:" >&2
    printf '  %s\n' "$dirty" >&2
    return 1
  fi

  # Every line in those files that names the old -dev version.
  local files=(VERSION README.md docs/index.md "$old_notes") f n mentions=0
  echo -e "Retarget dev: ${CHIEF_COLOR_YELLOW}${rel}-dev${CHIEF_NO_COLOR} → ${CHIEF_COLOR_GREEN}${target}-dev${CHIEF_NO_COLOR}"
  echo "  rename ${old_notes} → ${new_notes}"
  for f in "${files[@]}"; do
    [[ -f "${CHIEF_PATH}/$f" ]] || continue
    n="$(grep -cF -e "${rel}-dev" -e "${rel}--dev" "${CHIEF_PATH}/$f")"
    ((n > 0)) && { echo "  ${f}: ${n} line(s) naming ${rel}-dev"; mentions=$((mentions + n)); }
  done
  if $dry; then
    echo -e "${CHIEF_COLOR_BLUE}Dry run: nothing was changed.${CHIEF_NO_COLOR}"
    return 0
  fi
  if ! $yes && ! __chief_confirm "Retarget, commit and push dev to ${remote}?"; then
    echo -e "${CHIEF_COLOR_BLUE}Nothing was changed.${CHIEF_NO_COLOR}"
    return 1
  fi

  local re="${rel//./\\.}"
  __chief_release_git mv "$old_notes" "$new_notes" || return 1
  files=(VERSION README.md docs/index.md "$new_notes")
  for f in "${files[@]}"; do
    [[ -f "${CHIEF_PATH}/$f" ]] || continue
    perl -pi -e "s/${re}--dev/${target}--dev/g; s/${re}-dev/${target}-dev/g" "${CHIEF_PATH}/$f" || return 1
  done
  if [[ "$(__chief_release_version)" != "${target}-dev" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} VERSION was not updated; check ${CHIEF_PATH} (git status)." >&2
    return 1
  fi
  if ! __chief_release_commit_push "Retarget dev to ${target}-dev" "$remote" "${paths[@]}"; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} the commit or push failed; check ${CHIEF_PATH} (git status, git log)." >&2
    return 1
  fi
  echo -e "${CHIEF_COLOR_GREEN}Dev now builds ${target}-dev${CHIEF_NO_COLOR} (committed and pushed to ${remote}/dev). Run chief.reload to load the new version."
}

function chief.release() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <status|prepare|publish|retarget|pages|notes> [options]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
  Release tooling for Chief maintainers. Each command has its own help:
  $FUNCNAME <command> -?

${CHIEF_COLOR_GREEN}Commands:${CHIEF_NO_COLOR}
  status                  Where the release stands and what to run next
  prepare --next vX.Y.Z   Optional: stage the release on dev (tests, bump, commit, push)
  publish --next vX.Y.Z   The whole release, resuming wherever it stands
  retarget vX.Y.Z         Change the version this dev cycle releases (v3.3.2 → v3.4.0)
  pages                   Preview docs/ the way GitHub Pages will build it
  notes [vX.Y.Z] [--glow] Show the changelog (the current dev one by default) in less or glow

${CHIEF_COLOR_BLUE}Maintainers only:${CHIEF_NO_COLOR} available when ${CHIEF_PATH} is on the dev branch
  and dev_tools is on (chief.config set dev_tools true)."
  local verb="${1:-}"
  case "$verb" in
    status|prepare|publish|retarget|pages|notes) shift; "__chief_release_cmd_${verb}" "$@" ;;
    ""|-\?|--help) __chief_help_print "${USAGE}" ;;
    *)
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown chief.release command: $verb" >&2
      __chief_help_print "${USAGE}"
      return 1
      ;;
  esac
}

function __chief_release_cmd_status() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.release status

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
  Shows where the current release stands: which steps are done, which come next,
  and the command to run. Changes nothing.

${CHIEF_COLOR_BLUE}Maintainers only:${CHIEF_NO_COLOR} available when ${CHIEF_PATH} is on the dev branch
  and dev_tools is on (chief.config set dev_tools true)."
  if [[ "$1" == "-?" || "$1" == "--help" ]]; then __chief_help_print "${USAGE}"; return 0; fi
  __chief_release_ready || return 1
  local mode=status dry=false
  local rc
  __chief_release_engine status false "" ""
  rc=$?
  # A run that stopped early keeps its step log for the failure output; remove it now.
  __chief_steps_cleanup
  return $rc
}

function __chief_release_cmd_prepare() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.release prepare --next vX.Y.Z [--dry-run] [--yes]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
  Optional. Stages the release on dev without publishing anything: checks, runs the
  test suite, bumps VERSION / release notes / badges to the release version, then
  commits \"Release vX.Y.Z\" and pushes dev (after you confirm).
  chief.release publish does this too when it has not been done, so use this only
  when you want to review before going public. Re-running continues where it stopped.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --next vX.Y.Z  Required. The next development version; the release's Dev Branch badge
                 shows it (use the same --next with chief.release publish).
  --dry-run      Show every step and what it would do; change nothing
  --yes, -y      Don't ask before committing and pushing

${CHIEF_COLOR_BLUE}Maintainers only:${CHIEF_NO_COLOR} available when ${CHIEF_PATH} is on the dev branch
  and dev_tools is on (chief.config set dev_tools true)."
  if [[ "$1" == "-?" || "$1" == "--help" ]]; then __chief_help_print "${USAGE}"; return 0; fi
  local next="" track="" dry=false yes=false admin=false noci=false runtests=false waitci=false
  __chief_release_parse_opts "$@" || { __chief_help_print "${USAGE}"; return 1; }
  __chief_release_ready || return 1
  local CHIEF_STEPS_ASSUME_YES=""
  $yes && CHIEF_STEPS_ASSUME_YES=1
  local mode=prepare
  local rc
  __chief_release_engine prepare "$dry" "$next" ""
  rc=$?
  # A run that stopped early keeps its step log for the failure output; remove it now.
  __chief_steps_cleanup
  return $rc
}

function __chief_release_cmd_publish() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} chief.release publish --next vX.Y.Z [--admin] [--no-ci] [--run-tests] [--wait-ci] [--track main|dev] [--dry-run] [--yes]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
  Releases the version on dev and starts the next development cycle, in one run:
    checks, bump, commit and push dev (if chief.release prepare has not done it),
    open the dev → main pull request, wait for CI, merge, tag, create the GitHub release,
    merge main back into dev, start vX.Y.Z-dev, commit and push dev.
  It asks before every push, merge and publish. If it stops for any reason, run the
  same command again: it skips what is already done and continues.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --next vX.Y.Z   Required. The next development version (must be newer than the release).
  --admin         Merge with your admin rights when main's branch rules require a review you
                  can't give yourself (gh pr merge --admin). Without it, a review-required
                  pull request stops the release with a hint instead of merging.
  --no-ci         Don't wait for CI on the pull request. Without it the release waits for the
                  checks to pass, and stops if none are reported before the timeout.
                  With --no-ci the test suite runs on this machine first.
  --run-tests     Also run the test suite on this machine before pushing. Without it the
                  tests run only in CI, which must pass before the merge.
  --wait-ci       Always wait for CI on the pull request. Without it the wait is skipped when
                  it can't tell you anything new: dev's CI already passed on the commit before
                  \"Release vX.Y.Z\", that commit only bumps the version (VERSION, the version in
                  the README and docs, release notes), main has nothing dev lacks, and main doesn't require checks.
  --track BRANCH  Also switch your own Chief updates to main or dev (CHIEF_CFG_UPDATE_BRANCH).
                  Without it your config is not touched.
  --dry-run       Show every step and what it would do; change nothing
  --yes, -y       Don't ask before pushes, merges and publishing

${CHIEF_COLOR_BLUE}Examples:${CHIEF_NO_COLOR}
  chief.release publish --next v3.2.1 --dry-run
  chief.release publish --next v3.3.0
  chief.release publish --next v3.2.1 --admin      # main requires a review; bypass it as repo admin

${CHIEF_COLOR_BLUE}Maintainers only:${CHIEF_NO_COLOR} available when ${CHIEF_PATH} is on the dev branch
  and dev_tools is on (chief.config set dev_tools true)."
  if [[ "$1" == "-?" || "$1" == "--help" ]]; then __chief_help_print "${USAGE}"; return 0; fi
  local next="" track="" dry=false yes=false admin=false noci=false runtests=false waitci=false
  __chief_release_parse_opts "$@" || { __chief_help_print "${USAGE}"; return 1; }
  __chief_release_ready || return 1
  local CHIEF_STEPS_ASSUME_YES=""
  $yes && CHIEF_STEPS_ASSUME_YES=1
  local mode=publish
  local rc
  __chief_release_engine publish "$dry" "$next" "$track" "$admin" "$noci" "$runtests"
  rc=$?
  # A run that stopped early keeps its step log for the failure output; remove it now.
  __chief_steps_cleanup
  return $rc
}
