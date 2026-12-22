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

# Chief Plugin File: ssh_chief-plugin.sh
# Author: Randy E. Oyarzabal
# Functions and aliases related to SSH.

# Block interactive execution
if [[ $0 == "${BASH_SOURCE[0]}" ]]; then
  echo "Error: $0 (Chief plugin) must be sourced; not executed interactively."
  exit 1
fi

# Remove a temp folder if the shell gets INT (Ctrl+C), HUP or TERM while it exists.
# __chief_ssh_tmp_release removes it and puts the user's own traps back as they were.
function __chief_ssh_tmp_guard() {
  __chief_ssh_tmp_dir="$1"
  __chief_ssh_tmp_traps="$(trap -p HUP INT TERM)"
  trap '__chief_ssh_tmp_signal HUP' HUP
  trap '__chief_ssh_tmp_signal INT' INT
  trap '__chief_ssh_tmp_signal TERM' TERM
}

function __chief_ssh_tmp_release() {
  [[ -n "${__chief_ssh_tmp_dir:-}" ]] && rm -rf -- "$__chief_ssh_tmp_dir"
  trap - HUP INT TERM
  [[ -n "${__chief_ssh_tmp_traps:-}" ]] && eval "$__chief_ssh_tmp_traps"
  unset __chief_ssh_tmp_dir __chief_ssh_tmp_traps
}

# The signal arrived mid-way: clean up, restore the traps, then deliver it again.
function __chief_ssh_tmp_signal() {
  __chief_ssh_tmp_release
  kill -s "$1" $$
}

