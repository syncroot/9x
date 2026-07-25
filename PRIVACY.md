# Privacy

9x works locally on the Mac. It has no network code, telemetry, analytics,
advertising, account system, or update service.

## Data observed

While enabled, the helper receives global left mouse down and left mouse up
events from macOS. It uses:

- Mouse location.
- Public on-screen window bounds and window identifiers.
- The owning process identifier and application bundle identifier.
- The local allowlist.

It does not subscribe to keyboard events. It does not read document contents,
window titles, clipboard contents, files belonging to applications, passwords,
or browser history.

## Data stored

The allowlist is stored at:

```text
~/Library/Application Support/9x/apps.txt
```

The file is readable and writable only by the current user. It contains bundle
identifiers selected by the user.

9x writes short operational messages to the macOS unified log. These messages
do not contain application names, bundle identifiers, document names, mouse
coordinates, or user content. macOS manages retention of the unified log.

## Data transmission

9x does not transmit data. There are no third-party services.

## Removal

`9x uninstall --purge` stops the helper and removes the program, allowlist,
LaunchAgent, and local settings.
