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

# Chief Plugin File: ddc_chief-plugin.sh
# Author: Randy E. Oyarzabal
#
# CONTRIB plugin: shipped with Chief and scanned on every load, but OFF by default.
# Turn it on with:  chief.plugin enable contrib.ddc    (off again: chief.plugin disable contrib.ddc)
#
# Switches the input on each external monitor, and can copy brightness and color
# from one numbered monitor onto another. You choose the numbers. They stay on
# this machine only (~/.config/ddc/monitors.conf). ddc.setup --reset deletes
# those numbers after a warning and a yes. The installed tool stays.
# Apple Silicon uses m1ddc. WSL is a Linux shell on Windows, so setup downloads
# winddcutil.exe, a Windows program, which WSL can run.

DDC_BIN_DIR="${HOME}/.local/bin"
DDC_SRC_DIR="${HOME}/.local/src/m1ddc"
DDC_CONFIG="${HOME}/.config/ddc/monitors.conf"
DDC_REPO="https://github.com/waydabber/m1ddc.git"
# The m1ddc commit setup builds. Pinned so a change upstream is not built
# unseen. To move to a newer one: export DDC_M1DDC_COMMIT=<full commit id>
# (git ls-remote https://github.com/waydabber/m1ddc.git HEAD), then ddc.setup --build.
DDC_M1DDC_COMMIT="${DDC_M1DDC_COMMIT:-13d3c78010cf0d6e04cbfd5875cf55c2eaa2d5c7}"
# How long, in seconds, one scan of the WSL monitors is reused.
DDC_WINDDCUTIL_CACHE_SECS="${DDC_WINDDCUTIL_CACHE_SECS:-10}"
# winddcutil.exe v2.0.0 and its sha256. Setup refuses a download with another hash.
# To use another release, set both: DDC_WINDDCUTIL_URL and DDC_WINDDCUTIL_SHA256.
DDC_WINDDCUTIL_URL="${DDC_WINDDCUTIL_URL:-https://github.com/scottaxcell/winddcutil/releases/download/v2.0.0/winddcutil.exe}"
DDC_WINDDCUTIL_SHA256="${DDC_WINDDCUTIL_SHA256:-a996f32846ebd71ad1c9fedeb934995fa237ca35c09671914b46dc252179d1ef}"

# Plain VCP input codes (what m1ddc documents). Some Dells read them back with
# both bytes set (USB-C 27 comes back as 6939). setup records which form each
# monitor uses. A bare number is always sent unchanged.

__ddc_c() { printf '%s' "${!1:-}"; }
__ddc_ok() { printf '%b\n' "$(__ddc_c CHIEF_COLOR_GREEN)${CHIEF_SYMBOL_CHECK:-✓}$(__ddc_c CHIEF_NO_COLOR) $*"; }
__ddc_err() { printf '%b\n' "$(__ddc_c CHIEF_COLOR_RED)Error:$(__ddc_c CHIEF_NO_COLOR) $*" >&2; }

# WSL is a Linux shell on Windows. uname reports Linux. The monitors are plugged into Windows.
__ddc_is_wsl() {
  [[ -n ${WSL_DISTRO_NAME:-} || -n ${WSL_INTEROP:-} ]] && return 0
  [[ -r /proc/version ]] && grep -qi microsoft /proc/version
}

# mac-arm, mac-intel, linux, wsl, or other.
__ddc_platform() {
  case "$(uname -s)" in
    Darwin)
      if [[ "$(uname -m)" == arm64 ]]; then
        printf '%s\n' mac-arm
      else
        printf '%s\n' mac-intel
      fi
      ;;
    Linux)
      if __ddc_is_wsl; then
        printf '%s\n' wsl
      else
        printf '%s\n' linux
      fi
      ;;
    *) printf '%s\n' other ;;
  esac
}

# Sets DDC_BACKEND. Apple Silicon uses m1ddc. WSL uses winddcutil.exe.
__ddc_use_backend() {
  case "$(__ddc_platform)" in
    mac-arm) DDC_BACKEND=m1ddc ;;
    wsl) DDC_BACKEND=winddcutil ;;
    mac-intel)
      __ddc_err "This is an Intel Mac. m1ddc is for Apple Silicon. (see ddc.help)"
      return 1
      ;;
    linux)
      __ddc_err "This is Linux. ddcutil is the tool when the monitors are plugged into this machine, and that path is not available yet. (see ddc.help)"
      return 1
      ;;
    *)
      __ddc_err "ddc runs on Apple Silicon Macs. (see ddc.help)"
      return 1
      ;;
  esac
}

__ddc_bin() {
  if [[ -x "$DDC_BIN_DIR/m1ddc" ]]; then
    printf '%s\n' "$DDC_BIN_DIR/m1ddc"
    return 0
  fi
  if command -v m1ddc >/dev/null 2>&1; then
    command -v m1ddc
    return 0
  fi
  return 1
}

# m1ddc help prints usage and exits 1 on purpose. A working binary is one that prints Usage.
__ddc_bin_works() {
  local bin out
  bin="$(__ddc_bin)" || return 1
  [[ -x $bin ]] || return 1
  out="$("$bin" help 2>&1)" || true
  [[ $out == *"Usage"* ]]
}

__ddc_byte() {
  local key
  key="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  case "$key" in
    usbc|usb-c|usb|type-c) printf '%s\n' 27 ;;
    hdmi|hdmi1) printf '%s\n' 17 ;;
    hdmi2) printf '%s\n' 18 ;;
    dp|displayport|dp1) printf '%s\n' 15 ;;
    *) return 1 ;;
  esac
}

__ddc_normalize_name() {
  local key
  key="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  case "$key" in
    usbc|usb-c|usb|type-c) printf '%s\n' usbc ;;
    hdmi|hdmi1) printf '%s\n' hdmi ;;
    hdmi2) printf '%s\n' hdmi2 ;;
    dp|displayport|dp1) printf '%s\n' dp ;;
    *) return 1 ;;
  esac
}

__ddc_label() {
  local low=$(( $1 & 255 ))
  case "$low" in
    27) printf '%s\n' usbc ;;
    17) printf '%s\n' hdmi ;;
    18) printf '%s\n' hdmi2 ;;
    15) printf '%s\n' dp ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# Names this plugin can send. A raw number is still sent unchanged.
# The monitor may not have every port. ddc.input with no arguments lists these names.
__ddc_inputs_for() {
  printf '%s\n' "usbc hdmi hdmi2 dp"
}