function chief.ssh_rm-host() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <line_number>

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Remove a host entry from ~/.ssh/known_hosts by line number.
The file is rewritten in place, so a known_hosts that is a symlink stays a symlink.
To remove every entry for a host name instead: ssh-keygen -R <host>

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  line_number  Line number from SSH host error message

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_GREEN}Use Case:${CHIEF_NO_COLOR}
When SSH reports host key conflict with message:
'WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!'
'Add correct host key in ~/.ssh/known_hosts to get rid of this message.'
'Offending RSA key in ~/.ssh/known_hosts:42'

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME 42     # Remove entry on line 42
"

  if [[ -z $1 ]] || [[ $1 == "-?" || $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi
  
  if [[ ! "$1" =~ ^[1-9][0-9]*$ ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Line number must be a positive integer (1 or more)" >&2
    return 1
  fi

  local kh="$HOME/.ssh/known_hosts" lines host tmp
  if [[ ! -f "$kh" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} $kh not found. Nothing removed." >&2
    return 1
  fi
  lines="$(awk 'END { print NR }' "$kh")"
  if (( $1 > lines )); then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} $kh has only $lines line(s). Nothing removed." >&2
    return 1
  fi
  host="$(awk -v n="$1" 'NR == n { print $1; exit }' "$kh")"
  echo -e "${CHIEF_COLOR_BLUE}Removing line $1 (${host:-blank line}) from ~/.ssh/known_hosts...${CHIEF_NO_COLOR}"
  # Filter into a temp file, then write it back over the original: the same file (and a symlink
  # to it) keeps its place and permissions, unlike perl -pi or sed -i, which replace it.
  tmp="$(mktemp "${TMPDIR:-/tmp}/chief-known_hosts.XXXXXX")" || {
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Cannot create a temporary file. Nothing removed." >&2
    return 1
  }
  if awk -v n="$1" 'NR != n' "$kh" >"$tmp" && cat "$tmp" >|"$kh"; then
    rm -f "$tmp"
    echo -e "${CHIEF_COLOR_GREEN}Success:${CHIEF_NO_COLOR} Host entry removed"
  else
    rm -f "$tmp"
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Could not rewrite $kh." >&2
    return 1
  fi
}

function chief.ssh_terminfo() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <host> [ssh options...]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Copy this terminal's type description (terminfo for \$TERM) to a host, once.
Run it on your own computer, not on the host. It runs: infocmp -x \$TERM | ssh <host> -- tic -x -
The host keeps it in ~/.terminfo, so no root is needed.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  host            The SSH host (anything ssh accepts, e.g. user@host or a ~/.ssh/config name)
  ssh options     Passed to ssh before the host (e.g. -p 2222)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_GREEN}Use Case:${CHIEF_NO_COLOR}
A newer terminal (e.g. Ghostty, TERM=xterm-ghostty) over SSH to a host that doesn't know it:
the up arrow and Tab print a new prompt line each time. Chief falls back to xterm-256color
there (CHIEF_CFG_TERM_FALLBACK) and says so; this keeps your terminal's own type instead.

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME wolfman
  $FUNCNAME admin@server -p 2222
"

  if [[ -z $1 ]] || [[ $1 == "-?" || $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  local host="$1"
  shift
  if [[ -z "${TERM:-}" || "$TERM" == dumb ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} TERM is not set here. Run this in your terminal." >&2
    return 1
  fi
  if ! command -v infocmp >/dev/null 2>&1; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} infocmp not found (it comes with ncurses)." >&2
    return 1
  fi
  local desc
  if ! desc="$(infocmp -x "$TERM" 2>/dev/null)" || [[ -z "$desc" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} This computer doesn't know TERM=${TERM} either. Run this on the computer your terminal runs on." >&2
    return 1
  fi
  echo -e "${CHIEF_COLOR_BLUE}Copying the ${TERM} description to ${host}...${CHIEF_NO_COLOR}"
  if printf '%s\n' "$desc" | ssh "$@" "$host" -- tic -x - ; then
    echo -e "${CHIEF_COLOR_GREEN}Success:${CHIEF_NO_COLOR} ${host} knows ${TERM} now. Open a new SSH session to use it."
  else
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Copy failed. The host needs tic (ncurses); check the SSH connection too." >&2
    return 1
  fi
}

function chief.ssh_get-publickey() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <private_key_file>

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Extract the public key from an OpenSSH private key file.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  private_key_file  Path to OpenSSH private key file

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help       Show this help

${CHIEF_COLOR_GREEN}Supported Key Types:${CHIEF_NO_COLOR}
- RSA, DSA, ECDSA, Ed25519
- OpenSSH format private keys

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME ~/.ssh/id_rsa
  $FUNCNAME /path/to/my_key
"

  if [[ -z $1 ]] || [[ $1 == "-?" || $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi
  
  if [[ ! -f "$1" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Private key file not found: $1"
    return 1
  fi
  
  echo -e "${CHIEF_COLOR_BLUE}Extracting public key from:${CHIEF_NO_COLOR} $1"
  ssh-keygen -y -f "$1"
}

function chief.ssh_create-keypair() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [key_name] [key_type] [user_email]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Create an OpenSSH private/public key pair in ~/.ssh with proper permissions.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  key_name     Name for key files (default: id_ed25519 or id_rsa). Letters, digits, . _ and - only
  key_type     Key type: ed25519 or rsa (default: ed25519)
  user_email   Email address for the key comment (optional)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_GREEN}Features:${CHIEF_NO_COLOR}
- Creates keys in ~/.ssh directory with proper permissions
- Supports modern Ed25519 (recommended) and RSA algorithms
- Creates ~/.ssh directory (mode 700) if it doesn't exist
- Sets secure permissions: private key (600), public key (644)
- Standard SSH naming: id_<type> and id_<type>.pub

${CHIEF_COLOR_MAGENTA}Key Types:${CHIEF_NO_COLOR}
- ed25519: Modern, fast, secure (256-bit security) [RECOMMENDED]
- rsa: Traditional RSA keys (4096-bit for security)

${CHIEF_COLOR_BLUE}Default Location:${CHIEF_NO_COLOR}
All keys are created in ~/.ssh/ directory for standard SSH usage.

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME                           # Create ~/.ssh/id_ed25519 & id_ed25519.pub
  $FUNCNAME mykey                     # Create ~/.ssh/mykey_ed25519.private & mykey_ed25519.public
  $FUNCNAME mykey rsa                 # Create ~/.ssh/mykey_rsa.private & mykey_rsa.public
  $FUNCNAME github ed25519 user@example.com  # With email comment
  $FUNCNAME work rsa user@company.com # Create ~/.ssh/work_rsa.private & work_rsa.public

${CHIEF_COLOR_BLUE}Next Steps:${CHIEF_NO_COLOR}
- Add public key to authorized_keys: ssh-copy-id user@host
- Add to SSH agent: ssh-add ~/.ssh/keyname
- Configure in ~/.ssh/config for specific hosts
"

  if [[ $1 == "-?" ]] || [[ $1 == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return
  fi

  # Parse arguments
  local key_name="${1}"
  local key_type="${2:-ed25519}"
  local user_email="${3}"
  
  # The name becomes a file name in ~/.ssh: no slashes, spaces or shell characters.
  if [[ -n "$key_name" && ! "$key_name" =~ ^[A-Za-z0-9._-]+$ ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Key name may only use letters, digits, '.', '_' and '-': $key_name" >&2
    return 1
  fi

  # Validate key type
  if [[ "$key_type" != "ed25519" && "$key_type" != "rsa" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unsupported key type: $key_type"
    echo -e "${CHIEF_COLOR_YELLOW}Supported types:${CHIEF_NO_COLOR} ed25519, rsa"
    return 1
  fi
  
  # Set default key name based on type
  local is_standard_name=false
  if [[ -z "$key_name" ]]; then
    key_name="id_${key_type}"
    is_standard_name=true
  elif [[ "$key_name" == "id_${key_type}" ]]; then
    is_standard_name=true
  fi
  
  # Ensure ~/.ssh directory exists with proper permissions
  if [[ ! -d "$HOME/.ssh" ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Creating ~/.ssh directory...${CHIEF_NO_COLOR}"
    mkdir -p "$HOME/.ssh"
    chmod 700 "$HOME/.ssh"
    echo -e "${CHIEF_COLOR_GREEN}✓ Created ~/.ssh with permissions 700${CHIEF_NO_COLOR}"
  fi
  
  # Determine the actual key file names
  local private_key_name
  local public_key_name
  
  if [[ "$is_standard_name" == true ]]; then
    # Standard SSH naming: id_type and id_type.pub
    private_key_name="$key_name"
    public_key_name="$key_name.pub"
  else
    # Custom naming: name_type.private and name_type.public
    private_key_name="${key_name}_${key_type}.private"
    public_key_name="${key_name}_${key_type}.public"
  fi
  
  # Full paths for the keys
  local private_key_path="$HOME/.ssh/$private_key_name"
  local public_key_path="$HOME/.ssh/$public_key_name"
  
  # Check if key already exists
  if [[ -f "$private_key_path" || -f "$public_key_path" ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} Key files already exist in ~/.ssh/"
    echo -e "${CHIEF_COLOR_BLUE}Existing files:${CHIEF_NO_COLOR}"
    [[ -f "$private_key_path" ]] && echo "  - $private_key_name"
    [[ -f "$public_key_path" ]] && echo "  - $public_key_name"
    if ! chief.etc_ask-yes-or-no "Do you want to overwrite them?"; then
      return 1
    fi
  fi
  
  # ssh-keygen arguments as an array: a comment like "Pat O'Neil" or "$(...)" is passed as is,
  # never parsed by the shell.
  local keygen_args=(-t "$key_type")
  if [[ "$key_type" == "rsa" ]]; then
    keygen_args+=(-b 4096)
    echo -e "${CHIEF_COLOR_BLUE}Generating RSA 4096-bit key pair...${CHIEF_NO_COLOR}"
  else
    echo -e "${CHIEF_COLOR_BLUE}Generating Ed25519 key pair...${CHIEF_NO_COLOR}"
  fi
  [[ -n "$user_email" ]] && keygen_args+=(-C "$user_email")

  # Generate in a private temp folder inside ~/.ssh (same disk, so the files are moved, not
  # copied). It is removed on failure and on Ctrl+C, HUP or TERM.
  local temp_dir
  temp_dir="$(mktemp -d "$HOME/.ssh/.chief-keygen.XXXXXX")" || {
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Cannot create a temporary folder in ~/.ssh" >&2
    return 1
  }
  local temp_key_path="$temp_dir/key"
  keygen_args+=(-f "$temp_key_path")
  __chief_ssh_tmp_guard "$temp_dir"

  echo -e "${CHIEF_COLOR_BLUE}Location:${CHIEF_NO_COLOR} ~/.ssh/"
  if [[ "$is_standard_name" == true ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Files:${CHIEF_NO_COLOR} $private_key_name, $public_key_name"
  else
    echo -e "${CHIEF_COLOR_BLUE}Files:${CHIEF_NO_COLOR} $private_key_name, $public_key_name"
  fi
  
  # Generate the key pair
  if ssh-keygen "${keygen_args[@]}" && [[ -f "$temp_key_path" && -f "$temp_key_path.pub" ]] \
    && mv -f "$temp_key_path" "$private_key_path" && mv -f "$temp_key_path.pub" "$public_key_path"; then
    __chief_ssh_tmp_release
    
    # Set proper permissions
    chmod 600 "$private_key_path"  # Private key: owner read/write only
    chmod 644 "$public_key_path"   # Public key: owner read/write, others read
    
    echo -e "${CHIEF_COLOR_GREEN}✓ SSH key pair created successfully!${CHIEF_NO_COLOR}"
    echo -e "${CHIEF_COLOR_BLUE}Private key:${CHIEF_NO_COLOR} $private_key_path (permissions: 600)"
    echo -e "${CHIEF_COLOR_BLUE}Public key:${CHIEF_NO_COLOR} $public_key_path (permissions: 644)"
    echo
    echo -e "${CHIEF_COLOR_YELLOW}Public key content:${CHIEF_NO_COLOR}"
    cat "$public_key_path"
    echo
    echo -e "${CHIEF_COLOR_BLUE}Next steps:${CHIEF_NO_COLOR}"
    if [[ "$is_standard_name" == true ]]; then
      echo "• Add to remote server: ssh-copy-id -i $private_key_path user@hostname"
      echo "• Add to SSH agent: ssh-add $private_key_path"
      echo "• Copy public key: pbcopy < $public_key_path  # macOS"
      echo "• Copy public key: xclip -sel clip < $public_key_path  # Linux"
    else
      echo "• Add to remote server: ssh-copy-id -i $private_key_path user@hostname"
      echo "• Add to SSH agent: ssh-add $private_key_path"
      echo "• Copy public key: pbcopy < $public_key_path  # macOS"
      echo "• Copy public key: xclip -sel clip < $public_key_path  # Linux"
      echo "• Add to SSH config: IdentityFile $private_key_path"
    fi
  else
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Failed to generate SSH key pair"
    __chief_ssh_tmp_release  # removes the partial files
    return 1
  fi
}
