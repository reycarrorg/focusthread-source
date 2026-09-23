# Security policy

FocusThread has a deliberately small attack and privacy surface. Security-sensitive contributions should preserve the following invariants:

- no outbound or inbound network entitlement in the core product;
- no executable command handling through URLs, Services, imports, or App Intents;
- bounded input sizes and history/import counts;
- coordinated atomic state replacement with recovery;
- no private user content in diagnostics;
- explicit confirmation for full local reset;
- no passive clipboard, screen, or keyboard monitoring.

When reporting a vulnerability, provide reproduction steps with synthetic content. Never attach a real FocusThread state document unless you have reviewed and redacted it.
