#!/usr/bin/env bash
# Copyright (C) 2025 Randy E. Oyarzabal <github@randyoyarzabal.com>
########################################################################
# Pack and install a shareable user plugin (tarball and GitHub URL checks).
# The GitHub clone itself is not run here: these checks stop before any network.
########################################################################

set -uo pipefail
GREEN='\033[0;32m'; RED='\033[0;31m'; CYAN='\033[0;36m'; NC='\033[0m'
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$(mktemp -d "${TMPDIR:-/tmp}/chief-plugin-pack-tests.XXXXXX")"
PASS=0; FAIL=0
trap 'rm -rf "$ROOT"' EXIT

ok() { echo -e "${GREEN}[PASS]${NC} $1"; PASS=$((PASS + 1)); }
bad() { echo -e "${RED}[FAIL]${NC} $1"; FAIL=$((FAIL + 1)); }

# Run chief.plugin in a shell whose user plugins directory is $1.
plugin() {
    local dir="$1"; shift
    CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null \
        CHIEF_CFG_PLUGINS_TYPE=local CHIEF_CFG_PLUGINS_PATH="$dir" \
        bash -c '
            source "$CHIEF_PATH/VERSION"
            source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
            chief.plugin "$@"
        ' _ "$@"
}

echo -e "${CYAN}PLUGIN PACK TESTS${NC}"

SRC="$ROOT/src"
DEST="$ROOT/dest"
mkdir -p "$SRC" "$DEST"
cat > "$SRC/weather_chief-plugin.sh" <<'EOF'
#!/usr/bin/env bash
if [[ $0 == "${BASH_SOURCE[0]}" ]]; then
  echo "Error: must be sourced"
  exit 1
fi
weather.help() { echo weather; }
EOF
printf 'Weather usage\n' > "$SRC/weather.md"
printf 'extra note\n' > "$ROOT/note.txt"

if plugin "$SRC" pack weather -o "$ROOT/weather-chief-plugin.tgz" --with "$ROOT/note.txt" >/dev/null; then
    ok "pack writes an archive"
else
    bad "pack writes an archive"
fi

if tar -tzf "$ROOT/weather-chief-plugin.tgz" | grep -qx 'weather_chief-plugin.sh' \
    && tar -tzf "$ROOT/weather-chief-plugin.tgz" | grep -qx 'README.md' \
    && tar -tzf "$ROOT/weather-chief-plugin.tgz" | grep -qx 'note.txt'; then
    ok "archive holds the plugin, README.md, and the extra file"
else
    bad "archive holds the plugin, README.md, and the extra file"
fi

if tar -xOf "$ROOT/weather-chief-plugin.tgz" README.md | grep -qx 'Weather usage'; then
    ok "README.md is the usage file"
else
    bad "README.md is the usage file"
fi

rm -f "$SRC/weather.md"
if plugin "$SRC" pack weather -o "$ROOT/missing.tgz" >/dev/null 2>&1; then
    bad "pack without a usage file fails"
else
    ok "pack without a usage file fails"
fi
printf 'Weather usage\n' > "$SRC/weather.md"

# A symlink is stored as a regular file.
LINK="$ROOT/linksrc"
mkdir -p "$LINK"
cp "$SRC/weather_chief-plugin.sh" "$LINK/real.sh"
ln -s real.sh "$LINK/weather_chief-plugin.sh"
cp "$SRC/weather.md" "$LINK/weather.md"
if plugin "$LINK" pack weather -o "$ROOT/link.tgz" >/dev/null; then
    if tar -tvzf "$ROOT/link.tgz" | grep 'weather_chief-plugin.sh' | grep -q '^-'; then
        ok "a symlinked plugin is packed as a regular file"
    else
        bad "a symlinked plugin is packed as a regular file"
    fi
else
    bad "a symlinked plugin is packed as a regular file"
fi

if plugin "$DEST" install "$ROOT/weather-chief-plugin.tgz" >/dev/null; then
    ok "install from a local archive"
else
    bad "install from a local archive"
