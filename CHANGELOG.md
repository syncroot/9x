# Changelog

## 0.1.0

- Added an allowlisted close-to-quit helper for macOS.
- Added case-insensitive app-name resolution and zsh completion.
- Added support for dragging an application into Terminal.
- Added frontmost-app, close-circle, and closed-window verification.
- Added bounded close verification for applications that retain off-screen
  windows.
- Added support for inset traffic-light controls used by Microsoft PowerPoint.
- Added protected system application blocking.
- Added private atomic allowlist updates.
- Added portable user-level installation and complete uninstallation.
- Added universal arm64 and x86_64 builds for macOS 13 or later.
- Added strict Swift 6 compilation and automated tests.
- Added an unsigned GitHub release path with hardened runtime, checksums, pinned
  workflow dependencies, and cryptographic build provenance.
- Added Homebrew as the recommended installation path while retaining a
  manually verified GitHub archive option.
- Kept Developer ID signing and notarization as an optional future path.
- Added security, privacy, threat model, licensing, and contribution documents.
