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
# Switches a desk to computers you name. Setup asks which monitor inputs change,
# and whether a Logitech Easy-Switch mouse, keyboard, both, or neither should move.
# Nothing here assumes a particular computer or that a keyboard is present.
# The answers stay on this machine (~/.config/kvm/channels.conf). When devices
# move, save the same channel map on every computer. After setup, kvm.<name>
# and kvm.switch <name> both run that computer. Running kvm.setup again
# repeats those questions. Enter keeps a saved name. A new name renames
# that computer and keeps its channel and monitor inputs. - removes it.
# kvm.setup --reset deletes the saved computers after a warning and a yes.
# mxswitch stays installed.

KVM_BIN_DIR="${HOME}/.local/bin"
KVM_SRC_DIR="${HOME}/.local/src/mxswitch"
KVM_CONFIG="${HOME}/.config/kvm/channels.conf"
KVM_REPO="https://github.com/marcocosta97/mxswitch.git"
KVM_RESERVED="help setup status switch test"

__kvm_c() { printf '%s' "${!1:-}"; }
__kvm_ok() { printf '%b\n' "$(__kvm_c CHIEF_COLOR_GREEN)${CHIEF_SYMBOL_CHECK:-✓}$(__kvm_c CHIEF_NO_COLOR) $*"; }
__kvm_err() { printf '%b\n' "$(__kvm_c CHIEF_COLOR_RED)Error:$(__kvm_c CHIEF_NO_COLOR) $*" >&2; }

__kvm_caveat() {
  printf '%s\n' "  Only when setup was told to move a mouse or keyboard."
  printf '%s\n' "  Run the switch on the computer that has those devices now."
  printf '%s\n' "  The computer you switch to cannot call them over. It has to be awake."
  printf '%s\n' "  A receiver stays available while that computer is on. Bluetooth has to be on."
  printf '%s\n' "  If the target is asleep, press the Easy-Switch button on the device."
  printf '%s\n' "  A keyboard is often asleep. Press one key if it stays behind."
  printf '%s\n' "  Mouse and keyboard are paired separately. They need the same channel numbers."
  printf '%s\n' "  both; moves every Easy-Switch device connected here."
  printf '%s\n' "  mouse; moves the preferred device, usually the mouse."
  printf '%s\n' "  keyboard; moves the device whose name contains the word you gave."
  printf '%s\n' "  macOS; allow Input Monitoring for mxswitch and this terminal."
  printf '%s\n' "  Windows; no extra permission. Setup copies mxswitch.ps1 and refreshes it when you run kvm.setup again."
  printf '%s\n' "  Windows; a receiver's short and long reports are read together. You do not name the receiver."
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

__kvm_devices_ok() {
  case "$1" in
    mouse|keyboard|both|none) return 0 ;;
    *) return 1 ;;
  esac
}

