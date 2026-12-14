# RouteLens architecture

RouteLens reads four kernel surfaces and renders them without a shell or a helper process. The systems layer is a standalone Swift package; the application is a thin SwiftUI shell over an AppKit data-grid engine.

## 1. Routing table

### Sysctl ABI

The IPv4 and IPv6 forwarding tables arrive as one packed byte stream from:

```c
int mib[] = { CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_DUMP2, 0 };
sysctl(mib, 6, NULL, &size, NULL, 0);
sysctl(mib, 6, buffer, &size, NULL, 0);
```

The size query and the read are separate syscalls. The size can grow between them; `Sysctl.read` retries on `ENOMEM` and truncates the buffer to the returned length. It allocates one kernel-sized byte buffer and parses it in place.

Each message begins with `rt_msghdr2` (92 bytes on arm64):

```
offset  size  field
0       2     rtm_msglen
2       1     rtm_version (RTM_VERSION = 5)
3       1     rtm_type
4       2     rtm_index
8       4     rtm_flags
12      4     rtm_addrs
16      4     rtm_refcnt
20      4     rtm_parentflags
24      4     rtm_reserved
28      4     rtm_use
32      4     rtm_inits
36      56    rtm_rmx
```

`NET_RT_DUMP2` emits `RTM_GET2` (0x14). A dump message is followed by zero or more `sockaddr` records, in ascending `RTA_*` bit order, starting immediately after the 92-byte header.

### Sockaddr alignment

Darwin sockaddrs carry a length byte; the message builder aligns each record to four bytes:

```
stride = (sa_len + 3) & ~3
```

Two details matter and both are covered by fixtures:

1. A zero-length address still occupies four bytes in the stream. Treating it as zero-width desynchronizes every following address.
2. A netmask can be encoded as a five-byte sockaddr with `sa_family = AF_UNSPEC` and one mask byte at offset 4. A conventional netmask uses `AF_INET` and a full 16-byte `sockaddr_in`.

The parser therefore advances `max(4, (sa_len + 3) & ~3)` and decodes masks from either representation. Prefix length is the popcount of the leading ones; non-contiguous masks produce no prefix.

### Address decoding

- `AF_INET`: `sockaddr_in` (16 bytes), address at offset 4.
- `AF_INET6`: `sockaddr_in6` (28 bytes), address at offset 8, `sin6_scope_id` at offset 24.
- `AF_LINK`: `sockaddr_dl` (20 bytes). `sdl_nlen` at 5, `sdl_alen` at 6, data at 8. The interface name occupies the first `nlen` bytes; the link-layer address follows.
- A zero-length `RTA_NETMASK` record is a zero mask, not a missing mask. Without that distinction a default route loses its `/0` prefix.

`IPAddress` stores sixteen network-order bytes in `InlineArray<16, UInt8>`. IPv4 uses the first four bytes. A link-local IPv6 address may carry a KAME scope ID in bytes 2 and 3; the parser extracts it, clears those bytes, and stores the scope in `scopeID`. `description` appends `%scope` when non-zero.

Route identity is `(family, destination, prefix, interface index, raw flags, gateway)`. Two routes to the same destination and interface can differ by flags — a local host route and a cloned route, for example — so the flags and gateway are part of the identity. The dump parser drops messages whose full identity repeats. The table uses this flag-sensitive identity for diffable uniqueness; `RouteEntry.hasStableIdentity` excludes flags so selection survives an up/down or clone flag change.

### Interface names

`RTA_IFP` is not always present. Route messages always carry `rtm_index`; the snapshotter builds an index-to-name map from `getifaddrs` and correlates each route by index. This also covers interface-scoped routes (`RTF_IFSCOPE`) where multiple entries share a destination.

## 2. Neighbor table

```c
int mib[] = { CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_FLAGS, RTF_LLINFO };
```

