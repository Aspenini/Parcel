#!/bin/sh
# shellcheck shell=dash
#
# The installer for Parcel. Download and run it:
#
#   curl -fsSL https://parcel.aspenini.com/install.sh | sh
#
# It builds Parcel from source and places `parcel` in ~/.parcel/bin (override
# with PARCEL_INSTALL). No root, and no writing to /usr/local/bin.

set -eu

# pipefail is a bash/dash extension. Enable it when the shell has it so a
# failing curl in `curl | tar` is not swallowed.
# shellcheck disable=SC3040
if (set -o pipefail) >/dev/null 2>&1; then
    # shellcheck disable=SC3040
    set -o pipefail
fi

REPO_DEFAULT="https://github.com/Aspenini/Parcel"
SITE_INSTALL="https://parcel.aspenini.com/install.sh"
PARCEL_INSTALL="${PARCEL_INSTALL:-$HOME/.parcel}"
PARCEL_REPO="${PARCEL_REPO:-$REPO_DEFAULT}"
REF_DEFAULT="main"

bold=""
reset=""
if [ -t 2 ] && [ "${TERM-}" != "dumb" ]; then
    bold="$(printf '\033[1m')"
    reset="$(printf '\033[0m')"
fi

say() {
    printf '%sinfo:%s %s\n' "$bold" "$reset" "$1" >&2
}

err() {
    printf '%serror:%s %s\n' "$bold" "$reset" "$1" >&2
}

need_cmd() {
    if ! command -v "$1" >/dev/null 2>&1; then
        err "need '$1' (command not found)"
        exit 1
    fi
}

usage() {
    cat <<EOF
The installer for Parcel.

Builds Parcel from source and installs the parcel binary into
\$PARCEL_INSTALL/bin (default: ~/.parcel/bin). Your shell profile is
updated so the command is on PATH. sudo is never required.

USAGE:
    curl -fsSL ${SITE_INSTALL} | sh
    curl -fsSL ${SITE_INSTALL} | sh -s -- v0.1.0
    ./install.sh
    ./install.sh --no-modify-path

OPTIONS:
    -h, --help             Show this help
        --no-modify-path   Do not update shell profiles

ENVIRONMENT:
    PARCEL_INSTALL         Install prefix (default: ~/.parcel)
    PARCEL_REPO            Source repository (default: ${REPO_DEFAULT})
    PARCEL_REF             Git ref to build (default: ${REF_DEFAULT})
    PARCEL_NO_MODIFY_PATH  If set, do not update shell profiles
EOF
}

is_parcel_checkout() {
    [ -f "$1/Package.swift" ] && [ -d "$1/Sources/parcel" ]
}

# Directory this file lives in, if it is actually a file. A curl | sh pipe
# has $0 equal to the shell, which we must not treat as the script.
script_dir() {
    case "$0" in
        *install.sh)
            if [ -f "$0" ]; then
                CDPATH='' cd -- "$(dirname -- "$0")" && pwd
                return 0
            fi
            ;;
    esac
    return 1
}

macos_major() {
    sw_vers -productVersion | cut -d. -f1
}

ensure_macos() {
    if [ "$(uname -s)" != "Darwin" ]; then
        err "Parcel is a macOS tool (found $(uname -s))."
        exit 1
    fi

    need_cmd sw_vers
    _major="$(macos_major)"
    if [ "$_major" -lt 13 ]; then
        err "Parcel requires macOS 13 or later (found $(sw_vers -productVersion))."
        exit 1
    fi
}

ensure_swift() {
    if ! xcode-select -p >/dev/null 2>&1; then
        err "Xcode Command Line Tools are not installed."
        err "Run:  xcode-select --install"
        exit 1
    fi

    if ! command -v swift >/dev/null 2>&1; then
        err "The Swift compiler is not on PATH."
        err "Install Xcode, or the Command Line Tools with:  xcode-select --install"
        exit 1
    fi
}