fi
if [[ -f "$DEST/weather/weather_chief-plugin.sh" && -f "$DEST/weather/README.md" && -f "$DEST/weather/note.txt" ]] \
    && grep -qx 'Weather usage' "$DEST/weather/README.md" \
    && [[ ! -f "$DEST/weather_chief-plugin.sh" && ! -f "$DEST/weather.md" ]]; then
    ok "install writes the package, README.md, and the extra file"
else
    bad "install writes the package, README.md, and the extra file"
fi
if plugin "$DEST" install "$ROOT/weather-chief-plugin.tgz" >/dev/null 2>&1; then
    bad "install refuses to replace an existing plugin"
else
    ok "install refuses to replace an existing plugin"
fi
printf 'replaced\n' > "$SRC/weather.md"
plugin "$SRC" pack weather -o "$ROOT/weather2.tgz" >/dev/null
if plugin "$DEST" install --force "$ROOT/weather2.tgz" >/dev/null \
    && grep -qx 'replaced' "$DEST/weather/README.md"; then
    ok "install --force replaces the plugin"
else
    bad "install --force replaces the plugin"
fi

python3 - <<PY
import tarfile
p = "$ROOT/bad.tgz"
tar = tarfile.open(p, "w:gz")
info = tarfile.TarInfo("../evil_chief-plugin.sh")
data = b"echo evil\n"
info.size = len(data)
import io
tar.addfile(info, io.BytesIO(data))
tar.close()
PY
if plugin "$DEST" install "$ROOT/bad.tgz" >/dev/null 2>&1; then
    bad "install refuses a path that leaves the archive"
else
    ok "install refuses a path that leaves the archive"
fi
if [[ ! -f "$ROOT/evil_chief-plugin.sh" && ! -f "$DEST/../evil_chief-plugin.sh" ]]; then
    ok "the refused archive was not extracted outside the temp dir"
else
    bad "the refused archive was not extracted outside the temp dir"
fi

# GitHub URL checks stop before clone.
PARSE="$(CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null bash -c '
    source "$CHIEF_PATH/VERSION"
    source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
    __chief_plugin_parse_github_url "https://github.com/acme/tools/tree/v1/plugins/weather"
')"
if [[ "$(printf '%s\n' "$PARSE" | sed -n '1p')" == acme \
    && "$(printf '%s\n' "$PARSE" | sed -n '2p')" == tools \
    && "$(printf '%s\n' "$PARSE" | sed -n '3p')" == v1 \
    && "$(printf '%s\n' "$PARSE" | sed -n '4p')" == plugins/weather ]]; then
    ok "a GitHub tree URL carries owner, repo, ref, and path"
else
    bad "a GitHub tree URL carries owner, repo, ref, and path"
fi

if plugin "$DEST" install 'https://github.com/acme/tools' >/dev/null 2>&1; then
    bad "a GitHub repo URL without --path fails"
else
    ok "a GitHub repo URL without --path fails"
fi
if plugin "$DEST" install 'https://github.com/acme/tools/tree/main/plugins/weather' --path other >/dev/null 2>&1; then
    bad "a --path that disagrees with the URL fails"
else
    ok "a --path that disagrees with the URL fails"
fi
if plugin "$DEST" install 'git@github.com:acme/tools.git' --path plugins/weather >/dev/null 2>&1; then
    bad "an SSH GitHub URL is refused"
else
    ok "an SSH GitHub URL is refused"
fi

python3 - <<PY
import tarfile
p = "$ROOT/link-member.tgz"
tar = tarfile.open(p, "w:gz")
info = tarfile.TarInfo("weather_chief-plugin.sh")
info.type = tarfile.SYMTYPE
info.linkname = "elsewhere.sh"
tar.addfile(info)
tar.close()
PY
if plugin "$DEST" install "$ROOT/link-member.tgz" >/dev/null 2>&1; then
    bad "install refuses an archive member that is a symlink"
else
    ok "install refuses an archive member that is a symlink"
fi

