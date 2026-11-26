# Changelog

## 0.1.2 — Compact menu bar

- Stack download (↓) above upload (↑) beside the node name and health dot. The status image is now 102 points wide, down from 156.
- Keep speed values right-aligned in fixed columns as the minute average changes.

## 0.1.1 — Clash Verge runtime socket compatibility

- Discover `external-controller-unix` from the selected runtime YAML before each request, fixing connection failures after Clash Verge 2.5.8 moves its socket into the user's temporary directory.
- Add a native automatic-discovery option while preserving manual Unix socket paths. Existing v0.1.0 default-path settings migrate automatically; custom paths remain manual.
- Reject invalid or ambiguous explicit endpoints without TCP fallback. Keep Bearer authentication, ordinary-only switching and dedicated-group isolation unchanged.
- Cover endpoint changes, old-setting migration and manual overrides with unit tests, native settings tests and a real-curl mock Unix socket integration test.

## 0.1.0 — community preview

- Render the fixed-width indicator through the native status button image, including light/dark and highlighted appearances.
- Keep the application delegate alive throughout the event loop; restore status-item visibility when reopened.

- Native first-run configuration for Unix socket, credential YAML source, and explicit ordinary Selector.
- Optional Codex / Google monitoring and optional isolated download sampling.
- Latency-based automatic selection works without dedicated routes or a sampling port.
- Configurable node-name filters, dynamic candidates, verified ordinary-only switching.
- Private local settings, native app icon, stable one-minute menu bar speed display.
- Standalone bundle identifier, universal build support, synthetic Unix-socket and native UI tests.
- Allowlisted source export, release ZIP checksums, public documentation and CI workflow.
