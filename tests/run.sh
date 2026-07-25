#!/bin/zsh
# SPDX-License-Identifier: Apache-2.0

emulate -LR zsh
set -euo pipefail
umask 077
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"

readonly project_root="${0:A:h:h}"
readonly helper_binary="${project_root}/build/release/9x-helper"
readonly temporary_root="$(/usr/bin/mktemp -d -t nine-x-tests)"
readonly test_prefix="${temporary_root}/prefix"
readonly test_home="${temporary_root}/home"

cleanup() {
    /bin/rm -rf "${temporary_root}"
}
trap cleanup EXIT INT TERM HUP

fail() {
    print -u2 "test failure: $1"
    exit 1
}

assert_fails() {
    if "$@" >/dev/null 2>&1; then
        fail "command unexpectedly succeeded: $*"
    fi
}

scripts=(
    "${project_root}/bin/9x"
    "${project_root}/completions/_9x"
    "${project_root}/scripts/build.sh"
    "${project_root}/scripts/install.sh"
    "${project_root}/scripts/uninstall.sh"
    "${project_root}/scripts/package.sh"
    "${project_root}/scripts/notarize.sh"
    "${project_root}/scripts/release-check.sh"
    "${project_root}/tests/run.sh"
)
for script in "${scripts[@]}"; do
    /bin/zsh -n "${script}" || fail "syntax error in ${script:t}"
done

/usr/bin/xcrun swift-format lint \
    --strict \
    -r "${project_root}/Sources"

[[ -x "${helper_binary}" ]] ||
    "${project_root}/scripts/build.sh"

[[ "$("${helper_binary}" version)" == "$(<"${project_root}/VERSION")" ]] ||
    fail "helper version mismatch"
"${helper_binary}" self-test

print "com.example.Valid-App" > "${temporary_root}/valid.txt"
"${helper_binary}" validate-config "${temporary_root}/valid.txt"

print "com.example.Valid-App" > "${temporary_root}/invalid.txt"
print "injected value" >> "${temporary_root}/invalid.txt"
assert_fails \
    "${helper_binary}" validate-config "${temporary_root}/invalid.txt"

print "COM.APPLE.DOCK" > "${temporary_root}/blocked.txt"
assert_fails \
    "${helper_binary}" validate-config "${temporary_root}/blocked.txt"

synthetic_app="${temporary_root}/Dragged Test.app"
/bin/mkdir -p \
    "${synthetic_app}/Contents/MacOS"
synthetic_plist="${synthetic_app}/Contents/Info.plist"
/bin/cp \
    /usr/bin/true \
    "${synthetic_app}/Contents/MacOS/DraggedTest"
/usr/bin/plutil -create xml1 "${synthetic_plist}"
/usr/bin/plutil -insert CFBundleIdentifier \
    -string "com.example.DraggedTest" "${synthetic_plist}"
/usr/bin/plutil -insert CFBundleExecutable \
    -string "DraggedTest" "${synthetic_plist}"
/usr/bin/plutil -insert CFBundleName \
    -string "Dragged Test" "${synthetic_plist}"
/usr/bin/plutil -insert CFBundlePackageType \
    -string "APPL" "${synthetic_plist}"
resolved_synthetic_app="$(
    "${helper_binary}" resolve-app "${synthetic_app}"
)"
[[ "${resolved_synthetic_app}" == "com.example.DraggedTest" ]] ||
    fail "application path resolution failed"

asan_helper="${temporary_root}/9x-helper-asan"
ASAN_OPTIONS=detect_leaks=0 /usr/bin/xcrun swiftc \
    -g \
    -sanitize=address \
    -parse-as-library \
    -swift-version 6 \
    -strict-concurrency=complete \
    -target arm64-apple-macosx13.0 \
    -framework AppKit \
    -framework CoreGraphics \
    "${project_root}/Sources/NineXHelper/main.swift" \
    -o "${asan_helper}"
