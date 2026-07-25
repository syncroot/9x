#!/bin/zsh
# SPDX-License-Identifier: Apache-2.0

emulate -LR zsh
set -euo pipefail
umask 077
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"

readonly script_dir="${0:A:h}"
if [[ "${script_dir:t}" == "scripts" &&
      -f "${script_dir:h}/VERSION" ]]
then
    readonly source_root="${script_dir:h}"
else
    readonly source_root="${script_dir}"
fi

user_home="${HOME}"
if [[ "${NINEX_TEST_MODE:-0}" == "1" &&
      -n "${NINEX_TEST_HOME:-}" ]]
then
    user_home="${NINEX_TEST_HOME:A}"
fi
readonly user_home

install_prefix="${user_home}/.local"
while (( $# > 0 )); do
    case "$1" in
        --prefix)
            (( $# >= 2 )) || {
                print -u2 "install.sh: --prefix requires a path"
                exit 64
            }
            install_prefix="$2"
            shift 2
            ;;
        -h|--help)
            print "Usage: ./install.sh [--prefix PATH]"
            exit 0
            ;;
        *)
            print -u2 "install.sh: unknown option: $1"
            exit 64
            ;;
    esac
done

install_prefix="${install_prefix:A}"
if [[ -z "${install_prefix}" ||
      "${install_prefix}" == "/" ||
      "${install_prefix}" == "${user_home}" ]]
then
    print -u2 "install.sh: unsafe installation prefix"
    exit 64
fi

if [[ -x "${source_root}/libexec/9x-helper" ]]; then
    helper_source="${source_root}/libexec/9x-helper"
else
    helper_source="${source_root}/build/release/9x-helper"
fi

[[ -x "${helper_source}" ]] || {
    print -u2 "install.sh: built helper is missing"
    print -u2 "Run scripts/build.sh first."
    exit 69
}
[[ -f "${source_root}/bin/9x" ]] || {
    print -u2 "install.sh: CLI is missing"
    exit 69
}
[[ -f "${source_root}/completions/_9x" ]] || {
    print -u2 "install.sh: zsh completion is missing"
    exit 69
}

if [[ -f "${source_root}/MANIFEST.sha256" ]]; then
    (
        cd "${source_root}"
        /usr/bin/shasum -a 256 -c MANIFEST.sha256
    )
fi

/usr/bin/codesign --verify --strict "${helper_source}"
architectures="$(/usr/bin/lipo -archs "${helper_source}")"
[[ "${architectures}" == *arm64* && "${architectures}" == *x86_64* ]] || {
    print -u2 "install.sh: helper must contain arm64 and x86_64"
    exit 65
}

readonly label="local.9x.helper"
readonly launch_domain="gui/${UID}"
readonly launch_agent="${user_home}/Library/LaunchAgents/${label}.plist"
was_loaded=0
if [[ -f "${launch_agent}" ]] &&
    /bin/launchctl print \
    "${launch_domain}/${label}" >/dev/null 2>&1
then
    was_loaded=1
    /bin/launchctl bootout \
        "${launch_domain}/${label}" >/dev/null 2>&1 || true
fi

/bin/mkdir -p \
    "${install_prefix}/bin" \
    "${install_prefix}/libexec" \
    "${install_prefix}/share/9x/docs" \
    "${install_prefix}/share/zsh/site-functions" \
    "${user_home}/Library/Application Support/9x"

/usr/bin/install -m 755 \
    "${source_root}/bin/9x" \
    "${install_prefix}/bin/9x"
/usr/bin/install -m 755 \
    "${helper_source}" \
    "${install_prefix}/libexec/9x-helper"
/usr/bin/install -m 755 \
    "${source_root}/scripts/uninstall.sh" \
    "${install_prefix}/share/9x/uninstall.sh"
/usr/bin/install -m 644 \
    "${source_root}/completions/_9x" \
    "${install_prefix}/share/zsh/site-functions/_9x"

for document in \
    LICENSE \
    NOTICE \
    README.md \
    CHANGELOG.md \
    PRIVACY.md \
    SECURITY.md \
    THREAT_MODEL.md \
    RELEASE.md \
    UNSIGNED.md \
    SBOM.spdx.json \
    SOURCE_COMMIT \
    VERSION
do
    if [[ -f "${source_root}/${document}" ]]; then
        /usr/bin/install -m 644 \
            "${source_root}/${document}" \
            "${install_prefix}/share/9x/docs/${document}"
    fi
done

readonly config_file="${user_home}/Library/Application Support/9x/apps.txt"
if [[ ! -e "${config_file}" ]]; then
    /usr/bin/touch "${config_file}"
fi
/bin/chmod 700 "${user_home}/Library/Application Support/9x"
/bin/chmod 600 "${config_file}"

/bin/rm -f \
    "${install_prefix}/share/9x/NineXHelper.swift" \
    "${user_home}/Library/Logs/9x.log"

if (( was_loaded == 1 )); then
    "${install_prefix}/bin/9x" on
fi

print "Installed 9x in ${install_prefix}"
print "No shell configuration was changed."
print "Add ${install_prefix}/bin to PATH if needed."
print "For zsh completion, add this directory to fpath:"
print "  ${install_prefix}/share/zsh/site-functions"
if (( was_loaded == 0 )); then
    print "Run '9x on' when you are ready to enable it."
fi
