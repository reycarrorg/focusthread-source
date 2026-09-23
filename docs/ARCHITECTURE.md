# Architecture

```text
User gesture / URL / Service / Share / Shortcut / Widget
                         │
                         ▼
                 FocusCore reducer
                         │
                         ▼
         coordinated versioned state document
             │                │               │
             ▼                ▼               ▼
       NSStatusItem       WidgetKit        SwiftUI views
```

`FocusCore` is Foundation-only. It owns models, invariants, timer math, local command parsing, Pulse CSV/JSON parsing, status formatting, and persistence. Every mutation goes through `FocusReducer`, making widget, URL, Service, Share, and UI changes consistent and testable.

The timer persists durable wall-clock state—not ticks. The host derives elapsed/remaining time in memory, and widgets use stored interval dates with WidgetKit timelines. This prevents disk churn and lets the app reconcile elapsed time when it next runs after a relaunch or Mac sleep; a physical sleep/wake integration test was not part of this handoff.

The main app uses a custom `NSStatusItem` for modifier clicks, drag/drop, exact sizing, tooltip/accessibility behavior, and visual progress. A SwiftUI editor and settings surface provide the richer controls.

In a normally provisioned build, the app, widget, and Share extension share only an App Group document. The ad-hoc local package deliberately gives the host a private sandbox document instead; its extensions cannot share state. The sandbox entitlement files in `Config/` are intentionally small and are audited during every validation run.