# 0 when the file has at least one computer.
# @devices is mouse, keyboard, both, or none. A missing line means both.
# "-" as the channel means no Easy-Switch device. "-" as the changes means no monitors.
__kvm_load() {
  __kvm_reset
  KVM_DEVICES=""
  KVM_FILTER=""
  [[ -f $KVM_CONFIG ]] || return 1
  local name channel actions
  while IFS=$'\t' read -r name channel actions || [[ -n ${name:-} ]]; do
    [[ -z ${name:-} || $name == \#* ]] && continue
    if [[ $name == @devices ]]; then
      __kvm_devices_ok "$channel" && KVM_DEVICES="$channel"
      continue
    fi
    if [[ $name == @filter ]]; then
      KVM_FILTER="$channel"
      continue
    fi
    __kvm_name_ok "$name" || continue
    [[ $channel == 1 || $channel == 2 || $channel == 3 || $channel == "-" ]] || continue
    if [[ -z ${actions:-} ]]; then
      actions="?"
    fi
    KVM_CHANNEL[$name]="$channel"
    KVM_ACTIONS[$name]="$actions"
    KVM_ORDER+=("$name")
  done < "$KVM_CONFIG"
  [[ ${#KVM_ORDER[@]} -gt 0 ]] || return 1
  if [[ -z ${KVM_DEVICES:-} ]]; then
    KVM_DEVICES="both"
  fi
  return 0
}

__kvm_write() {
  local tmp name
  mkdir -p "$(dirname "$KVM_CONFIG")"
  tmp="$(mktemp "${KVM_CONFIG}.XXXXXX")" || return 1
  {
    printf '%s\n' "# Written by kvm.setup on this machine. Re-run kvm.setup to change it."
    printf '%s\n' "# @devices is mouse, keyboard, both, or none. Then name, channel, monitor changes."
    printf '%s\n' "@devices"$'\t'"${KVM_DEVICES}"
    if [[ -n ${KVM_FILTER:-} ]]; then
      printf '%s\n' "@filter"$'\t'"${KVM_FILTER}"
    fi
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
    "-") printf '%s\n' "monitors left alone" ;;
    *) printf '%s\n' "$spec" ;;
  esac
}

__kvm_devices_text() {
  case "${KVM_DEVICES:-}" in
    keyboard) printf '%s\n' "keyboard (${KVM_FILTER:-no name})" ;;
    mouse|both|none) printf '%s\n' "$KVM_DEVICES" ;;
    *) printf '%s\n' "not set" ;;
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

__kvm_saved_input() {
  local spec="$1" mon="$2" pair
  [[ $spec == "-" || $spec == "?" || -z $spec ]] && return 1
  for pair in $spec; do
    if [[ ${pair%%=*} == "$mon" ]]; then
      printf '%s\n' "${pair#*=}"
      return 0
    fi
  done
  return 1
}

__kvm_head() {
  printf '\n%b\n' "$(__kvm_c CHIEF_COLOR_YELLOW)$1$(__kvm_c CHIEF_NO_COLOR)" >/dev/tty
}

__kvm_hint() {
  printf '%s\n' "  $1" >/dev/tty
}

__kvm_choice() {
  local word="$1"
  shift
  printf '%b\n' "  $(__kvm_c CHIEF_COLOR_CYAN)${word}$(__kvm_c CHIEF_NO_COLOR); $*" >/dev/tty
}

__kvm_ask() {
  local prompt="$1" default="${2:-}" answer shown
  shown="  $(__kvm_c CHIEF_COLOR_BLUE)${prompt}$(__kvm_c CHIEF_NO_COLOR)"
  [[ -n $default ]] && shown+=" $(__kvm_c CHIEF_COLOR_CYAN)[${default}]$(__kvm_c CHIEF_NO_COLOR)"
  printf '%b' "${shown}: " >/dev/tty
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

__kvm_load_monitors() {
  local i
  KVM_MON_ID=()
  KVM_MON_NAME=()
  declare -F __ddc_load_config >/dev/null 2>&1 || return 1
  __ddc_load_config || return 1
  for i in "${!DDC_ID[@]}"; do
    KVM_MON_ID+=("${DDC_ID[$i]}")
    KVM_MON_NAME+=("${DDC_NAME[$i]}")
  done
  [[ ${#KVM_MON_ID[@]} -gt 0 ]]
}

__kvm_choose_devices() {
  local answer previous=""
  __kvm_load || true
  previous="${KVM_DEVICES:-}"
  KVM_FILTER="${KVM_FILTER:-}"
  if [[ ! -r /dev/tty ]]; then
    __kvm_err "No terminal. Pass --devices mouse, keyboard, both, or none."
    return 1
  fi
  __kvm_head "Mouse and keyboard"
  __kvm_hint "A Logitech MX mouse or keyboard can follow you to another computer."
  __kvm_hint "mouse, keyboard, both, or none."
  __kvm_choice none "leaves them where they are."
  while true; do
    if ! answer="$(__kvm_ask "Which ones move" "$previous")"; then
      __kvm_err "Stopped before the devices were chosen."
      return 1
    fi
    answer="$(printf '%s' "$answer" | tr '[:upper:]' '[:lower:]')"
    if __kvm_devices_ok "$answer"; then
      KVM_DEVICES="$answer"
      break
    fi
    __kvm_hint "Type mouse, keyboard, both, or none."
    previous=""
  done
  if [[ $KVM_DEVICES == keyboard ]]; then
    while true; do
      if ! answer="$(__kvm_ask "A word in the keyboard product name, such as Keys" "${KVM_FILTER:-}")"; then
        __kvm_err "Stopped before the keyboard was named."
        return 1
      fi
      if [[ -n $answer && $answer != *$'\t'* ]]; then
        KVM_FILTER="$answer"
        break
      fi
      __kvm_hint "Type a word that appears in the keyboard name."
    done
  else
    KVM_FILTER=""
  fi
  if [[ $KVM_DEVICES == none ]]; then
    __kvm_hint "No Easy-Switch tool will be installed."
  else
    case "$(__kvm_platform)" in
      wsl|windows)
        __kvm_hint "mxswitch will be copied into the Windows user profile."
        __kvm_hint "The receiver is found when you switch. You do not name it."
        ;;
      mac)
        __kvm_hint "mxswitch will be installed so that device can move. A Mac then opens Input Monitoring."
        ;;
      *)
        __kvm_hint "mxswitch will be installed so that device can move."
        ;;
    esac
  fi
}

# Delete the saved computers only after a warning and an explicit yes.
__kvm_confirm_reset() {
  local answer
  if [[ ! -f $KVM_CONFIG ]]; then
    printf '%s\n' "No computers are saved on this machine."
    return 0
  fi
  if ! { : >/dev/tty; } 2>/dev/null; then
    __kvm_err "No terminal, so the warning cannot be shown. Run kvm.setup --reset from a terminal."
    return 1
  fi
  printf '%b\n' "$(__kvm_c CHIEF_COLOR_YELLOW)Warning:$(__kvm_c CHIEF_NO_COLOR) This deletes the computers, channels, and monitor inputs saved on this machine." >/dev/tty
  __kvm_hint "kvm.<name> for those computers goes away. mxswitch stays installed."
  __kvm_choice Yes "deletes that saved setup."
  __kvm_choice No "leaves it."
  if ! answer="$(__kvm_ask_yes "Delete the saved setup" "no")"; then
    __kvm_err "Stopped before anything was deleted."
    return 1
  fi
  if [[ $answer != yes ]]; then
    __kvm_hint "Left the saved setup in place."
    return 0
  fi
  rm -f "$KVM_CONFIG"
  __kvm_define_hosts
  __kvm_ok "Saved computers deleted. Run kvm.setup to name them again."
}

__kvm_ask_yes() {
  local prompt="$1" default="${2:-}" answer
  while true; do
    if ! answer="$(__kvm_ask "$prompt" "$default")"; then
      return 1
    fi
    answer="$(printf '%s' "$answer" | tr '[:upper:]' '[:lower:]')"
    case "$answer" in
      y|yes) printf '%s\n' yes; return 0 ;;
      n|no) printf '%s\n' no; return 0 ;;
      *) printf '%s\n' "Type yes or no." >/dev/tty ;;
    esac
  done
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

__kvm_store_host() {
  local name="$1" channel="$2" actions="$3"
  if [[ ${KVM_DEVICES} == none ]]; then
    [[ $channel == "-" ]] || {
      __kvm_err "${name} has no Easy-Switch channel. Use ${name}=-:changes, or - when no monitor changes."
      return 1
    }
  else
    [[ $channel == 1 || $channel == 2 || $channel == 3 ]] || {
      __kvm_err "Channel for ${name} is a number from 1 to 3."
      return 1
    }
    if [[ -n ${used[$channel]:-} ]]; then
      __kvm_err "Channel ${channel} is used more than once."
      return 1
    fi
    used[$channel]="$name"
  fi
  if [[ ${KVM_DEVICES} == none && $actions == "-" ]]; then
    __kvm_err "${name} changes no monitors and moves no devices."
    return 1
  fi
  KVM_CHANNEL[$name]="$channel"
  KVM_ACTIONS[$name]="$actions"
  KVM_ORDER+=("$name")
}

__kvm_number() {
  local -a previous=()
  local -A used=()
  local -A prev_channel=()
  local -A prev_actions=()
  local name channel actions token rest row def_ch def_act monitors i mon input saved chosen
  local devices_now="${KVM_DEVICES:-}" filter_now="${KVM_FILTER:-}"
  __kvm_load || true
  previous=("${KVM_ORDER[@]}")
  for name in "${previous[@]}"; do
    prev_channel[$name]="${KVM_CHANNEL[$name]}"
    prev_actions[$name]="${KVM_ACTIONS[$name]}"
  done
  KVM_DEVICES="$devices_now"
  KVM_FILTER="$filter_now"
  if ! __kvm_devices_ok "${KVM_DEVICES:-}"; then
    __kvm_err "Say which devices to move: --devices mouse, keyboard, both, or none."
    return 1
  fi
  if [[ ${KVM_DEVICES} == keyboard && -z ${KVM_FILTER:-} ]]; then
    __kvm_err "A keyboard needs a word from its product name: --name Keys"
    return 1
  fi
  if [[ $# -gt 0 ]]; then
    __kvm_reset
    KVM_DEVICES="$devices_now"
    KVM_FILTER="$filter_now"
    for token in "$@"; do
      if [[ ! $token =~ ^([a-z][a-z0-9]*)=(-|[123]):(.*)$ ]]; then
        __kvm_err "Bad assignment '${token}'. Use name=channel:changes, for example laptop=1:1=usbc,2=hdmi. With --devices none, use laptop=-:1=usbc. Use - after the colon when monitors stay put."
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
      if ! actions="$(__kvm_normalize_actions "$rest")"; then
        __kvm_err "Monitor changes for ${name} should look like 1=usbc,2=hdmi, or - when the monitors stay put."
        return 1
      fi
      __kvm_store_host "$name" "$channel" "$actions" || return 1
    done
    [[ ${#KVM_ORDER[@]} -gt 0 ]] || {
      __kvm_err "No computers given."
      return 1
    }
    __kvm_write || return 1
    __kvm_define_hosts
    return 0
  fi
  if [[ ! -r /dev/tty ]]; then
    __kvm_err "No computers given, and this is not a terminal. Pass them: kvm.setup --devices both laptop=1:1=usbc,2=hdmi desktop=2:1=dp"
    return 1
  fi
  __kvm_head "Monitors"
  __kvm_choice Yes "asks, after each computer name, which input a monitor should switch to."
  __kvm_choice No "leaves every monitor on its current input."
  if ! monitors="$(__kvm_ask_yes "Change monitor inputs" "yes")"; then
    __kvm_err "Stopped before the monitors were chosen."
    return 1
  fi
  if [[ $monitors == yes ]]; then
    if ! __kvm_load_monitors; then
      __kvm_err "No monitors are numbered yet. Turn on ddc with chief.plugin enable contrib.ddc, run ddc.setup, then kvm.setup again."
      return 1
    fi
    __kvm_hint "The monitors ddc.setup numbered will be asked after you type a computer name."
  fi
  __kvm_reset
  KVM_DEVICES="$devices_now"
  KVM_FILTER="$filter_now"
  __kvm_head "Computers"
  if [[ ${#previous[@]} -gt 0 ]]; then
    __kvm_choice Enter "keeps the computer name in brackets."
    __kvm_hint "Type a different name to rename it."
    __kvm_choice - "removes it."
  else
    __kvm_hint "Type one computer on this desk, such as laptop. That becomes the command kvm.laptop."
    __kvm_hint "This is not a monitor input. Letters and digits, starting with a letter."
    __kvm_choice Enter "finishes the list when nothing is typed."
  fi
  for row in "${previous[@]}"; do
    while true; do
      if ! name="$(__kvm_ask "Computer name" "$row")"; then
        __kvm_err "Stopped before the list was saved."
        return 1
      fi
      if [[ $name == "-" ]]; then
        break
      fi
      if ! __kvm_name_ok "$name"; then
        __kvm_hint "That is not a computer name. Use letters and digits, starting with a letter. help, setup, status, and switch are reserved."
        continue
      fi
      if [[ -n ${KVM_CHANNEL[$name]:-} ]]; then
        __kvm_hint "${name} is already in this list."
        continue
      fi
      __kvm_add_interactive "$name" "${prev_channel[$row]:-}" "${prev_actions[$row]:-}" "$monitors" || return 1
      break
    done
  done
  while true; do
    if ! name="$(__kvm_ask "Computer name, such as laptop. Enter when the list is done" "")"; then
      __kvm_err "Stopped before the list was saved."
      return 1
    fi
    [[ -z $name ]] && break
    if ! __kvm_name_ok "$name"; then
      __kvm_hint "That is not a computer name. Use letters and digits, starting with a letter. help, setup, status, and switch are reserved."
      continue
    fi
    if [[ -n ${KVM_CHANNEL[$name]:-} ]]; then
      __kvm_hint "${name} is already in this list."
      continue
    fi
    __kvm_add_interactive "$name" "" "" "$monitors" || return 1
  done
  if [[ ${#KVM_ORDER[@]} -eq 0 ]]; then
    __kvm_err "No computers saved. Run kvm.setup again."
    return 1
  fi
  __kvm_write || return 1
  __kvm_define_hosts
}

__kvm_add_interactive() {
  local name="$1" def_ch="$2" def_act="$3" monitors="$4"
  local channel actions input saved i mon chosen=""
  if ! __kvm_name_ok "$name"; then
    __kvm_err "Name '${name}' must start with a letter and use only letters and digits, and it cannot be help, setup, status, or switch."
    return 1
  fi
  if [[ -n ${KVM_CHANNEL[$name]:-} ]]; then
    __kvm_err "${name} is already in this list."
    return 1
  fi
  if [[ ${KVM_DEVICES} == none ]]; then
    channel="-"
  else
    [[ $def_ch == "-" ]] && def_ch=""
    while true; do
      if ! channel="$(__kvm_ask "Easy-Switch channel for ${name}. A number from 1 to 3" "$def_ch")"; then
        __kvm_err "Stopped before the list was saved."
        return 1
      fi
      if [[ $channel == 1 || $channel == 2 || $channel == 3 ]]; then
        if [[ -n ${used[$channel]:-} ]]; then
          __kvm_hint "${channel} is already ${used[$channel]}. Pick another channel."
          def_ch=""
          continue
        fi
        break
      fi
      __kvm_hint "Enter a number from 1 to 3."
    done
  fi
  if [[ $monitors == yes ]]; then
    actions=""
    __kvm_hint "Inputs for ${name}. This is the port on the monitor, not another computer name."
    __kvm_hint "usbc, hdmi, hdmi2, or dp."
    __kvm_choice Enter "leaves that monitor alone."
    for i in "${!KVM_MON_ID[@]}"; do
      mon="${KVM_MON_ID[$i]}"
      saved=""
      saved="$(__kvm_saved_input "$def_act" "$mon" 2>/dev/null || true)"
      while true; do
        if ! input="$(__kvm_ask "Monitor ${mon} ${KVM_MON_NAME[$i]} input for ${name}" "$saved")"; then
          __kvm_err "Stopped before the list was saved."
          return 1
        fi
        if [[ -z $input || $input == "-" ]]; then
          break
        fi
        if chosen="$(__kvm_normalize_actions "1=${input}")"; then
          actions+="${actions:+ }${mon}=${chosen#1=}"
          break
        fi
        __kvm_hint "Use usbc, hdmi, hdmi2, dp, or a number."
        __kvm_choice Enter "leaves this monitor alone."
        saved=""
      done
    done
    [[ -n $actions ]] || actions="-"
  else
    actions="-"
  fi
  __kvm_store_host "$name" "$channel" "$actions"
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

# The Windows script shipped with Chief. A downloaded mxswitch tree is only
# the fallback, so onboarding does not depend on a patched clone.
__kvm_windows_script() {
  if [[ -n ${CHIEF_PATH:-} && -f ${CHIEF_PATH}/libs/contrib/share/mxswitch.ps1 ]]; then
    printf '%s\n' "${CHIEF_PATH}/libs/contrib/share/mxswitch.ps1"
    return 0
  fi
  if [[ -f ${KVM_SRC_DIR}/windows/mxswitch.ps1 ]]; then
    printf '%s\n' "${KVM_SRC_DIR}/windows/mxswitch.ps1"
    return 0
  fi
  return 1
}

__kvm_install() {
  local platform dest src
  platform="$(__kvm_platform)"
  case "$platform" in
    mac|linux|wsl|windows) ;;
    *)
      __kvm_err "kvm.setup does not know this host. (see kvm.help)"
      return 1
      ;;
  esac
  case "$platform" in
    mac|linux)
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
      ;;
  esac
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
      src="$(__kvm_windows_script)" || {
        __kvm_err "mxswitch.ps1 is not in this Chief install."
        return 1
      }
      mkdir -p "$(dirname "$dest")" || return 1
      cp -f "$src" "$dest" || return 1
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

# Read feature 0x1814 function 0 only. Never pass a channel.
__kvm_probe_mx() {
  local ps1 bin
  local -a args=()
  case "$(__kvm_platform)" in
    wsl|windows)
      __kvm_install || return 1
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
      args=(-NoProfile -ExecutionPolicy Bypass -File "$ps1" -Verbose -All -Info)
      "$bin" "${args[@]}"
      return $?
      ;;
    mac|linux)
      bin="$KVM_BIN_DIR/mxswitch"
      [[ -x $bin ]] || {
        __kvm_err "mxswitch is not installed. Run kvm.setup"
        return 1
      }
      "$bin" --verbose --all --info
      return $?
      ;;
    *)
      __kvm_err "This host cannot look for an Easy-Switch device. (see kvm.help)"
      return 1
      ;;
  esac
}

__kvm_switch_mx() {
  local channel="$1" ps1 out rc bin
  local -a args=()
  case "${KVM_DEVICES:-}" in
    none) return 0 ;;
    both) ;;
    mouse) ;;
    keyboard)
      [[ -n ${KVM_FILTER:-} ]] || {
        __kvm_err "No keyboard name saved. Run kvm.setup"
        return 1
      }
      ;;
    *)
      __kvm_err "No devices saved. Run kvm.setup"
      return 1
      ;;
  esac
  case "$(__kvm_platform)" in
    mac|linux)
      bin="$KVM_BIN_DIR/mxswitch"
      [[ -x $bin ]] || {
        __kvm_err "mxswitch is not installed. Run kvm.setup"
        return 1
      }
      case "$KVM_DEVICES" in
        both) args=(--all "$channel") ;;
        mouse) args=("$channel") ;;
        keyboard) args=(--name "$KVM_FILTER" "$channel") ;;
      esac
      out="$("$bin" "${args[@]}" 2>&1)"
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
      args=(-NoProfile -ExecutionPolicy Bypass -File "$ps1")
      case "$KVM_DEVICES" in
        both) args+=(-All -Channel "$channel") ;;
        mouse) args+=(-Channel "$channel") ;;
        keyboard) args+=(-Name "$KVM_FILTER" -Channel "$channel") ;;
      esac
      out="$("$bin" "${args[@]}" 2>&1)"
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

