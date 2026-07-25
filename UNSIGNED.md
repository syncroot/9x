# Unsigned GitHub Release

This archive is not signed with an Apple Developer ID and is not notarized by
Apple. The helper has an ad-hoc code signature so macOS can validate its own
contents, but Apple has not verified the identity of the publisher or scanned
this archive through its notarization service.

Before installing:

1. Download the archive and its `.sha256` file from the same GitHub Release.
2. Verify the checksum:

   ```sh
   shasum -a 256 -c 9x-0.1.0-unsigned.zip.sha256
   ```

3. If GitHub CLI is installed, verify the build provenance:

   ```sh
   gh attestation verify 9x-0.1.0-unsigned.zip \
     --repo syncroot/9x \
     --signer-workflow syncroot/9x/.github/workflows/release.yml \
     --source-ref refs/tags/v0.1.0 \
     --deny-self-hosted-runners
```

macOS may block the helper because its developer cannot be verified. First try
to run 9x. If macOS blocks it and you trust the verified download, open System
Settings, choose Privacy & Security, and use Open Anyway for the blocked
helper. Then try `9x on` again.

Do not disable Gatekeeper globally. If you do not want to approve an unsigned
binary, build 9x from the tagged source instead.
