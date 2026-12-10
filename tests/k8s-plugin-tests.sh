#!/usr/bin/env bash
# Copyright (C) 2025 Randy E. Oyarzabal <github@randyoyarzabal.com>
########################################################################
# Chief Test Suite - k8s plugin (libs/core/plugins/k8s_chief-plugin.sh)
#
#   - Sources quietly with kubectl and oc missing; every command keeps -? and --help.
#   - Portable commands prefer kubectl, fall back to oc, and fail with one error without either.
#   - OpenShift-only commands say so in help and stop early without oc or OpenShift.
#   - Helpers: current user (auth whoami, then the kubeconfig user), API server, reachability.
#   No cluster is needed: stub kubectl/oc scripts answer the few calls the checks make.
########################################################################

set -uo pipefail
GREEN='\033[0;32m'; RED='\033[0;31m'; CYAN='\033[0;36m'; NC='\033[0m'
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN="$PROJECT_ROOT/libs/core/plugins/k8s_chief-plugin.sh"
PASS=0; FAIL=0

WORK="$(mktemp -d "${TMPDIR:-/tmp}/chief-k8s-test.XXXXXX")" || exit 1
trap 'rm -r "$WORK"' EXIT
mkdir -p "$WORK/none" "$WORK/kubectl" "$WORK/oc" "$WORK/both"
# Tools the plugin and library use, without kubectl or oc (whatever their location on this host).
for tool in awk grep sed head tail cut tr sort uniq wc cat date mktemp printf env dirname basename uname tput; do
    p="$(command -v "$tool" 2>/dev/null)" && [[ "$p" == /* ]] && ln -sf "$p" "$WORK/none/$tool"
done

# Stub CLI: answers config, auth whoami, whoami (oc) and get --raw; anything else fails.
# Absolute shebang: the tests limit PATH, so env would not find bash.
echo "#!$BASH" > "$WORK/stub"
cat >> "$WORK/stub" <<'EOF'
case "$*" in
  "config current-context") echo stub-ctx ;;
  *"config view --minify -o jsonpath={.clusters[0].cluster.server}"*) echo https://stub.example:6443 ;;
  *"config view --minify -o jsonpath={.contexts[0].context.user}"*) echo stub-kubeconfig-user ;;
  "auth whoami"*) [[ -n "${STUB_WHOAMI:-}" ]] && echo "$STUB_WHOAMI" || exit 1 ;;
  whoami) echo stub-oc-user ;;
  "get --raw /api "*) exit "${STUB_REACH:-0}" ;;
  "get --raw /apis/config.openshift.io/v1"*)
    [[ "${STUB_OCP:-0}" == 1 ]] && echo '{"resources":[{"name":"clusterversions"}]}' || exit 1 ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$WORK/stub"
ln -s "$WORK/stub" "$WORK/kubectl/kubectl"
ln -s "$WORK/stub" "$WORK/oc/oc"
ln -s "$WORK/stub" "$WORK/both/kubectl"
ln -s "$WORK/stub" "$WORK/both/oc"

# Run <expr> with the library and plugin loaded and PATH limited to <bins> (none|kubectl|oc|both).
# Usage: expect <label> <want-exit> <bins> <expr> [<grep-pattern on output>]
expect() {
    local label="$1" want="$2" bins="$3" expr="$4" pattern="${5:-}" out got
    out="$(CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null BINS="$WORK/$bins:$WORK/none" "$BASH" -c '
        source "$CHIEF_PATH/VERSION"
        source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
        export PATH="$BINS"; hash -r
        source "$CHIEF_PATH/libs/core/plugins/k8s_chief-plugin.sh"
        eval "$1"' _ "$expr" 2>&1 </dev/null)"
    got=$?
    if [[ $got -ne $want ]]; then
        echo -e "${RED}[FAIL]${NC} $label (exit $got, wanted $want)"; echo "$out" | head -5 | sed 's/^/    /'
        FAIL=$((FAIL + 1)); return
    fi
    if [[ -n "$pattern" ]] && ! grep -qE -- "$pattern" <<<"$(sed 's/\x1b\[[0-9;]*m//g' <<<"$out")"; then
        echo -e "${RED}[FAIL]${NC} $label (output lacks /$pattern/)"; echo "$out" | head -5 | sed 's/^/    /'
        FAIL=$((FAIL + 1)); return
    fi
    echo -e "${GREEN}[PASS]${NC} $label"; PASS=$((PASS + 1))
}

echo -e "${CYAN}K8S PLUGIN TESTS${NC}"

expect "sources quietly with kubectl and oc missing" 0 none ':' '^$'
expect "bash -n" 0 none "'$BASH' -n '$PLUGIN'"

# Every command: -? and --help print usage and return 0 (chief.k8s_k passes --help to kubectl).
COMMANDS="ctx use current ns pods whoami get-all-objects clean-olm clean-replicasets approve-csrs
  show-stuck-resources login vault-kubeadmin delete-stuck-ns status debug-pod"
for c in $COMMANDS; do
    expect "chief.k8s_$c -?"     0 none "chief.k8s_$c -?" 'Usage:'
    expect "chief.k8s_$c --help" 0 none "chief.k8s_$c --help" 'Usage:'
done
expect "chief.k8s_k -?" 0 none "chief.k8s_k -?" 'Usage:'

# OpenShift-only commands say so first in their description.
for c in login vault-kubeadmin clean-olm; do
    expect "chief.k8s_$c help starts with OpenShift only:" 0 none \
        "chief.k8s_$c -? | sed 's/\x1b\[[0-9;]*m//g' | grep -A1 '^Description:' | tail -1" '^OpenShift only:'
done

# CLI choice
expect "prefers kubectl when both are installed" 0 both '[[ "$(__chief_k8s_cli)" == kubectl ]]'
expect "falls back to oc"                        0 oc   '[[ "$(__chief_k8s_cli)" == oc ]]'
expect "no CLI: __chief_k8s_cli fails"           1 none '__chief_k8s_cli'

# Portable commands without a CLI: one error, exit 1.
for c in whoami "get-all-objects default" "clean-replicasets -n" "approve-csrs -l" \
         "show-stuck-resources default --before-delete" "delete-stuck-ns foo -n" "status --current" debug-pod; do
    expect "no CLI: chief.k8s_$c fails with one error" 1 none "chief.k8s_$c" 'kubectl \(or oc\) is not installed'
done
expect "deprecated chief.oc_whoami still runs chief.k8s_whoami" 1 none 'chief.oc_whoami' 'renamed to chief.k8s_'

# Helpers
expect "server from kubeconfig"            0 kubectl '[[ "$(__chief_k8s_server)" == https://stub.example:6443 ]]'
expect "user from kubectl auth whoami"     0 kubectl 'export STUB_WHOAMI=alice; [[ "$(__chief_k8s_user)" == alice ]]'
expect "user falls back to kubeconfig"     0 kubectl '[[ "$(__chief_k8s_user)" == stub-kubeconfig-user ]]'
expect "user from oc whoami with oc"       0 oc      '[[ "$(__chief_k8s_user)" == stub-oc-user ]]'
expect "reachable"                         0 kubectl '__chief_k8s_reachable'
expect "unreachable"                       1 kubectl 'export STUB_REACH=1; __chief_k8s_reachable'
expect "whoami: unreachable cluster fails" 1 kubectl 'export STUB_REACH=1; chief.k8s_whoami' 'cannot reach the cluster'
expect "whoami -j reports the user"        0 kubectl 'export STUB_WHOAMI=alice; chief.k8s_whoami -j' '"user": "alice"'

# OpenShift-only gating
expect "clean-olm without oc"              1 kubectl 'chief.k8s_clean-olm -n' 'OpenShift only and needs the OpenShift CLI'
expect "clean-olm on a non-OpenShift cluster" 1 oc   'chief.k8s_clean-olm -n' 'is not OpenShift'
expect "need_openshift passes on OpenShift" 0 oc     'export STUB_OCP=1; __chief_k8s_need_openshift'
expect "login without oc"                  1 kubectl 'chief.k8s_login hub' 'OpenShift only'
expect "status Vault report without oc"    1 kubectl 'chief.k8s_status' 'chief.k8s_status --current'
expect "status --current rejects -f"       1 kubectl 'chief.k8s_status --current -f x' 'Vault report'

# #58 additions
expect "before-delete does not combine with --fix" 1 kubectl \
    'chief.k8s_show-stuck-resources ns1 --before-delete --fix' 'read-only'
expect "before-delete one resource needs TYPE/NAME" 1 kubectl \
    'chief.k8s_show-stuck-resources ns1 -b justaname' 'TYPE/NAME'
expect "debug-pod needs a TTY"             1 kubectl 'chief.k8s_debug-pod' 'needs a terminal'
expect "debug-pod --image needs a value"   1 kubectl 'chief.k8s_debug-pod --image' 'needs a value'
expect "debug-pod help names the default image" 0 none 'chief.k8s_debug-pod -?' 'nicolaka/netshoot:latest'

echo ""
echo -e "${CYAN}k8s plugin: ${PASS} passed, ${FAIL} failed${NC}"
[[ $FAIL -eq 0 ]]
