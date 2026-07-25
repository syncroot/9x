# Threat Model

## Purpose

9x turns a confirmed close-window action into a normal Quit request for an
application selected by the user.

## Protected assets

- Unsaved user work.
- The integrity of the application allowlist.
- The user's macOS session.
- The integrity of the installed helper and command-line tool.
- Private information visible through input events or window metadata.

## Trust boundaries

The user trusts:

- The downloaded 9x release and its checksum.
- GitHub Actions and the verified artifact provenance.
- The official Homebrew tap when Homebrew installation is used.
- macOS AppKit, CoreGraphics, launchd, and the unified log.
- Applications that the user explicitly adds to the allowlist.

9x does not trust arbitrary shell PATH entries, malformed configuration lines,
background applications, or clicks outside the standard close-button region.

## Controls

### Privilege

9x runs as a per-user LaunchAgent. It does not use sudo, root privileges,
setuid files, kernel extensions, or privileged helpers.

### Process selection

The helper requires all of the following before sending Quit:

1. The application bundle identifier is in the local allowlist.
2. The application is not a protected macOS component.
3. The application is the frontmost regular application.
4. The pointer is inside a bounded standard or inset close-button region.
5. Mouse down and mouse up occur in that region within three seconds.
6. The exact clicked window is no longer on-screen before Quit is requested.

### Termination

The helper uses the normal AppKit terminate request. It does not use signals,
force termination, event injection, or Accessibility actions. The target
application keeps control of save prompts and cancellation.

### Configuration

The CLI validates bundle identifiers, rejects control characters, blocks
protected components without regard to capitalization, serializes updates,
writes through a temporary file, and uses mode 600.

### Supply chain

The CLI and scripts set a fixed system PATH and use absolute paths for system
tools. End users receive a prebuilt universal helper. Distribution checks
require a transparent ad-hoc signature, hardened runtime, complete attribution,
and a SHA-256 checksum. The tagged GitHub workflow pins actions to immutable
commit hashes, builds the archive, records the exact source commit, generates a
GitHub artifact attestation, and publishes the archive with its checksum.
The official Homebrew formula requires the exact published checksum before it
installs that archive.

The primary release is not signed with an Apple Developer ID and is not
notarized. The filename and bundled warning state this directly.

### Privacy

The helper subscribes only to left mouse button events. It has no network code
and does not record application names, bundle identifiers, mouse coordinates,
or user content in its logs.

## Residual risks

- A custom window can place another control at the standard close-button
  location. Requiring the exact window to disappear reduces this risk.
- A target application can implement unusual termination behavior.
- A compromised user account can alter user-owned binaries and configuration.
- A compromised source repository, GitHub workflow, action dependency, or
  build platform can produce a malicious release.
- An attacker can modify an unsigned archive. Checksum and provenance
  verification detect modification only when the verifier obtains trusted
  release metadata from GitHub.
- GitHub provenance does not provide Apple's publisher identity verification or
  notarization scan, and does not prove the source has no vulnerabilities.

## Out of scope

- Protecting a user account already controlled by an attacker.
- Guaranteeing behavior for custom nonstandard window systems.
- Preventing a user from manually quitting an application.
- Replacing backups or application autosave.
