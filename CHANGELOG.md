# Changelog

All notable changes to RouteLens are documented here. The format follows Keep a Changelog, and the project uses semantic versioning.

## [Unreleased]

### Fixed

- The socket table distinguishes pending and failed scans, limited visibility, empty results, and filters with no matches.
- Capture controls no longer cover the status bar.
- All Fields includes process IDs and the other scoped search terms. Missing socket states and endpoints no longer match their display placeholders.
- Filter by Interface is available only when the row has an interface name or a nonzero index.

## [0.0.2] - 2026-12-14

### Fixed

- If a socket scan fails, the table keeps the last successful results and selection. The warning clears when the next scan succeeds.
- Filtering by interface or process keeps the selected row when it matches the new filter.
- Menus, shortcuts and inspector buttons only offer actions the row supports. For example, an interface without addresses no longer offers Copy CIDR.
- Context menu actions follow the clicked row across table refreshes. If that row disappears, the action is canceled.

## [0.0.1] - 2026-12-13

First public alpha. Distributed as an unsigned development build; not notarized.

### Added

- Native Darwin routing inspection for IPv4 and IPv6: `NET_RT_DUMP2`, `rt_msghdr2`, variable-length sockaddr decoding, KAME scope IDs, and interface-scoped routes.
- Live `PF_ROUTE` kernel event stream for route adds, deletes, changes, address changes, and interface state, with continuous-clock timestamps.
- ARP and NDP neighbor table via `NET_RT_FLAGS` with `RTF_LLINFO`.
- Interface telemetry from `getifaddrs`: addresses, flags, MTU, line rate, 32-bit counter unwrapping, per-second rates, and 60-second histories.
- Process socket attribution through libproc: TCP state, local and remote endpoints, Unix paths, buffer sizes, and explicit reporting of unreadable processes.
- `NWPathMonitor` path status, DNS capability, and expensive/constrained hints.
- Three-column SwiftUI shell with native inspector, menu-bar status item, commands, and keyboard navigation.
- View-based `NSTableView` grids with diffable data sources, sortable columns, persistent column visibility, context-menu focus rings, and monospaced numerals.
- Liquid Glass chrome with opaque content surfaces, and accessibility fallbacks for Reduce Transparency, Increase Contrast, and Reduce Motion.
- Layered Icon Composer app icon with Light, Dark, and Tinted renditions.
- Swift Testing suite with golden kernel fixtures, rollover coverage, live capture smoke tests, and a socket attribution test.
- Non-hosted presentation tests for surface filtering, sorting, projections, empty states, filter capability, selection, route identity, and exact formatting.
- Strict-concurrency build gate and GitHub Actions CI.

### Changed

- Each inspected surface is now a module that owns its columns, filter fields, comparators, copy projections, empty-state copy, and inspector body. `SurfaceContent` carries the active definition and rows; one selection enum and one selected-row enum own selection, summary, and copy dispatch. A generic table bridge renders the active surface.
- The routing dump parser and the live `PF_ROUTE` event drain share one message walker and sockaddr decoder. The live reader retains an incomplete trailing message and prepends it to the next read. Event decoding is covered by a golden fixture.
- The pure surface schema now lives in `RouteLensPresentation`, free of AppKit, SwiftUI, and main-actor isolation. The app is the AppKit/SwiftUI adapter; non-hosted package tests cover the pure logic.

### Fixed

- Route identity now includes flags and gateway, so distinct routes to the same destination and interface no longer share a table identifier. Exact duplicate display identities are removed; selection follows the stable identity when flags change.
- Filter scopes are limited to the fields the active surface provides; Process is no longer offered for routes, and Interface is no longer offered for sockets. The capability list lives on each surface definition and `Surface` delegates to it. Copy actions follow the same list.
- IPv4 and IPv6 route tables no longer share column autosave state.
- Interface status text now agrees between the data grid and the inspector.
- The table bridge drops repeated row identifiers and logs the drop instead of trapping while building a diffable snapshot.
- An unknown sort column falls back to the surface default. Incomplete live route messages no longer stop the event stream.
