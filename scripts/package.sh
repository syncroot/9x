#!/bin/zsh
# SPDX-License-Identifier: Apache-2.0

emulate -LR zsh
set -euo pipefail
umask 022
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"

readonly project_root="${0:A:h:h}"
readonly version="$(<"${project_root}/VERSION")"
mode="github"

if (( $# > 1 )); then
    print -u2 "Usage: scripts/package.sh [--development|--github|--apple]"
    exit 64
fi
if (( $# == 1 )); then
    case "$1" in
        --development)
            mode="development"
            ;;
        --github)
            mode="github"
            ;;
        --apple|--distribution)
            mode="apple"
            ;;
        *)
            print -u2 \
                "Usage: scripts/package.sh [--development|--github|--apple]"
            exit 64
            ;;
    esac
fi

if source_commit="$(
    /usr/bin/git -C "${project_root}" rev-parse HEAD 2>/dev/null
)"
then
    :
else
    source_commit="unversioned"
fi
if working_tree_state="$(
    /usr/bin/git -C "${project_root}" status --porcelain 2>/dev/null
)"
then
    :
else
    if [[ "${mode}" != "development" ]]; then
        print -u2 "package.sh: public packages require a Git checkout"
        exit 65
    fi
    working_tree_state="unknown"
fi
if [[ "${mode}" != "development" &&
      ! "${source_commit}" =~ '^[0-9a-f]{40}$' ]]
then
    print -u2 "package.sh: public packages require an exact Git commit"
    exit 65
fi
if [[ -n "${working_tree_state}" ]]; then
    if [[ "${mode}" != "development" ]]; then
        print -u2 "package.sh: public packages require a clean Git tree"
        exit 65
    fi
    source_commit="${source_commit}-dirty"
fi

case "${mode}" in
    development)
        "${project_root}/scripts/build.sh"
        "${project_root}/scripts/release-check.sh"
        package_name="9x-${version}-development"
        ;;
    github)
        SIGNING_IDENTITY="" "${project_root}/scripts/build.sh"
        "${project_root}/scripts/release-check.sh" --github
        package_name="9x-${version}-unsigned"
        ;;
    apple)
        [[ -n "${SIGNING_IDENTITY:-}" ]] || {
            print -u2 \
                "package.sh: --apple requires SIGNING_IDENTITY"
            exit 64
        }
        "${project_root}/scripts/build.sh"
        "${project_root}/scripts/release-check.sh" --apple
        package_name="9x-${version}"
        ;;
esac

readonly distribution_dir="${project_root}/build/distribution"
readonly stage_parent="${project_root}/build/stage"
readonly stage_root="${stage_parent}/${package_name}"
readonly archive="${distribution_dir}/${package_name}.zip"

/bin/rm -rf "${stage_root}"
/bin/mkdir -p \
    "${stage_root}/bin" \
    "${stage_root}/libexec" \
    "${stage_root}/completions" \
    "${stage_root}/scripts"

/bin/cp "${project_root}/bin/9x" "${stage_root}/bin/9x"
/bin/cp \
    "${project_root}/build/release/9x-helper" \
    "${stage_root}/libexec/9x-helper"
/bin/cp \
    "${project_root}/completions/_9x" \
    "${stage_root}/completions/_9x"
/bin/cp \
    "${project_root}/scripts/install.sh" \
    "${stage_root}/install.sh"
/bin/cp \
    "${project_root}/scripts/uninstall.sh" \
    "${stage_root}/scripts/uninstall.sh"

for document in \
    README.md \
    CHANGELOG.md \
    PRIVACY.md \
    SECURITY.md \
    THREAT_MODEL.md \
    RELEASE.md \
    LICENSE \
    NOTICE \
    VERSION \
    SBOM.spdx.json
do
    /bin/cp \
        "${project_root}/${document}" \
        "${stage_root}/${document}"
done

if [[ "${mode}" == "github" ]]; then
    /bin/cp \
        "${project_root}/UNSIGNED.md" \
        "${stage_root}/UNSIGNED.md"
fi

print -r -- "${source_commit}" > "${stage_root}/SOURCE_COMMIT"

/bin/chmod 755 \
    "${stage_root}/bin/9x" \
    "${stage_root}/libexec/9x-helper" \
    "${stage_root}/install.sh" \
    "${stage_root}/scripts/uninstall.sh"
/bin/chmod 644 \
    "${stage_root}/completions/_9x" \
    "${stage_root}"/*.md \
    "${stage_root}/LICENSE" \
    "${stage_root}/NOTICE" \
    "${stage_root}/SOURCE_COMMIT" \
    "${stage_root}/VERSION" \
    "${stage_root}/SBOM.spdx.json"

(
    cd "${stage_root}"
    /usr/bin/find . -type f ! -name MANIFEST.sha256 -print |
        LC_ALL=C /usr/bin/sort |
        while IFS= read -r packaged_file; do
            /usr/bin/shasum -a 256 "${packaged_file}"
        done > MANIFEST.sha256
)
/bin/chmod 644 "${stage_root}/MANIFEST.sha256"

/bin/mkdir -p "${distribution_dir}"
/bin/rm -f "${archive}" "${archive}.sha256"
(
    cd "${stage_parent}"
    /usr/bin/ditto \
        -c \
        -k \
        --keepParent \
        "${package_name}" \
        "${archive}"
)
(
    cd "${distribution_dir}"
    /usr/bin/shasum -a 256 "${archive:t}" > "${archive:t}.sha256"
    /usr/bin/shasum -a 256 -c "${archive:t}.sha256"
)

print "Package: ${archive}"
print "Checksum: ${archive}.sha256"
case "${mode}" in
    github)
        print "This package is not signed with Apple Developer ID or notarized."
        print "Publish it with its checksum and GitHub artifact attestation."
        ;;
    apple)
    print "Submit the archive with scripts/notarize.sh before release."
        ;;
esac