# Monitors first, when this computer has any. Then the devices setup was told to move.
# A monitor this computer has not numbered is left alone.
__kvm_go() {
  local name="$1" rc=0 spec pair mon input channel
  spec="${KVM_ACTIONS[$name]:-}"
  channel="${KVM_CHANNEL[$name]:-}"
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
  elif [[ ${KVM_DEVICES:-} == none ]]; then
    __kvm_err "${name} changes no monitors and moves no devices. Run kvm.setup"
    return 1
  fi
  if [[ ${KVM_DEVICES:-} == none ]]; then
    return "$rc"
  fi
  if [[ $channel != 1 && $channel != 2 && $channel != 3 ]]; then
    __kvm_err "No channel saved for ${name}. Run kvm.setup"
    return 1
  fi
  __kvm_switch_mx "$channel" || rc=1
  return "$rc"
}

__kvm_command_help() {
  local name="$1" spec channel move
  channel="${KVM_CHANNEL[$name]:-}"
  spec="$(__kvm_actions_text "${KVM_ACTIONS[$name]:-?}")"
  if [[ ${KVM_DEVICES:-} == none ]]; then
    move="No Easy-Switch devices move."
    channel="none"
  else
    move="Easy-Switch devices: $(__kvm_devices_text). Channel ${channel:-not set}."
  fi
  echo -e "${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} kvm.${name}

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Switch the desk to ${name}.
Monitor changes: ${spec}.
${move}
A monitor this computer has not numbered is left alone.
See kvm.help for the limits.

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
List the kvm commands, or show one command.
Turn it on with chief.plugin enable contrib.kvm, then run kvm.setup.
kvm.help setup prints the same text as kvm.setup -?.
The lists below name what setup installs and what a switch cannot do.

${CHIEF_COLOR_YELLOW}Caveats:${CHIEF_NO_COLOR}
$(__kvm_caveat)

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  command         setup, status, switch, test, or a computer you named. Omit it to list every command.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_GREEN}Prerequisites:${CHIEF_NO_COLOR}
  git             macOS and Linux, when a mouse or keyboard moves. Setup downloads mxswitch with it.
  clang           macOS, when a device moves. Run xcode-select --install. Setup does not install clang.
  PowerShell      Windows and WSL, when a device moves. Setup copies mxswitch.ps1 and runs it.
  ddc.setup       When monitors change. chief.plugin enable contrib.ddc, then ddc.setup. That command installs the monitor tool.
  Input Monitoring  macOS, after setup installs mxswitch. Allow mxswitch and this terminal.

