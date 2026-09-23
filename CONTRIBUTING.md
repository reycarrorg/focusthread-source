# Contributing

Thank you for helping FocusThread remain small, native, accessible, and verifiably private.

Before proposing a feature, ask whether it supports the active focus, timer, or glanceable local Pulse. Features that require accounts, telemetry, broad permissions, or a network entitlement are intentionally out of scope for the core target.

For code changes:

1. Run `./scripts/validate.sh`.
2. Add deterministic FocusCore tests for model or persistence behavior.
3. Verify VoiceOver labels, keyboard use, reduced motion, and light/dark/high-contrast appearances for UI changes.
4. Never include private focus text or exported state in fixtures or logs.
5. Keep the entitlement audit passing.

The project uses only Apple frameworks and the local `FocusCore` Swift package. New third-party runtime dependencies require a strong justification and a privacy/license review.
