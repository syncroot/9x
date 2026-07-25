# Release Process

The primary public release is built by GitHub Actions. It does not require an
Apple Developer Program membership.

## One-time preparation

1. Create a public GitHub repository.
2. Confirm the name and project URL in `NOTICE`.
3. Confirm the copyright holder and download URL in `SBOM.spdx.json`.
4. Confirm that the copyright holder has the right to license the code.
5. Perform a current trademark search for the name 9x.
6. Keep GitHub Actions enabled with permission to create releases and artifact
   attestations.

## Build and test

From a clean source checkout:

```sh
make clean
make verify
```

The verification must pass without warnings.

## Test the GitHub archive locally

```sh
make github-release
```

This step requires:

- A universal arm64 and x86_64 helper.
- A macOS 13 deployment target for both architectures.
- Strict Swift 6 compilation with warnings treated as errors.
- A transparent ad-hoc signature, not an Apple Developer ID signature.
- Hardened runtime.
- Complete Apache-2.0 attribution.
- Only system frameworks and libraries.
- Plain ASCII in readable project files.
- A SHA-256 checksum.
- The exact clean source commit recorded in `SOURCE_COMMIT`.

The filename contains `unsigned` because Apple has not verified the publisher
or notarized the archive.

## Publish

1. Commit every intended release change.
2. Confirm `make verify` passes on the exact commit.
3. Create and push an annotated tag matching `VERSION`, such as `v0.1.0`.
4. Let `.github/workflows/release.yml` build the archive.
5. Confirm the workflow creates the GitHub Release, checksum, and provenance
   attestation.
6. Update `syncroot/homebrew-9x` with the release URL and SHA-256 checksum.
7. Run the Homebrew formula audit, installation test, and formula test.
8. Verify the published artifact:

   ```sh
   shasum -a 256 -c 9x-0.1.0-unsigned.zip.sha256
   gh attestation verify 9x-0.1.0-unsigned.zip \
     --repo syncroot/9x \
     --signer-workflow syncroot/9x/.github/workflows/release.yml \
     --source-ref refs/tags/v0.1.0 \
     --deny-self-hosted-runners
   ```

The workflow pins every third-party action to a full commit hash. It rejects a
tag that does not exactly match `VERSION`, an unannotated tag, or a release
commit that is not on the repository's default branch.

## Homebrew release

The tap repository is `https://github.com/syncroot/homebrew-9x`. Its formula
installs the same archive and verifies the checksum before extraction. Test:

```sh
brew tap syncroot/9x
brew trust --formula syncroot/9x/nine-x
brew install syncroot/9x/9x
brew test syncroot/9x/9x
9x version
9x off
brew uninstall syncroot/9x/9x
```

The formula must tell users to stop 9x before upgrading or uninstalling it.

## Final checks

1. Test both Homebrew and archive installation on a supported Mac.
2. Verify the published SHA-256 checksum and artifact attestation.
3. Run `9x doctor`.
4. Test add, remove, on, off, status, completion, and drag-to-Terminal.
5. Test at least one Apple app and one third-party app.
6. Confirm save and cancel behavior with an unsaved document.
7. Run `9x uninstall` and `9x uninstall --purge` in separate archive tests.
8. Confirm Homebrew removal preserves the allowlist.
9. Review `PRIVACY.md`, `SECURITY.md`, and `THREAT_MODEL.md`.
10. Confirm the release page clearly labels the archive unsigned and
    unnotarized.

Do not publish a development archive. Its filename includes `development`, and
it may have been produced from a dirty source tree.

## Optional Apple release

Apple Developer ID signing and notarization are not part of the primary
release. If a future maintainer joins the Apple Developer Program, the optional
path is:

```sh
SIGNING_IDENTITY="Developer ID Application: Name (TEAMID)" \
  make signed-distribution
NOTARY_PROFILE="9x-notary" \
  scripts/notarize.sh build/distribution/9x-0.1.0.zip
```

That path requires a Developer ID Application certificate, hardened runtime,
a secure timestamp, and a successful notarization result.