${CHIEF_COLOR_GREEN}Tested:${CHIEF_NO_COLOR}
  macOS           Apple Silicon. Logitech MX Keys S Combo for Mac (keyboard and mouse), Dell P2725QE, and Dell S2725QC. Switching the MX devices from WSL has not passed.

${CHIEF_COLOR_GREEN}Installed by setup:${CHIEF_NO_COLOR}
  mxswitch        When you answer mouse, keyboard, or both. https://github.com/marcocosta97/mxswitch by marcocosta97, MIT. A Mac builds it into ~/.local/bin. Windows and WSL copy the script shipped with Chief into the Windows user profile. Answering none skips this.

${CHIEF_COLOR_GREEN}Commands:${CHIEF_NO_COLOR}
  kvm.setup       Ask for computers, monitor inputs, and which devices move. Run it again to rename a computer. kvm.setup --reset deletes the saved computers after a warning
  kvm.status      Show the saved devices, channels, and monitor changes
  kvm.switch      Switch to one computer you named
  kvm.test        Look for Easy-Switch devices on this computer. Does not switch

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  kvm.help
  kvm.setup
  kvm.setup --devices both laptop=1:1=usbc,2=hdmi desktop=2:1=dp
  kvm.setup --devices none laptop=-:1=usbc
  kvm.switch laptop
  kvm.test
