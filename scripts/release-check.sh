#!/bin/zsh
# SPDX-License-Identifier: Apache-2.0

emulate -LR zsh
set -euo pipefail
umask 022
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"

readonly project_root="${0:A:h:h}"
readonly helper_binary="${project_root}/build/release/9x-helper"
mode="development"

if (( $# > 1 )); then
    print -u2 "Usage: scripts/release-check.sh [--github|--apple]"
    exit 64
fi
if (( $# == 1 )); then
    case "$1" in
        --github)
            mode="github"
            ;;
        --apple|--distribution)
            mode="apple"
            ;;
        *)
            print -u2 "Usage: scripts/release-check.sh [--github|--apple]"
            exit 64
            ;;
    esac
fi

"${project_root}/tests/run.sh"

[[ -x "${helper_binary}" ]] || {
    print -u2 "release-check: helper is missing"
    exit 69
}

/usr/bin/codesign --verify --strict "${helper_binary}"
architectures="$(/usr/bin/lipo -archs "${helper_binary}")"
[[ "${architectures}" == *arm64* && "${architectures}" == *x86_64* ]] || {
    print -u2 "release-check: helper is not universal"
    exit 65
}

min_versions=(
    "${(@f)$(/usr/bin/otool -l "${helper_binary}" |
        /usr/bin/awk '/minos/{print $2}')}"
)
(( ${#min_versions[@]} >= 2 )) || {
    print -u2 "release-check: deployment targets are missing"
    exit 65
}
for minimum_version in "${min_versions[@]}"; do
    [[ "${minimum_version}" == "13.0" ]] || {
        print -u2 \
            "release-check: unexpected deployment target ${minimum_version}"
        exit 65
    }
done

foreign_libraries="$(
    /usr/bin/otool -L "${helper_binary}" |
        /usr/bin/awk '/^\t/{print $1}' |
        /usr/bin/grep -Ev '^(/System/Library/|/usr/lib/)' || true
)"
[[ -z "${foreign_libraries}" ]] || {
    print -u2 "release-check: found a non-system dynamic library"
    print -u2 "${foreign_libraries}"
    exit 65
}

version="$(<"${project_root}/VERSION")"
[[ "$("${helper_binary}" version)" == "${version}" ]] || {
    print -u2 "release-check: helper version mismatch"
    exit 65
}
[[ "$("${project_root}/bin/9x" version)" == "9x ${version}" ]] || {
    print -u2 "release-check: CLI version mismatch"
    exit 65
}

readable_files=(
    "${project_root}/README.md"
    "${project_root}/CHANGELOG.md"
    "${project_root}/CONTRIBUTING.md"
    "${project_root}/PRIVACY.md"
    "${project_root}/SECURITY.md"
    "${project_root}/THREAT_MODEL.md"
    "${project_root}/RELEASE.md"
    "${project_root}/UNSIGNED.md"
    "${project_root}/LICENSE"
    "${project_root}/NOTICE"
    "${project_root}/VERSION"
    "${project_root}/SBOM.spdx.json"
    "${project_root}/Makefile"
    "${project_root}/.github/workflows/ci.yml"
    "${project_root}/.github/workflows/release.yml"
    "${project_root}/.github/dependabot.yml"
    "${project_root}/.gitignore"
    "${project_root}/bin/9x"
    "${project_root}/completions/_9x"
    "${project_root}/scripts/build.sh"
    "${project_root}/scripts/install.sh"
    "${project_root}/scripts/uninstall.sh"
    "${project_root}/scripts/package.sh"
    "${project_root}/scripts/notarize.sh"
    "${project_root}/scripts/release-check.sh"
    "${project_root}/tests/run.sh"
    "${project_root}/Sources/NineXHelper/main.swift"
)

for readable_file in "${readable_files[@]}"; do
    [[ -f "${readable_file}" ]] || {
        print -u2 "release-check: missing ${readable_file:t}"
        exit 66
    }
    if LC_ALL=C /usr/bin/perl -ne \
        'if (/[^\x09\x0a\x0d\x20-\x7e]/) { exit 1 }' \
        "${readable_file}"
    then
        :
    else
        print -u2 "release-check: non-ASCII text in ${readable_file:t}"
        exit 65
    fi
done

unpinned_actions="$(
    /usr/bin/awk '/^[[:space:]]*uses:/{print}' \
        "${project_root}/.github/workflows/"*.yml |
        /usr/bin/grep -Ev \
            '@[0-9a-f]{40}([[:space:]]*(#.*)?)?$' ||
        true
)"
if [[ -n "${unpinned_actions}" ]]; then
    print -u2 "release-check: GitHub actions must use full commit hashes"
    print -u2 "${unpinned_actions}"
    exit 65
fi

if /usr/bin/grep -R \
    --exclude-dir=.git \
    --exclude-dir=build \
    -- "${project_root:h}" "${project_root}" >/dev/null
then
    print -u2 "release-check: found a hard-coded developer home path"
    exit 65
fi

if [[ "${mode}" != "development" ]]; then
    if /usr/bin/grep -Eq \
        'AUTHOR_NAME|PROJECT_URL' \
        "${project_root}/NOTICE" \
        "${project_root}/SBOM.spdx.json"
    then
        print -u2 "release-check: NOTICE still contains placeholders"
        exit 65
    fi
fi

if [[ "${mode}" == "github" ]]; then
    signing_details="$(
        /usr/bin/codesign -dvvv "${helper_binary}" 2>&1
    )"
    [[ "${signing_details}" == *"Signature=adhoc"* ]] || {
        print -u2 "release-check: GitHub package must be ad-hoc signed"
        exit 77
    }
    [[ "${signing_details}" == *"(adhoc,runtime)"* ]] || {
        print -u2 "release-check: hardened runtime is required"
        exit 77
    }
    [[ "${signing_details}" != *"Authority=Developer ID Application:"* ]] || {
        print -u2 "release-check: GitHub package must not claim Apple signing"
        exit 77
    }
fi

if [[ "${mode}" == "apple" ]]; then
    signing_details="$(
        /usr/bin/codesign -dvvv "${helper_binary}" 2>&1
    )"
    [[ "${signing_details}" == *"Authority=Developer ID Application:"* ]] || {
        print -u2 "release-check: Developer ID signature is required"
        exit 77
    }
    [[ "${signing_details}" == *"flags=0x10000(runtime)"* ]] || {
        print -u2 "release-check: hardened runtime is required"
        exit 77
    }
    [[ "${signing_details}" == *"Timestamp="* ]] || {
        print -u2 "release-check: secure timestamp is required"
        exit 77
    }
fi

print "Release check: pass"
case "${mode}" in
    development)
        print "Public package signing and NOTICE identity were not required."
        ;;
    github)
        print "GitHub unsigned-package checks passed."
        ;;
    apple)
        print "Apple Developer ID distribution checks passed."
        ;;
esac
