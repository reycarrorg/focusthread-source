<div align="center">
  <h1>FocusThread</h1>
  <p><strong>Turn one line in your Mac menu bar into a focus timer.</strong></p>
  <p>macOS 14+ · Swift · Source distribution</p>
  <p><a href="#first-session">First session</a> · <a href="#requirements">Requirements</a> · <a href="#build-and-verify">Build and verify</a> · <a href="#automation">Automation</a> · <a href="#repository-layout">Repository layout</a> · <a href="#license">License</a></p>
</div>

## First session

Build the app with the instructions below. Once the menu-bar item appears, click to enter a short intention such as “Review the lab notes.” Start a countdown, then check that the remaining time still makes sense after sleep or relaunch.

| Gesture | Result |
| --- | --- |
| Drag text onto the menu-bar item | Set the focus from a selection. |
| <kbd>Shift</kbd> + click | Clear the current focus with an undo option. |
| <kbd>Command</kbd> + click | Mark the focus complete. |
| <kbd>Option</kbd> + click | Rotate the display. |

For a first build, check local timer persistence before adding widgets. The widget and Share targets need a working App Group. Keep results for those targets separate from a local app launch. [Build reproducibility](https://github.com/reycarrorg/focusthread-source/pull/1) and [package recovery](https://github.com/reycarrorg/focusthread-source/pull/3) have separate review histories.

### Export provenance

This public repository is a clean source export from the FocusThread tree at
local commit `920e357`. It does not include private repository history or a
prebuilt app. The build and runtime statements below describe the source
project's prior validation; a new local candidate must be checked separately.

![FocusThread icon](Resources/App/Assets.xcassets/AppIcon.appiconset/AppIcon-128@2x.png)

FocusThread is an original, open-source macOS menu-bar focus companion. It keeps one intention visible, adds a durable visual timer, can rotate compact local metrics such as stock quotes, and includes real desktop widgets for a properly provisioned App Group build—all without giving its targets permission to access the internet.

The project is inspired by the useful *interaction category* of single-focus menu-bar apps, including One Thing. It was independently written from scratch with its own name, icon, code, layouts, wording, and expanded feature set. It contains no copied third-party source or artwork and does not claim a license to either.

## Highlights

- Native menu-bar focus text with Markdown styling, width safety, full-text tooltip, prefix/suffix styling, a permanent recovery icon, and an explicit double-click/context-menu action for links.
- Click-to-edit popover, Shift-click clear with undo, Command-click complete, Option-click display rotation, and a native right-click menu.
- Drag text directly onto the menu-bar item.
- Focus countdowns and count-up sessions that persist wall-clock timestamps so elapsed time can be reconciled after relaunch or sleep without writing timer ticks to disk.
- Visual timer progress in the menu bar, editor, optional floating timer, and, in provisioned builds, widgets.
- In a provisioned App Group build, small and medium WidgetKit widgets with interactive complete, pause/resume, and add-time controls.
- Optional bounded local history for completed, replaced, and cleared focuses, plus a deliberately small **Up Next** shelf.
- **Pulse** mode for short local metrics: stocks, deadlines, build status, weather snapshots, or anything else a Shortcut or script can provide.
- A local `focusthread:` URL scheme, command-line bridge, and macOS Service; provisioned builds also expose cross-process App Intents/Shortcuts and a Share extension.
- Separate explicit global shortcuts for opening the editor and setting focus from the clipboard; no passive clipboard monitoring.
- JSON export/import and CSV/JSON Pulse import.
- Presentation Privacy mode that replaces sensitive focus text with a neutral label in glanceable surfaces.
- An in-app privacy inspector and a build-time entitlement audit.
- VoiceOver labels, keyboard access, high-contrast system colors, non-color trend symbols, and reduced-motion-aware presentation.

## Privacy by capability, not promises

The shipping target is sandboxed and deliberately omits `com.apple.security.network.client`. That means the signed app is not entitled to initiate outbound network connections.

It also contains:

- no analytics;
- no advertising SDK;
- no crash uploader;
- no account system;
- no cloud sync;
- no passive clipboard monitoring;
- no camera, microphone, location, contacts, calendar, Reminders, Accessibility, or Full Disk Access capability;
- no third-party runtime dependencies.

Focus, timer, history, preferences, and Pulse data are stored in one local versioned document. A normally provisioned build uses an App Group so the host app, widgets, and extensions can share it; the ready-to-run local package uses the host app's private sandbox container. Read [PRIVACY.md](PRIVACY.md) for the complete storage and capability map.

### How the stock-style ticker remains offline

FocusThread does not fetch quotes. A Pulse can be entered manually, imported from a local CSV/JSON file, or updated through the URL scheme, CLI, or a provisioned build's App Intent. If you make a Shortcut that fetches a quote and then calls **Update Pulse**, the Shortcut—not FocusThread—uses the network. The quote is labeled with its source and observation time so cached data is never implied to be live.

## Requirements

- macOS 14 or later.
- The original build used Xcode 27 beta. Other Xcode versions and older supported macOS releases were not runtime-tested in that handoff.
- XcodeGen 2.46 or later to regenerate the checked-in Xcode project.
- The scripts target Apple silicon and default to `/Applications/Xcode-beta.app`. For another Xcode installation, set `DEVELOPER_DIR` to its `Contents/Developer` directory.
- Install `jq` for asset checks and ripgrep (`rg`) for the privacy audit.

## Install a locally built package

After running the packaging script successfully, open `dist/FocusThread.dmg`.

1. Open the generated disk image.
2. Drag **FocusThread** to the **Applications** shortcut in the disk image.
3. Launch FocusThread. It runs only in the menu bar, so it does not add a Dock icon.

This local build is ad-hoc signed and is not notarized. Depending on the Mac's Gatekeeper settings, the first launch may require Control-clicking FocusThread in Applications, choosing **Open**, and confirming once. The checksum file in `dist/` covers both delivered archives.

## Build and verify

```sh
./scripts/validate.sh
./scripts/build-app.sh
```

The first command runs the core test suite, validates metadata/assets, audits the offline capability boundary, and performs an unsigned app-and-extension build. The second creates an ad-hoc signed local package:

```text
dist/FocusThread-macOS.zip
dist/FocusThread.dmg
dist/SHA256SUMS.txt
```

The DMG/ZIP are intentionally ad-hoc signed with a **local-package entitlement set**. The menu-bar focus, timer, floating timer, Pulse/ticker, history, Up Next, Markdown, import/export, local URL automation, and global shortcuts work offline in the app's private sandbox. This ad-hoc package intentionally omits the `group.` App Group because it has no Apple-issued profile/team authorization. WidgetKit and Share extensions remain embedded, but they cannot share state in this package; cross-process App Intents likewise return an App Group error. FocusThread states this in Privacy settings without blocking first launch.

For the complete cross-process build, open the checked-in Xcode project, select your Apple Developer team for all three targets, create/authorize `group.com.bigsby.FocusThread`, and build normally. The project entitlements already contain the shared capability. That provisioned App Group/widget/Share path is source-configured and builds, but was not provisioned or runtime-verified in this handoff. Outside-Mac-App-Store distribution requires Developer ID signing and notarization; Mac App Store distribution uses App Store signing, provisioning, and submission. The app probes the shared location at startup and falls back safely instead of pretending an unusable container works.

## Automation

Examples after launching FocusThread:

```sh
./Tools/focusthread set "Finish the project brief"
./Tools/focusthread timer 25
./Tools/focusthread pulse AAPL 218.42 +0.8%
./Tools/focusthread display ticker
./Tools/focusthread complete
```

You can also open URLs directly:

```sh
open --background 'focusthread://set?text=Write%20the%20introduction'
open --background 'focusthread://timer/start?minutes=25'
open --background 'focusthread://pulse/update?title=AAPL&value=218.42&change=%2B0.8%25'
```

See [docs/AUTOMATION.md](docs/AUTOMATION.md) for the allowlisted URL grammar, Shortcuts actions, Service, Share extension, and local command grammar.

## Repository layout

```text
Packages/FocusCore/  deterministic model, reducer, timer, Pulse import, persistence
Sources/App/         native menu-bar host, editor, settings, privacy inspector
Sources/Widgets/     WidgetKit extension and interactive intents
Sources/ShareExtension/ macOS Share extension
Config/              Info.plists and auditable sandbox entitlements
Resources/           original app icon and privacy manifest
Tests/               app-level tests
scripts/             validation, packaging, and privacy audit
Tools/               local command-line bridge
```

## Design boundaries

- One focus remains primary. History, Up Next, and Pulse support that focus rather than becoming a full project manager.
- Timer completion never silently clears or completes the focus.
- History is bounded and can be disabled.
- Pulse values always have a local source/freshness story; FocusThread does not provide investment recommendations or trading.
- Destructive reset requires explicit confirmation. Export is available first.
- No feature depends on internet access.
- FocusThread intentionally keeps a recovery placeholder instead of offering the original app's hide-when-empty option; hiding the only menu-bar control can strand a menu-bar-only app. Fixed conflict-aware hotkey choices also avoid requesting Accessibility or input-monitoring permission.

## License

MIT. See [LICENSE](LICENSE).