On macOS this returns `RTM_GET` messages with an `rt_msghdr` (not `rt_msghdr2`). The two headers share the same first sixteen bytes and the same `rtm_inits`/`rtm_rmx` offsets, so the common decoder handles both. `RTA_DST` carries the neighbor address and `RTA_GATEWAY` carries `sockaddr_dl`. Expiry comes from `rtm_rmx.rmx_expire`; static entries use `RTF_STATIC`, and a missing link address marks an incomplete entry.

Duplicates are removed by (address, interface index), because the kernel can report cloned entries more than once.

## 3. PF_ROUTE event stream

`RouteEventMonitor` opens `socket(PF_ROUTE, SOCK_RAW, 0)`, sets `O_NONBLOCK`, raises `SO_RCVBUF`, and attaches a `DispatchSourceRead` to a serial queue with `.utility` QoS.

Reads drain into one 64 KiB buffer allocated for the lifetime of the monitor. Each `read(2)` may contain several messages; the parser walks `rtm_msglen` boundaries and builds `RouteEvent` values over a `RawSpan` without copying the whole batch.

- `RTM_ADD`, `RTM_DELETE`, `RTM_CHANGE`, `RTM_GET`, `RTM_GET2`, `RTM_REDIRECT`, `RTM_MISS`: `rt_msghdr`; interface index at offset 4.
- `RTM_IFINFO`: `if_msghdr`; index at offset 12. No sockaddr walk follows the fixed header.
- `RTM_NEWADDR`, `RTM_DELADDR`, `RTM_NEWMADDR`, `RTM_DELMADDR`: `ifa_msghdr` (20 bytes); sockaddrs follow the header.

Every event gets a monotonic sequence number, a wall-clock timestamp at batch read time, and a `mach_continuous_time()` timestamp converted to nanoseconds through the mach timebase. The continuous clock keeps counting across sleep, so event ordering is stable even after a wake.

The dump parser and the event drain share `RouteMessage` for the frame walk and sockaddr alignment. `RouteEventDecoder` is independent of the socket lifecycle; `rtm_add_event.bin` feeds it the same way a live drain does. The drain retains an incomplete trailing message in its buffer and prepends it to the next read; complete events before the tail are delivered immediately. The sysctl dump path still rejects an incomplete buffer as corruption.

The monitor is independent of snapshot capture. Pausing the UI does not stop route events.

## 4. Interface telemetry

`getifaddrs` provides one linked list containing `AF_LINK`, `AF_INET`, and `AF_INET6` records. `ifa_data` on the `AF_LINK` record points at `if_data` (96 bytes):

```
ifi_type, ifi_mtu, ifi_baudrate, ifi_ipackets, ifi_ierrors, ifi_opackets,
ifi_oerrors, ifi_collisions, ifi_ibytes, ifi_obytes, ifi_iqdrops, ifi_lastchange
```

The byte and packet counters in `if_data` are 32-bit and roll over on busy links. Each counter is wrapped in a `MonotonicCounter` that applies:

```
delta = raw >= last ? raw - last : (2^width - last) + raw
```

The accumulated total is kept separately, so the UI shows a monotonic total while the rate uses the unwrapped delta. `InterfaceRateTracker` divides by the elapsed continuous-clock interval and pushes the result into four 60-sample `InlineArray` rings: RX bytes, TX bytes, RX packets, TX packets. Ring access is by age (0 = newest), which lets the inspector sparkline walk the series in place without allocating an array.

`NetworkPathMonitor` wraps `NWPathMonitor` and extracts the status, DNS capability, interface availability, and the expensive and constrained hints. `NWPath` does not expose resolver or gateway addresses; the UI derives gateway health from the routing snapshot.

## 5. Process socket attribution

`SocketInspector` reads the process table in four steps:

1. `proc_listpids(PROC_ALL_PIDS, 0, ...)` returns a packed `pid_t` array.
2. For each PID, `proc_pidinfo(PID, PROC_PIDLISTFDS, ...)` returns a packed `proc_fdinfo` array (8 bytes per descriptor).
3. `proc_pidpath` supplies the executable path; `proc_name` supplies the short name.
4. For descriptors with `PROX_FDTYPE_SOCKET`, `proc_pidfdinfo(PID, FD, PROC_PIDFDSOCKETINFO, ...)` fills a `socket_fdinfo` (792 bytes).

