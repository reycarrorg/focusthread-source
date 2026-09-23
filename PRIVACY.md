# FocusThread privacy model

FocusThread is designed so its default privacy claims can be inspected in source and in the signed application, rather than requiring trust in a policy alone.

## Network boundary

The host app, widget, and Share extension are sandboxed. None declares the outbound-network entitlement `com.apple.security.network.client`; the project also declares no inbound-network entitlement.

Consequences:

- FocusThread cannot directly fetch stock quotes, weather, remote tasks, updates, analytics configuration, or advertisements.
- Opening a user-selected Markdown link hands that URL to the user's default browser. The browser is a separate process with its own permissions.
- A user-created Shortcut may fetch external data before it calls a FocusThread App Intent. That traffic belongs to the Shortcut and its chosen provider. FocusThread receives only the final value the user chose to pass in.
- macOS and the App Store may independently perform system update checks; that is not network activity initiated by the app binary.

Run `./scripts/audit-privacy.sh /path/to/FocusThread.app` to inspect the source configuration and the entitlements of an extracted, installed, or mounted app. The packaging script runs this audit against the mounted disk-image copy automatically.

## Data stored locally

The app stores one versioned state document containing:

- current focus and optional supporting note;
- optional bounded history of completed, replaced, and cleared focuses;
- the small Up Next list;
- timer state (phase, duration, start/end state—not per-second ticks);
- locally supplied Pulse values and their source/update timestamps;
- display and behavior preferences.

For a properly signed App Group build, this data is designed to live under the current macOS user's Group Containers directory for:

```text
group.com.bigsby.FocusThread
```

If a development or local package cannot access the App Group, the host app uses its private sandbox's Application Support folder and shows a non-blocking explanation in Privacy settings. Extensions do not silently fall back to their separate sandbox containers: their action fails explicitly until the shared entitlement is available. The exact host location is shown in the in-app Privacy Inspector. The provisioned cross-process path is source-configured and builds, but was not provisioned and runtime-tested in this handoff.

State writes are versioned, coordinated, bounded, and atomic. A last-known-good local backup is retained so an interrupted write or incompatible document does not silently destroy the current focus.

The state and recovery copy are readable JSON. FocusThread protects them with the macOS user account, sandbox/container controls, and mode `0600` file permissions; it does not add application-level encryption. Explicit JSON/CSV exports are also plaintext and leave the sandbox at the user-selected destination, where that destination's permissions and backups apply.

## Data not collected

FocusThread has no developer server and transmits no user content. It contains no analytics, advertising, attribution, remote logging, or crash-upload SDK. There is no account, device identifier, remote configuration, or cross-app tracking.

The privacy manifest declares no tracking and no collected-data categories.

## Permissions and capabilities

The fully provisioned main app declares:

- App Sandbox;
- its own App Group, shared with its widget and Share extension;
- user-selected file read/write access for explicit import/export.

The ad-hoc DMG/ZIP intentionally omit this `group.` App Group because the package has no Apple-issued profile or team authorization for it; a provisioned build is required for deterministic shared access. They retain App Sandbox and explicit user-selected file access. Consequently, the local package's host features work in one private container, while WidgetKit, Share, and cross-process Shortcuts require a normally provisioned build from the same source.

It does not declare access to:

- network client/server;
- iCloud or CloudKit;
- camera or microphone;
- location;
- contacts, calendars, or Reminders;
- photos or music libraries;
- Bluetooth or USB;
- Apple Events automation;
- Accessibility or input monitoring;
- Full Disk Access.

The app does not poll the clipboard. Clipboard content is read only after the user chooses Paste or invokes a user-configured explicit action.

## Widgets, Services, Share, and Shortcuts

- Widgets read the same local state and mutate it only through allowlisted App Intents.
- The macOS Service and Share extension accept text the user explicitly sends.
- The URL scheme accepts a limited grammar, bounds text lengths, and treats values as data—not executable commands. It does not authenticate callers: another local app, or a webpage after browser/macOS mediation, may invoke allowlisted set/clear/complete/timer/Pulse routes. There is no shell-execution or full-reset URL, but callers can replace or clear visible content.
- App Intents make requested local changes. Their metadata may be processed by macOS/Shortcuts according to Apple's platform behavior, but FocusThread does not transmit that metadata to the developer.

## History and deletion

History can be disabled and has a configurable upper bound. Clearing the current focus is separate from clearing history. Clearing history and a full local reset are previewed and require confirmation in the app; export is offered before reset. These privacy-clearing operations replace the primary document with sanitized state and purge its recovery backup so deleted content is not retained there. They also discard any in-memory Undo copy.

Removing the app bundle does not automatically remove its local sandbox or App Group container. The app's reset action replaces its owned document with a blank initial state and removes its recovery backup. It cannot securely erase copies retained in Time Machine, APFS snapshots, other user backups, or previously exported files. A fully provisioned build uses the matching Group Containers directory; the local package uses the app container path displayed by its Privacy Inspector.

## Privacy curtain

Presentation Privacy replaces focus, Pulse, and ticker content with neutral labels in the menu bar and widgets. It is a convenience for screen sharing, not a security control and not a claim that the app can detect every recording or broadcast.

## Reporting a concern

Please open a minimal issue that does not include focus text, history, Pulse values, file exports, API credentials, or other private content. See [SECURITY.md](SECURITY.md).
