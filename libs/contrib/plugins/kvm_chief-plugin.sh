#!/usr/bin/env bash
# Copyright (C) 2026 Randy E. Oyarzabal <github@randyoyarzabal.com>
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

# Chief Plugin File: kvm_chief-plugin.sh
# Author: Randy E. Oyarzabal
#
# CONTRIB plugin: shipped with Chief and scanned on every load, but OFF by default.
# Turn it on with:  chief.plugin enable contrib.kvm    (off again: chief.plugin disable contrib.kvm)
#
# Switches a desk to one computer: the monitors through the ddc plugin, then the
# Logitech Easy-Switch mouse and keyboard. You name each computer and choose its
# channel. The map stays on this machine (~/.config/kvm/channels.conf). Save the
# same map on every computer, because the channel is a slot on the device.
# After setup, kvm.<name> and kvm.switch <name> both run that computer.

KVM_BIN_DIR="${HOME}/.local/bin"
KVM_SRC_DIR="${HOME}/.local/src/mxswitch"
KVM_CONFIG="${HOME}/.config/kvm/channels.conf"
KVM_REPO="https://github.com/marcocosta97/mxswitch.git"
KVM_RESERVED="help setup status switch"

__kvm_c() { printf '%s' "${!1:-}"; }
__kvm_ok() { printf '%b\n' "$(__kvm_c CHIEF_COLOR_GREEN)${CHIEF_SYMBOL_CHECK:-✓}$(__kvm_c CHIEF_NO_COLOR) $*"; }
__kvm_err() { printf '%b\n' "$(__kvm_c CHIEF_COLOR_RED)Error:$(__kvm_c CHIEF_NO_COLOR) $*" >&2; }

__kvm_caveat() {
  printf '%s\n' "Run this on the computer that has the mouse and keyboard now. That computer tells the devices to leave. The computer you are switching to cannot call them over. The target has to be awake. A Logi Bolt receiver stays available while that computer is on. A Bluetooth computer needs to be on, with Bluetooth on. If the target is asleep, the device stays on that channel until you press its Easy-Switch button. A keyboard is often asleep, so press one key if it does not leave with the mouse. Windows has no extra permission for this. Quit Logi Options+ or the Logi Bolt app if a keypress is not enough, because that app can hold the keyboard. Each device is paired on its own, so the mouse and the keyboard need the same channel numbers. This moves every Easy-Switch device connected here. macOS must allow Input Monitoring for mxswitch and for this terminal. See kvm.help."
}

# WSL is a Linux shell on Windows. uname reports Linux.
__kvm_is_wsl() {
  [[ -n ${WSL_DISTRO_NAME:-} || -n ${WSL_INTEROP:-} ]] && return 0
  [[ -r /proc/version ]] && grep -qi microsoft /proc/version
}

# mac, windows, wsl, linux, or other.
__kvm_platform() {
  case "$(uname -s)" in
    Darwin) printf '%s\n' mac ;;
    Linux)
      if __kvm_is_wsl; then
        printf '%s\n' wsl
      else
        printf '%s\n' linux
      fi
      ;;
    MINGW*|MSYS*|CYGWIN*) printf '%s\n' windows ;;
    *) printf '%s\n' other ;;
  esac
}

__kvm_name_ok() {
  local name="$1"
  [[ $name =~ ^[a-z][a-z0-9]*$ ]] || return 1
  [[ " ${KVM_RESERVED} " == *" ${name} "* ]] && return 1
  return 0
}

__kvm_reset() {
  declare -gA KVM_CHANNEL=()
  declare -gA KVM_ACTIONS=()
  KVM_ORDER=()
}