"
  local arg="${1:-}" listed channel
  if [[ -z $arg || $arg == "-?" || $arg == "--help" ]]; then
    echo -e "${USAGE}"
    if __kvm_load; then
      echo -e "${CHIEF_COLOR_GREEN}Saved on this machine:${CHIEF_NO_COLOR} $(__kvm_devices_text)"
      echo -e "${CHIEF_COLOR_GREEN}Computers:${CHIEF_NO_COLOR}"
      for listed in "${KVM_ORDER[@]}"; do
        channel="${KVM_CHANNEL[$listed]}"
        [[ $channel == "-" ]] && channel="none"
        printf '  kvm.%-12s channel %s, %s\n' "${listed}" "$channel" "$(__kvm_actions_text "${KVM_ACTIONS[$listed]}")"
      done
    fi
    return 0
  fi
  case "$arg" in
    setup|reset) kvm.setup -? ;;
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
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [--devices mouse|keyboard|both|none] [--name word] [--reset] [name=channel:changes]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Ask for each computer, whether monitor inputs change, and whether a mouse, keyboard, both, or neither moves.
The name you type becomes kvm.<name>. Nothing is assumed.
Enter; leaves a monitor alone. A channel from 1 to 3 is asked only when a device moves.
Run it again to rename a computer. Enter; keeps the saved name. -; removes it.
kvm.setup --reset warns, then deletes the saved computers only after yes. mxswitch stays installed.
See kvm.help for what setup installs.

