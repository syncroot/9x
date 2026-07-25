#!/bin/zsh
# SPDX-License-Identifier: Apache-2.0

emulate -LR zsh
set -euo pipefail
umask 077
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"

readonly script_path="${0:A}"
readonly install_prefix="${script_path:h:h:h}"
readonly label="local.9x.helper"
readonly launch_domain="gui/${UID}"
user_home="${HOME}"
if [[ "${NINEX_TEST_MODE:-0}" == "1" &&
      -n "${NINEX_TEST_HOME:-}" ]]
then
    user_home="${NINEX_TEST_HOME:A}"
fi
readonly user_home
readonly launch_agent="${user_home}/Library/LaunchAgents/${label}.plist"
readonly config_dir="${user_home}/Library/Application Support/9x"
purge=0

if (( $# > 1 )); then
    print -u2 "Usage: 9x uninstall [--purge]"
    exit 64
fi
if (( $# == 1 )); then
    [[ "$1" == "--purge" ]] || {
        print -u2 "Usage: 9x uninstall [--purge]"
        exit 64
    }
    purge=1
fi

if [[ -z "${install_prefix}" ||
      "${install_prefix}" == "/" ||
      "${install_prefix}" == "${user_home}" ]]
then
    print -u2 "9x uninstall: unsafe installation prefix"
    exit 64
fi

if [[ "${NINEX_TEST_MODE:-0}" != "1" &&
    -f "${launch_agent}" ]] &&
    /bin/launchctl print \
    "${launch_domain}/${label}" >/dev/null 2>&1
then
    /bin/launchctl bootout \
        "${launch_domain}/${label}" >/dev/null 2>&1 || true
fi

/bin/rm -f \
    "${launch_agent}" \
    "${user_home}/Library/Logs/9x.log" \
    "${install_prefix}/bin/9x" \
    "${install_prefix}/libexec/9x-helper" \
    "${install_prefix}/share/zsh/site-functions/_9x"
/bin/rm -rf "${install_prefix}/share/9x"

if (( purge == 1 )); then
    /bin/rm -rf "${config_dir}"
    print "Removed 9x, its allowlist, and its local settings."
else
    print "Removed 9x. The allowlist remains at:"
    print "  ${config_dir}/apps.txt"
fi

print "No shell configuration was changed."
