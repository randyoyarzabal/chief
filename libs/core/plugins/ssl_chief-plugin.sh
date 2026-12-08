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

# Chief Plugin File: ssl_chief-plugin.sh
# Author: Randy E. Oyarzabal
# Functions and aliases related to SSL/TLS.

# Block interactive execution
if [[ $0 == "${BASH_SOURCE[0]}" ]]; then
  echo "Error: $0 (Chief plugin) must be sourced; not executed interactively."
  exit 1
fi

########################################################################
# Internal helpers (not commands)
########################################################################

# Print an error on stderr.
function __chief_ssl_error() {
  echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} $*" >&2
}

# Fail when an option that takes a value is the last argument.
# Usage: __chief_ssl_need_value <option> <number of remaining args>
function __chief_ssl_need_value() {
  if [[ "$2" -lt 2 ]]; then
    __chief_ssl_error "Option $1 needs a value."
    return 1
  fi
}

# Run openssl without its chatter. On failure, show what it printed on stderr
# and return its exit status.
# Usage: __chief_ssl_openssl <what it is doing> <openssl arguments...>
function __chief_ssl_openssl() {
  local what="$1"
  shift
  local output rc
  output=$(openssl "$@" 2>&1)
  rc=$?
  if [[ $rc -ne 0 ]]; then
    __chief_ssl_error "openssl failed while ${what} (exit ${rc}):"
    [[ -n "$output" ]] && printf '%s\n' "$output" | sed 's/^/  /' >&2
    return $rc
  fi
  return 0
}

