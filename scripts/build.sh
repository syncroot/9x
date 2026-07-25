#!/bin/zsh
# SPDX-License-Identifier: Apache-2.0

emulate -LR zsh
set -euo pipefail
umask 022
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"

readonly project_root="${0:A:h:h}"
readonly source_file="${project_root}/Sources/NineXHelper/main.swift"
readonly output_dir="${BUILD_DIR:-${project_root}/build/release}"
readonly deployment_target="13.0"
readonly arm_binary="${output_dir}/9x-helper-arm64"
readonly intel_binary="${output_dir}/9x-helper-x86_64"
readonly universal_binary="${output_dir}/9x-helper"

/bin/mkdir -p "${output_dir}"

common_flags=(
    -O
    -parse-as-library
    -swift-version 6
    -warnings-as-errors
    -strict-concurrency=complete
    -framework AppKit
    -framework CoreGraphics
)

/usr/bin/xcrun swiftc \
    "${common_flags[@]}" \
    -target "arm64-apple-macosx${deployment_target}" \
    "${source_file}" \
    -o "${arm_binary}"

/usr/bin/xcrun swiftc \
    "${common_flags[@]}" \
    -target "x86_64-apple-macosx${deployment_target}" \
    "${source_file}" \
    -o "${intel_binary}"

/usr/bin/lipo -create \
    "${arm_binary}" \
    "${intel_binary}" \
    -output "${universal_binary}"
/bin/rm -f "${arm_binary}" "${intel_binary}"

if [[ -n "${SIGNING_IDENTITY:-}" ]]; then
    /usr/bin/codesign \
        --force \
        --options runtime \
        --timestamp \
        --sign "${SIGNING_IDENTITY}" \
        "${universal_binary}"
    print "Signed with Developer ID identity: ${SIGNING_IDENTITY}"
else
    /usr/bin/codesign \
        --force \
        --options runtime \
        --timestamp=none \
        --sign - \
        "${universal_binary}"
    print "Created an ad-hoc signed build."
    print "This build is not signed with an Apple Developer ID."
fi

/usr/bin/codesign --verify --strict "${universal_binary}"
/bin/chmod 755 "${universal_binary}"

print "Built: ${universal_binary}"
print "Architectures: $(/usr/bin/lipo -archs "${universal_binary}")"
