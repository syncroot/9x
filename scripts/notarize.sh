#!/bin/zsh
# SPDX-License-Identifier: Apache-2.0

emulate -LR zsh
set -euo pipefail
umask 077
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"

if (( $# != 1 )); then
    print -u2 "Usage: NOTARY_PROFILE=name scripts/notarize.sh ARCHIVE"
    exit 64
fi

readonly archive="${1:A}"
readonly profile="${NOTARY_PROFILE:-}"

[[ -f "${archive}" ]] || {
    print -u2 "notarize.sh: archive does not exist"
    exit 66
}
[[ -n "${profile}" ]] || {
    print -u2 "notarize.sh: NOTARY_PROFILE is required"
    exit 64
}

/usr/bin/xcrun notarytool submit \
    "${archive}" \
    --keychain-profile "${profile}" \
    --wait

case "${archive:l}" in
    *.pkg|*.dmg)
        /usr/bin/xcrun stapler staple "${archive}"
        /usr/bin/xcrun stapler validate "${archive}"
        ;;
    *.zip)
        print "ZIP notarization completed."
        print "Notarization tickets cannot be stapled to ZIP archives."
        ;;
    *)
        print -u2 "notarize.sh: unsupported archive type"
        exit 65
        ;;
esac