download_source() {
    _ref="$1"
    _dest="$2"

    need_cmd curl
    need_cmd tar
    need_cmd mktemp

    _url="${PARCEL_REPO}/archive/${_ref}.tar.gz"
    _tarball="$(mktemp "${TMPDIR:-/tmp}/parcel-src.XXXXXX")"
    # mktemp created a file; curl overwrites it. Remove it on any failure
    # after this point via the caller's EXIT trap on the extract directory,
    # plus an explicit rm of the tarball when we are done.
    say "downloading ${_url}"
    if ! curl --proto '=https' --tlsv1.2 --fail --location --progress-bar "$_url" --output "$_tarball"; then
        rm -f "$_tarball"
        err "failed to download Parcel source from ${_url}"
        err "Check PARCEL_REF (current: ${_ref}) and that ${PARCEL_REPO} is reachable."
        exit 1
    fi

    mkdir -p "$_dest"
    if ! tar -xzf "$_tarball" -C "$_dest" --strip-components 1; then
        rm -f "$_tarball"
        err "failed to unpack Parcel source"
        exit 1
    fi
    rm -f "$_tarball"

    if ! is_parcel_checkout "$_dest"; then
        err "downloaded archive did not look like a Parcel checkout"
        exit 1
    fi
}

build_parcel() {
    _src="$1"
    say "building (swift build -c release)"
    # Compiler chatter must not land on stdout: the caller captures the
    # binary path from this function. stdin is closed so SwiftPM cannot
    # stall on a keypress at "Write swift-version-….txt".
    if ! swift build -c release --package-path "$_src" </dev/null >&2; then
        err "swift build failed"
        exit 1
    fi

    if [ -x "$_src/.build/release/parcel" ]; then
        printf '%s\n' "$_src/.build/release/parcel"
        return 0
    fi

    err "build finished but .build/release/parcel was not produced"
    exit 1
}

write_env_file() {
    _bin="$1"
    _env="$2"
    cat > "$_env" <<EOF
#!/bin/sh
# Generated by the Parcel installer. Source this file from your shell profile
# to put \`parcel\` on PATH.
case ":\${PATH}:" in
    *:"${_bin}":*) ;;
    *) export PATH="${_bin}:\$PATH" ;;
esac
EOF
}

# Append a source-line to a profile if that line is not already present.
append_profile() {
    _file="$1"
    _line="$2"
    _needle="$3"

    if [ -f "$_file" ] && grep -F "$_needle" "$_file" >/dev/null 2>&1; then
        return 1
    fi

    mkdir -p "$(dirname -- "$_file")"
    if [ -f "$_file" ] && [ -s "$_file" ]; then
        printf '\n' >> "$_file"
    fi
    printf '%s\n' "$_line" >> "$_file"
    return 0
}

touch_profile() {
    _file="$1"
    _line="$2"
    _needle="$3"
    _label="$4"

    if append_profile "$_file" "$_line" "$_needle"; then
        say "updated ${_label}"
        return 0
    fi
    return 1
}

# Write the env source-line into every profile that already exists, and always
# into ~/.zshrc — that is the default login shell on macOS.
# Labels are shown as ~/… and are not paths to expand.
# shellcheck disable=SC2088
update_profiles() {
    _env="$1"
    _bin="$2"
    _modified=0

    _source_line=". \"${_env}\""
    _fish_line="fish_add_path -m \"${_bin}\""

    # Labels are shown to the user as ~/…; they are not paths to expand.
    if touch_profile "${HOME}/.zshrc" "$_source_line" "$_env" '~/.zshrc'; then
        _modified=1
    fi

    if [ -f "${HOME}/.bashrc" ]; then
        if touch_profile "${HOME}/.bashrc" "$_source_line" "$_env" '~/.bashrc'; then
            _modified=1
        fi
    fi

    if [ -f "${HOME}/.bash_profile" ]; then
        if touch_profile "${HOME}/.bash_profile" "$_source_line" "$_env" '~/.bash_profile'; then
            _modified=1
        fi
    fi

    if [ -f "${HOME}/.profile" ]; then
        if touch_profile "${HOME}/.profile" "$_source_line" "$_env" '~/.profile'; then
            _modified=1
        fi
    fi

    case "${SHELL-}" in
        */fish)
            if touch_profile "${HOME}/.config/fish/config.fish" "$_fish_line" "$_bin" '~/.config/fish/config.fish'; then
                _modified=1
            fi
            ;;
    esac

    printf '%s\n' "$_modified"
}