pack_help="$(plugin "$SRC" pack --help 2>&1)" || true
if grep -q 'README.md' <<<"$pack_help"; then
    ok "pack help names the usage file"
else
    bad "pack help names the usage file"
fi

if help="$(plugin "$SRC" -?)"; then
    if grep -q 'repo <git-url>' <<<"$help" && grep -q 'update \[--force\]' <<<"$help" && grep -q 'chief.plugin root' <<<"$help"; then
        ok "chief.plugin -? lists repo, update, and root"
    else
        bad "chief.plugin -? lists repo, update, and root"
    fi
else
    bad "chief.plugin -? lists repo, update, and root"
fi
if plugin "$SRC" repo -? >/dev/null && plugin "$SRC" repo --help >/dev/null; then
    ok "chief.plugin repo -? and --help return 0"
else
    bad "chief.plugin repo -? and --help return 0"
fi
if plugin "$SRC" update -? >/dev/null && plugin "$SRC" update --help >/dev/null; then
    ok "chief.plugin update -? and --help return 0"
else
    bad "chief.plugin update -? and --help return 0"
fi
if plugin "$SRC" root -? >/dev/null && plugin "$SRC" root --help >/dev/null; then
    ok "chief.plugin root -? and --help return 0"
else
    bad "chief.plugin root -? and --help return 0"
fi
if repo_help="$(plugin "$SRC" repo -?)"; then
    if grep -q -- '--path' <<<"$repo_help" && grep -q -- '--user' <<<"$repo_help" && grep -q -- '--branch' <<<"$repo_help" && grep -q -- '--dir' <<<"$repo_help"; then
        ok "chief.plugin repo -? lists --path, --user, --branch, and --dir"
    else
        bad "chief.plugin repo -? lists --path, --user, --branch, and --dir"
    fi
else
    bad "chief.plugin repo -? lists --path, --user, --branch, and --dir"
fi
if gone="$(CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null CHIEF_CFG_PLUGINS_TYPE=local bash -c '
    source "$CHIEF_PATH/VERSION"
    source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
    missing=0
    for name in chief.plugins chief.plugins-repo chief.plugins-update chief.plugins-root; do
        if declare -F "$name" >/dev/null; then
            echo "still defined: $name"
            missing=1
        fi
    done
    exit $missing
')"; then
    if [[ -z "$gone" ]]; then
        ok "old chief.plugins commands are not defined"
    else
        bad "old chief.plugins commands are not defined ($gone)"
    fi
else
    bad "old chief.plugins commands are not defined${gone:+ ($gone)}"
fi

# A package directory is archived whole and installed as <plugins-dir>/<name>/.
PKG="$ROOT/pkgsrc"
mkdir -p "$PKG/kit/files" "$PKG/kit/scripts" "$PKG/kit/templates"
cat > "$PKG/kit/kit_chief-plugin.sh" <<'EOF'
#!/usr/bin/env bash
if [[ $0 == "${BASH_SOURCE[0]}" ]]; then
  echo "Error: must be sourced"
  exit 1
fi
kit.help() { echo kit; }
EOF
printf 'kit usage\n' > "$PKG/kit/README.md"
printf 'shipped\n' > "$PKG/kit/files/note.txt"
printf 'decoy\n' > "$PKG/kit/files/decoy_chief-plugin.sh"
: > "$PKG/kit/scripts/.gitkeep"
: > "$PKG/kit/templates/.gitkeep"
if plugin "$PKG" pack kit -o "$ROOT/kit-chief-plugin.tgz" >/dev/null; then
    ok "pack writes a package archive"
else
    bad "pack writes a package archive"
fi
kit_list="$(tar -tzf "$ROOT/kit-chief-plugin.tgz")"
if grep -qx 'kit_chief-plugin.sh' <<<"$kit_list" \
    && grep -qx 'README.md' <<<"$kit_list" \
    && grep -qx 'files/note.txt' <<<"$kit_list" \
    && grep -qx 'files/decoy_chief-plugin.sh' <<<"$kit_list" \
    && grep -qx 'scripts/.gitkeep' <<<"$kit_list" \
    && grep -qx 'templates/.gitkeep' <<<"$kit_list"; then
    ok "package archive holds the plugin, README, and package directories"