# id, serial, style (standard|mirrored), name  — tab-separated, one monitor per line.
__ddc_load_config() {
  DDC_ID=()
  DDC_SERIAL=()
  DDC_STYLE=()
  DDC_NAME=()
  DDC_COUNT=0
  [[ -f $DDC_CONFIG ]] || return 1
  local id serial style name
  while IFS=$'\t' read -r id serial style name || [[ -n ${id:-} ]]; do
    [[ -z ${id:-} || $id == \#* ]] && continue
    [[ $id =~ ^[0-9]+$ && -n $serial && -n $name ]] || continue
    [[ $style == mirrored || $style == standard ]] || style="standard"
    DDC_ID+=("$id")
    DDC_SERIAL+=("$serial")
    DDC_STYLE+=("$style")
    DDC_NAME+=("$name")
    DDC_COUNT=$((DDC_COUNT + 1))
  done < "$DDC_CONFIG"
  [[ $DDC_COUNT -gt 0 ]]
}

__ddc_find() {
  local want="$1" i
  __ddc_load_config || return 1
  for i in "${!DDC_ID[@]}"; do
    if [[ ${DDC_ID[$i]} == "$want" ]]; then
      __ddc_i="$i"
      return 0
    fi
  done
  return 1
}

# External DDC monitors, one per line: serial<TAB>name
__ddc_displays() {
  case "${DDC_BACKEND:-m1ddc}" in
    winddcutil) __ddc_winddcutil_displays ;;
    *) __ddc_m1ddc_displays ;;
  esac
}

__ddc_m1ddc_displays() {
  local bin
  bin="$(__ddc_bin)" || return 1
  "$bin" display list all 2>/dev/null | sed -n 's/^\[[0-9][0-9]*\] \(.*\) (\([^)]*\))[[:space:]]*$/\2\t\1/p'
}

# External displays macOS can see, one per line: name<TAB>rotation
__ddc_macos_displays() {
  system_profiler SPDisplaysDataType 2>/dev/null | awk '
    function __ddc_flush() {
      if (name != "" && internal == 0)
        printf "%s\t%s\n", name, rotation
    }
    /^        [^ ]/ {
      __ddc_flush()
      name=$0
      sub(/^        /, "", name)
      sub(/:[[:space:]]*$/, "", name)
      internal=0
      rotation=""
      next
    }
    /^      [^ ]/ || /^    [^ ]/ { __ddc_flush(); name=""; next }
    name != "" && /Connection Type: Internal/ { internal=1 }
    name != "" && /Rotation:/ { rotation=$NF }
    END { __ddc_flush() }
  '
}

