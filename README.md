# RouteLens

RouteLens is a native macOS inspector for the live Darwin networking stack. It reads the kernel routing tables, interface counters, ARP and NDP caches, and per-process sockets directly through kernel interfaces. Nothing is shelled out, and the application has no third-party dependencies.

RouteLens runs entirely on-device. It makes no network requests, contains no analytics or telemetry, and does not persist captured kernel data.

The project targets macOS 26.0 and builds in Swift 6 language mode with complete strict-concurrency checking.

## Features

- IPv4 and IPv6 forwarding tables decoded from `NET_RT_DUMP2` and `rt_msghdr2`.
- Live route, address, and interface events from a non-blocking `PF_ROUTE` socket.
- ARP and NDP neighbor caches with expiry and link-layer detail.
- Interface addresses, flags, MTU, line rate, wrapped counters, and 60-second rate histories.
- Process socket attribution through libproc, including TCP state, local and remote endpoints, Unix paths, and an explicit count of processes the kernel will not expose.
- Local path status, DNS capability, and expensive/constrained hints from `NWPathMonitor`.
- View-based `NSTableView` grids with diffable updates, sortable columns, persistent column visibility, and TSV, CIDR, and JSON copy actions.
- Native SwiftUI shell with a menu-bar status item, keyboard navigation, and accessibility fallbacks for Reduce Transparency, Increase Contrast, and Reduce Motion.
- Strict-concurrency build gate, golden kernel fixtures, and CI on GitHub Actions.

## Data sources

| Surface | Source |
| --- | --- |
| IPv4 and IPv6 forwarding tables | `sysctl` MIB `[CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_DUMP2, 0]`, decoded from `rt_msghdr2` |
| ARP and NDP neighbors | `sysctl` MIB `[CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_FLAGS, RTF_LLINFO]` |
| Live route changes | Non-blocking `PF_ROUTE` raw socket on a serial utility queue |
| Interfaces, addresses, counters | `getifaddrs` with `AF_LINK` / `if_data`, `AF_INET`, and `AF_INET6` records |
| Path status and hints | `NWPathMonitor` |
| Process sockets | `proc_listpids`, `proc_pidpath`, `proc_pidinfo(PROC_PIDLISTFDS)`, `proc_pidfdinfo(PROC_PIDFDSOCKETINFO)` |

Socket attribution is limited by the kernel's process-access rules. Without elevated privileges, RouteLens reports the sockets of the current user and counts the processes it cannot read. The UI shows that count rather than silently dropping rows.

## Tech stack

| Layer | Choice |
| --- | --- |
| Systems layer | `RouteLensCore`, a pure Swift package over Darwin `sysctl`, `PF_ROUTE`, `getifaddrs`, libproc, and Network.framework |
| Presentation model | `RouteLensPresentation`, a pure value-type package with no AppKit or SwiftUI imports |
| UI | SwiftUI shell with view-based AppKit `NSTableView` bridged through `NSViewRepresentable` |
| Build | XcodeGen, Xcode 26+, and Swift Package Manager |
| Tests | Swift Testing, with package tests and hosted app adapter tests |
| CI | GitHub Actions |

There are no third-party runtime dependencies.

## Prerequisites

- macOS 26 or later.
- Xcode 26 or later with the macOS 26 SDK.
- XcodeGen 2.49 or later.

If `xcode-select -p` points at the Command Line Tools instead of Xcode, prefix commands with `DEVELOPER_DIR`:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

## Setup and installation

Clone the repository, generate the Xcode project, and open it:

```bash
git clone https://github.com/chiranjeevi-max/routelens.git
cd routelens
xcodegen generate
open RouteLens.xcodeproj
```

The generated project is committed for direct opening; `xcodegen generate` is the reproducible source of truth.

Command-line build:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
xcodebuild -project RouteLens.xcodeproj \
  -scheme RouteLens \
  -configuration Release \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

The layered icon source is `Design/AppIcon.icon`. `Tools/render-app-icon.sh` regenerates the preview and the fallback `Assets.xcassets` appiconset with `ictool`. The built target uses the asset catalog so ad-hoc and CI builds do not depend on Icon Composer at compile time.

## Usage

Launch RouteLens from Xcode or from the built app. The sidebar switches between IPv4 routes, IPv6 routes, interfaces, neighbors, sockets, and kernel events. Each surface provides its own columns, filters, sort order, empty state, and inspector.

- Use the toolbar or the floating controls to change snapshot cadence between 0.5 s, 1 s, 2 s, and paused.
- Press `⌘F` to focus the filter below the table. All Fields includes every searchable value from the available scopes. On Sockets, both Process and All Fields accept a process name, PID, or executable path.
- Sort by clicking a column header; column visibility, width, and sort order persist per surface.
- Select a row to open the inspector. The inspector and keyboard shortcuts act on the selection. A context menu acts on the row you clicked.
- Kernel events keep flowing while snapshot capture is paused.

### Keyboard reference

| Shortcut | Action |
| --- | --- |
| `⌘⌥S` | Toggle sidebar |
| `⌘⌥I` | Toggle inspector |
| `Space` | Toggle inspector when a data table has focus |
| `⌘F` | Focus the filter field |
| `⌘K` | Clear the kernel event stream |
| `⌘.` | Pause or resume snapshot capture |
| `⌘R` | Capture immediately |
| `⌘C` | Copy a summary of the selected row as TSV |
| `⇧⌘C` | Copy the selected route or interface as CIDR when available |
| `⌥⌘C` | Copy the selected row as JSON |
| Arrow keys | Move through table rows and sidebar sections |