`socket_fdinfo` starts with `proc_fileinfo` and `socket_info` (768 bytes). `soi_kind` selects the union member:

- `SOCKINFO_TCP`: `tcp_sockinfo`; state at `tcpsi_state`, addresses and ports in `tcpsi_ini`.
- `SOCKINFO_IN`: `in_sockinfo` for UDP and other IP sockets.
- `SOCKINFO_UN`: `un_sockinfo` for bound and connected Unix paths.

Ports are network-order 32-bit fields in `in_sockinfo`; they are truncated to 16 bits and byte-swapped. IPv4 addresses live in the last four bytes of `in4in6_addr`, not the first four. IPv6 uses the full `in6_addr`. Socket buffer sizes come from `soi_rcv.sbi_hiwat` and `soi_snd.sbi_hiwat`.

The kernel returns `EPERM` for processes owned by other users unless RouteLens runs as root. The inspector counts those processes, stores a bounded sample of their PIDs and names, and reports the count. It never substitutes an empty row for a denied process.

## 6. Concurrency model

- `RoutingSnapshotter`, `SocketInspector`, and `InterfaceMonitor` are `Sendable` value or mutex-guarded types.
- `TelemetryEngine` is an actor. Each capture schedules blocking work on dedicated serial utility queues using continuations, so cooperative-pool threads never sit inside `sysctl` or a process sweep.
- Routing and interface captures run in parallel; the socket sweep runs on its own queue. A tick does not overlap the next tick.
- Results are merged into one immutable `TelemetrySnapshot`, which is delivered to a `@MainActor @Observable` application model.
- The last successful routing, interface, and socket values are retained across transient failures. A failed source produces a `CaptureIssue` banner instead of blanking the table.
- `RouteEventMonitor` uses `Synchronization.Mutex` for its file descriptor, source, sequence, and handler state. Event callbacks never run while the monitor's lock is held.
- Snapshot cadence defaults to 1 Hz. The socket sweep runs every fifth tick unless the Sockets section is active. Route events remain real time.

## 7. AppKit / SwiftUI boundary

`Packages/RouteLensPresentation` is AppKit- and SwiftUI-free. Each inspected surface is a module there: `RouteSurface`, `InterfaceSurface`, `NeighborSurface`, `SocketSurface`, and `EventSurface`. A surface owns its columns, filter fields, row ordering, copy projections, empty-state copy, and filter capability. `Column` pairs its presentation with its row ordering, and `ColumnBuilder` supplies the surface's identity tie-break, so a column cannot drift from its sort behavior. `SurfaceContent` carries the active definition and rows; `SurfaceSelection` and `SelectedRow` own selection, summary, and copy dispatch. `AppModel` keeps the snapshot, query, and selection and derives only the active surface. The app maps `ColumnAlignment` to `NSTextAlignment` and `BadgeTone` to `NSColor`; its inspector views render the selected row. `SurfaceTableView` is one generic `DataTable` bridge for all five row types; `InspectorView` dispatches to the selected row's inspector.

`SurfaceDefinition.supportedFilterScopes` determines which fields can be searched. Routes, interfaces, neighbors, and events support address and interface searches. Sockets support address and process searches. Switching surfaces resets an unsupported scope to all fields. `AppModel` applies scope and text together before `SurfaceContent` checks whether the selection is still visible. If a route's flags change, the replacement must be unique in the full snapshot.

`FilterFields` combines scoped values with the surface’s additional terms for All Fields. The first process or interface value also supplies the corresponding context menu filter. An unnamed interface uses its nonzero index. Socket search uses actual states and endpoints so a missing value cannot match its display placeholder.

The socket table, sidebar, and status bar use `SocketScanStatus`. Before the first successful scan, the inventory has no capture time and a socket issue indicates failure. A skipped or failed scan keeps the previous inventory and its process counts. The issue banner reports failures. A filter explains an empty table only when the inventory contains rows.