# 0 when the file has at least one computer. A two-column line is an older file
# that still needs monitor changes (actions stored as ?). "-" means devices only.
__kvm_load() {
  __kvm_reset
  [[ -f $KVM_CONFIG ]] || return 1
  local name channel actions
  while IFS=$'\t' read -r name channel actions || [[ -n ${name:-} ]]; do
    [[ -z ${name:-} || $name == \#* ]] && continue
    __kvm_name_ok "$name" || continue
    [[ $channel == 1 || $channel == 2 || $channel == 3 ]] || continue
    if [[ -z ${actions+x} ]]; then
      actions="?"
    elif [[ -z $actions ]]; then
      actions="?"
    fi
    KVM_CHANNEL[$name]="$channel"
    KVM_ACTIONS[$name]="$actions"
    KVM_ORDER+=("$name")
  done < "$KVM_CONFIG"
  [[ ${#KVM_ORDER[@]} -gt 0 ]]
}

__kvm_write() {
  local tmp name
  mkdir -p "$(dirname "$KVM_CONFIG")"
  tmp="$(mktemp "${KVM_CONFIG}.XXXXXX")" || return 1
  {
    printf '%s\n' "# Written by kvm.setup on this machine. Re-run kvm.setup to change it."
    printf '%s\n' "# name, channel, monitor changes. You choose these. Use the same map on every computer."
    for name in "${KVM_ORDER[@]}"; do
      printf '%s\n' "${name}"$'\t'"${KVM_CHANNEL[$name]}"$'\t'"${KVM_ACTIONS[$name]}"
    done
  } >| "$tmp" || {
    rm -f "$tmp"
    return 1
  }
  mv -f "$tmp" "$KVM_CONFIG"
  __kvm_load
}

__kvm_actions_text() {
  local spec="$1"
  case "$spec" in
    "?") printf '%s\n' "not set yet" ;;
    "-") printf '%s\n' "mouse and keyboard only" ;;
    *) printf '%s\n' "$spec" ;;
  esac
}

# Accept "1=usbc 2=hdmi", commas, or "-". Prints the stored form.
__kvm_normalize_actions() {
  local raw="$1" pair mon input out=""
  raw="${raw//,/ }"
  [[ $raw == "-" ]] && { printf '%s\n' "-"; return 0; }
  [[ -n $raw ]] || return 1
  for pair in $raw; do
    [[ $pair =~ ^([1-9][0-9]*)=([A-Za-z0-9-]+)$ ]] || return 1
    mon="${BASH_REMATCH[1]}"
    input="$(printf '%s' "${BASH_REMATCH[2]}" | tr '[:upper:]' '[:lower:]')"
    case "$input" in
      usbc|usb-c|usb|type-c) input="usbc" ;;
      hdmi|hdmi1) input="hdmi" ;;
      hdmi2) input="hdmi2" ;;
      dp|displayport|dp1) input="dp" ;;
      *) [[ $input =~ ^[0-9]+$ ]] || return 1 ;;
    esac
    out+="${out:+ }${mon}=${input}"
  done
  printf '%s\n' "$out"
}

__kvm_ask() {
  local prompt="$1" default="${2:-}" answer
  [[ -n $default ]] && prompt+=" [${default}]"
  printf '%s' "${prompt}: " >/dev/tty
  if ! IFS= read -r answer </dev/tty; then
    printf '\n' >/dev/tty
    return 1
  fi
  if [[ -z $answer && -n $default ]]; then
    printf '%s\n' "$default"
    return 0
  fi
  printf '%s\n' "$answer"
}

__kvm_define_hosts() {
  local name old
  for old in ${KVM_DEFINED:-}; do
    unset -f "kvm.${old}" 2>/dev/null || true
  done
  KVM_DEFINED=""
  __kvm_load || return 0
  for name in "${KVM_ORDER[@]}"; do
    eval "function kvm.${name}() { __kvm_command $(printf '%q' "$name") \"\$@\"; }"
    KVM_DEFINED+=" ${name}"
  done
}