ASAN_OPTIONS=detect_leaks=0 \
    "${asan_helper}" resolve-app "Microsoft PowerPoint" >/dev/null
ASAN_OPTIONS=detect_leaks=0 \
    "${asan_helper}" validate-config "${temporary_root}/valid.txt"

/bin/mkdir -p "${test_home}"
/usr/bin/env \
    NINEX_TEST_MODE=1 \
    NINEX_TEST_HOME="${test_home}" \
    "${project_root}/scripts/install.sh" \
    --prefix "${test_prefix}" >/dev/null

readonly test_cli="${test_prefix}/bin/9x"
[[ -x "${test_cli}" ]] || fail "installer did not install the CLI"
[[ -x "${test_prefix}/libexec/9x-helper" ]] ||
    fail "installer did not install the helper"
[[ -f "${test_prefix}/share/zsh/site-functions/_9x" ]] ||
    fail "installer did not install completion"
[[ -x "${test_prefix}/share/9x/uninstall.sh" ]] ||
    fail "installer did not install the uninstaller"

test_env=(
    /usr/bin/env
    NINEX_TEST_MODE=1
    NINEX_TEST_HOME="${test_home}"
)

"${test_env[@]}" "${test_cli}" add "com.example.Valid-App" >/dev/null
"${test_env[@]}" "${test_cli}" add "COM.EXAMPLE.VALID-APP" |
    /usr/bin/grep -q "Already allowlisted" ||
    fail "case-insensitive duplicate detection failed"

config_file="${test_home}/Library/Application Support/9x/apps.txt"
[[ "$(/usr/bin/stat -f '%Lp' "${config_file}")" == "600" ]] ||
    fail "allowlist permissions are not 600"
[[ "$(/usr/bin/wc -l < "${config_file}" | /usr/bin/tr -d ' ')" == "1" ]] ||
    fail "duplicate allowlist entry was written"

assert_fails \
    "${test_env[@]}" "${test_cli}" add $'com.example.good\ncom.example.bad'
assert_fails \
    "${test_env[@]}" "${test_cli}" add "COM.APPLE.DOCK"

"${test_env[@]}" "${test_cli}" on >/dev/null
test_plist="${test_home}/Library/LaunchAgents/local.9x.helper.plist"
/usr/bin/plutil -lint "${test_plist}" >/dev/null
[[ "$(/usr/bin/stat -f '%Lp' "${test_plist}")" == "600" ]] ||
    fail "launch agent permissions are not 600"
if /usr/bin/plutil -extract StandardOutPath raw "${test_plist}" \
    >/dev/null 2>&1
then
    fail "launch agent contains an unbounded file log"
fi

"${test_env[@]}" "${test_cli}" doctor >/dev/null
"${test_env[@]}" "${test_cli}" remove "COM.EXAMPLE.VALID-APP" \
    >/dev/null
[[ ! -s "${config_file}" ]] || fail "remove did not update allowlist"

if /usr/bin/grep -Eq \
    'forceTerminate|CGEventPost|AXUIElement|URLSession|Network[.]framework' \
    "${project_root}/Sources/NineXHelper/main.swift"
then
    fail "helper contains a prohibited API"
fi

/usr/bin/touch "${test_prefix}/INSTALL_RECEIPT.json"
assert_fails \
    "${test_env[@]}" "${test_cli}" uninstall
[[ -x "${test_cli}" ]] ||
    fail "Homebrew-managed uninstall removed the CLI"
/bin/rm -f "${test_prefix}/INSTALL_RECEIPT.json"

"${test_env[@]}" "${test_cli}" uninstall --purge >/dev/null
[[ ! -e "${test_prefix}/bin/9x" ]] ||
    fail "uninstaller left the CLI behind"
[[ ! -e "${test_home}/Library/Application Support/9x" ]] ||
    fail "purge left settings behind"

print "Tests: pass"
