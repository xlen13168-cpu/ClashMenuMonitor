# Clash Menu Monitor

**English** | [简体中文](README.zh-CN.md)

A native macOS menu bar app for monitoring Mihomo / Clash Verge traffic and proxy status, with quick node switching. Built with Swift and AppKit, with no Electron, web wrapper, or third-party runtime dependencies.

Connect to an existing Mihomo Unix socket and choose your own proxy selector. Dedicated routes and download sampling are optional.

**[Download for macOS — Apple Silicon & Intel](https://github.com/xlen13168-cpu/ClashMenuMonitor/releases/download/v0.1.2/ClashMenuMonitorCommunity-0.1.2-universal.zip)** · [Release notes](https://github.com/xlen13168-cpu/ClashMenuMonitor/releases/tag/v0.1.2) · [Build from source](#installation-and-building)

macOS 13+ · v0.1.2 preview · Free and open source (MIT)

> Requires a running Mihomo / Clash Verge instance with a Unix control socket. The app is ad-hoc signed, not Apple-notarized; macOS may block the downloaded build. See the release notes for known issues and the source-build option below.

![Light and dark menu bar previews showing a health dot, example node, and fixed-position traffic rates](docs/menu-bar-preview.png)

*Rendered by the app's own menu bar code using example data, not a capture of a live connection. The app interface currently uses Chinese.*

## Quick start

1. Download and extract the app ZIP, then move `ClashMenuMonitorCommunity.app` to **Applications**.
2. Open it and connect to your existing Mihomo Unix socket and runtime YAML. Choose the ordinary **Selector** you want to control.
3. Check your node and traffic from the menu bar. Click to switch nodes or enable automatic selection; a manual choice turns automatic mode off.

No subscription or proxy service is included. Dedicated Codex / Google groups are optional.

If this tool is useful to you, please consider giving it a **⭐ Star** at the top of this repository. Found a problem? [Report an issue](https://github.com/xlen13168-cpu/ClashMenuMonitor/issues) with sensitive details removed.

## Features

- The 102-point menu bar indicator shows the current node and health dot beside two rows of traffic. Download (↓) is on top and upload (↑) is below. Right-aligned monospaced rates update once a minute.
- Live traffic and detailed status in a submenu, with recursive resolution of the ordinary proxy's actual node.
- Dynamic node discovery from your ordinary Selector, a complete manual list, and up to six rotating candidates.
- Latency recommendations and automatic selection without requiring Codex, Google, or a dedicated test port. Selecting a node manually turns automatic mode off.
- Optional monitoring of separate Codex / Google groups and an optional Codex subgroup restore action.
- Configurable name filters for Hong Kong, high-multiplier, and residential nodes.
- Optional isolated download sampling, which temporarily selects and restores a probe group only after you explicitly enable it.
- Ordinary node switching writes only to your selected ordinary group and requires HTTP 204 plus verification through both group and full-inventory reads.

This is community preview **0.1.2**, with its own application identifier and settings directory. The app bundle is named `ClashMenuMonitorCommunity.app`; it does not automatically replace other editions.

## Requirements

- macOS 13 or later.
- A running Mihomo instance, such as Clash Verge Rev, with an existing Unix control socket and a readable control secret.
- TCP-only control interfaces are not supported. The app does not create listeners or change system proxy settings, Clash configuration, or ports.
- The ordinary group must be a `Selector`. URLTest / Fallback groups can be monitored as optional groups. LoadBalance groups without a single outbound node are shown as unknown.

## First launch

1. Open the app. Settings appear on first launch and are also available from **设置…** (Settings) in the menu bar.
2. The runtime YAML path for Clash Verge Rev is prefilled. **从运行 YAML 自动读取控制套接字** (Read the socket from runtime YAML) is on by default: the app reads `external-controller-unix` before each request, including after upgrades such as Clash Verge 2.5.8. If the field is absent, it uses the displayed fallback path. Invalid explicit values are rejected; there is no TCP fallback. For another Mihomo installation, select its runtime YAML with **选择…** (Choose), or turn off automatic discovery and enter a manual Unix socket path.

3. Click **连接并读取代理组** (Connect and read proxy groups), then explicitly choose an ordinary proxy group. This step only reads the control API; it does not switch routes.
4. Codex, Google, and download sampling settings can all remain empty. Click **保存并应用** (Save and apply) to start monitoring.
5. To enable automatic selection, choose **自动选择** (Automatic selection) in the menu and confirm. Download sampling permission is not required. Automatic mode starts off on every launch and whenever new settings are applied.

Upgrading from v0.1.0 preserves existing settings: the old default socket path enables discovery automatically; custom paths remain manual. You can change this in Settings, then reconnect and save. No Clash configuration is modified.

The app interface currently uses Chinese labels. The English labels above are translations to help you navigate it.

![Native settings preview with example data](docs/settings.png)

Settings are stored only in `~/Library/Application Support/ClashMenuMonitorCommunity/settings.json`, with directory permissions `0700` and file permissions `0600`. They contain local paths, group names, and preferences, but no control secret. Applying settings waits for current work and probe-group restoration to finish before changing configuration.

## Installation and building

When a release package is available, extract the ZIP and drag `ClashMenuMonitorCommunity.app` into Applications, then open it. There is no Dock icon; use the top menu bar. The app does not add itself to login items.

Building from source requires Apple Command Line Tools or full Xcode. Build and test scripts also require Python 3. No package-manager dependencies are needed. Run these commands from the project directory:

```bash
xcode-select --install  # Only if developer tools are not installed
bash test.sh
bash build.sh          # Build for the current CPU architecture
open dist/ClashMenuMonitorCommunity.app
```

For a universal build and local release packages:

```bash
bash build.sh universal
bash integration-test.sh
bash preferences-test.sh
bash release.sh universal
```

The `dist/` directory contains the universal `.app`, app ZIP, source ZIP exported from an explicit allowlist, and SHA-256 checksums. The build script supports `arm64`, `x86_64`, and `universal`. AppKit draws and packages the app icon.

Builds currently use ad-hoc signing, without a Developer ID signature or Apple notarization. Security policies on other Macs may prevent downloaded builds from opening. Prefer building from source; do not disable Gatekeeper. The Intel build has been cross-compiled but has not been verified on physical Intel hardware locally.

## Automatic selection and probing

The current ordinary node is tested at most once every 45 seconds. At most one candidate is tested every 15 seconds. Probes run serially with traffic and proxy-group refreshes. Active probing pauses when traffic is busy or unknown.

Latency probes try Google's `generate_204` endpoint first, then a Cloudflare connectivity endpoint if the first attempt fails. Authentication errors are not retried. Latency is not bandwidth and does not prove that every website is reachable. Failed probes do not disable manual selection.

The candidate pool contains up to six nodes and is replenished every five minutes, after repeated failures, or when subscription entries disappear. Automatic selection only considers recent successful probes with latency at or below 1500 ms. A switch requires a clear improvement across two consecutive rounds, with at least three minutes between switches. Replacing a healthy current node also requires at least a 25% improvement and a score difference of at least 150. Without valid results, the current selection stays unchanged.

For optional download sampling, configure three existing resources in **筛选与下载测速** (Filters and download sampling): an isolated probe Selector, a listener name, and a port. The app only accepts listeners explicitly configured in YAML with `127.0.0.1`, type `mixed`, `users: []`, and the matching probe group. It refuses sampling when its conservative parser cannot verify the configuration, or when any other proxy group references the probe group.

Configuring a probe channel does not enable downloads. After a separate menu confirmation, each sample downloads 1 MiB from Cloudflare, with at least ten minutes between samples for the same node, at most five samples globally in a rolling ten-minute window, and a six-second limit per sample. The app verifies restoration of the original probe selection afterward. External changes or uncertain restoration stop both downloads and automatic selection. Do not force-quit the app during a download probe.

When all candidates have fresh download samples, recommendations consider both latency and small-file transfer time. Otherwise, all candidates are compared by latency; missing bandwidth is not treated as zero. These are sampled recommendations, not guarantees of maximum bandwidth.

## Credentials and route isolation

All control requests send a Bearer header. The secret is passed to system curl through an anonymous stdin pipe and is not included in command-line arguments, the interface, or logs. The selected runtime YAML is the preferred source. Only when it cannot be parsed does the app fall back to a user-provided `~/Library/Application Support/ClashMenuMonitorCommunity/control.json`. That must be a regular file owned by the current user with permissions `0600`, containing a `secret` string. Never commit this file.

The app does not automatically discover, upload, or store subscription URLs, and does not print raw server errors. Displayed node names filter out URLs, IP addresses, and control characters.

Mihomo documents that the Unix socket API itself does not validate the secret. Sending a Bearer header does not replace socket file permissions, which are managed by the original client. See the [official API documentation](https://wiki.metacubex.one/api/) and [Unix socket configuration](https://wiki.metacubex.one/config/general/).

Ordinary, dedicated, and probe groups must be distinct. Selected dedicated groups must not depend on the ordinary group. Configured dedicated Selectors are checked before and after switching; URLTest / Fallback groups may independently change their active nodes. The app cannot control concurrent actions by other clients and does not retry writes whose outcomes are uncertain.

## Tests and troubleshooting

```bash
bash test.sh                 # Logic, settings permissions, and mock API tests
bash preferences-test.sh     # Native settings interactions and light/dark previews
bash layout-test.sh          # Fixed-width menu bar layout preview
bash integration-test.sh     # Build first; temporary mock Unix socket, no live Clash access
python3 Scripts/audit-public.py
```

- **Awaiting configuration:** Select and save an ordinary Selector. The app does not guess a group or switch one automatically during setup.
- **Connection failed:** Check that Mihomo is running, the socket exists, and the configuration file has a parseable top-level secret.
- **No nodes:** The selected group may be missing, may not be a Selector, or may have all members filtered out. Adjust the group and filters in Settings.
- **Cannot save:** Check ownership and permissions of the app's own settings directory and file. Do not copy another user's settings file into it.
- **No download sampling button:** The three probe-channel fields have not been configured. This is normal; latency recommendations and automatic selection still work.
- **Red status while some websites work:** The probe target may be temporarily unreachable. Check detailed status; manual switching remains available.
- **Probe restoration unconfirmed:** Check the isolated probe group in your original Clash client before attempting more download tests.
- **Menu bar item missing:** Check available space, the display notch, and menu bar management tools. There is no main window or Dock icon. A running process with a missing status item has been observed after extended use; a graceful quit and relaunch restored it, but the underlying trigger has not been identified. Do not force-quit during download sampling.

To uninstall, quit normally and move this app to the Trash. If you no longer need them, you can also remove its private `ClashMenuMonitorCommunity` settings directory. Do not delete Clash Verge / Mihomo files. Remove any login item you added yourself separately.

## Open source and releases

[MIT License](LICENSE). The icon is an original vector asset created for this project. This project is not officially affiliated with Clash Verge Rev, Mihomo, or OpenAI.

See the [file inventory](FILES.md), [validation record](docs/VALIDATION.md), [release instructions](docs/RELEASING.md), [contributing guide](CONTRIBUTING.md), and [security policy](SECURITY.md). These supporting documents currently use Chinese. CI defines builds and mock integration tests on Apple Silicon and Intel runners; having the workflow locally does not mean it has run successfully on GitHub.