${CHIEF_COLOR_YELLOW}Caveats:${CHIEF_NO_COLOR}
$(__kvm_caveat)

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  name=channel:changes    A name, then =, then 1, 2, 3, or - , then :, then monitor=input pairs separated by commas, or - when the monitors stay put.
  reset                   Same as --reset

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --devices KIND  mouse, keyboard, both, or none
  --name WORD     A word in the keyboard product name. Required with --devices keyboard
  --reset         Delete the saved computers. Warns first and requires yes. mxswitch stays installed
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  kvm.setup
  kvm.setup --devices both laptop=1:1=usbc,2=hdmi desktop=2:1=dp
  kvm.setup --devices none laptop=-:1=usbc
  kvm.setup --devices keyboard --name Keys laptop=1:1=hdmi
  kvm.setup --reset
  kvm.setup reset
"
  if [[ ${1:-} == "-?" || ${1:-} == "--help" ]]; then
    echo -e "${USAGE}"
    return 0
  fi
  local arg phrase name devices="" filter="" reset=false
  local -a assigns=()
  while [[ $# -gt 0 ]]; do
    arg="$1"
    case "$arg" in
      '-?'|--help)
        echo -e "${USAGE}"
        return 0
        ;;
      --reset|reset)
        reset=true
        shift
        ;;
      --devices)
        devices="${2:-}"
        shift 2 || true
        ;;
      --devices=*)
        devices="${arg#--devices=}"
        shift
        ;;
      --name)
        filter="${2:-}"
        shift 2 || true
        ;;
      --name=*)
        filter="${arg#--name=}"
        shift
        ;;
      *=*)
        assigns+=("$arg")
        shift
        ;;
      *)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $arg" >&2
        echo -e "${USAGE}"
        return 1
        ;;
    esac
  done
  if $reset; then
    if [[ -n $devices || -n $filter || ${#assigns[@]} -gt 0 ]]; then
      __kvm_err "--reset does not take other options."
      return 1
    fi
    __kvm_confirm_reset
    return
  fi
  if [[ ${#assigns[@]} -eq 0 && -r /dev/tty ]]; then
    printf '%b\n' "$(__kvm_c CHIEF_COLOR_CYAN)Setting up kvm$(__kvm_c CHIEF_NO_COLOR)" >/dev/tty
  fi
  if [[ -n $devices ]]; then
    devices="$(printf '%s' "$devices" | tr '[:upper:]' '[:lower:]')"
    if ! __kvm_devices_ok "$devices"; then
      __kvm_err "--devices is mouse, keyboard, both, or none."
      return 1
    fi
    KVM_DEVICES="$devices"
    KVM_FILTER="$filter"
  elif [[ ${#assigns[@]} -gt 0 ]]; then
    __kvm_err "Pass --devices mouse, keyboard, both, or none."
    return 1
  else
    __kvm_choose_devices || return 1
  fi
  if [[ ${KVM_DEVICES} == keyboard && -z ${KVM_FILTER:-} ]]; then
    __kvm_err "A keyboard needs --name, a word from its product name."
    return 1
  fi
  if [[ ${KVM_DEVICES} != none ]]; then
    case "$(__kvm_platform)" in
      wsl|windows)
        # Refresh the script on every setup so a later Chief update reaches
        # this machine. Discovery stays in the script. Setup stores no receiver.
        if __kvm_tool_ready; then
          if __kvm_install; then
            __kvm_ok "mxswitch is current"
          else
            __kvm_err "mxswitch was not installed. (see kvm.help)"
            return 1
          fi
        elif __kvm_install; then
          __kvm_ok "installed mxswitch"
        else
          __kvm_err "mxswitch was not installed. (see kvm.help)"
          return 1
        fi
        ;;
      *)
        if __kvm_tool_ready; then
          __kvm_ok "mxswitch already installed"
        elif __kvm_install; then
          __kvm_ok "installed mxswitch"
        else
          __kvm_err "mxswitch was not installed. (see kvm.help)"
          return 1
        fi
        ;;
    esac
  fi
  __kvm_number "${assigns[@]}" || return 1
  phrase="$(__kvm_devices_text)"
  for name in "${KVM_ORDER[@]}"; do
    phrase+="; ${name} ${KVM_CHANNEL[$name]}"
  done
  __kvm_ok "$phrase"
}

function kvm.status() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Show the devices, channels, and monitor changes saved for each computer you named. This does not switch anything. Run kvm.setup to change them.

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
  local name channel
  printf '%s\n' "devices: $(__kvm_devices_text)"
  for name in "${KVM_ORDER[@]}"; do
    channel="${KVM_CHANNEL[$name]}"
    [[ $channel == "-" ]] && channel="none"
    printf '%s  channel %s  %s\n' "$name" "$channel" "$(__kvm_actions_text "${KVM_ACTIONS[$name]}")"
  done
}

function kvm.test() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Look for Easy-Switch devices on this computer.
On Windows and WSL this copies the script shipped with Chief, then asks what it can see.
Nothing moves. No channel is sent.
See kvm.help for the limits.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  kvm.test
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
  printf '%s\n' "Checking Easy-Switch devices. This does not switch."
  __kvm_probe_mx
}

function kvm.switch() {
  local joined="" name channel example="laptop" who="<name>" saved=""
  if __kvm_load; then
    for name in "${KVM_ORDER[@]}"; do
      joined+="${joined:+|}${name}"
    done
    who="<${joined}>"
    example="${KVM_ORDER[0]}"
    saved="${CHIEF_COLOR_GREEN}Saved on this machine:${CHIEF_NO_COLOR} $(__kvm_devices_text)"$'\n'
    saved+="${CHIEF_COLOR_GREEN}Computers:${CHIEF_NO_COLOR}"$'\n'
    for name in "${KVM_ORDER[@]}"; do
      channel="${KVM_CHANNEL[$name]}"
      [[ $channel == "-" ]] && channel="none"
      saved+="$(printf '  kvm.switch %-12s channel %s, %s' "$name" "$channel" "$(__kvm_actions_text "${KVM_ACTIONS[$name]}")")"$'\n'
    done
  else
    saved="${CHIEF_COLOR_GREEN}Computers:${CHIEF_NO_COLOR}"$'\n'"  None saved yet. Run kvm.setup"$'\n'
  fi
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME ${who}

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Switch the desk to one computer you named in kvm.setup.
Monitors change first. A monitor this computer has not numbered is left alone.
Then the mouse, keyboard, both, or neither moves, whichever setup saved.
kvm.<name> does the same thing.
See kvm.help for the limits.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  name            A computer saved on this machine. The choices are listed below.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  kvm.switch ${example}

${saved}"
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