### Privileges and entitlements

RouteLens is not sandboxed. The App Sandbox blocks the kernel-wide views this tool exists to show: routing messages, interface statistics, and socket descriptors owned by other processes. Hardened Runtime stays enabled.

| Setting | Value | Reason |
| --- | --- | --- |
| App Sandbox | Disabled | `PF_ROUTE`, `sysctl` routing MIBs, and libproc need host visibility |
| Hardened Runtime | Enabled | Normal production hardening |
| JIT | Disabled | No interpreter or JIT is used |
| Library validation | Enabled | No plugins or unsigned libraries are loaded |
| Network client entitlement | Not requested | The app never transmits; `NWPathMonitor` is local path observation |

Local builds use ad-hoc signing with no development team. For distribution, replace `CODE_SIGN_IDENTITY` with a Developer ID Application identity and notarize the archive.

Run the app as your user to inspect your own sockets. Elevated privileges expand visibility to other users' processes but are not required for normal use and are not recommended. The menu bar and status bar always state how many processes are unreadable.

## Privacy

RouteLens reads local kernel state and keeps it in memory. It does not send data anywhere, does not include analytics or a crash reporter, and does not write a capture database. Preferences such as column widths and the selected cadence are stored in the standard macOS user defaults.

## Architecture

RouteLens is split into a pure systems library and a hybrid AppKit/SwiftUI application.

- `Packages/RouteLensCore` has no AppKit, SwiftUI, or UIKit imports. It parses kernel buffers with `RawSpan`, streams `PF_ROUTE` events, samples interface counters, enumerates sockets through libproc, and publishes immutable `Sendable` snapshots.
- `Packages/RouteLensPresentation` is also AppKit- and SwiftUI-free. Each inspected surface owns its columns, filter fields, row ordering, copy projections, empty-state copy, and filter capability. `SurfaceContent` carries the active definition and rows; one selection enum and one selected-row projection drive the inspector and copy actions. The app is the AppKit/SwiftUI adapter and derives only the active rows.
- `TelemetryEngine` is an actor. Blocking captures run on dedicated utility `DispatchQueue` instances; snapshots are handed to the main actor. UI commits default to 1 Hz and can be set to 0.5 s, 2 s, or paused. Kernel events keep flowing while snapshot capture is paused.
- Primary data grids are view-based `NSTableView` instances backed by `NSTableViewDiffableDataSource`, bridged through `NSViewRepresentable`. The shell is SwiftUI: `NavigationSplitView`, native inspector, toolbar, menu-bar status item, commands, and Liquid Glass on chrome only.
- Content surfaces are opaque system surfaces. Glass is applied to the sidebar, toolbar, inspector chrome, and the floating capture controls, never to a data table or a second glass layer.

`docs/ARCHITECTURE.md` documents the kernel memory layouts and the AppKit/SwiftUI boundary in detail.

## Testing

```bash
swift test --package-path Packages/RouteLensCore
swift test --package-path Packages/RouteLensPresentation
```

The presentation package tests are non-hosted and cover filtering, sorting, projections, empty states, filter capability, selection projection, and formatting. The app adapter tests run through the Xcode scheme:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project RouteLens.xcodeproj \
  -scheme RouteLens \
  -destination 'platform=macOS' \
  test
```

The core test target includes golden binary fixtures for `rt_msghdr2`, IPv6 KAME scope IDs, `AF_LINK` gateways, misaligned `sockaddr` padding, and a route event message. It covers incomplete event tails, sockaddr overruns, and duplicate route messages. The presentation package tests cover surface filtering, sorting, copy projections, empty states, filter capability, selection projection, and exact timestamp/ISO formatting. The app tests cover surface switching/filter normalization, selection binding, column-alignment mapping, and diffable row replacement. Live smoke tests read the host kernel and open a local listener to verify process attribution.

## Releases

The current public alpha is [RouteLens v0.0.2](https://github.com/chiranjeevi-max/routelens/releases/tag/v0.0.2) for macOS 26 or later. See the [changelog](CHANGELOG.md) for fixes in this release.

These development builds lack Developer ID signing and notarization. macOS may require approval in **System Settings → Privacy & Security** before the first launch.

Pushing a `v0.*` tag runs the [release workflow](.github/workflows/release.yml). It archives the app and attaches `RouteLens-<tag>-unsigned.zip` to a draft pre-release for a maintainer to publish.

## Repository layout

```text
App/                            SwiftUI shell, AppKit table bridge, commands, resources
Packages/RouteLensCore/         Pure Swift Darwin systems layer and tests
Packages/RouteLensPresentation/ Pure Swift surface schema and non-hosted tests
Tools/                          Fixture and icon generation scripts
Design/                         Layered Icon Composer source
docs/                           Architecture notes
Tests/                          Hosted app adapter tests
.github/workflows/              CI and release automation
```

## Contributing

See `CONTRIBUTING.md` for build, test, and pull-request expectations. Report suspected vulnerabilities privately using the process in `SECURITY.md`.

## License

MIT. See `LICENSE`.