# Check numeric inputs before openssl sees them.
function __chief_ssl_check_days() {
  if ! [[ "$1" =~ ^[0-9]+$ ]] || [[ $((10#$1)) -lt 1 ]]; then
    __chief_ssl_error "Days must be a positive whole number (got '$1')."
    return 1
  fi
}

function __chief_ssl_check_keysize() {
  if ! [[ "$1" =~ ^[0-9]+$ ]] || [[ $((10#$1)) -lt 2048 || $((10#$1)) -gt 16384 ]]; then
    __chief_ssl_error "Key size must be a number of bits from 2048 to 16384 (got '$1')."
    return 1
  fi
}

function __chief_ssl_check_country() {
  if [[ -n "$1" && ! "$1" =~ ^[A-Za-z]{2}$ ]]; then
    __chief_ssl_error "Country must be a two-letter code such as US or GB (got '$1')."
    return 1
  fi
}

# Fail when the directory a file will be written to does not exist.
function __chief_ssl_check_dir() {
  local dir
  dir=$(dirname -- "$1")
  if [[ ! -d "$dir" ]]; then
    __chief_ssl_error "Directory not found: $dir"
    return 1
  fi
}

# Private temporary directory (mode 700). The caller removes it.
function __chief_ssl_workdir() {
  local dir="${TMPDIR:-/tmp}"
  mktemp -d "${dir%/}/chief-ssl.XXXXXX"
}

# Escape a value for an openssl config file ($ expands, # starts a comment,
# quotes are removed).
function __chief_ssl_cfg_value() {
  local v="$1"
  v="${v//\\/\\\\}"
  v="${v//\$/\\\$}"
  v="${v//#/\\#}"
  v="${v//\"/\\\"}"
  v="${v//\'/\\\'}"
  printf '%s' "$v"
}

# Trim spaces around a value.
function __chief_ssl_trim() {
  local v="$1"
  v="${v#"${v%%[![:space:]]*}"}"
  v="${v%"${v##*[![:space:]]}"}"
  printf '%s' "$v"
}

# True when the value is an IPv4 address or looks like an IPv6 address.
function __chief_ssl_is_ip() {
  [[ "$1" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ || ( "$1" == *:* && "$1" =~ ^[0-9A-Fa-f:.]+$ ) ]]
}

# Print a certificate's subject as SN=value lines, in order.
function __chief_ssl_subject_fields() {
  openssl x509 -in "$1" -noout -subject -nameopt sep_multiline,sname,utf8 2>/dev/null |
    sed -n '2,$s/^ *//p'
}

# Print the first value of one field from SN=value lines on stdin.
function __chief_ssl_field() {
  local line
  while IFS= read -r line; do
    if [[ "${line%%=*}" == "$1" ]]; then
      printf '%s' "${line#*=}"
      return 0
    fi
  done
  return 1
}

# Write a [dn] config section from SN=value lines on stdin. Empty values are
# skipped. Each line gets a numeric prefix so a field can repeat (two OUs).
function __chief_ssl_write_dn() {
  local i=0 line field value
  echo "[dn]"
  while IFS= read -r line; do
    [[ "$line" == *=* ]] || continue
    field="${line%%=*}"
    value="${line#*=}"
    [[ -z "$field" || -z "$value" ]] && continue
    echo "${i}.${field} = $(__chief_ssl_cfg_value "$value")"
    i=$((i + 1))
  done
}

# The [req] section shared by every config this plugin writes.
function __chief_ssl_write_req() {
  printf '%s\n' "[req]" "distinguished_name = dn" "prompt = no" "utf8 = yes" "string_mask = utf8only" ""
}

# Generate an RSA key that only the owner can read.
# Usage: __chief_ssl_genkey <file> <bits>
function __chief_ssl_genkey() {
  (umask 077 && __chief_ssl_openssl "generating a ${2}-bit RSA key" genrsa -out "$1" "$2") || return 1
  chmod 600 "$1"
}

# True when the key file is passphrase-protected (PKCS#8 or traditional PEM).
function __chief_ssl_key_encrypted() {
  grep -q -e "BEGIN ENCRYPTED PRIVATE KEY" -e "Proc-Type: 4,ENCRYPTED" "$1" 2>/dev/null
}

# True when the private key belongs to the certificate. A passphrase-protected
# key is not checked here, so openssl asks for the passphrase only once, when
# it signs; the verify after signing still catches a wrong key.
# Usage: __chief_ssl_key_matches <cert> <key>
function __chief_ssl_key_matches() {
  local cert_pub key_pub
  if __chief_ssl_key_encrypted "$2"; then
    echo -e "${CHIEF_COLOR_BLUE}Note:${CHIEF_NO_COLOR} $2 is passphrase-protected; openssl will ask for it." >&2
    return 0
  fi
  cert_pub=$(openssl x509 -in "$1" -noout -pubkey 2>/dev/null) || return 1
  key_pub=$(openssl pkey -in "$2" -pubout -passin pass: 2>/dev/null) || return 1
  [[ -n "$cert_pub" && "$cert_pub" == "$key_pub" ]]
}

# Move a finished file from the work directory into place with a mode.
# Usage: __chief_ssl_install <source> <destination> <mode>
function __chief_ssl_install() {
  chmod "$3" "$1" && command mv -f "$1" "$2"
}

# Check the CA pair and sign a leaf certificate. The config must hold [req],
# [dn] and [v3_leaf].
# Usage: __chief_ssl_sign_leaf <workdir> <key> <config> <ca_cert> <ca_key> <days> <out>
function __chief_ssl_sign_leaf() {
  local work="$1" key="$2" config="$3" ca_cert="$4" ca_key="$5" days="$6" out="$7"
  __chief_ssl_openssl "creating the certificate request" \
    req -new -key "$key" -config "$config" -out "$work/request.csr" || return 1
  __chief_ssl_openssl "signing the certificate with $ca_cert" \
    x509 -req -in "$work/request.csr" -CA "$ca_cert" -CAkey "$ca_key" -CAcreateserial \
    -sha256 -days "$days" -extfile "$config" -extensions v3_leaf -out "$out" || return 1
  __chief_ssl_openssl "checking the new certificate against $ca_cert" \
    verify -CAfile "$ca_cert" "$out" || return 1
}

# Check that a CA certificate and key exist and belong together.
# Usage: __chief_ssl_check_ca <ca_cert> <ca_key> <ca_name>
function __chief_ssl_check_ca() {
  if [[ ! -f "$1" || ! -f "$2" ]]; then
    __chief_ssl_error "CA files not found: $1 and $2"
    echo -e "${CHIEF_COLOR_BLUE}Hint:${CHIEF_NO_COLOR} Run 'chief.ssl_create-ca $3' first" >&2
    return 1
  fi
  if ! __chief_ssl_key_matches "$1" "$2"; then
    __chief_ssl_error "$2 is not the key for $1."
    return 1
  fi
}

function chief.ssl_create-ca() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [ca_name] [options]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Create a Certificate Authority (CA) for signing certificates. The CA certificate
is X.509 v3 with basicConstraints CA:TRUE and keyUsage keyCertSign, cRLSign, with
both LibreSSL (macOS) and OpenSSL. The key is written with mode 600.

${CHIEF_COLOR_BLUE}Arguments (all optional):${CHIEF_NO_COLOR}
  ca_name         CA name (default: 'ca' - creates ca-ca.key and ca-ca.crt)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -c, --country CODE      Two-letter country code (default: US)
  -s, --state STATE       State/province (default: CA)
  -l, --city CITY         City/locality (default: San Francisco)
  -o, --org NAME          Organization name (default: \${ca_name} CA)
  -u, --unit NAME         Organizational unit (default: Certificate Authority)
  -e, --email EMAIL       Email address (optional)
  -d, --days DAYS         Validity period in days (default: 3650)
  -k, --keysize SIZE      Key size in bits, 2048 to 16384 (default: 4096)
  -f, --force             Force overwrite existing files
  -?, --help              Show this help

${CHIEF_COLOR_GREEN}Files:${CHIEF_NO_COLOR}
  \${ca_name}-ca.key    CA private key, mode 600 (keep secure!)
  \${ca_name}-ca.crt    CA certificate
  \${ca_name}-ca.srl    Serial number file, written when the CA signs a certificate

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME                           # Creates ca-ca.key, ca-ca.crt with all defaults
  $FUNCNAME mycompany                 # Creates mycompany-ca.key, mycompany-ca.crt
  $FUNCNAME corp -o \"ACME Corp\" -d 7300              # Custom org, 20-year validity
  $FUNCNAME -c GB -s England -l London uk-ca         # UK-based CA
  $FUNCNAME -e admin@company.com -k 2048 dev         # With email, smaller key
  $FUNCNAME production -o \"Prod CA\" -c US -s NY -l NYC -d 1825  # Full production CA
"

  # Set defaults - all optional
  local ca_name="ca"
  local country="US"
  local state="CA"
  local city="San Francisco"
  local org=""
  local unit="Certificate Authority"
  local email=""
  local days="3650"
  local keysize="4096"
  local force=false

  # Parse optional arguments
  while [[ $# -gt 0 ]]; do
    case $1 in
      -c|--country)
        __chief_ssl_need_value "$1" $# || return 1
        country="$2"
        shift 2
        ;;
      -s|--state)
        __chief_ssl_need_value "$1" $# || return 1
        state="$2"
        shift 2
        ;;
      -l|--city)
        __chief_ssl_need_value "$1" $# || return 1
        city="$2"
        shift 2
        ;;
      -o|--org)
        __chief_ssl_need_value "$1" $# || return 1
        org="$2"
        shift 2
        ;;
      -u|--unit)
        __chief_ssl_need_value "$1" $# || return 1
        unit="$2"
        shift 2
        ;;
      -e|--email)
        __chief_ssl_need_value "$1" $# || return 1
        email="$2"
        shift 2
        ;;
      -d|--days)
        __chief_ssl_need_value "$1" $# || return 1
        days="$2"
        shift 2
        ;;
      -k|--keysize)
        __chief_ssl_need_value "$1" $# || return 1
        keysize="$2"
        shift 2
        ;;
      -f|--force)
        force=true
        shift
        ;;
      -\?|--help)
        __chief_help_print "${USAGE}"
        return 0
        ;;
      -*)
        __chief_ssl_error "Unknown option: $1"
        return 1
        ;;
      *)
        ca_name="$1"
        shift
        ;;
    esac
  done

  # Check if OpenSSL is available
  if ! command -v openssl &>/dev/null; then
    __chief_ssl_error "OpenSSL is required but not found."
    return 1
  fi

  __chief_ssl_check_days "$days" || return 1
  __chief_ssl_check_keysize "$keysize" || return 1
  __chief_ssl_check_country "$country" || return 1

  # Set default org if not specified
  if [[ -z "$org" ]]; then
    org="${ca_name##*/} CA"
  fi

  # Define output files
  local key_file="${ca_name}-ca.key"
  local cert_file="${ca_name}-ca.crt"

  __chief_ssl_check_dir "$key_file" || return 1

  # Check existing files
  if [[ (-f "$key_file" || -f "$cert_file") && "$force" != true ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Warning: Files exist. Use -f to overwrite${CHIEF_NO_COLOR}"
    return 1
  fi

  echo -e "${CHIEF_COLOR_BLUE}Creating CA: $ca_name (valid $days days)${CHIEF_NO_COLOR}"

  local work
  if ! work=$(__chief_ssl_workdir); then
    __chief_ssl_error "Cannot create a temporary directory."
    return 1
  fi

  # Explicit config and extensions so the result does not depend on the
  # system openssl.cnf (macOS LibreSSL otherwise makes a v1 cert with no
  # CA extensions).
  {
    __chief_ssl_write_req
    printf '%s\n' "C=$country" "ST=$state" "L=$city" "O=$org" "OU=$unit" "CN=${ca_name##*/} CA" \
      ${email:+"emailAddress=$email"} | __chief_ssl_write_dn
    printf '%s\n' "" "[v3_ca]" \
      "basicConstraints = critical,CA:TRUE" \
      "keyUsage = critical,keyCertSign,cRLSign" \
      "subjectKeyIdentifier = hash" \
      "authorityKeyIdentifier = keyid:always"
  } > "$work/ca.cnf"

  local rc=0
  if __chief_ssl_genkey "$work/ca.key" "$keysize" &&
    __chief_ssl_openssl "creating the CA certificate" \
      req -new -x509 -key "$work/ca.key" -config "$work/ca.cnf" -extensions v3_ca \
      -sha256 -days "$days" -out "$work/ca.crt" &&
    __chief_ssl_install "$work/ca.key" "$key_file" 600 &&
    __chief_ssl_install "$work/ca.crt" "$cert_file" 644; then
    rc=0
  else
    rc=1
  fi
  command rm -rf "$work"

  if [[ $rc -ne 0 ]]; then
    __chief_ssl_error "CA not created."
    return 1
  fi

  echo -e "${CHIEF_COLOR_GREEN}✓ CA created: $key_file, $cert_file${CHIEF_NO_COLOR}"
  echo -e "${CHIEF_COLOR_YELLOW}Next:${CHIEF_NO_COLOR} chief.ssl_create-tls-cert <cert_name> $ca_name"
}

function chief.ssl_create-tls-cert() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <cert_name> [ca_name] [options]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Create a TLS certificate signed by a CA. The certificate always has a Subject
Alternative Name: without --san it is DNS:<cert_name> (or IP:<cert_name> when the
name is an IP address), because browsers and Go reject certificates without one.
The key is written with mode 600.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  cert_name       Name for the certificate (required). The last part of the name
                  is the CN; the whole name is the file path (sub/web -> sub/web.crt)
  ca_name         CA name (default: 'ca' - looks for ca-ca.key and ca-ca.crt)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -c, --country CODE      Two-letter country code (default: the CA's)
  -s, --state STATE       State/province (default: the CA's)
  -l, --city CITY         City/locality (default: the CA's)
  -o, --org NAME          Organization name (default: the CA's)
  -u, --unit NAME         Organizational unit (default: IT Department)
  -e, --email EMAIL       Email address in the subject (required for -t email,
                          which also puts it in the SAN)
  --san DOMAINS           DNS names for the SAN, comma-separated
                          (default: DNS:<cert_name>)
  --ip IPS                IP addresses for the SAN, comma-separated
  -d, --days DAYS         Validity period in days (default: 365)
  -k, --keysize SIZE      Key size in bits, 2048 to 16384 (default: 2048)
  -t, --type TYPE         server (serverAuth), client (clientAuth) or
                          email (emailProtection) (default: server)
  -f, --force             Force overwrite existing files
  -?, --help              Show this help

${CHIEF_COLOR_GREEN}Files:${CHIEF_NO_COLOR}
  \${cert_name}.key    Private key, mode 600
  \${cert_name}.crt    Certificate

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME myserver                          # Server cert, SAN DNS:myserver
  $FUNCNAME webserver mycompany               # Use mycompany-ca.crt / mycompany-ca.key
  $FUNCNAME api --san \"api.example.com,api.test.com\"   # Multi-domain SAN
  $FUNCNAME server --ip \"192.168.1.10,10.0.0.5\"       # With IP addresses
  $FUNCNAME mail -t email -e admin@company.com         # Email certificate
  $FUNCNAME client -t client -o \"Client Dept\"         # Client auth cert
  $FUNCNAME web --san \"*.example.com\" -d 730 -k 4096  # Wildcard, 2yr, 4K key
"

  # Set defaults - all optional except cert_name
  local cert_name=""
  local ca_name="ca"
  local ca_name_given=false
  local country=""
  local state=""
  local city=""
  local org=""
  local unit="IT Department"
  local email=""
  local san_domains=""
  local san_ips=""
  local days="365"
  local keysize="2048"
  local cert_type="server"
  local force=false

  # Parse optional arguments
  while [[ $# -gt 0 ]]; do
    case $1 in
      -c|--country)
        __chief_ssl_need_value "$1" $# || return 1
        country="$2"
        shift 2
        ;;
      -s|--state)
        __chief_ssl_need_value "$1" $# || return 1
        state="$2"
        shift 2
        ;;
      -l|--city)
        __chief_ssl_need_value "$1" $# || return 1
        city="$2"
        shift 2
        ;;
      -o|--org)
        __chief_ssl_need_value "$1" $# || return 1
        org="$2"
        shift 2
        ;;
      -u|--unit)
        __chief_ssl_need_value "$1" $# || return 1
        unit="$2"
        shift 2
        ;;
      -e|--email)
        __chief_ssl_need_value "$1" $# || return 1
        email="$2"
        shift 2
        ;;
      --san)
        __chief_ssl_need_value "$1" $# || return 1
        san_domains="$2"
        shift 2
        ;;
      --ip)
        __chief_ssl_need_value "$1" $# || return 1
        san_ips="$2"
        shift 2
        ;;
      -d|--days)
        __chief_ssl_need_value "$1" $# || return 1
        days="$2"
        shift 2
        ;;
      -k|--keysize)
        __chief_ssl_need_value "$1" $# || return 1
        keysize="$2"
        shift 2
        ;;
      -t|--type)
        __chief_ssl_need_value "$1" $# || return 1
        cert_type="$2"
        shift 2
        ;;
      -f|--force)
        force=true
        shift
        ;;
      -\?|--help)
        __chief_help_print "${USAGE}"
        return 0
        ;;
      -*)
        __chief_ssl_error "Unknown option: $1"
        return 1
        ;;
      *)
        if [[ -z "$cert_name" ]]; then
          cert_name="$1"
        elif [[ "$ca_name_given" == false ]]; then
          ca_name="$1"
          ca_name_given=true
        else
          __chief_ssl_error "Too many arguments: $1"
          return 1
        fi
        shift
        ;;
    esac
  done

  # Only cert_name is required
  if [[ -z "$cert_name" ]]; then
    __chief_ssl_error "Certificate name is required"
    __chief_help_print "${USAGE}"
    return 1
  fi

  # Check if OpenSSL is available
  if ! command -v openssl &>/dev/null; then
    __chief_ssl_error "OpenSSL is required but not found."
    return 1
  fi

  __chief_ssl_check_days "$days" || return 1
  __chief_ssl_check_keysize "$keysize" || return 1
  __chief_ssl_check_country "$country" || return 1

  local key_usage="critical,digitalSignature,keyEncipherment"
  local ext_key_usage
  case "$cert_type" in
    server) ext_key_usage="serverAuth" ;;
    client) ext_key_usage="clientAuth" ;;
    email)
      ext_key_usage="emailProtection"
      if [[ -z "$email" ]]; then
        __chief_ssl_error "-t email needs -e <address>."
        return 1
      fi
      ;;
    *)
      __chief_ssl_error "Unknown certificate type: $cert_type (use server, client or email)"
      return 1
      ;;
  esac

  # Check CA files exist and belong together
  local ca_key="${ca_name}-ca.key"
  local ca_cert="${ca_name}-ca.crt"
  __chief_ssl_check_ca "$ca_cert" "$ca_key" "$ca_name" || return 1

  # Define output files
  local key_file="${cert_name}.key"
  local cert_file="${cert_name}.crt"
  local cn="${cert_name##*/}"

  __chief_ssl_check_dir "$key_file" || return 1

  # Check existing files
  if [[ (-f "$key_file" || -f "$cert_file") && "$force" != true ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Warning: Files exist. Use -f to overwrite${CHIEF_NO_COLOR}"
    return 1
  fi

  # Inherit location and organization from the CA when not given
  local ca_fields
  ca_fields=$(__chief_ssl_subject_fields "$ca_cert")
  [[ -z "$country" ]] && country=$(__chief_ssl_field C <<< "$ca_fields")
  [[ -z "$state" ]] && state=$(__chief_ssl_field ST <<< "$ca_fields")
  [[ -z "$city" ]] && city=$(__chief_ssl_field L <<< "$ca_fields")
  [[ -z "$org" ]] && org=$(__chief_ssl_field O <<< "$ca_fields")

  # Subject Alternative Names
  local -a san=()
  local item
  local -a items=()
  if [[ -n "$san_domains" ]]; then
    IFS=',' read -ra items <<< "$san_domains"
    for item in "${items[@]}"; do
      item=$(__chief_ssl_trim "$item")
      [[ -z "$item" ]] && continue
      if ! [[ "$item" =~ ^[A-Za-z0-9*_.-]+$ ]]; then
        __chief_ssl_error "Not a DNS name: '$item' (use --ip for IP addresses)"
        return 1
      fi
      san+=("DNS:$item")
    done
  elif __chief_ssl_is_ip "$cn"; then
    san+=("IP:$cn")
  elif [[ "$cn" =~ ^[A-Za-z0-9*_.-]+$ ]]; then
    san+=("DNS:$cn")
  else
    __chief_ssl_error "'$cn' is not a DNS name, so it cannot be the default SAN. Give --san."
    return 1
  fi
  if [[ -n "$san_ips" ]]; then
    IFS=',' read -ra items <<< "$san_ips"
    for item in "${items[@]}"; do
      item=$(__chief_ssl_trim "$item")
      [[ -z "$item" ]] && continue
      if ! __chief_ssl_is_ip "$item"; then
        __chief_ssl_error "Not an IP address: $item"
        return 1
      fi
      [[ " ${san[*]} " == *" IP:$item "* ]] || san+=("IP:$item")
    done
  fi
  [[ "$cert_type" == "email" ]] && san+=("email:$(__chief_ssl_cfg_value "$email")")

  local san_line
  san_line=$(IFS=','; echo "${san[*]}")

  echo -e "${CHIEF_COLOR_BLUE}Creating certificate: $cert_name (valid $days days)${CHIEF_NO_COLOR}"

  local work
  if ! work=$(__chief_ssl_workdir); then
    __chief_ssl_error "Cannot create a temporary directory."
    return 1
  fi

  {
    __chief_ssl_write_req
    printf '%s\n' "C=$country" "ST=$state" "L=$city" "O=$org" "OU=$unit" "CN=$cn" \
      ${email:+"emailAddress=$email"} | __chief_ssl_write_dn
    printf '%s\n' "" "[v3_leaf]" \
      "basicConstraints = critical,CA:FALSE" \
      "keyUsage = $key_usage" \
      "extendedKeyUsage = $ext_key_usage" \
      "subjectAltName = $san_line" \
      "subjectKeyIdentifier = hash" \
      "authorityKeyIdentifier = keyid,issuer"
  } > "$work/cert.cnf"

  local rc=0
  if __chief_ssl_genkey "$work/cert.key" "$keysize" &&
    __chief_ssl_sign_leaf "$work" "$work/cert.key" "$work/cert.cnf" "$ca_cert" "$ca_key" "$days" "$work/cert.crt" &&
    __chief_ssl_install "$work/cert.key" "$key_file" 600 &&
    __chief_ssl_install "$work/cert.crt" "$cert_file" 644; then
    rc=0
  else
    rc=1
  fi
  command rm -rf "$work"

  if [[ $rc -ne 0 ]]; then
    __chief_ssl_error "Certificate not created."
    return 1
  fi

  echo -e "${CHIEF_COLOR_GREEN}✓ Certificate created: $key_file, $cert_file${CHIEF_NO_COLOR}"
  echo -e "${CHIEF_COLOR_BLUE}SAN:${CHIEF_NO_COLOR} ${san_line//,/, }"
  echo -e "${CHIEF_COLOR_YELLOW}Next:${CHIEF_NO_COLOR} chief.ssl_view-cert $cert_file"
}

function chief.ssl_view-cert() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [options] <certificate_file>

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
View and analyze SSL/TLS certificate files with detailed information display.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  certificate_file  Path to certificate file (.pem, .crt, .cer, etc.)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -s, --subject     Show only certificate subject information
  -i, --issuer      Show only certificate issuer information
  -d, --dates       Show only validity dates (not before/after)
  -c, --chain       Show certificate chain if available
  -e, --extended    Show extended certificate details (serial, fingerprints, key info)
  -r, --raw         Show raw certificate text without parsing
  -?, --help        Show this help

${CHIEF_COLOR_GREEN}Features:${CHIEF_NO_COLOR}
- Displays certificate subject, issuer, and validity dates
- Shows certificate fingerprints and serial number
- Handles certificate bundles with multiple certificates
- Supports various certificate formats (PEM, DER via automatic conversion)

${CHIEF_COLOR_MAGENTA}Information Displayed:${CHIEF_NO_COLOR}
- Subject: Certificate owner details (CN, O, OU, etc.)
- Issuer: Certificate Authority information
- Validity: Not valid before/after dates
- Serial Number: Unique certificate identifier
- Fingerprints: SHA1 and SHA256 hashes
- Extensions: Subject Alternative Names, Key Usage, etc.

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME cert.pem                    # View full certificate details
  $FUNCNAME -s cert.pem                 # Show only subject info
  $FUNCNAME -i cert.pem                 # Show only issuer info
  $FUNCNAME -d cert.pem                 # Show only validity dates
  $FUNCNAME -c bundle.pem               # Show certificate chain
  $FUNCNAME -r cert.pem                 # Show raw certificate text
"

  # Check if OpenSSL is available
  if ! command -v openssl &>/dev/null; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} OpenSSL is required but not found."
    echo -e "${CHIEF_COLOR_YELLOW}Install:${CHIEF_NO_COLOR}"
    echo "  macOS: brew install openssl"
    echo "  Linux: Use your package manager (apt install openssl, yum install openssl, etc.)"
    return 1
  fi

  local show_subject=false
  local show_issuer=false
  local show_dates=false
  local show_chain=false
  local show_extended=false
  local show_raw=false
  local cert_file=""

  # Parse options
  while [[ $# -gt 0 ]]; do
    case $1 in
      -s|--subject)
        show_subject=true
        shift
        ;;
      -i|--issuer)
        show_issuer=true
        shift
        ;;
      -d|--dates)
        show_dates=true
        shift
        ;;
      -c|--chain)
        show_chain=true
        shift
        ;;
      -e|--extended)
        show_extended=true
        shift
        ;;
      -r|--raw)
        show_raw=true
        shift
        ;;
      -\?|--help)
        __chief_help_print "${USAGE}"
        return 0
        ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $1"
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        if [[ -z "$cert_file" ]]; then
          cert_file="$1"
        else
          echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Multiple certificate files specified. Only one file allowed."
          __chief_help_print "${USAGE}"
          return 1
        fi
        shift
        ;;
    esac
  done

  # Validate certificate file
  if [[ -z "$cert_file" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Certificate file is required"
    __chief_help_print "${USAGE}"
    return 1
  fi

  if [[ ! -f "$cert_file" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Certificate file not found: $cert_file"
    return 1
  fi

  if [[ ! -r "$cert_file" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Cannot read certificate file: $cert_file"
    return 1
  fi

  # DER file: convert to PEM in a private temp file and show that instead
  if ! grep -q "BEGIN CERTIFICATE" "$cert_file" 2>/dev/null; then
    local der_work rc
    if ! der_work=$(__chief_ssl_workdir); then
      __chief_ssl_error "Cannot create a temporary directory."
      return 1
    fi
    if ! openssl x509 -inform DER -in "$cert_file" -out "$der_work/cert.pem" >/dev/null 2>&1; then
      command rm -rf "$der_work"
      __chief_ssl_error "No certificate found in $cert_file (not PEM or DER)."
      return 1
    fi
    local -a view_flags=()
    [[ "$show_subject" == true ]] && view_flags+=(-s)
    [[ "$show_issuer" == true ]] && view_flags+=(-i)
    [[ "$show_dates" == true ]] && view_flags+=(-d)
    [[ "$show_chain" == true ]] && view_flags+=(-c)
    [[ "$show_extended" == true ]] && view_flags+=(-e)
    [[ "$show_raw" == true ]] && view_flags+=(-r)
    # Read by the call below (dynamic scope) so it shows the user's file name
    local __chief_ssl_view_label="$cert_file (DER, converted to PEM)"
    chief.ssl_view-cert "${view_flags[@]}" "$der_work/cert.pem"
    rc=$?
    command rm -rf "$der_work"
    return $rc
  fi

  echo -e "${CHIEF_COLOR_BLUE}Analyzing certificate:${CHIEF_NO_COLOR} ${__chief_ssl_view_label:-$cert_file}"
  echo ""

  # Show raw certificate if requested
  if [[ "$show_raw" == true ]]; then
    openssl x509 -in "$cert_file" -text -noout | less
    return
  fi

  # Show certificate chain if requested
  if [[ "$show_chain" == true ]]; then
    echo -e "${CHIEF_COLOR_CYAN}Certificate Chain:${CHIEF_NO_COLOR}"
    openssl crl2pkcs7 -nocrl -certfile "$cert_file" | openssl pkcs7 -print_certs -text -noout | less
    return
  fi

  # Show specific information based on options
  if [[ "$show_subject" == true ]]; then
    echo -e "${CHIEF_COLOR_CYAN}Subject:${CHIEF_NO_COLOR}"
    openssl x509 -in "$cert_file" -noout -subject
    return
  fi

  if [[ "$show_issuer" == true ]]; then
    echo -e "${CHIEF_COLOR_CYAN}Issuer:${CHIEF_NO_COLOR}"
    openssl x509 -in "$cert_file" -noout -issuer
    return
  fi

  if [[ "$show_dates" == true ]]; then
    echo -e "${CHIEF_COLOR_CYAN}Validity Dates:${CHIEF_NO_COLOR}"
    openssl x509 -in "$cert_file" -noout -dates
    return
  fi

  # Default: Show comprehensive certificate information
  # Check how many certificates are in the file
  local cert_count
  # grep -c prints 0 and exits 1 when nothing matches; don't add a second 0
  cert_count=$(grep -c "BEGIN CERTIFICATE" "$cert_file" 2>/dev/null)
  [[ "$cert_count" =~ ^[0-9]+$ ]] || cert_count=0

  if [[ "$cert_count" -eq 0 ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} No certificates found in file"
    return 1
  elif [[ "$cert_count" -eq 1 ]]; then
    echo -e "${CHIEF_COLOR_CYAN}Certificate Information:${CHIEF_NO_COLOR}"
    __chief_ssl_show_single_cert_info "$cert_file" "$show_extended"
  else
    echo -e "${CHIEF_COLOR_CYAN}Certificate Chain Information (${cert_count} certificates):${CHIEF_NO_COLOR}"
    echo ""
    
    # Extract and process each certificate individually
    local temp_dir
    temp_dir=$(__chief_ssl_workdir) || { __chief_ssl_error "Cannot create a temporary directory."; return 1; }
    local cert_num=1
    
    # Extract each certificate block individually
    local cert_counter=1
    local line_start=1
    
    while true; do
      # Find the next certificate block
      local begin_line=$(sed -n "${line_start},\$p" "$cert_file" | grep -n "BEGIN CERTIFICATE" | head -1 | cut -d: -f1)
      if [[ -z "$begin_line" ]]; then
        break
      fi
      
      # Calculate actual line number
      begin_line=$((line_start + begin_line - 1))
      local end_line=$(sed -n "${begin_line},\$p" "$cert_file" | grep -n "END CERTIFICATE" | head -1 | cut -d: -f1)
      if [[ -z "$end_line" ]]; then
        break
      fi
      end_line=$((begin_line + end_line - 1))
      
      # Extract this certificate
      sed -n "${begin_line},${end_line}p" "$cert_file" > "$temp_dir/cert_${cert_counter}.pem"
      
      # Move to next potential certificate
      line_start=$((end_line + 1))
      ((cert_counter++))
    done
    
    # Display information for each certificate
    for cert_temp_file in "$temp_dir"/cert_*.pem; do
      if [[ -f "$cert_temp_file" ]]; then
        echo -e "${CHIEF_COLOR_MAGENTA}=== Certificate #${cert_num} ===${CHIEF_NO_COLOR}"
        __chief_ssl_show_single_cert_info "$cert_temp_file" "$show_extended"
        echo ""
        ((cert_num++))
      fi
    done
    
    # Cleanup
    rm -rf "$temp_dir"
  fi
  
  echo -e "${CHIEF_COLOR_YELLOW}Use -e for extended details, -r for full certificate text${CHIEF_NO_COLOR}"
}

# Helper function to display information for a single certificate
function __chief_ssl_show_single_cert_info() {
  local single_cert_file="$1"
  local show_extended="${2:-false}"
  
  # Always show the basic three pieces of information
  echo -e "${CHIEF_COLOR_BLUE}Subject:${CHIEF_NO_COLOR}"
  openssl x509 -in "$single_cert_file" -noout -subject
  echo ""
  
  echo -e "${CHIEF_COLOR_BLUE}Issuer:${CHIEF_NO_COLOR}"
  openssl x509 -in "$single_cert_file" -noout -issuer
  echo ""
  
  echo -e "${CHIEF_COLOR_BLUE}Validity:${CHIEF_NO_COLOR}"
  
  # Get certificate dates and analyze expiry
  local cert_dates
  local not_before
  local not_after
  local current_epoch
  local expiry_epoch
  
  cert_dates=$(openssl x509 -in "$single_cert_file" -noout -dates)
  not_before=$(echo "$cert_dates" | grep "notBefore" | cut -d'=' -f2)
  not_after=$(echo "$cert_dates" | grep "notAfter" | cut -d'=' -f2)
  current_epoch=$(date +%s)
  
  # Try different date formats for cross-platform compatibility
  # First detect if we have GNU date (either via gdate or native date)
  if command -v gdate >/dev/null 2>&1; then
    # GNU date (via brew on macOS)
    expiry_epoch=$(gdate -d "$not_after" +%s 2>/dev/null)
  elif date --version 2>/dev/null | grep -q "GNU"; then
    # GNU date (native on Linux or installed on other systems)
    expiry_epoch=$(date -d "$not_after" +%s 2>/dev/null)
  else
    # BSD date (macOS default) - try without timezone first, then with
    expiry_epoch=$(date -j -f "%b %d %H:%M:%S %Y" "${not_after% GMT}" +%s 2>/dev/null)
    if [[ -z "$expiry_epoch" ]]; then
      expiry_epoch=$(date -j -f "%b %d %H:%M:%S %Y %Z" "$not_after" +%s 2>/dev/null)
    fi
  fi
  
  # Fallback if date parsing fails
  if [[ -z "$expiry_epoch" ]]; then
    echo "$cert_dates"
    echo -e "${CHIEF_COLOR_YELLOW}⚠ Warning: Unable to parse expiry date for analysis${CHIEF_NO_COLOR}"
  else
    # Calculate days until expiry
    local days_until_expiry=$(( (expiry_epoch - current_epoch) / 86400 ))
    
    # Display dates with appropriate coloring and warnings
    echo "notBefore=$not_before"
    
    if [[ $days_until_expiry -lt 0 ]]; then
      # Certificate has expired
      echo -e "notAfter=${CHIEF_COLOR_RED}$not_after${CHIEF_NO_COLOR}"
      echo -e "${CHIEF_COLOR_RED}⚠ CRITICAL: Certificate has EXPIRED $((days_until_expiry * -1)) days ago!${CHIEF_NO_COLOR}"
    elif [[ $days_until_expiry -le 30 ]]; then
      # Certificate expires within 30 days (near expiry range 15-30 days)
      echo -e "notAfter=${CHIEF_COLOR_YELLOW}$not_after${CHIEF_NO_COLOR}"
      echo -e "${CHIEF_COLOR_YELLOW}⚠ WARNING: Certificate expires in $days_until_expiry days${CHIEF_NO_COLOR}"
    else
      # Certificate is valid for more than 30 days
      echo "notAfter=$not_after"
      echo -e "${CHIEF_COLOR_GREEN}✓ Certificate is valid for $days_until_expiry more days${CHIEF_NO_COLOR}"
    fi
  fi
  
  echo ""
  
  # Show extended information only if requested
  if [[ "$show_extended" == true ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Serial Number:${CHIEF_NO_COLOR}"
    openssl x509 -in "$single_cert_file" -noout -serial
    echo ""
    
    echo -e "${CHIEF_COLOR_BLUE}Fingerprints:${CHIEF_NO_COLOR}"
    echo -n "SHA1:   "
    openssl x509 -in "$single_cert_file" -noout -fingerprint -sha1 | cut -d'=' -f2
    echo -n "SHA256: "
    openssl x509 -in "$single_cert_file" -noout -fingerprint -sha256 | cut -d'=' -f2
    echo ""
    
    echo -e "${CHIEF_COLOR_BLUE}Key Details:${CHIEF_NO_COLOR}"
    openssl x509 -in "$single_cert_file" -noout -text | grep -A1 "Public Key Algorithm\|Signature Algorithm"
    echo ""
  fi
}

function chief.ssl_get-cert() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME [options] <hostname> [port] [output_file]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Download SSL/TLS certificate(s) from a remote server and save to a file.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  hostname      Server hostname or IP address
  port          Server port (default: 443 for HTTPS)
  output_file   Output filename (default: <hostname>.pem)

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -c, --chain   Download full certificate chain
  -r, --raw     Save raw certificate without text analysis
  -t, --timeout SECONDS  Connection timeout (default: 10)
  -v, --verify  Verify certificate chain (show verification status)
  -i, --info    Display certificate info after download
  -?, --help      Show this help

${CHIEF_COLOR_GREEN}Features:${CHIEF_NO_COLOR}
- Downloads server certificate with SNI support
- Handles various ports (HTTPS, SMTP, IMAP, etc.)
- Supports certificate chain extraction
- Automatic timeout and error handling
- Optional certificate verification

${CHIEF_COLOR_MAGENTA}Common Ports:${CHIEF_NO_COLOR}
- 443:  HTTPS
- 993:  IMAPS (secure IMAP)
- 995:  POP3S (secure POP3)
- 587:  SMTP with STARTTLS
- 465:  SMTPS (secure SMTP)
- 636:  LDAPS (secure LDAP)

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME google.com                       # Download google.com cert (port 443)
  $FUNCNAME mail.example.com 993             # Download IMAPS certificate
  $FUNCNAME -c example.com 443 chain.pem     # Download full cert chain
  $FUNCNAME -i -v secure.example.com         # Download with info and verification
  $FUNCNAME -t 30 slow.example.com           # Use 30-second timeout
  $FUNCNAME --raw example.com cert.crt       # Save raw certificate only
"

  # Check if OpenSSL is available
  if ! command -v openssl &>/dev/null; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} OpenSSL is required but not found."
    echo -e "${CHIEF_COLOR_YELLOW}Install:${CHIEF_NO_COLOR}"
    echo "  macOS: brew install openssl"
    echo "  Linux: Use your package manager (apt install openssl, yum install openssl, etc.)"
    return 1
  fi

  local hostname=""
  local port="443"
  local output_file=""
  local get_chain=false
  local raw_only=false
  local timeout="10"
  local verify_cert=false
  local show_info=false

  # Parse options
  while [[ $# -gt 0 ]]; do
    case $1 in
      -c|--chain)
        get_chain=true
        shift
        ;;
      -r|--raw)
        raw_only=true
        shift
        ;;
      -t|--timeout)
        if [[ -n "$2" && "$2" =~ ^[0-9]+$ ]]; then
          timeout="$2"
          shift 2
        else
          echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Timeout must be a positive number"
          return 1
        fi
        ;;
      -v|--verify)
        verify_cert=true
        shift
        ;;
      -i|--info)
        show_info=true
        shift
        ;;
      -\?|--help)
        __chief_help_print "${USAGE}"
        return 0
        ;;
      -*)
        echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Unknown option: $1"
        __chief_help_print "${USAGE}"
        return 1
        ;;
      *)
        if [[ -z "$hostname" ]]; then
          hostname="$1"
        elif [[ -z "$port" || "$port" == "443" ]] && [[ "$1" =~ ^[0-9]+$ ]]; then
          port="$1"
        elif [[ -z "$output_file" ]]; then
          output_file="$1"
        else
          echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Too many arguments"
          __chief_help_print "${USAGE}"
          return 1
        fi
        shift
        ;;
    esac
  done

  # Validate required parameters
  if [[ -z "$hostname" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Hostname is required"
    __chief_help_print "${USAGE}"
    return 1
  fi

  # Set default output file if not provided
  if [[ -z "$output_file" ]]; then
    if [[ "$get_chain" == true ]]; then
      output_file="${hostname}-chain.pem"
    else
      output_file="${hostname}.pem"
    fi
  fi

  # Validate port
  if [[ ! "$port" =~ ^[0-9]+$ ]] || [[ "$port" -lt 1 ]] || [[ "$port" -gt 65535 ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Invalid port number: $port"
    return 1
  fi

  echo -e "${CHIEF_COLOR_BLUE}Connecting to:${CHIEF_NO_COLOR} $hostname:$port"
  echo -e "${CHIEF_COLOR_BLUE}Output file:${CHIEF_NO_COLOR} $output_file"
  echo -e "${CHIEF_COLOR_BLUE}Timeout:${CHIEF_NO_COLOR} ${timeout}s"

  # Test connectivity using OpenSSL (more reliable than /dev/tcp)
  echo -e "${CHIEF_COLOR_BLUE}Testing SSL connectivity...${CHIEF_NO_COLOR}"
  
  # Use timeout if available, otherwise rely on OpenSSL's default behavior
  local timeout_cmd=""
  if command -v timeout >/dev/null 2>&1; then
    timeout_cmd="timeout $timeout"
  elif command -v gtimeout >/dev/null 2>&1; then
    timeout_cmd="gtimeout $timeout"
  fi
  
  if ! $timeout_cmd openssl s_client -connect "$hostname:$port" -servername "$hostname" </dev/null >/dev/null 2>&1; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Cannot connect to $hostname:$port"
    echo -e "${CHIEF_COLOR_YELLOW}Check:${CHIEF_NO_COLOR}"
    echo "- Hostname is correct and resolvable"
    echo "- Port $port is open and accepting SSL/TLS connections"
    echo "- Network connectivity is available"
    return 1
  fi

  # Download certificate(s)
  if [[ "$get_chain" == true ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Downloading certificate chain...${CHIEF_NO_COLOR}"
    if [[ "$raw_only" == true ]]; then
      $timeout_cmd openssl s_client -showcerts -servername "$hostname" -connect "$hostname:$port" </dev/null 2>/dev/null | \
        sed -ne '/-BEGIN CERTIFICATE-/,/-END CERTIFICATE-/p' > "$output_file"
    else
      # Extract certificates and process them properly for chain display
      local temp_certs=$(mktemp /tmp/ssl_certs.XXXXXX)
      # Remove any existing temp file first and use >| to override noclobber
      rm -f "$temp_certs"
      $timeout_cmd openssl s_client -showcerts -servername "$hostname" -connect "$hostname:$port" </dev/null 2>/dev/null | \
        sed -ne '/-BEGIN CERTIFICATE-/,/-END CERTIFICATE-/p' >| "$temp_certs"
      
      if [[ -s "$temp_certs" ]]; then
        # Convert to PKCS7 format and extract with subject/issuer info
        openssl crl2pkcs7 -nocrl -certfile "$temp_certs" | openssl pkcs7 -print_certs >| "$output_file" 2>/dev/null
        # If PKCS7 conversion fails, fall back to raw certificates
        if [[ ! -s "$output_file" ]]; then
          cp "$temp_certs" "$output_file"
        fi
      else
        touch "$output_file"
      fi
      rm -f "$temp_certs"
    fi
  else
    echo -e "${CHIEF_COLOR_BLUE}Downloading server certificate...${CHIEF_NO_COLOR}"
    if [[ "$raw_only" == true ]]; then
      $timeout_cmd openssl s_client -showcerts -servername "$hostname" -connect "$hostname:$port" </dev/null 2>/dev/null | \
        openssl x509 -outform PEM > "$output_file"
    else
      $timeout_cmd openssl s_client -showcerts -servername "$hostname" -connect "$hostname:$port" </dev/null 2>/dev/null | \
        openssl x509 -text > "$output_file"
    fi
  fi

  # Check if download was successful
  if [[ ! -f "$output_file" ]] || [[ ! -s "$output_file" ]]; then
    echo -e "${CHIEF_COLOR_RED}Error:${CHIEF_NO_COLOR} Failed to download certificate"
    echo -e "${CHIEF_COLOR_YELLOW}Possible causes:${CHIEF_NO_COLOR}"
    echo "- Server doesn't support SSL/TLS on port $port"
    echo "- Connection timeout (current: ${timeout}s)"
    echo "- Certificate format not supported"
    echo "- Network connectivity issues"
    [[ -f "$output_file" ]] && rm -f "$output_file"
    return 1
  fi

  echo -e "${CHIEF_COLOR_GREEN}Certificate downloaded successfully${CHIEF_NO_COLOR}"

  # Verify certificate if requested
  if [[ "$verify_cert" == true ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Verifying certificate...${CHIEF_NO_COLOR}"
    if openssl verify "$output_file" >/dev/null 2>&1; then
      echo -e "${CHIEF_COLOR_GREEN}✓ Certificate verification: PASSED${CHIEF_NO_COLOR}"
    else
      echo -e "${CHIEF_COLOR_YELLOW}⚠ Certificate verification: FAILED${CHIEF_NO_COLOR}"
      echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} This may be normal for self-signed or private CA certificates"
    fi
  fi

  # Show certificate info if requested
  if [[ "$show_info" == true ]]; then
    echo ""
    echo -e "${CHIEF_COLOR_CYAN}Certificate Information:${CHIEF_NO_COLOR}"
    openssl x509 -in "$output_file" -noout -subject -issuer -dates
  fi

  # Show file size and location
  local file_size
  file_size=$(wc -c < "$output_file" 2>/dev/null || echo "unknown")
  echo -e "${CHIEF_COLOR_BLUE}File saved:${CHIEF_NO_COLOR} $output_file (${file_size} bytes)"
  
  if [[ "$get_chain" == true ]]; then
    local cert_count
    cert_count=$(grep -c "BEGIN CERTIFICATE" "$output_file" 2>/dev/null)
    [[ "$cert_count" =~ ^[0-9]+$ ]] || cert_count="unknown"
    echo -e "${CHIEF_COLOR_BLUE}Certificates in chain:${CHIEF_NO_COLOR} $cert_count"
  fi

  echo -e "${CHIEF_COLOR_YELLOW}Use chief.ssl_view-cert $output_file to analyze the certificate${CHIEF_NO_COLOR}"
}


# Print the value line under one X509v3 extension header from `x509 -text`.
# Usage: __chief_ssl_ext_value <cert text> <header, e.g. "Key Usage">
function __chief_ssl_ext_value() {
  printf '%s\n' "$1" | awk -v h="X509v3 $2:" 'found { sub(/^ +/, ""); sub(/ +$/, ""); print; exit } index($0, h) { found = 1 }'
}

# True when the extension header is marked critical.
function __chief_ssl_ext_critical() {
  printf '%s\n' "$1" | grep -q "X509v3 $2: critical"
}

# Days until a certificate expires (negative when expired). Prints nothing
# when the date cannot be parsed.
function __chief_ssl_days_left() {
  local end end_epoch now
  end=$(openssl x509 -in "$1" -noout -enddate 2>/dev/null | cut -d= -f2)
  [[ -z "$end" ]] && return 1
  if command -v gdate >/dev/null 2>&1; then
    end_epoch=$(gdate -d "$end" +%s 2>/dev/null)
  elif date --version 2>/dev/null | grep -q "GNU"; then
    end_epoch=$(date -d "$end" +%s 2>/dev/null)
  else
    end_epoch=$(date -j -f "%b %d %H:%M:%S %Y %Z" "$end" +%s 2>/dev/null)
  fi
  [[ "$end_epoch" =~ ^[0-9]+$ ]] || return 1
  now=$(date +%s)
  echo $(( (end_epoch - now) / 86400 ))
}

function chief.ssl_renew-tls-cert() {
  local USAGE="${CHIEF_COLOR_CYAN}Usage:${CHIEF_NO_COLOR} $FUNCNAME <cert_name> [ca_name] [options]

${CHIEF_COLOR_YELLOW}Description:${CHIEF_NO_COLOR}
Renew an existing TLS certificate: sign a new one with the same CA, keeping the
subject, Subject Alternative Names, key usage and extended key usage of the old
one, with a new validity period. The existing key is reused unless --new-key or
-k is given. Files are replaced only after the new certificate is signed and
verified against the CA.

${CHIEF_COLOR_BLUE}Arguments:${CHIEF_NO_COLOR}
  cert_name       Name of the certificate to renew (required; uses \${cert_name}.crt
                  and \${cert_name}.key)
  ca_name         CA name (default: the *-ca.crt next to the certificate or in the
                  current directory that issued it, else 'ca')

${CHIEF_COLOR_BLUE}Options:${CHIEF_NO_COLOR}
  -d, --days DAYS         New validity period in days (default: 365)
  -k, --keysize SIZE      Generate a new key with this size (implies --new-key)
  --new-key               Generate a new private key (default size: the old key's)
  --check-expiry          Check expiration without renewing
  -f, --force             Renew even if the certificate expires in more than 30 days
  -b, --backup            Keep the old certificate (and old key, with --new-key) as .bak
  -?, --help              Show this help

${CHIEF_COLOR_GREEN}Features:${CHIEF_NO_COLOR}
- Keeps the subject (Country, State, City, Org, Unit, CN, email), SAN, key usage
  and extended key usage of the old certificate
- A certificate without a SAN gets DNS:<CN>, which browsers and Go require
- Checks that the CA issued the old certificate and that the keys match
- Refuses to renew when the certificate expires in more than 30 days (unless --force)
- Does not renew CA certificates; make a new CA with chief.ssl_create-ca

${CHIEF_COLOR_GREEN}Files:${CHIEF_NO_COLOR}
  \${cert_name}.crt       Renewed certificate
  \${cert_name}.key       Existing key, or the new key (mode 600) with --new-key
  \${cert_name}.crt.bak   Old certificate (with --backup)
  \${cert_name}.key.bak   Old key (with --backup and --new-key)

${CHIEF_COLOR_YELLOW}Examples:${CHIEF_NO_COLOR}
  $FUNCNAME webserver                         # Renew webserver.crt with existing key
  $FUNCNAME api --check-expiry                # Check when api.crt expires
  $FUNCNAME webserver mycompany               # Renew with mycompany-ca.crt / .key
  $FUNCNAME api -d 730 --backup               # 2-year renewal with backup
  $FUNCNAME server --new-key -k 4096 -b       # New 4K key + backup
  $FUNCNAME web -f                            # Force renewal regardless of expiry
"

  # Parse arguments
  local cert_name=""
  local ca_name="ca"
  local ca_name_specified=false
  local days=365
  local keysize=""
  local new_key=false
  local check_expiry=false
  local force_renewal=false
  local backup=false

  # Parse positional and optional arguments
  while [[ $# -gt 0 ]]; do
    case $1 in
      -\?|--help)
        __chief_help_print "${USAGE}"
        return 0
        ;;
      -d|--days)
        __chief_ssl_need_value "$1" $# || return 1
        days="$2"
        shift 2
        ;;
      -k|--keysize)
        __chief_ssl_need_value "$1" $# || return 1
        keysize="$2"
        new_key=true
        shift 2
        ;;
      --new-key)
        new_key=true
        shift
        ;;
      --check-expiry)
        check_expiry=true
        shift
        ;;
      -f|--force)
        force_renewal=true
        shift
        ;;
      -b|--backup)
        backup=true
        shift
        ;;
      -*)
        __chief_ssl_error "Unknown option: $1"
        echo -e "${CHIEF_COLOR_CYAN}Use $FUNCNAME -? for help${CHIEF_NO_COLOR}" >&2
        return 1
        ;;
      *)
        if [[ -z "$cert_name" ]]; then
          cert_name="$1"
        elif [[ "$ca_name_specified" == false ]]; then
          ca_name="$1"
          ca_name_specified=true
        else
          __chief_ssl_error "Too many arguments: $1"
          return 1
        fi
        shift
        ;;
    esac
  done

  # Validate required arguments
  if [[ -z "$cert_name" ]]; then
    __chief_ssl_error "Certificate name is required"
    echo -e "${CHIEF_COLOR_CYAN}Usage: $FUNCNAME <cert_name> [ca_name] [options]${CHIEF_NO_COLOR}" >&2
    return 1
  fi

  # Check if OpenSSL is available
  if ! command -v openssl &>/dev/null; then
    __chief_ssl_error "OpenSSL is required but not installed."
    return 1
  fi

  __chief_ssl_check_days "$days" || return 1
  if [[ -n "$keysize" ]]; then
    __chief_ssl_check_keysize "$keysize" || return 1
  fi

  # Define file paths
  local cert_file="${cert_name}.crt"
  local key_file="${cert_name}.key"

  # Check if certificate exists
  if [[ ! -f "$cert_file" ]]; then
    __chief_ssl_error "Certificate file not found: $cert_file"
    return 1
  fi

  local cert_text
  if ! cert_text=$(openssl x509 -in "$cert_file" -noout -text 2>&1); then
    __chief_ssl_error "Cannot read $cert_file as a PEM certificate:"
    printf '%s\n' "$cert_text" | sed 's/^/  /' >&2
    return 1
  fi

  # Check certificate expiry and validity
  echo -e "${CHIEF_COLOR_BLUE}Analyzing existing certificate: $cert_file${CHIEF_NO_COLOR}"

  local cert_expiry days_until_expiry
  cert_expiry=$(openssl x509 -in "$cert_file" -noout -enddate 2>/dev/null | cut -d= -f2)
  days_until_expiry=$(__chief_ssl_days_left "$cert_file")

  # openssl -checkend decides; the day count is for display
  local expired=false soon=false
  openssl x509 -in "$cert_file" -noout -checkend 0 >/dev/null 2>&1 || expired=true
  openssl x509 -in "$cert_file" -noout -checkend $((30 * 86400)) >/dev/null 2>&1 || soon=true

  echo -e "${CHIEF_COLOR_BLUE}Certificate expires:${CHIEF_NO_COLOR} $cert_expiry"
  if [[ "$expired" == true ]]; then
    echo -e "${CHIEF_COLOR_RED}Certificate has expired${CHIEF_NO_COLOR}${days_until_expiry:+ ($((-days_until_expiry)) days ago)}"
  elif [[ -n "$days_until_expiry" ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Days until expiry:${CHIEF_NO_COLOR} $days_until_expiry"
  fi

  # If only checking expiry, return here
  if [[ "$check_expiry" == true ]]; then
    if [[ "$expired" == true ]]; then
      echo -e "${CHIEF_COLOR_RED}✗ Certificate has expired${CHIEF_NO_COLOR}"
    elif [[ "$soon" == true ]]; then
      echo -e "${CHIEF_COLOR_YELLOW}⚠ Certificate expires soon${days_until_expiry:+ (in $days_until_expiry days)}${CHIEF_NO_COLOR}"
    else
      echo -e "${CHIEF_COLOR_GREEN}✓ Certificate is still valid${days_until_expiry:+ for $days_until_expiry days}${CHIEF_NO_COLOR}"
    fi
    return 0
  fi

  # Check if renewal is needed (unless forced)
  if [[ "$force_renewal" != true && "$soon" != true ]]; then
    echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} Certificate is still valid${days_until_expiry:+ for $days_until_expiry days}"
    echo "Use --force to renew anyway, or --check-expiry to just check expiration."
    return 1
  fi

  # A CA certificate is not a TLS certificate
  if printf '%s\n' "$cert_text" | grep -q "CA:TRUE"; then
    __chief_ssl_error "$cert_file is a CA certificate. Make a new CA with chief.ssl_create-ca."
    return 1
  fi

  # Find the CA that issued the certificate
  local issuer_hash candidate
  issuer_hash=$(openssl x509 -in "$cert_file" -noout -issuer_hash 2>/dev/null)
  if [[ "$ca_name_specified" == false ]]; then
    local cert_dir
    cert_dir=$(dirname -- "$cert_file")
    for candidate in "$cert_dir"/*-ca.crt ./*-ca.crt; do
      [[ -f "$candidate" ]] || continue
      if [[ "$(openssl x509 -in "$candidate" -noout -subject_hash 2>/dev/null)" == "$issuer_hash" ]]; then
        ca_name="${candidate%-ca.crt}"
        ca_name="${ca_name#./}"
        break
      fi
    done
  fi
  local ca_cert_file="${ca_name}-ca.crt"
  local ca_key_file="${ca_name}-ca.key"
  __chief_ssl_check_ca "$ca_cert_file" "$ca_key_file" "$ca_name" || return 1
  if [[ "$(openssl x509 -in "$ca_cert_file" -noout -subject_hash 2>/dev/null)" != "$issuer_hash" ]]; then
    __chief_ssl_error "$cert_file was not issued by $ca_cert_file."
    echo "  Issuer: $(openssl x509 -in "$cert_file" -noout -issuer 2>/dev/null)" >&2
    return 1
  fi
  echo -e "${CHIEF_COLOR_BLUE}Signing CA:${CHIEF_NO_COLOR} $ca_cert_file"

  # Key: reuse the existing one, or size the new one like the old one
  if [[ "$new_key" == false ]]; then
    if [[ ! -f "$key_file" ]]; then
      __chief_ssl_error "Private key not found: $key_file (use --new-key to make one)"
      return 1
    fi
    if ! __chief_ssl_key_matches "$cert_file" "$key_file"; then
      __chief_ssl_error "$key_file is not the key for $cert_file."
      return 1
    fi
  elif [[ -z "$keysize" ]]; then
    keysize=$(printf '%s\n' "$cert_text" | sed -n 's/.*Public-Key: (\([0-9]*\) bit).*/\1/p' | head -1)
    [[ "$keysize" =~ ^[0-9]+$ ]] && [[ $keysize -ge 2048 ]] || keysize=2048
  fi
  __chief_ssl_check_dir "$key_file" || return 1

  # Subject from the old certificate
  local subject_fields
  subject_fields=$(__chief_ssl_subject_fields "$cert_file")
  if [[ -z "$subject_fields" ]]; then
    __chief_ssl_error "Cannot read the subject of $cert_file."
    return 1
  fi

  # SAN from the old certificate
  local -a san=()
  local entry san_text
  san_text=$(__chief_ssl_ext_value "$cert_text" "Subject Alternative Name")
  if [[ -n "$san_text" ]]; then
    local -a entries=()
    IFS=',' read -ra entries <<< "$san_text"
    for entry in "${entries[@]}"; do
      entry=$(__chief_ssl_trim "$entry")
      case "$entry" in
        DNS:*|email:*|URI:*) san+=("$(__chief_ssl_cfg_value "$entry")") ;;
        "IP Address:"*) san+=("IP:${entry#IP Address:}") ;;
        "") ;;
        *) echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} SAN entry not kept: $entry" ;;
      esac
    done
  fi
  if [[ ${#san[@]} -eq 0 ]]; then
    local old_cn
    old_cn=$(__chief_ssl_field CN <<< "$subject_fields")
    if [[ -n "$old_cn" ]]; then
      if __chief_ssl_is_ip "$old_cn"; then
        san+=("IP:$old_cn")
      else
        san+=("DNS:$(__chief_ssl_cfg_value "$old_cn")")
      fi
      echo -e "${CHIEF_COLOR_YELLOW}Note:${CHIEF_NO_COLOR} the old certificate has no SAN; adding ${san[0]}"
    fi
  fi

  # Key usage and extended key usage from the old certificate
  local ku_text eku_text name
  local -a ku=() eku=()
  ku_text=$(__chief_ssl_ext_value "$cert_text" "Key Usage")
  if [[ -n "$ku_text" ]]; then
    local -a names=()
    IFS=',' read -ra names <<< "$ku_text"
    for name in "${names[@]}"; do
      case "$(__chief_ssl_trim "$name")" in
        "Digital Signature") ku+=(digitalSignature) ;;
        "Non Repudiation"|"Content Commitment") ku+=(nonRepudiation) ;;
        "Key Encipherment") ku+=(keyEncipherment) ;;
        "Data Encipherment") ku+=(dataEncipherment) ;;
        "Key Agreement") ku+=(keyAgreement) ;;
        "Encipher Only") ku+=(encipherOnly) ;;
        "Decipher Only") ku+=(decipherOnly) ;;
        *) echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} key usage not kept: $name" ;;
      esac
    done
  fi
  eku_text=$(__chief_ssl_ext_value "$cert_text" "Extended Key Usage")
  if [[ -n "$eku_text" ]]; then
    local -a names=()
    IFS=',' read -ra names <<< "$eku_text"
    for name in "${names[@]}"; do
      name=$(__chief_ssl_trim "$name")
      case "$name" in
        "TLS Web Server Authentication") eku+=(serverAuth) ;;
        "TLS Web Client Authentication") eku+=(clientAuth) ;;
        "E-mail Protection") eku+=(emailProtection) ;;
        "Code Signing") eku+=(codeSigning) ;;
        "Time Stamping") eku+=(timeStamping) ;;
        "OCSP Signing") eku+=(OCSPSigning) ;;
        *)
          if [[ "$name" =~ ^[0-9]+(\.[0-9]+)+$ ]]; then
            eku+=("$name")
          else
            echo -e "${CHIEF_COLOR_YELLOW}Warning:${CHIEF_NO_COLOR} extended key usage not kept: $name"
          fi
          ;;
      esac
    done
  fi

  local work
  if ! work=$(__chief_ssl_workdir); then
    __chief_ssl_error "Cannot create a temporary directory."
    return 1
  fi

  {
    __chief_ssl_write_req
    printf '%s\n' "$subject_fields" | __chief_ssl_write_dn
    echo ""
    echo "[v3_leaf]"
    echo "basicConstraints = critical,CA:FALSE"
    if [[ ${#ku[@]} -gt 0 ]]; then
      local ku_line
      ku_line=$(IFS=','; echo "${ku[*]}")
      __chief_ssl_ext_critical "$cert_text" "Key Usage" && ku_line="critical,$ku_line"
      echo "keyUsage = $ku_line"
    fi
    if [[ ${#eku[@]} -gt 0 ]]; then
      echo "extendedKeyUsage = $(IFS=','; echo "${eku[*]}")"
    fi
    if [[ ${#san[@]} -gt 0 ]]; then
      echo "subjectAltName = $(IFS=','; echo "${san[*]}")"
    fi
    echo "subjectKeyIdentifier = hash"
    echo "authorityKeyIdentifier = keyid,issuer"
  } > "$work/renew.cnf"

  local sign_key="$key_file"
  local rc=0
  if [[ "$new_key" == true ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Generating new ${keysize}-bit key${CHIEF_NO_COLOR}"
    __chief_ssl_genkey "$work/new.key" "$keysize" || rc=1
    sign_key="$work/new.key"
  fi

  if [[ $rc -eq 0 ]] &&
    __chief_ssl_sign_leaf "$work" "$sign_key" "$work/renew.cnf" "$ca_cert_file" "$ca_key_file" "$days" "$work/renewed.crt"; then
    # Signed and verified: back up, then replace
    if [[ "$backup" == true ]]; then
      command cp -p "$cert_file" "${cert_file}.bak" || rc=1
      if [[ $rc -eq 0 && "$new_key" == true && -f "$key_file" ]]; then
        command cp -p "$key_file" "${key_file}.bak" && chmod 600 "${key_file}.bak" || rc=1
      fi
      [[ $rc -ne 0 ]] && __chief_ssl_error "Backup failed; nothing was replaced."
    fi
    if [[ $rc -eq 0 && "$new_key" == true ]]; then
      __chief_ssl_install "$work/new.key" "$key_file" 600 || rc=1
    fi
    if [[ $rc -eq 0 ]]; then
      __chief_ssl_install "$work/renewed.crt" "$cert_file" 644 || rc=1
    fi
  else
    rc=1
  fi
  command rm -rf "$work"

  if [[ $rc -ne 0 ]]; then
    __chief_ssl_error "Certificate not renewed."
    return 1
  fi

  echo -e "${CHIEF_COLOR_GREEN}✓ Certificate renewed: $cert_file (valid $days days)${CHIEF_NO_COLOR}"
  [[ "$new_key" == true ]] && echo -e "${CHIEF_COLOR_GREEN}✓ New key: $key_file${CHIEF_NO_COLOR}"
  if [[ "$backup" == true ]]; then
    echo -e "${CHIEF_COLOR_BLUE}Backup:${CHIEF_NO_COLOR} ${cert_file}.bak$([[ "$new_key" == true ]] && echo ", ${key_file}.bak")"
  fi
  echo -e "${CHIEF_COLOR_YELLOW}Next:${CHIEF_NO_COLOR} chief.ssl_view-cert $cert_file"
}