Each surface resolves actions against a specific row. The inspector and keyboard shortcuts use the selection. Each context menu item stores the clicked row's identifier so it can look up the current row after the menu closes. If the row disappears or loses the data the action needs, the action does nothing.

`DataTable<Row>` is an `NSViewRepresentable` over `NSScrollView` + `LensTableView`.

- Rows arrive already filtered and sorted by the SwiftUI model. The table preserves that order.
- `NSTableViewDiffableDataSource<Int, Row.ID>` applies identifier snapshots without animations. Row content changes for existing identifiers are reloaded selectively, preserving selection and scroll.
- Column definitions are rebuilt only when their identifier list changes, so user widths and visibility survive a 1 Hz update. `autosaveName` persists column state.
- Sorting is a binding: the table writes a `TableSort` on header click and reflects the current value without a feedback loop.
- Selection is a two-way binding; diffable applies re-select the same identifier.
- The context menu tracks the clicked row separately from the active selection. `LensRowView` draws a focus ring around that row while the menu is open and clears it on menu close. Opening the menu does not change selection.
- `LensRowView.isEmphasized` is derived from window key status and table first-responder status. When focus moves to the filter field or inspector, selection renders de-emphasized. Primary cell text switches to `disabledControlTextColor` when the window is inactive.
- Numeric cells use `NSFont.monospacedDigitSystemFont`, keeping columns stable as values change.
- Space with no modifiers toggles the inspector only when the table, not a text field, is first responder.

## 8. Liquid Glass rules

- `NavigationSplitView` supplies the sidebar and toolbar chrome; `.inspector` supplies the trailing column. Those surfaces inherit native Liquid Glass.
- The menu-bar readout is an AppKit `NSStatusItem` with a lazily created SwiftUI popover. It renders the active interface throughput and default-route health with a template symbol and a compact title.
- The floating pause/resume, filter, and clear controls are grouped in a `GlassEffectContainer`; each capsule has a `glassEffectID` for morphing between capture states.
- Main content, tables, the event hex dump, the inspector body, and the status bar use `controlBackgroundColor` / `textBackgroundColor` and standard separators. No glass is applied inside content.
- `BackgroundExtensionView` wraps `NSBackgroundExtensionView` and hosts an opaque `NSHostingView` so the status bar and content background extend under adjacent chrome without a second glass layer.
- `Reduce Transparency` replaces every capsule with an opaque control background and a border. `Increase Contrast` adds a one-point label-color border. `Reduce Motion` removes the morph animation.

## 9. Tests and invariants

- Golden binary fixtures: IPv4 default route, IPv6 link-local with explicit scope, IPv6 link-local with KAME-embedded scope, AF_LINK neighbor gateway, misaligned five-byte netmask padding, and a live route event message.
- Counter tests: 32-bit and 64-bit wrap, ring capacity and eviction, rate calculation across a rollover.
- Live tests: routing snapshot, unique route identifiers, interface sample, socket inventory, route event socket lifecycle, path monitor update, and a local TCP listener attributed back to the test process.
- Presentation package tests (non-hosted): filtering by scope, column sorting with tie-breaks and unknown-column fallback, TSV/CIDR/JSON projections, empty-state copy, filter capability, selection projection, route identity, and exact timestamp/ISO formatting.
- App adapter tests (hosted): surface switching/filter normalization, selection binding, and column-alignment mapping. The test host skips capture start.
- Live event tests: a complete fixture decoded through the shared walker, a complete event delivered before an incomplete tail, and an incomplete tail left for the next read. Sockaddr overruns and truncated dump buffers are rejected.
- Duplicate route messages are removed at the display identity; the table bridge logs and drops any repeated row identifier before building a diffable snapshot.
- Core, presentation, and app compile in Swift 6 language mode with complete strict concurrency. CI builds with warnings as errors and runs all three test surfaces.
- No shell-outs. No third-party packages. No data is transmitted.
