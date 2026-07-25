# Contributing

Contributions should be small, reviewable, and directly related to 9x.

## Development

Requirements:

- macOS
- Xcode with Swift 6
- zsh

Run all checks before submitting a change:

```sh
make verify
```

The checks compile strict Swift 6 code for Intel and Apple Silicon, run CLI and
configuration tests, validate shell and plist syntax, inspect deployment
targets, and enforce plain ASCII in human-readable project files.

## Code rules

- Do not add root access, sudo, setuid behavior, kernel components, event
  injection, Accessibility control, telemetry, or network access.
- Keep the normal AppKit termination path. Do not force-terminate applications.
- Treat the allowlist as private user data.
- Use fixed command paths in security-sensitive shell code.
- Add a test for every behavior or security fix.
- Keep user-facing text short, specific, and plain ASCII.

## Changes

A pull request should explain:

- What problem it solves.
- How the behavior changes.
- How it was tested.
- Any privacy, security, or compatibility impact.

Security vulnerabilities should follow `SECURITY.md`.