# Bracket number from `m1ddc display list detailed` for this EDID serial.
# That list is the displays macOS is driving. serial= uses a different scan and
# can miss a display this Mac is showing.
__ddc_m1ddc_online_index() {
  local serial="$1" bin line n="" an
  bin="$(__ddc_bin)" || return 1
  while IFS= read -r line; do
    if [[ $line =~ ^\[([0-9]+)\] ]]; then
      n="${BASH_REMATCH[1]}"
      continue
    fi
    if [[ -n $n && $line =~ AN\ Serial:[[:space:]]*(.*)$ ]]; then
      an="${BASH_REMATCH[1]}"
      an="${an%"${an##*[![:space:]]}"}"
      if [[ $an == "$serial" ]]; then
        printf '%s\n' "$n"
        return 0
      fi
      n=""
    fi
  done < <("$bin" display list detailed 2>/dev/null)
  return 1
}

# $1 is the EDID serial. The rest is the m1ddc command, such as get input.
__ddc_m1ddc_run() {
  local serial="$1" bin out idx
  shift
  bin="$(__ddc_bin)" || return 1
  if out="$("$bin" --read-wait 80 display "serial=${serial}" "$@" 2>&1)"; then
    printf '%s\n' "$out"
    return 0
  fi
  if [[ $out == *"does not exist"* ]] && idx="$(__ddc_m1ddc_online_index "$serial")"; then
    if out="$("$bin" --read-wait 80 display "$idx" "$@" 2>&1)"; then
      printf '%s\n' "$out"
      return 0
    fi
  fi
  printf '%s\n' "$out" >&2
  return 1
}

__ddc_m1ddc_read() {
  local out
  out="$(__ddc_m1ddc_run "$1" get input 2>/dev/null)" || return 1
  [[ $out =~ ^[0-9]+$ ]] || return 1
  printf '%s\n' "$out"
}

# Where setup stores winddcutil.exe: the Windows user profile, which WSL can run.
# An .exe in the Linux home directory does not run.
__ddc_winddcutil_dest() {
  local profile win
  if [[ -n ${DDC_WINDDCUTIL_DEST:-} ]]; then
    printf '%s\n' "$DDC_WINDDCUTIL_DEST"
    return 0
  fi
  if [[ -n ${USERPROFILE:-} ]]; then
    profile="$(wslpath -u "$USERPROFILE" 2>/dev/null)" || profile=""
  fi
  if [[ -z ${profile:-} ]] && command -v cmd.exe >/dev/null 2>&1 && command -v wslpath >/dev/null 2>&1; then
    win="$(cmd.exe /c 'echo %USERPROFILE%' </dev/null 2>/dev/null | tr -d '\r')"
    [[ -n $win ]] && profile="$(wslpath -u "$win" 2>/dev/null)" || profile=""
  fi
  [[ -n ${profile:-} && $profile == /mnt/* ]] || return 1
  printf '%s\n' "$profile/AppData/Local/ddc/winddcutil.exe"
}

__ddc_winddcutil_bin() {
  local found dest
  if [[ -n ${DDC_WINDDCUTIL:-} && -e $DDC_WINDDCUTIL ]]; then
    printf '%s\n' "$DDC_WINDDCUTIL"
    return 0
  fi
  if dest="$(__ddc_winddcutil_dest)" && [[ -e $dest ]]; then
    printf '%s\n' "$dest"
    return 0
  fi
  found="$(command -v winddcutil.exe 2>/dev/null)" || true
  if [[ -n $found ]]; then
    printf '%s\n' "$found"
    return 0
  fi
  return 1
}

__ddc_winddcutil_works() {
  local bin out
  bin="$(__ddc_winddcutil_bin)" || return 1
  out="$("$bin" -h </dev/null 2>&1)" || true
  [[ $out == *detect* && $out == *setvcp* ]]
}

__ddc_winddcutil_hint() {
  printf '%s\n' "Setup could not download winddcutil.exe from ${DDC_WINDDCUTIL_URL}"
  printf '%s\n' "Save that file as %USERPROFILE%\\AppData\\Local\\ddc\\winddcutil.exe and run ddc.setup again."
  printf '%s\n' "Its sha256 should be ${DDC_WINDDCUTIL_SHA256}"
}

# One scan costs detect plus capabilities per monitor, and each get or set needs the
# id, so the rows are reused for DDC_WINDDCUTIL_CACHE_SECS. __ddc_ready rescans at
# the start of every command, so a monitor that went away or moved is seen by the
# next command. Only a scan that found monitors is kept.
__ddc_now() { date +%s; }

__ddc_winddcutil_cache_refresh() {
  local rows
  __DDC_WROWS=""
  __DDC_WROWS_AT=""
  rows="$(__ddc_winddcutil_scan)" || return 0
  [[ -n $rows ]] || return 0
  __DDC_WROWS="$rows"
  __DDC_WROWS_AT="$(__ddc_now)"
}

# index, match key, model. The key is the model. Two of the same model get model#index.
__ddc_winddcutil_rows() {
  local now
  if [[ -n ${__DDC_WROWS_AT:-} && -n ${__DDC_WROWS:-} ]]; then
    now="$(__ddc_now)"
    if (( now >= __DDC_WROWS_AT && now - __DDC_WROWS_AT <= DDC_WINDDCUTIL_CACHE_SECS )); then
      printf '%s\n' "$__DDC_WROWS"
      return 0
    fi
  fi
  __ddc_winddcutil_scan
}

__ddc_winddcutil_scan() {
  local bin id desc caps model pair
  local -a pairs=()
  declare -A count=()
  bin="$(__ddc_winddcutil_bin)" || return 1
  __DDC_REASON=""
  while read -r id desc; do
    [[ $id =~ ^[0-9]+$ && -n $desc ]] || continue
    model="$desc"
    # winddcutil.exe reads stdin. Inside this loop that would consume the rest of detect.
    caps="$("$bin" capabilities "$id" </dev/null 2>/dev/null)" || caps=""
    local re='model\(([^)]+)\)'
    if [[ $caps =~ $re ]]; then
      model="${BASH_REMATCH[1]}"
    fi
    pairs+=("$id"$'\t'"$model")
    count["$model"]=$(( ${count["$model"]:-0} + 1 ))
  done < <("$bin" detect </dev/null 2>| "${TMPDIR:-/tmp}/ddc-winddcutil.$$")
  if [[ ${#pairs[@]} -eq 0 && -s ${TMPDIR:-/tmp}/ddc-winddcutil.$$ ]]; then
    if grep -q "more than one physical monitor" "${TMPDIR:-/tmp}/ddc-winddcutil.$$"; then
      __DDC_REASON="Windows is mirroring these displays onto one desktop. Extend the desktop, then run ddc.setup again."
    else
      __DDC_REASON="$(head -n 2 "${TMPDIR:-/tmp}/ddc-winddcutil.$$")"
    fi
  fi
  rm -f "${TMPDIR:-/tmp}/ddc-winddcutil.$$"
  for pair in "${pairs[@]}"; do
    id="${pair%%$'\t'*}"
    model="${pair#*$'\t'}"
    if [[ ${count[$model]} -gt 1 ]]; then
      printf '%s\t%s#%s\t%s\n' "$id" "$model" "$id" "$model"
    else
      printf '%s\t%s\t%s\n' "$id" "$model" "$model"
    fi
  done
}

__ddc_winddcutil_displays() {
  local id key name
  while IFS=$'\t' read -r id key name; do
    [[ -n $key && -n $name ]] || continue
    printf '%s\t%s\n' "$key" "$name"
  done < <(__ddc_winddcutil_rows)
}

__ddc_winddcutil_id() {
  local id key name
  while IFS=$'\t' read -r id key name; do
    if [[ $key == "$1" ]]; then
      printf '%s\n' "$id"
      return 0
    fi
  done < <(__ddc_winddcutil_rows)
  return 1
}

__ddc_winddcutil_read() {
  local bin id out
  bin="$(__ddc_winddcutil_bin)" || return 1
  id="$(__ddc_winddcutil_id "$1")" || return 1
  out="$("$bin" getvcp "$id" 0x60 </dev/null 2>/dev/null)" || return 1
  [[ $out =~ [Vv][Cc][Pp][[:space:]]+0[xX]60[[:space:]]+([0-9]+) ]] || return 1
  printf '%s\n' "${BASH_REMATCH[1]}"
}

__ddc_read_input() {
  case "${DDC_BACKEND:-m1ddc}" in
    winddcutil) __ddc_winddcutil_read "$1" ;;
    *) __ddc_m1ddc_read "$1" ;;
  esac
}

__ddc_set_input() {
  local serial="$1" code="$2" bin id
  case "${DDC_BACKEND:-m1ddc}" in
    winddcutil)
      bin="$(__ddc_winddcutil_bin)" || return 1
      id="$(__ddc_winddcutil_id "$serial")" || return 1
      "$bin" setvcp "$id" 0x60 "$code" </dev/null
      ;;
    *)
      __ddc_m1ddc_run "$serial" set input "$code"
      ;;
  esac
}

# label, m1ddc control name (- when m1ddc has no name), VCP code.
# preset is the monitor's color mode. m1ddc cannot read or write it.
__ddc_picture_controls() {
  printf '%s\n' $'brightness\tluminance\t0x10'
  printf '%s\n' $'contrast\tcontrast\t0x12'
  printf '%s\n' $'preset\t-\t0x14'
  printf '%s\n' $'red\tred\t0x16'
  printf '%s\n' $'green\tgreen\t0x18'
  printf '%s\n' $'blue\tblue\t0x1A'
}

__ddc_vcp_get() {
  local serial="$1" name="$2" vcp="$3" bin id out
  case "${DDC_BACKEND:-m1ddc}" in
    winddcutil)
      bin="$(__ddc_winddcutil_bin)" || return 1
      id="$(__ddc_winddcutil_id "$serial")" || return 1
      out="$("$bin" getvcp "$id" "$vcp" </dev/null 2>/dev/null)" || return 1
      [[ $out =~ [Vv][Cc][Pp][[:space:]]+0[xX][0-9A-Fa-f]+[[:space:]]+([0-9]+) ]] || return 1
      printf '%s\n' "${BASH_REMATCH[1]}"
      ;;
    *)
      [[ $name != "-" ]] || return 1
      out="$(__ddc_m1ddc_run "$serial" get "$name" 2>/dev/null)" || return 1
      [[ $out =~ ^[0-9]+$ ]] || return 1
      printf '%s\n' "$out"
      ;;
  esac
}

__ddc_vcp_set() {
  local serial="$1" name="$2" vcp="$3" value="$4" bin id
  case "${DDC_BACKEND:-m1ddc}" in
    winddcutil)
      bin="$(__ddc_winddcutil_bin)" || return 1
      id="$(__ddc_winddcutil_id "$serial")" || return 1
      "$bin" setvcp "$id" "$vcp" "$value" </dev/null >/dev/null
      ;;
    *)
      [[ $name != "-" ]] || return 1
      __ddc_m1ddc_run "$serial" set "$name" "$value" >/dev/null
      ;;
  esac
}

__ddc_picture_line() {
  local serial="$1" label name vcp value line=""
  while IFS=$'\t' read -r label name vcp; do
    if value="$(__ddc_vcp_get "$serial" "$name" "$vcp")"; then
      [[ -n $line ]] && line+=", "
      line+="${label} ${value}"
    elif [[ $name != "-" ]]; then
      [[ -n $line ]] && line+=", "
      line+="${label} no reply"
    fi
  done < <(__ddc_picture_controls)
  printf '%s\n' "$line"
}

# Copy picture settings from monitor number $1 onto monitor number $2.
__ddc_copy_picture() {
  local src="$1" dst="$2" label name vcp value copied="" failed=""
  __ddc_find "$src" || return 1
  local src_serial="${DDC_SERIAL[$__ddc_i]}" src_name="${DDC_NAME[$__ddc_i]}"
  __ddc_find "$dst" || return 1
  local dst_serial="${DDC_SERIAL[$__ddc_i]}" dst_name="${DDC_NAME[$__ddc_i]}"
  while IFS=$'\t' read -r label name vcp; do
    if ! value="$(__ddc_vcp_get "$src_serial" "$name" "$vcp")"; then
      [[ $name == "-" ]] || failed+="${label} "
      continue
    fi
    if __ddc_vcp_set "$dst_serial" "$name" "$vcp" "$value"; then
      [[ -n $copied ]] && copied+=", "
      copied+="${label} ${value}"
    else
      failed+="${label} "
    fi
  done < <(__ddc_picture_controls)
  if [[ -z $copied ]]; then
    __ddc_err "Monitor ${src} (${src_name}) did not answer. It may be showing another computer."
    return 1
  fi
  __ddc_ok "Monitor ${dst} (${dst_name}) ← monitor ${src}: ${copied}"
  if [[ -n $failed ]]; then
    __ddc_err "Not copied: ${failed% }"
    return 1
  fi
}

__ddc_tool_works() {
  case "${DDC_BACKEND:-m1ddc}" in
    winddcutil) __ddc_winddcutil_works ;;
    *) __ddc_bin_works ;;
  esac
}

# sha256 of a file: sha256sum (Linux, WSL), else shasum -a 256.
__ddc_sha256() {
  local out
  if command -v sha256sum >/dev/null 2>&1; then
    out="$(sha256sum "$1")" || return 1
  elif command -v shasum >/dev/null 2>&1; then
    out="$(shasum -a 256 "$1")" || return 1
  else
    return 1
  fi
  printf '%s\n' "${out%% *}" | tr '[:upper:]' '[:lower:]'
}

__ddc_install_winddcutil() {
  local dest tmp sig sum want
  dest="$(__ddc_winddcutil_dest)" || {
    echo "Could not find the Windows user profile to store winddcutil.exe." >&2
    __ddc_winddcutil_hint >&2
    return 1
  }
  if ! command -v curl >/dev/null 2>&1; then
    echo "curl is not installed." >&2
    __ddc_winddcutil_hint >&2
    return 1
  fi
  mkdir -p "$(dirname "$dest")" || return 1
  tmp="$(mktemp "${TMPDIR:-/tmp}/winddcutil.XXXXXX")" || return 1
  if ! curl -fsSL -o "$tmp" "$DDC_WINDDCUTIL_URL"; then
    rm -f "$tmp"
    echo "Could not download winddcutil.exe." >&2
    __ddc_winddcutil_hint >&2
    return 1
  fi
  sig="$(dd if="$tmp" bs=2 count=1 2>/dev/null || true)"
  if [[ $sig != MZ ]]; then
    rm -f "$tmp"
    echo "The download was not a Windows program." >&2
    __ddc_winddcutil_hint >&2
    return 1
  fi
  want="$(printf '%s' "${DDC_WINDDCUTIL_SHA256:-}" | tr '[:upper:]' '[:lower:]')"
  if [[ ! $want =~ ^[0-9a-f]{64}$ ]]; then
    rm -f "$tmp"
    echo "DDC_WINDDCUTIL_SHA256 must be a 64-character sha256, not '${DDC_WINDDCUTIL_SHA256:-}'." >&2
    return 1
  fi
  if ! sum="$(__ddc_sha256 "$tmp")"; then
    rm -f "$tmp"
    echo "Could not check the download: neither sha256sum nor shasum is installed." >&2
    return 1
  fi
  if [[ $sum != "$want" ]]; then
    rm -f "$tmp"
    echo "The download from ${DDC_WINDDCUTIL_URL} does not match the expected sha256, so it was deleted and not installed." >&2
    echo "  expected ${want}" >&2
    echo "  got      ${sum}" >&2
    echo "If you meant to use another release, set DDC_WINDDCUTIL_URL and DDC_WINDDCUTIL_SHA256 together." >&2
    return 1
  fi
  if ! cp -f "$tmp" "$dest"; then
    rm -f "$tmp"
    echo "Could not save ${dest}." >&2
    return 1
  fi
  rm -f "$tmp"
  __ddc_winddcutil_works
}

__ddc_install_tool() {
  case "${DDC_BACKEND:-m1ddc}" in
    winddcutil) __ddc_install_winddcutil ;;
    *) __ddc_install_m1ddc ;;
  esac
}

__ddc_tool_label() {
  case "${DDC_BACKEND:-m1ddc}" in
    winddcutil) printf '%s\n' winddcutil.exe ;;
    *) printf '%s\n' m1ddc ;;
  esac
}

__ddc_style_of() {
  local value="$1" low high
  low=$((value & 255))
  high=$((value >> 8))
  if [[ $value -gt 255 && $high -eq $low ]]; then
    printf '%s\n' mirrored
  else
    printf '%s\n' standard
  fi
}

__ddc_wire_code() {
  local style="$1" byte="$2"
  if [[ $style == mirrored ]]; then
    printf '%s\n' $(( (byte << 8) | byte ))
  else
    printf '%s\n' "$byte"
  fi
}

# Shallow checkout of DDC_REPO at DDC_M1DDC_COMMIT in DDC_SRC_DIR. Nothing to do
# when it is already there.
__ddc_checkout() {
  local commit="$DDC_M1DDC_COMMIT" have
  if [[ ! $commit =~ ^[0-9a-f]{40}$ ]]; then
    echo "DDC_M1DDC_COMMIT must be a full 40-character commit id, not '${commit}'." >&2
    return 1
  fi
  if [[ -d $DDC_SRC_DIR/.git ]]; then
    have="$(git -C "$DDC_SRC_DIR" rev-parse HEAD 2>/dev/null)" || have=""
    [[ $have == "$commit" ]] && return 0
  else
    git init -q "$DDC_SRC_DIR" || return 1
  fi
  git -C "$DDC_SRC_DIR" fetch -q --depth 1 "$DDC_REPO" "$commit" || return 1
  git -C "$DDC_SRC_DIR" checkout -q --detach FETCH_HEAD || return 1
  [[ "$(git -C "$DDC_SRC_DIR" rev-parse HEAD)" == "$commit" ]]
}

# False when setup's own m1ddc checkout is on another commit than the pin.
# An m1ddc you installed yourself (on PATH, no checkout here) counts as current.
__ddc_src_current() {
  local have
  [[ ${DDC_BACKEND:-} == m1ddc ]] || return 0
  [[ -d $DDC_SRC_DIR/.git ]] || return 0
  have="$(git -C "$DDC_SRC_DIR" rev-parse HEAD 2>/dev/null)" || return 1
  [[ $have == "$DDC_M1DDC_COMMIT" ]]
}

__ddc_install_m1ddc() {
  if ! command -v git >/dev/null 2>&1; then
    echo "git is not installed." >&2
    return 1
  fi
  if ! command -v clang >/dev/null 2>&1; then
    echo "clang is missing. Run: xcode-select --install" >&2
    echo "When that finishes, run ddc.setup again." >&2
    return 1
  fi
  mkdir -p "$DDC_BIN_DIR" "$(dirname "$DDC_SRC_DIR")"
  __ddc_checkout || return 1
  make -C "$DDC_SRC_DIR" || return 1
  cp "$DDC_SRC_DIR/m1ddc" "$DDC_BIN_DIR/m1ddc" || return 1
  chmod +x "$DDC_BIN_DIR/m1ddc"
  __ddc_bin_works
}

# Monitors connected now. Fills DDC_FOUND_*. Order is name, then serial.
# Portrait is a note. It does not choose a number.
__ddc_discover() {
  local name rot serial value
  local -a rows=()
  declare -A rot_of=()
  DDC_FOUND_SERIAL=()
  DDC_FOUND_NAME=()
  DDC_FOUND_NOTE=()
  DDC_FOUND_STYLE=()
  DDC_FOUND_NOW=()

  while IFS=$'\t' read -r name rot; do
    [[ -n $name ]] || continue
    rot_of["$name"]="$rot"
  done < <(__ddc_macos_displays)

  while IFS=$'\t' read -r serial name; do
    [[ -n $serial && $serial != "(null)" && -n $name ]] || continue
    rows+=("${name}"$'\t'"${serial}")
  done < <(__ddc_displays)

  [[ ${#rows[@]} -gt 0 ]] || return 0
  while IFS=$'\t' read -r name serial; do
    [[ -n $serial && -n $name ]] || continue
    rot="${rot_of[$name]:-}"
    DDC_FOUND_NAME+=("$name")
    DDC_FOUND_SERIAL+=("$serial")
    if [[ $rot == 90 || $rot == 270 ]]; then
      DDC_FOUND_NOTE+=("portrait")
    else
      DDC_FOUND_NOTE+=("")
    fi
    if value="$(__ddc_read_input "$serial")"; then
      DDC_FOUND_STYLE+=("$(__ddc_style_of "$value")")
      DDC_FOUND_NOW+=("$(__ddc_label "$value")")
    else
      DDC_FOUND_STYLE+=("standard")
      DDC_FOUND_NOW+=("no reply")
    fi
  done < <(printf '%s\n' "${rows[@]}" | sort -t $'\t' -k1,1 -k2,2)
}

__ddc_print_found() {
  local i note
  for i in "${!DDC_FOUND_SERIAL[@]}"; do
    note=""
    [[ -n ${DDC_FOUND_NOTE[$i]} ]] && note=", ${DDC_FOUND_NOTE[$i]}"
    printf '  %s (%s%s)\n' "${DDC_FOUND_NAME[$i]}" "${DDC_FOUND_SERIAL[$i]}" "$note" >&2
  done
}

# Prints the index of the monitor whose serial or product name is $1.
__ddc_match_found() {
  local key="$1" i hits=0 hit="" lkey lname
  for i in "${!DDC_FOUND_SERIAL[@]}"; do
    if [[ ${DDC_FOUND_SERIAL[$i]} == "$key" ]]; then
      printf '%s\n' "$i"
      return 0
    fi
  done
  for i in "${!DDC_FOUND_NAME[@]}"; do
    if [[ ${DDC_FOUND_NAME[$i]} == "$key" ]]; then
      hits=$((hits + 1))
      hit="$i"
    fi
  done
  if [[ $hits -eq 0 ]]; then
    lkey="$(printf '%s' "$key" | tr '[:upper:]' '[:lower:]')"
    for i in "${!DDC_FOUND_NAME[@]}"; do
      lname="$(printf '%s' "${DDC_FOUND_NAME[$i]}" | tr '[:upper:]' '[:lower:]')"
      if [[ $lname == "$lkey" ]]; then
        hits=$((hits + 1))
        hit="$i"
      fi
    done
  fi
  if [[ $hits -eq 1 ]]; then
    printf '%s\n' "$hit"
    return 0
  fi
  if [[ $hits -gt 1 ]]; then
    __DDC_REASON="'${key}' matches more than one monitor. Use the serial."
    return 2
  fi
  return 1
}

__ddc_write_assigned() {
  local i tmp
  local -a lines=()
  for i in "${!DDC_FOUND_SERIAL[@]}"; do
    lines+=("${DDC_ASSIGN[$i]}"$'\t'"${DDC_FOUND_SERIAL[$i]}"$'\t'"${DDC_FOUND_STYLE[$i]}"$'\t'"${DDC_FOUND_NAME[$i]}")
  done
  mkdir -p "$(dirname "$DDC_CONFIG")"
  tmp="$(mktemp "${DDC_CONFIG}.XXXXXX")" || return 1
  # mktemp creates the file. noclobber makes a plain > refuse that file.
  {
    printf '%s\n' "# Written by ddc.setup on this machine. Re-run ddc.setup to change the numbers."
    printf '%s\n' "# number, serial, style, name. You choose the numbers."
    printf '%s\n' "${lines[@]}" | sort -n
  } >| "$tmp" || {
    rm -f "$tmp"
    return 1
  }
  mv -f "$tmp" "$DDC_CONFIG"
  __ddc_load_config
}

__ddc_apply_tokens() {
  local token num key idx rc i missing=""
  declare -A used=()
  DDC_ASSIGN=()
  for i in "${!DDC_FOUND_SERIAL[@]}"; do
    DDC_ASSIGN[$i]=""
  done
  for token in "$@"; do
    if [[ ! $token =~ ^([1-9][0-9]*)=(.+)$ ]]; then
      __DDC_REASON="Bad assignment '${token}'. Use a number, then =, then the serial or the product name."
      return 1
    fi
    num="${BASH_REMATCH[1]}"
    key="${BASH_REMATCH[2]}"
    if [[ -n ${used[$num]:-} ]]; then
      __DDC_REASON="Number ${num} is used more than once."
      return 1
    fi
    idx="$(__ddc_match_found "$key")"
    rc=$?
    if [[ $rc -ne 0 ]]; then
      if [[ $rc -ne 2 ]]; then
        __DDC_REASON="No monitor matches '${key}'."
        __ddc_print_found
      fi
      return 1
    fi
    if [[ -n ${DDC_ASSIGN[$idx]} ]]; then
      __DDC_REASON="${DDC_FOUND_NAME[$idx]} is assigned more than once."
      return 1
    fi
    DDC_ASSIGN[$idx]="$num"
    used[$num]=1
  done
  for i in "${!DDC_FOUND_SERIAL[@]}"; do
    if [[ -z ${DDC_ASSIGN[$i]} ]]; then
      missing+="${DDC_FOUND_NAME[$i]} (${DDC_FOUND_SERIAL[$i]}) "
    fi
  done
  if [[ -n $missing ]]; then
    __DDC_REASON="Still need a number for: ${missing% }"
    return 1
  fi
  __ddc_write_assigned
}

__ddc_ask_number() {
  local prompt="$1" default="${2:-}" answer
  [[ -n $default ]] && prompt+=" [${default}]"
  while true; do
    printf '%s' "${prompt}: " >/dev/tty
    if ! IFS= read -r answer </dev/tty; then
      printf '\n' >/dev/tty
      return 1
    fi
    if [[ -z $answer ]]; then
      if [[ -n $default ]]; then
        printf '%s\n' "$default"
        return 0
      fi
      printf '%s\n' "Enter a positive whole number." >/dev/tty
      continue
    fi
    if [[ ! $answer =~ ^[1-9][0-9]*$ ]]; then
      printf '%s\n' "Enter a positive whole number." >/dev/tty
      continue
    fi
    printf '%s\n' "$answer"
    return 0
  done
}

# Delete the saved numbers only after a warning and an explicit yes.
__ddc_confirm_reset() {
  local answer
  if [[ ! -f $DDC_CONFIG ]]; then
    printf '%s\n' "No monitor numbers are saved on this machine."
    return 0
  fi
  if ! { : >/dev/tty; } 2>/dev/null; then
    __ddc_err "No terminal, so the warning cannot be shown. Run ddc.setup --reset from a terminal."
    return 1
  fi
  printf '%b\n' "$(__ddc_c CHIEF_COLOR_YELLOW)Warning:$(__ddc_c CHIEF_NO_COLOR) This deletes the monitor numbers saved on this machine." >/dev/tty
  printf '%s\n' "  The installed tool stays." >/dev/tty
  printf '%b\n' "  $(__ddc_c CHIEF_COLOR_CYAN)Yes$(__ddc_c CHIEF_NO_COLOR); deletes the saved numbers." >/dev/tty
  printf '%b\n' "  $(__ddc_c CHIEF_COLOR_CYAN)No$(__ddc_c CHIEF_NO_COLOR); leaves them." >/dev/tty
  while true; do
    printf '%b' "  $(__ddc_c CHIEF_COLOR_BLUE)Delete the saved monitor numbers$(__ddc_c CHIEF_NO_COLOR) $(__ddc_c CHIEF_COLOR_CYAN)[no]$(__ddc_c CHIEF_NO_COLOR): " >/dev/tty
    if ! IFS= read -r answer </dev/tty; then
      printf '\n' >/dev/tty
      return 1
    fi
    [[ -z $answer ]] && answer="no"
    answer="$(printf '%s' "$answer" | tr '[:upper:]' '[:lower:]')"
    case "$answer" in
      y|yes)
        rm -f "$DDC_CONFIG"
        __ddc_load_config || true
        __ddc_ok "Saved monitor numbers deleted. Run ddc.setup to number them again."
        return 0
        ;;
      n|no)
        printf '%s\n' "  Left the saved numbers in place." >/dev/tty
        return 0
        ;;
      *) printf '%s\n' "  Type yes or no." >/dev/tty ;;
    esac
  done
}

# Save DDC_CONFIG from the monitors connected right now.
# With arguments, each one is n=serial or n=name. With none, ask on the terminal.
__ddc_number_monitors() {
  local i num default detail
  declare -A old_id=()
  declare -A used=()
  local why=""
  __ddc_discover
  if [[ ${#DDC_FOUND_SERIAL[@]} -eq 0 ]]; then
    why="$__DDC_REASON"
    __DDC_REASON="${why:-No external DDC monitors found. Connect one with DDC/CI on, then run ddc.setup again.}"
    return 1
  fi
  if [[ $# -gt 0 ]]; then
    __ddc_apply_tokens "$@"
    return $?
  fi
  if ! { : >/dev/tty; } 2>/dev/null; then
    __DDC_REASON="No numbers given, and this is not a terminal. Pass them: ddc.setup 1=SERIAL 2=SERIAL"
    __ddc_print_found
    return 1
  fi

  if __ddc_load_config; then
    for i in "${!DDC_ID[@]}"; do
      old_id["${DDC_SERIAL[$i]}"]="${DDC_ID[$i]}"
    done
  fi

  local count="${#DDC_FOUND_SERIAL[@]}" word="monitors"
  [[ $count -eq 1 ]] && word="monitor"
  printf '%s\n' "Setup detected ${count} external ${word} on this computer. DDC/CI needs to be on. A line that says no reply is not answering. Give each one a number." >/dev/tty
  printf '%b\n' "  $(__ddc_c CHIEF_COLOR_CYAN)Enter$(__ddc_c CHIEF_NO_COLOR); keeps the number it already has." >/dev/tty
  DDC_ASSIGN=()
  for i in "${!DDC_FOUND_SERIAL[@]}"; do
    detail="${DDC_FOUND_SERIAL[$i]}"
    [[ -n ${DDC_FOUND_NOTE[$i]} ]] && detail+=", ${DDC_FOUND_NOTE[$i]}"
    detail+=", now ${DDC_FOUND_NOW[$i]}"
    default="${old_id[${DDC_FOUND_SERIAL[$i]}]:-}"
    if [[ -n $default && -n ${used[$default]:-} ]]; then
      default=""
    fi
    while true; do
      if ! num="$(__ddc_ask_number "Number for ${DDC_FOUND_NAME[$i]} (${detail})" "$default")"; then
        __DDC_REASON="Stopped before every monitor had a number."
        return 1
      fi
      if [[ -n ${used[$num]:-} ]]; then
        printf '%s\n' "${num} is already ${used[$num]}. Pick another number." >/dev/tty
        default=""
        continue
      fi
      break
    done
    DDC_ASSIGN[$i]="$num"
    used[$num]="${DDC_FOUND_NAME[$i]}"
  done
  __ddc_write_assigned
}

__ddc_ready() {
  if ! __ddc_use_backend; then
    return 1
  fi
  if ! __ddc_tool_works; then
    if [[ $DDC_BACKEND == winddcutil ]]; then
      __ddc_err "winddcutil.exe is not installed. Run ddc.setup"
    else
      __ddc_err "m1ddc is not installed. Run ddc.setup"
    fi
    return 1
  fi
  if ! __ddc_load_config; then
    __ddc_err "No monitors numbered on this machine yet. Run ddc.setup"
    return 1
  fi
  if [[ $DDC_BACKEND == winddcutil ]]; then
    __ddc_winddcutil_cache_refresh
  fi
}

__ddc_show() {
  local i value label
  __ddc_load_config || return 1
  printf '%s\n' "Current input"
  for i in "${!DDC_ID[@]}"; do
    if value="$(__ddc_read_input "${DDC_SERIAL[$i]}")"; then
      label="$(__ddc_label "$value")"
    else
      label="no reply"
    fi
    printf '%s  %-16s %-14s current input: %s\n' "${DDC_ID[$i]}" "${DDC_NAME[$i]}" "(${DDC_SERIAL[$i]})" "$label"
    printf '   %s\n' "$(__ddc_picture_line "${DDC_SERIAL[$i]}")"
  done
}

__ddc_list_inputs() {
  local i inputs
  __ddc_load_config || return 1
  for i in "${!DDC_ID[@]}"; do
    inputs="$(__ddc_inputs_for "${DDC_NAME[$i]}")"
    printf '%s  %s (%s)\n' "${DDC_ID[$i]}" "${DDC_NAME[$i]}" "${DDC_SERIAL[$i]}"
    printf '   inputs: %s\n' "${inputs// /, }"
  done
}

__ddc_list_phrase() {
  local i phrase=""
  __ddc_load_config || return 1
  for i in "${!DDC_ID[@]}"; do
    [[ -n $phrase ]] && phrase+=", "
    phrase+="${DDC_ID[$i]} ${DDC_NAME[$i]}"
  done
  printf '%s\n' "$phrase"
}

function ddc.help() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [command]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
List the ddc commands, or show one command.
Turn it on with chief.plugin enable contrib.ddc, then run ddc.setup.
ddc.help setup prints the same text as ddc.setup -?.
The lists below name the monitor you need and the tool setup installs.
Runs on Apple Silicon Macs and on WSL. Not on an Intel Mac, and not on native Linux yet.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  command         setup, status, input, or sync. Omit it to list every command.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_GREEN}Prerequisites:${CHIEF_NO_COLOR}
  DDC/CI monitor  An external monitor with DDC/CI on. The built-in display is ignored. ddc.setup detects the ones this computer can see.
  git             Apple Silicon, to download m1ddc.
  clang           Apple Silicon. Run xcode-select --install. Setup does not install clang.
  curl            WSL, to download winddcutil.exe.

${CHIEF_COLOR_GREEN}Installed by setup:${CHIEF_NO_COLOR}
  m1ddc           Apple Silicon. https://github.com/waydabber/m1ddc by waydabber. Installed into ~/.local/bin.
  winddcutil      WSL. https://github.com/scottaxcell/winddcutil by scottaxcell. Downloaded into the Windows user profile. WSL runs that file.

${CHIEF_COLOR_GREEN}Tested:${CHIEF_NO_COLOR}
  macOS           Apple Silicon. Dell P2725QE and Dell S2725QC.

${CHIEF_COLOR_GREEN}Not used:${CHIEF_NO_COLOR}
  ddcutil         Linux, when the monitors are plugged into that machine. https://www.ddcutil.com/ by Sanford Rockowitz. Not available yet. Not offered on a Mac. In WSL it cannot see the monitors, because they are plugged into Windows.

${CHIEF_COLOR_GREEN}Commands:${CHIEF_NO_COLOR}
  ddc.setup       Install the tool, detect external monitors, then you number them. ddc.setup --reset deletes the saved numbers after a warning
  ddc.status      Show the current input, brightness, contrast, and color
  ddc.input       Read or switch one monitor, or list the inputs it accepts
  ddc.sync        Copy monitor 1's brightness, contrast, and color onto the others

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  ddc.help
  ddc.help setup
  ddc.setup
"
  local arg="${1:-}"
  if [[ -z $arg || $arg == "-?" || $arg == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return 0
  fi
  case "$arg" in
    setup|reset) ddc.setup -? ;;
    status) ddc.status -? ;;
    input) ddc.input -? ;;
    sync) ddc.sync -? ;;
    *)
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} No help for '${arg}'. Try: ddc.help" >&2
      return 1
      ;;
  esac
}

function ddc.setup() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [--build|--reset] [n=serial]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Install the tool for this host, detect external monitors, and ask you to number them.
The built-in display is ignored. A line that says no reply is not answering.
Enter; keeps a number already saved for that serial.
Numbers stay on this machine.
ddc.setup --reset warns, then deletes those numbers only after yes. The installed tool stays.
See ddc.help for the tool each host uses.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  n=serial        Number for one monitor. The value is its serial, or a product name that matches one monitor.
  reset           Same as --reset

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  --build         Build m1ddc again even when it is already installed. Uses the pinned commit (DDC_M1DDC_COMMIT); downloads it only when the checkout is on another commit
  --reset         Delete the saved monitor numbers. Warns first and requires yes. The installed tool stays
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  ddc.setup
  ddc.setup 1=ABC123 2=DEF456
  ddc.setup --build
  ddc.setup --reset
  ddc.setup reset
"
  local build=false reset=false arg
  local -a assigns=()
  while [[ $# -gt 0 ]]; do
    arg="$1"
    case "$arg" in
      '-?'|--help)
        __chief_help_print "${USAGE}"
        return 0
        ;;
      --build) build=true ;;
      --reset|reset) reset=true ;;
      *=*) assigns+=("$arg") ;;
      *)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $arg" >&2
        __chief_help_print "${USAGE}"
        return 1
        ;;
    esac
    shift
  done
  if $reset; then
    if $build || [[ ${#assigns[@]} -gt 0 ]]; then
      __ddc_err "--reset does not take other options."
      return 1
    fi
    __ddc_confirm_reset
    return
  fi
  if ! __ddc_use_backend; then
    return 1
  fi
  # Setup always looks at the monitors connected now.
  __DDC_WROWS=""
  __DDC_WROWS_AT=""

  local steps=false
  declare -F __chief_steps_begin >/dev/null 2>&1 && steps=true

  local tool
  tool="$(__ddc_tool_label)"
  if $steps; then
    __chief_steps_begin "Setting up ddc" "$tool" "Number monitors"
    __chief_steps_start
  else
    printf '%s\n' "Setting up ddc"
  fi

  if ! $build && __ddc_tool_works && __ddc_src_current; then
    if $steps; then
      __chief_steps_skip "already installed"
    else
      __ddc_ok "$tool already installed"
    fi
  else
    if $steps; then
      if __chief_steps_exec __ddc_install_tool; then
        __chief_steps_done "$tool"
      else
        __chief_steps_show_log
        printf '%s\n' "    ddc.help"
        __chief_steps_fail "not installed"
        return 1
      fi
    else
      if __ddc_install_tool; then
        __ddc_ok "installed $tool"
      else
        __ddc_err "$tool was not installed. (see ddc.help)"
        return 1
      fi
    fi
  fi

  if ! __ddc_number_monitors "${assigns[@]}"; then
    if $steps; then
      __chief_steps_start
      __chief_steps_fail "not numbered" "$__DDC_REASON"
    else
      __ddc_err "$__DDC_REASON"
    fi
    return 1
  fi

  local phrase
  phrase="$(__ddc_list_phrase)"
  if $steps; then
    __chief_steps_start
    __chief_steps_done "$phrase"
    __chief_steps_end "Ready" "ddc.status" "ddc.input 1 usbc" "ddc.help"
  else
    __ddc_ok "$phrase"
    printf '%s\n' "Ready. Try: ddc.status"
  fi
}

function ddc.status() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Show the input each numbered monitor is using right now, and its brightness, contrast, and color gains. On WSL the color preset is included. For the list of ports, run ddc.input. 'no reply' means that screen is not answering this computer, often because it is showing another computer.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  ddc.status
"
  if [[ ${1:-} == "-?" || ${1:-} == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return 0
  fi
  if [[ $# -ne 0 ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown argument: $1" >&2
    __chief_help_print "${USAGE}"
    return 1
  fi
  __ddc_ready || return 1
  __ddc_show
}

function ddc.input() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [-l|--list|status] [<n> [input]]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
With no arguments, list each monitor and the inputs it accepts. -l, --list, and status do the same. With a number, show that monitor's current input. With a number and an input, switch it. This computer can change a monitor only while that monitor is showing it. Every monitor lists the same names this plugin can send. The monitor may not have every port.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  n               Monitor number from ddc.status
  input           usbc, hdmi, hdmi2, dp, or a number sent as-is
  status          Same as --list

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -l, --list      List each monitor and the inputs it accepts
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  ddc.input
  ddc.input -l
  ddc.input status
  ddc.input 1
  ddc.input 1 usbc
  ddc.input 2 hdmi
"
  local mon="${1:-}" want="${2:-}" byte code bin out label
  if [[ $mon == "-?" || $mon == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return 0
  fi
  if [[ $mon == "-l" || $mon == "--list" || $mon == "status" ]]; then
    if [[ $# -ne 1 ]]; then
      echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown argument: $2" >&2
      __chief_help_print "${USAGE}"
      return 1
    fi
    __ddc_ready || return 1
    __ddc_list_inputs
    return 0
  fi
  __ddc_ready || return 1
  if [[ $# -eq 0 ]]; then
    __ddc_list_inputs
    return 0
  fi
  if ! __ddc_find "$mon"; then
    __ddc_err "No monitor ${mon}. Run ddc.status to see the numbers on this Mac."
    return 1
  fi
  if [[ $# -eq 1 ]]; then
    if out="$(__ddc_read_input "${DDC_SERIAL[$__ddc_i]}")"; then
      printf '%s  %s  current input: %s\n' "$mon" "${DDC_NAME[$__ddc_i]}" "$(__ddc_label "$out")"
      return 0
    fi
    __ddc_err "Monitor ${mon} did not answer. It may be showing another computer, or DDC/CI is off (Others → DDC/CI → On)."
    return 1
  fi
  if [[ $# -ne 2 ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown argument: $3" >&2
    __chief_help_print "${USAGE}"
    return 1
  fi

  if [[ $want =~ ^[0-9]+$ ]]; then
    code="$want"
    label="$(__ddc_label "$code")"
  else
    byte="$(__ddc_byte "$want")" || {
      __ddc_err "Unknown input '${want}'. Use usbc, hdmi, hdmi2, dp, or a number."
      return 1
    }
    code="$(__ddc_wire_code "${DDC_STYLE[$__ddc_i]}" "$byte")"
    label="$(__ddc_normalize_name "$want")"
  fi

  if out="$(__ddc_set_input "${DDC_SERIAL[$__ddc_i]}" "$code" 2>&1)"; then
    __ddc_ok "Monitor ${mon} (${DDC_NAME[$__ddc_i]}) → ${label}"
    return 0
  fi
  if [[ $out == *"does not exist"* ]]; then
    __ddc_err "Monitor ${mon} (${DDC_NAME[$__ddc_i]}) is not visible to this Mac. It may be showing another computer. Run ddc.setup while it is showing this Mac."
    return 1
  fi
  __ddc_err "Monitor ${mon} did not take '${want}'."
  [[ -n $out ]] && printf '%s\n' "$out" >&2
  return 1
}

function ddc.sync() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [source target]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Copy brightness, contrast, and color from one monitor onto another. With no numbers, monitor 1 is copied onto every other numbered monitor. With two numbers, the first is the monitor to copy and the second is the one that changes. Brightness and contrast are copied, then the red, green, and blue gains. On WSL the color preset is copied too (VCP 0x14, the monitor's color mode). m1ddc on a Mac has no control for that preset, so a Mac copies brightness, contrast, and the three color gains. A monitor that is showing another computer will not answer. See ddc.help

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  source          Number of the monitor to copy.
  target          Number of the monitor that receives those settings.

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -?, --help      Show this help

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  ddc.sync
  ddc.sync 2 1
"
  local src="${1:-}" dst="${2:-}"
  if [[ $src == "-?" || $src == "--help" ]]; then
    __chief_help_print "${USAGE}"
    return 0
  fi
  if [[ $# -gt 2 ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown argument: $3" >&2
    __chief_help_print "${USAGE}"
    return 1
  fi
  if [[ $# -eq 1 ]]; then
    __ddc_err "Name the monitor to copy and the monitor that changes. Example: ddc.sync 2 1"
    return 1
  fi
  __ddc_ready || return 1
  local id rc=0 others=false
  local -a ids=()
  if [[ $# -eq 0 ]]; then
    __ddc_find 1 || {
      __ddc_err "No monitor 1. Run ddc.status to see the numbers, then ddc.sync SOURCE TARGET."
      return 1
    }
    ids=("${DDC_ID[@]}")
    for id in "${ids[@]}"; do
      [[ $id == 1 ]] && continue
      others=true
      __ddc_copy_picture 1 "$id" || rc=1
    done
    if ! $others; then
      __ddc_err "Only monitor 1 is numbered. There is no other monitor to change."
      return 1
    fi
    return "$rc"
  fi
  if [[ $src == "$dst" ]]; then
    __ddc_err "Pick two different monitors."
    return 1
  fi
  __ddc_find "$src" || {
    __ddc_err "No monitor ${src}. Run ddc.status to see the numbers on this machine."
    return 1
  }
  __ddc_find "$dst" || {
    __ddc_err "No monitor ${dst}. Run ddc.status to see the numbers on this machine."
    return 1
  }
  __ddc_copy_picture "$src" "$dst"
}