path_contains() {
    case ":${PATH}:" in
        *:"$1":*) return 0 ;;
        *) return 1 ;;
    esac
}

main() {
    _ref="${PARCEL_REF:-$REF_DEFAULT}"
    _modify_path=1
    _ref_from_cli=0

    if [ -n "${PARCEL_NO_MODIFY_PATH-}" ]; then
        _modify_path=0
    fi

    for _arg in "$@"; do
        case "$_arg" in
            -h | --help)
                usage
                exit 0
                ;;
            --no-modify-path)
                _modify_path=0
                ;;
            -*)
                err "unknown option: ${_arg}"
                err "Run with --help for usage."
                exit 1
                ;;
            *)
                _ref="$_arg"
                _ref_from_cli=1
                ;;
        esac
    done

    ensure_macos
    ensure_swift
    need_cmd uname
    need_cmd mkdir
    need_cmd chmod
    need_cmd grep
    need_cmd cut

    _src=""
    _tmpdir=""
    _local=""
    if _local="$(script_dir)" && is_parcel_checkout "$_local" && [ "$_ref_from_cli" -eq 0 ] && [ -z "${PARCEL_REF-}" ]; then
        _src="$_local"
        say "building from local checkout ${_src}"
    else
        _tmpdir="$(mktemp -d "${TMPDIR:-/tmp}/parcel-build.XXXXXX")"
        trap 'if [ -n "${_tmpdir-}" ]; then rm -rf "${_tmpdir}"; fi' EXIT INT HUP
        download_source "$_ref" "$_tmpdir"
        _src="$_tmpdir"
    fi

    say "installing Parcel into ${PARCEL_INSTALL}"
    _built="$(build_parcel "$_src")"

    _bin="${PARCEL_INSTALL}/bin"
    mkdir -p "$_bin"
    cp "$_built" "${_bin}/parcel"
    chmod 755 "${_bin}/parcel"

    _env="${PARCEL_INSTALL}/env"
    write_env_file "$_bin" "$_env"
    chmod 644 "$_env"

    if [ ! -x "${_bin}/parcel" ]; then
        err "installed binary is not executable: ${_bin}/parcel"
        exit 1
    fi

    _version="$("${_bin}/parcel" version 2>/dev/null || true)"
    if [ -z "$_version" ]; then
        err "installed binary could not run: ${_bin}/parcel"
        exit 1
    fi
    say "installed ${_bin}/parcel"
    say "$_version"

    _profile_changed=0
    if [ "$_modify_path" -eq 1 ]; then
        _profile_changed="$(update_profiles "$_env" "$_bin")"
    else
        say "skipped PATH modification"
    fi

    printf '\n' >&2
    if path_contains "$_bin"; then
        printf 'Parcel is installed and already on your PATH.\n\n' >&2
        printf '  parcel doctor\n' >&2
    else
        printf 'Parcel is installed. To put it on your PATH, run:\n\n' >&2
        printf '  . "%s"\n\n' "$_env" >&2
        if [ "$_profile_changed" = "1" ]; then
            printf 'A new terminal will pick this up automatically.\n\n' >&2
        elif [ "$_modify_path" -eq 1 ]; then
            printf 'Then add this line to your shell profile:\n\n' >&2
            printf '  . "%s"\n\n' "$_env" >&2
        fi
        printf '  parcel doctor\n' >&2
    fi
    printf '\n' >&2
}

main "$@"