else
    bad "package archive holds the plugin, README, and package directories"
fi
PKGDEST="$ROOT/pkgdest"
mkdir -p "$PKGDEST"
if plugin "$PKGDEST" install "$ROOT/kit-chief-plugin.tgz" >/dev/null \
    && [[ -f "$PKGDEST/kit/kit_chief-plugin.sh" && -f "$PKGDEST/kit/files/note.txt" && -f "$PKGDEST/kit/scripts/.gitkeep" ]] \
    && [[ ! -f "$PKGDEST/kit_chief-plugin.sh" ]]; then
    ok "install places the package at <plugins-dir>/<name>/"
else
    bad "install places the package at <plugins-dir>/<name>/"
fi

INIT="$ROOT/init"
mkdir -p "$INIT"
if plugin "$INIT" init weather >/dev/null \
    && [[ -f "$INIT/weather/weather_chief-plugin.sh" && -f "$INIT/weather/README.md" \
       && -f "$INIT/weather/files/.gitkeep" && -f "$INIT/weather/scripts/.gitkeep" \
       && -f "$INIT/weather/templates/.gitkeep" ]]; then
    ok "init creates the package skeleton"
else
    bad "init creates the package skeleton"
fi
if plugin "$INIT" init weather >/dev/null 2>&1; then
    bad "init refuses to replace an existing plugin"
else
    ok "init refuses to replace an existing plugin"
fi

# Loader: flat files and one-level packages. files/ is not a plugin directory.
LOAD="$ROOT/load"
mkdir -p "$LOAD/pkgok/files" "$LOAD/files"
printf 'flatok.ping() { echo flat; }\n' > "$LOAD/flatok_chief-plugin.sh"
printf 'pkgok.ping() { echo pkg; }\n' > "$LOAD/pkgok/pkgok_chief-plugin.sh"
printf 'decoy.ping() { echo decoy; }\n' > "$LOAD/pkgok/files/decoy_chief-plugin.sh"
printf 'files.ping() { echo files; }\n' > "$LOAD/files/files_chief-plugin.sh"
load_out="$(CHIEF_PATH="$PROJECT_ROOT" CHIEF_CONFIG=/dev/null \
    CHIEF_CFG_PLUGINS_TYPE=local CHIEF_CFG_PLUGINS_PATH="$LOAD" \
    bash -c '
        source "$CHIEF_PATH/VERSION"
        source "$CHIEF_PATH/libs/core/chief_library.sh" >/dev/null 2>&1
        __chief_plugin_files "$CHIEF_CFG_PLUGINS_PATH"
        echo ---
        __chief_load_plugins user >/dev/null
        declare -F flatok.ping >/dev/null && echo have-flat
        declare -F pkgok.ping >/dev/null && echo have-pkg
        declare -F decoy.ping >/dev/null && echo have-decoy
        declare -F files.ping >/dev/null && echo have-files
    ')"
if grep -q 'flatok_chief-plugin.sh' <<<"$load_out" \
    && grep -q 'pkgok/pkgok_chief-plugin.sh' <<<"$load_out" \
    && ! grep -q 'decoy_chief-plugin.sh' <<<"$load_out" \
    && ! grep -q 'files/files_chief-plugin.sh' <<<"$load_out" \
    && grep -qx 'have-flat' <<<"$load_out" \
    && grep -qx 'have-pkg' <<<"$load_out" \
    && ! grep -qx 'have-decoy' <<<"$load_out" \
    && ! grep -qx 'have-files' <<<"$load_out"; then
    ok "loader accepts a flat file and a package, and does not walk files/"
else
    bad "loader accepts a flat file and a package, and does not walk files/"
    printf '%s\n' "$load_out" >&2
fi

echo
echo "Passed: $PASS  Failed: $FAIL"
[[ $FAIL -eq 0 ]]