__kvm_number() {
  local -a previous=()
  local -A used=()
  local -A prev_channel=()
  local -A prev_actions=()
  local name channel actions token rest row def_ch def_act
  __kvm_load || true
  previous=("${KVM_ORDER[@]}")
  for name in "${previous[@]}"; do
    prev_channel[$name]="${KVM_CHANNEL[$name]}"
    prev_actions[$name]="${KVM_ACTIONS[$name]}"
  done
  if [[ $# -gt 0 ]]; then
    __kvm_reset
    for token in "$@"; do
      if [[ ! $token =~ ^([a-z][a-z0-9]*)=([123]):(.*)$ ]]; then
        __kvm_err "Bad assignment '${token}'. Use name=channel:changes, for example laptop=1:1=usbc,2=usbc. A channel is 1, 2, or 3. Use name=channel:- to move only the mouse and keyboard."
        return 1
      fi
      name="${BASH_REMATCH[1]}"
      channel="${BASH_REMATCH[2]}"
      rest="${BASH_REMATCH[3]}"
      if ! __kvm_name_ok "$name"; then
        __kvm_err "Name '${name}' must start with a letter and use only letters and digits, and it cannot be help, setup, status, or switch."
        return 1
      fi
      if [[ -n ${KVM_CHANNEL[$name]:-} ]]; then
        __kvm_err "${name} is assigned more than once."
        return 1
      fi
      if [[ -n ${used[$channel]:-} ]]; then
        __kvm_err "Channel ${channel} is used more than once."
        return 1
      fi
      if ! actions="$(__kvm_normalize_actions "$rest")"; then
        __kvm_err "Monitor changes for ${name} should look like 1=usbc,2=hdmi, or - for the mouse and keyboard only."
        return 1
      fi
      KVM_CHANNEL[$name]="$channel"
      KVM_ACTIONS[$name]="$actions"
      KVM_ORDER+=("$name")
      used[$channel]="$name"
    done
    __kvm_write || return 1
    __kvm_define_hosts
    return 0
  fi
  if [[ ! -r /dev/tty ]]; then
    __kvm_err "No computers given, and this is not a terminal. Pass them: kvm.setup laptop=1:1=usbc,2=usbc desktop=2:1=hdmi"
    return 1
  fi
  __kvm_reset
  printf '%s\n' "Name each computer. The name becomes kvm.<name>. Use letters and digits, and start with a letter. The channel is a number from 1 to 3. Enter keeps a value this machine already has. Type - as the name to drop a saved computer. An empty name finishes the list. Save the same map on every computer." >/dev/tty
  for row in "${previous[@]}"; do
    if ! name="$(__kvm_ask "Name" "$row")"; then
      __kvm_err "Stopped before the list was saved."
      return 1
    fi
    [[ $name == "-" ]] && continue
    if ! __kvm_name_ok "$name"; then
      __kvm_err "Name '${name}' must start with a letter and use only letters and digits, and it cannot be help, setup, status, or switch."
      return 1
    fi
    if [[ -n ${KVM_CHANNEL[$name]:-} ]]; then
      __kvm_err "${name} is already in this list."
      return 1
    fi
    def_ch="${prev_channel[$row]}"
    def_act="${prev_actions[$row]}"
    [[ $def_act == "?" ]] && def_act=""
    while true; do
      if ! channel="$(__kvm_ask "Channel for ${name}, a number from 1 to 3" "$def_ch")"; then
        __kvm_err "Stopped before the list was saved."
        return 1
      fi
      if [[ $channel == 1 || $channel == 2 || $channel == 3 ]]; then
        if [[ -n ${used[$channel]:-} ]]; then
          printf '%s\n' "${channel} is already ${used[$channel]}. Pick another channel." >/dev/tty
          def_ch=""
          continue
        fi
        break
      fi
      printf '%s\n' "Enter a number from 1 to 3." >/dev/tty
    done
    while true; do
      if ! actions="$(__kvm_ask "Monitor changes for ${name}. Type monitor=input separated by spaces, for example 1=usbc 2=hdmi. Use - for the mouse and keyboard only" "$def_act")"; then
        __kvm_err "Stopped before the list was saved."
        return 1
      fi
      if actions="$(__kvm_normalize_actions "$actions")"; then
        break
      fi
      printf '%s\n' "Use monitor=input separated by spaces, or - for the mouse and keyboard only." >/dev/tty
      def_act=""
    done
    KVM_CHANNEL[$name]="$channel"
    KVM_ACTIONS[$name]="$actions"
    KVM_ORDER+=("$name")
    used[$channel]="$name"
  done
  while true; do
    if ! name="$(__kvm_ask "Name, or Enter to finish" "")"; then
      __kvm_err "Stopped before the list was saved."
      return 1
    fi
    [[ -z $name ]] && break
    if ! __kvm_name_ok "$name"; then
      printf '%s\n' "Use letters and digits, starting with a letter. help, setup, status, and switch are reserved." >/dev/tty
      continue
    fi
    if [[ -n ${KVM_CHANNEL[$name]:-} ]]; then
      printf '%s\n' "${name} is already in this list." >/dev/tty
      continue
    fi
    while true; do
      if ! channel="$(__kvm_ask "Channel for ${name}, a number from 1 to 3" "")"; then
        __kvm_err "Stopped before the list was saved."
        return 1
      fi
      if [[ $channel == 1 || $channel == 2 || $channel == 3 ]]; then
        if [[ -n ${used[$channel]:-} ]]; then
          printf '%s\n' "${channel} is already ${used[$channel]}. Pick another channel." >/dev/tty
          continue
        fi
        break
      fi
      printf '%s\n' "Enter a number from 1 to 3." >/dev/tty
    done
    while true; do
      if ! actions="$(__kvm_ask "Monitor changes for ${name}. Type monitor=input separated by spaces, for example 1=usbc 2=hdmi. Use - for the mouse and keyboard only" "")"; then
        __kvm_err "Stopped before the list was saved."
        return 1
      fi
      if actions="$(__kvm_normalize_actions "$actions")"; then
        break
      fi
      printf '%s\n' "Use monitor=input separated by spaces, or - for the mouse and keyboard only." >/dev/tty
    done
    KVM_CHANNEL[$name]="$channel"
    KVM_ACTIONS[$name]="$actions"
    KVM_ORDER+=("$name")
    used[$channel]="$name"
  done
  if [[ ${#KVM_ORDER[@]} -eq 0 ]]; then
    __kvm_err "No computers saved. Run kvm.setup again."
    return 1
  fi
  __kvm_write || return 1
  __kvm_define_hosts
}

__kvm_ps1() {
  local profile win
  if [[ -n ${KVM_PS1:-} ]]; then
    printf '%s\n' "$KVM_PS1"
    return 0
  fi
  case "$(__kvm_platform)" in
    windows)
      if [[ -n ${LOCALAPPDATA:-} ]]; then
        printf '%s\n' "${LOCALAPPDATA}/kvm/mxswitch.ps1"
        return 0
      fi
      if [[ -n ${USERPROFILE:-} ]]; then
        printf '%s\n' "${USERPROFILE}/AppData/Local/kvm/mxswitch.ps1"
        return 0
      fi
      return 1
      ;;
    wsl)
      if [[ -n ${USERPROFILE:-} ]]; then
        profile="$(wslpath -u "$USERPROFILE" 2>/dev/null)" || profile=""
      fi
      if [[ -z ${profile:-} ]] && command -v cmd.exe >/dev/null 2>&1 && command -v wslpath >/dev/null 2>&1; then
        win="$(cmd.exe /c 'echo %USERPROFILE%' 2>/dev/null | tr -d '\r')"
        [[ -n $win ]] && profile="$(wslpath -u "$win" 2>/dev/null)" || profile=""
      fi
      [[ -n ${profile:-} && $profile == /mnt/* ]] || return 1
      printf '%s\n' "$profile/AppData/Local/kvm/mxswitch.ps1"
      ;;
    *) return 1 ;;
  esac
}

__kvm_install() {
  local platform dest
  platform="$(__kvm_platform)"
  case "$platform" in
    mac|linux|wsl|windows) ;;
    *)
      __kvm_err "kvm.setup does not know this host. (see kvm.help)"
      return 1
      ;;
  esac
  if ! command -v git >/dev/null 2>&1; then
    __kvm_err "git is not installed."
    return 1
  fi
  if [[ $platform == mac ]] && ! command -v clang >/dev/null 2>&1; then
    __kvm_err "clang is missing. Run: xcode-select --install"
    return 1
  fi
  mkdir -p "$KVM_BIN_DIR" "$(dirname "$KVM_SRC_DIR")"
  if [[ ! -d $KVM_SRC_DIR/.git ]]; then
    git clone --depth 1 "$KVM_REPO" "$KVM_SRC_DIR" || return 1
  fi
  case "$platform" in
    mac)
      make -C "$KVM_SRC_DIR" || return 1
      cp -f "$KVM_SRC_DIR/mxswitch" "$KVM_BIN_DIR/mxswitch" || return 1
      chmod +x "$KVM_BIN_DIR/mxswitch"
      "$KVM_BIN_DIR/mxswitch" --setup >/dev/null 2>&1 || true
      ;;
    linux)
      cp -f "$KVM_SRC_DIR/linux/mxswitch.sh" "$KVM_BIN_DIR/mxswitch" || return 1
      chmod +x "$KVM_BIN_DIR/mxswitch"
      ;;
    wsl|windows)
      dest="$(__kvm_ps1)" || {
        __kvm_err "Could not find the Windows user profile to store mxswitch.ps1."
        return 1
      }
      mkdir -p "$(dirname "$dest")" || return 1
      cp -f "$KVM_SRC_DIR/windows/mxswitch.ps1" "$dest" || return 1
      ;;
  esac
}

__kvm_tool_ready() {
  local ps1
  case "$(__kvm_platform)" in
    mac|linux) [[ -x $KVM_BIN_DIR/mxswitch ]] ;;
    wsl|windows)
      ps1="$(__kvm_ps1)" || return 1
      [[ -f $ps1 ]] || return 1
      command -v powershell.exe >/dev/null 2>&1 || command -v powershell >/dev/null 2>&1
      ;;
    *) return 1 ;;
  esac
}

__kvm_switch_mx() {
  local channel="$1" ps1 out rc bin
  case "$(__kvm_platform)" in
    mac|linux)
      bin="$KVM_BIN_DIR/mxswitch"
      [[ -x $bin ]] || {
        __kvm_err "mxswitch is not installed. Run kvm.setup"
        return 1
      }
      out="$("$bin" --all "$channel" 2>&1)"
      rc=$?
      ;;
    wsl|windows)
      ps1="$(__kvm_ps1)" || {
        __kvm_err "mxswitch.ps1 is not installed. Run kvm.setup"
        return 1
      }
      [[ -f $ps1 ]] || {
        __kvm_err "mxswitch.ps1 is not installed. Run kvm.setup"
        return 1
      }
      if command -v powershell.exe >/dev/null 2>&1; then
        bin="powershell.exe"
      elif command -v powershell >/dev/null 2>&1; then
        bin="powershell"
      else
        __kvm_err "PowerShell is not available. (see kvm.help)"
        return 1
      fi
      if [[ $(__kvm_platform) == wsl ]]; then
        ps1="$(wslpath -w "$ps1")" || return 1
      fi
      out="$("$bin" -NoProfile -ExecutionPolicy Bypass -File "$ps1" -All -Channel "$channel" 2>&1)"
      rc=$?
      ;;
    *)
      __kvm_err "This host cannot switch an Easy-Switch device. (see kvm.help)"
      return 1
      ;;
  esac
  [[ -n $out ]] && printf '%s\n' "$out"
  [[ $rc -eq 0 ]]
}

__kvm_need_ddc() {
  declare -F ddc.input >/dev/null 2>&1 && return 0
  __kvm_err "ddc.input is not loaded. Turn it on with chief.plugin enable contrib.ddc, then run ddc.setup."
  return 1
}

# 0 when this machine numbered that monitor, or when ddc's list cannot be read.
# 1 when the monitor is absent from this machine's numbers.
__kvm_monitor_here() {
  local mon="$1"
  declare -F __ddc_load_config >/dev/null 2>&1 || return 0
  declare -F __ddc_find >/dev/null 2>&1 || return 0
  __ddc_load_config || return 0
  __ddc_find "$mon"
}

# Switch the saved monitors, then move every Easy-Switch device to this computer's channel.
# A monitor this computer has not numbered is left alone. The devices still move.
__kvm_go() {
  local name="$1" rc=0 spec pair mon input
  spec="${KVM_ACTIONS[$name]:-}"
  if [[ -z $spec || $spec == "?" ]]; then
    __kvm_err "No monitor changes saved for ${name}. Run kvm.setup"
    return 1
  fi
  if [[ $spec != "-" ]]; then
    __kvm_need_ddc || return 1
    for pair in $spec; do
      mon="${pair%%=*}"
      input="${pair#*=}"
      if ! __kvm_monitor_here "$mon"; then
        printf '%s\n' "Monitor ${mon} is not numbered on this machine. Left it alone."
        continue
      fi
      ddc.input "$mon" "$input" || rc=1
    done
  fi
  if [[ -z ${KVM_CHANNEL[$name]:-} ]]; then
    __kvm_err "No channel saved for ${name}. Run kvm.setup"
    return 1
  fi
  __kvm_switch_mx "${KVM_CHANNEL[$name]}" || rc=1
  return "$rc"
}

__kvm_command_help() {
  local name="$1" spec channel
  channel="${KVM_CHANNEL[$name]:-}"
  spec="$(__kvm_actions_text "${KVM_ACTIONS[$name]:-?}")"
  echo -e "${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} kvm.${name}

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Switch the desk to ${name}. Channel ${channel:-not set}. Monitor changes: ${spec}. A monitor this computer has not numbered is left alone, and the Easy-Switch devices still move. $(__kvm_caveat)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  kvm.${name}
  kvm.switch ${name}
"
}

__kvm_command() {
  local name="$1"
  shift
  if [[ ${1:-} == "-?" || ${1:-} == "--help" ]]; then
    __kvm_load || true
    __kvm_command_help "$name"
    return 0
  fi
  if [[ $# -ne 0 ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown argument: $1" >&2
    __kvm_command_help "$name"
    return 1
  fi
  __kvm_load || {
    __kvm_err "No computers saved on this machine. Run kvm.setup"
    return 1
  }
  if [[ -z ${KVM_CHANNEL[$name]:-} ]]; then
    __kvm_err "No computer named ${name}. Run kvm.setup"
    return 1
  fi
  __kvm_go "$name"
}

function kvm.help() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [command]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
List the kvm commands, or show one command's usage. kvm.help setup prints the same text as kvm.setup -?. Turn it on with chief.plugin enable contrib.kvm, then run kvm.setup. Setup installs mxswitch (https://github.com/marcocosta97/mxswitch, by marcocosta97, MIT) and then you name each computer, give it an Easy-Switch channel from 1 to 3, and say which monitors change. You choose the names and the channels. Save the same map on every computer, because the channel is a slot on the device. The command for a computer is kvm.<name>, and kvm.switch <name> does the same thing. Tested on an Apple Silicon Mac and on WSL. WSL is a Linux shell on Windows. Native Linux copies the mxswitch script and has not been tested. The file still loads on those hosts.

${CHIEF_COLOR_YELLOW}Caveats:${CHIEF_NO_COLOR}
$(__kvm_caveat)

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  command         setup, status, switch, or a computer you named. Omit it to list every command.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_GREEN}Requires:${CHIEF_NO_COLOR}
  mxswitch        macOS, Windows, and WSL. https://github.com/marcocosta97/mxswitch by marcocosta97. kvm.setup installs it.
  ddc.input       The ddc contrib plugin, when a computer changes monitors. chief.plugin enable contrib.ddc
  clang           macOS, to build mxswitch. xcode-select --install
  PowerShell      Windows and WSL. Setup stores mxswitch.ps1 in the Windows user profile, which WSL runs.
  Input Monitoring  macOS. System Settings, Privacy & Security. Allow mxswitch and this terminal.

${CHIEF_COLOR_GREEN}Commands:${CHIEF_NO_COLOR}
  kvm.setup       Install mxswitch, then you name each computer and its channel
  kvm.status      Show the channel and monitor changes saved for each computer
  kvm.switch      Switch to one computer you named

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  kvm.help
  kvm.setup
  kvm.setup laptop=1:1=usbc,2=usbc desktop=2:1=hdmi
  kvm.switch laptop
"
  local arg="${1:-}" listed
  if [[ -z $arg || $arg == "-?" || $arg == "--help" ]]; then
    echo -e "${USAGE}"
    if __kvm_load; then
      echo -e "${CHIEF_COLOR_GREEN}Computers:${CHIEF_NO_COLOR}"
      for listed in "${KVM_ORDER[@]}"; do
        printf '  kvm.%-12s channel %s, %s\n' "${listed}" "${KVM_CHANNEL[$listed]}" "$(__kvm_actions_text "${KVM_ACTIONS[$listed]}")"
      done
    fi
    return 0
  fi
  case "$arg" in
    setup) kvm.setup -? ;;
    status) kvm.status -? ;;
    switch) kvm.switch -? ;;
    *)
      if __kvm_load && [[ -n ${KVM_CHANNEL[$arg]:-} ]]; then
        __kvm_command_help "$arg"
        return 0
      fi
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} No help for '${arg}'. Try: kvm.help" >&2
      return 1
      ;;
  esac
}

function kvm.setup() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [name=channel:changes]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Install mxswitch (https://github.com/marcocosta97/mxswitch, by marcocosta97, MIT), then ask you to name each computer. The channel is 1, 2, or 3. You type each one. Enter keeps a value already saved for that computer. Monitor changes look like 1=usbc 2=hdmi. A monitor this computer has not numbered is left alone later, when you switch. Use - when that computer should move only the mouse and keyboard. With no terminal, pass name=channel:changes for every computer. The map is saved on this machine. Save the same map on the other computers. Safe to run again. On a Mac, setup opens Input Monitoring if this binary is not allowed yet. Native Linux copies the script and has not been tested. See kvm.help.

${CHIEF_COLOR_YELLOW}Caveats:${CHIEF_NO_COLOR}
$(__kvm_caveat)

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  name=channel:changes    A name, then =, then 1, 2, or 3, then :, then monitor=input pairs separated by commas, or -.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  kvm.setup
  kvm.setup laptop=1:1=usbc,2=usbc desktop=2:1=hdmi
"
  if [[ ${1:-} == "-?" || ${1:-} == "--help" ]]; then
    echo -e "${USAGE}"
    return 0
  fi
  local arg phrase name
  local -a assigns=()
  for arg in "$@"; do
    case "$arg" in
      '-?'|--help)
        echo -e "${USAGE}"
        return 0
        ;;
      *=*) assigns+=("$arg") ;;
      *)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $arg" >&2
        echo -e "${USAGE}"
        return 1
        ;;
    esac
  done
  if __kvm_tool_ready; then
    __kvm_ok "mxswitch already installed"
  else
    if __kvm_install; then
      __kvm_ok "installed mxswitch"
    else
      __kvm_err "mxswitch was not installed. (see kvm.help)"
      return 1
    fi
  fi
  __kvm_number "${assigns[@]}" || return 1
  phrase=""
  for name in "${KVM_ORDER[@]}"; do
    phrase+="${phrase:+, }${name} ${KVM_CHANNEL[$name]}"
  done
  __kvm_ok "$phrase"
}

function kvm.status() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Show the Easy-Switch channel and the monitor changes saved for each computer you named. This does not switch anything. Run kvm.setup to change them.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  kvm.status
"
  if [[ ${1:-} == "-?" || ${1:-} == "--help" ]]; then
    echo -e "${USAGE}"
    return 0
  fi
  if [[ $# -ne 0 ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown argument: $1" >&2
    echo -e "${USAGE}"
    return 1
  fi
  if ! __kvm_load; then
    __kvm_err "No computers saved on this machine. Run kvm.setup"
    return 1
  fi
  local name
  for name in "${KVM_ORDER[@]}"; do
    printf '%s  channel %s  %s\n' "$name" "${KVM_CHANNEL[$name]}" "$(__kvm_actions_text "${KVM_ACTIONS[$name]}")"
  done
}

function kvm.switch() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <name>

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Switch the desk to a computer you named in kvm.setup. The monitors change first. A monitor this computer has not numbered is left alone. Then every Easy-Switch device on this computer moves to that computer's channel. kvm.<name> does the same thing. $(__kvm_caveat)

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  name            A computer from kvm.setup.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  kvm.switch laptop
"
  if [[ ${1:-} == "-?" || ${1:-} == "--help" ]]; then
    echo -e "${USAGE}"
    return 0
  fi
  if [[ $# -ne 1 ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Give one computer name." >&2
    echo -e "${USAGE}"
    return 1
  fi
  __kvm_command "$1"
}

# Bash 4+ can build kvm.<name> from this machine's file. Older bash still has kvm.switch.
if (( BASH_VERSINFO[0] >= 4 )); then
  __kvm_define_hosts
fi
