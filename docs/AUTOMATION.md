# Local automation

All FocusThread automation is allowlisted and local. URL values are interpreted only as text, numbers, identifiers, or enum choices; they are never executed as shell commands.

The URL scheme, command-line bridge, editor grammar, and macOS Service work in the ready-to-run local package. App Intents, interactive widgets, and Share-extension state sharing require an Apple-provisioned build with the checked-in App Group enabled; that cross-process path is source-configured but was not provisioned or runtime-tested in this handoff.

## URL scheme

| URL | Effect |
| --- | --- |
| `focusthread://set?text=...&detail=...` | Replace the current focus. |
| `focusthread://open?section=focus` | Open the editor to `focus`, `timer`, or `pulse`. |
| `focusthread://clear` | Clear the current focus. |
| `focusthread://complete` | Complete the current focus without clearing timer state. |
| `focusthread://timer/start?minutes=25` | Start a 1-second to 24-hour countdown. |
| `focusthread://timer/toggle` | Pause or resume the current timer. |
| `focusthread://display?mode=focus` | Select `focus`, `countdown`, `stopwatch`, `pulse`, or `ticker`. |
| `focusthread://pulse/update?title=AAPL&value=218.42&change=%2B0.8%25` | Add or update a local Pulse. |

Inputs are normalized and length-bounded. Unsupported hosts, paths, modes, trends, and malformed numbers are ignored; oversized text is safely truncated to the documented local limits.

## Command-line bridge

`Tools/focusthread` creates an allowlisted URL and hands it to macOS. It does not read the shared state directly and needs no elevated permission.

```sh
./Tools/focusthread set "Review the pull request"
./Tools/focusthread timer 45
./Tools/focusthread timer toggle
./Tools/focusthread pulse AAPL 218.42 +0.8%
./Tools/focusthread display ticker
```

## Shortcuts and App Intents

The app exposes local actions for setting/getting focus, prefix, suffix, and light/dark text colors; clearing/completing a focus; starting or toggling a timer; adding time; changing display mode; updating Pulse values; and toggling Presentation Privacy. Interactive widget controls use the same reducer and persistence path.

A privacy-preserving quote workflow is:

1. Create a Shortcut using a quote provider you trust.
2. Fetch only the symbols you choose.
3. Normalize the response to label, value, change, source, and observation time.
4. Call FocusThread's **Update Pulse** intent.

The API key and network response remain in Shortcuts; FocusThread receives the final short value only.

## Service and Share extension

Select text in another macOS app and choose **Services › Send to FocusThread**, or, in a provisioned build, use a compatible Share menu and choose **Send to FocusThread**. These actions run only after explicit user interaction.

## Local command grammar

The quick editor also understands a deliberately small offline grammar:

- `25m Write introduction` — set the focus and prepare a 25-minute countdown.
- `!45 Review pull request` — set the focus and start a 45-minute countdown.
- `/clear`, `/complete`, `/pause`, `/resume`, `/timer`, `/pulse` — local actions.

Unrecognized input is ordinary focus text.
