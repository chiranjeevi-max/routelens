import Foundation
@testable import RouteLensPresentation
import RouteLensCore
import Testing

@Suite
struct SurfaceTests {
    @Test func surfaceMetadataSeparatesRouteFamilies() {
        #expect(Surface.routesV4.defaultSort == TableSort(columnID: "destination"))
        #expect(Surface.routesV6.defaultSort == TableSort(columnID: "destination"))
        #expect(Surface.events.defaultSort == TableSort(columnID: "time", ascending: false))
        #expect(Surface.routesV4.autosaveName == "RouteLens.routes")
        #expect(Surface.routesV6.autosaveName == "RouteLens.routesV6")
    }

    @Test func surfaceIdentifiersAreStableAndUnique() {
        #expect(Set(Surface.allCases.map(\.autosaveName)).count == Surface.allCases.count)
        #expect(Set(FilterScope.allCases.map(\.id)).count == FilterScope.allCases.count)
        #expect(Set(Surface.sidebarGroups.map(\.id)).count == Surface.sidebarGroups.count)

        let grouped = Surface.sidebarGroups.flatMap(\.surfaces)
        #expect(Set(grouped) == Set(Surface.allCases))
    }

    @Test func everySurfaceAdvertisesAllFieldsAndAtLeastOneScope() {
        for surface in Surface.allCases {
            #expect(surface.supportedFilterScopes.contains(.all))
            #expect(surface.supportedFilterScopes.count > 1)
        }
    }

    @Test func normalizedFilterScopeFallsBackForUnsupportedScopes() {
        #expect(Surface.routesV4.normalizedFilterScope(.process) == .all)
        #expect(Surface.sockets.normalizedFilterScope(.interface) == .all)
        #expect(Surface.sockets.normalizedFilterScope(.process) == .process)
    }

    @Test func surfaceCapabilitiesDelegateToDefinitions() {
        #expect(Surface.routesV4.supportedFilterScopes == RouteSurface.supportedFilterScopes)
        #expect(Surface.routesV6.supportedFilterScopes == RouteSurface.supportedFilterScopes)
        #expect(Surface.interfaces.supportedFilterScopes == InterfaceSurface.supportedFilterScopes)
        #expect(Surface.neighbors.supportedFilterScopes == NeighborSurface.supportedFilterScopes)
        #expect(Surface.sockets.supportedFilterScopes == SocketSurface.supportedFilterScopes)
        #expect(Surface.events.supportedFilterScopes == EventSurface.supportedFilterScopes)
    }

    @Test func routeFilterUsesOnlyTheFieldsTheSurfaceProvides() throws {
        let definition = RouteSurface(family: .v4)
        let defaultRoute = try route("0.0.0.0", prefix: 0, gateway: "192.168.1.1", interface: "en0")
        let labRoute = try route("10.0.0.0", prefix: 24, gateway: "10.0.0.1", interface: "en1")
        let snapshot = snapshot(routes: [defaultRoute, labRoute])

        let byInterface = definition.preparedRows(
            from: snapshot,
            events: [],
            query: SurfaceQuery(text: "en1", scope: .interface),
            sort: definition.defaultSort
        )
        #expect(byInterface.map(\.destinationText) == ["10.0.0.0/24"])

        let byAddress = definition.preparedRows(
            from: snapshot,
            events: [],
            query: SurfaceQuery(text: "192.168", scope: .address),
            sort: definition.defaultSort
        )
        #expect(byAddress.map(\.destinationText) == ["0.0.0.0/0"])
    }

    @Test func socketFilterUsesProcessAndAddressFields() throws {
        let definition = SocketSurface()
        let browser = try socket(process: "Safari", pid: 100, connected: true, state: .established)
        let server = try socket(process: "sshd", pid: 101, connected: false, state: .listen)
        let snapshot = snapshot(sockets: [browser, server])

        let byProcess = definition.preparedRows(
            from: snapshot,
            events: [],
            query: SurfaceQuery(text: "safari", scope: .process),
            sort: definition.defaultSort
        )
        #expect(byProcess.map(\.process.name) == ["Safari"])

        let byAddress = definition.preparedRows(
            from: snapshot,
            events: [],
            query: SurfaceQuery(text: "10.0.0.1", scope: .address),
            sort: definition.defaultSort
        )
        #expect(byAddress.map(\.process.name) == ["Safari"])
    }

    @Test func eventDefaultSortIsNewestFirst() throws {
        let definition = EventSurface()
        let older = try event(sequence: 2, timestamp: 1_800_000_000)
        let newer = try event(sequence: 1, timestamp: 1_800_000_001)
        let rows = definition.preparedRows(
            from: .empty,
            events: [older, newer],
            query: SurfaceQuery(text: "", scope: .all),
            sort: definition.defaultSort
        )
        #expect(rows.map(\.id.sequence) == [1, 2])
    }

    @Test func routeDestinationSortsNumerically() throws {
        let definition = RouteSurface(family: .v4)
        let nine = try route("9.0.0.0", prefix: 8)
        let ten = try route("10.0.0.0", prefix: 8)
        let ten24 = try route("10.0.0.0", prefix: 24)
        let sorted = definition.sortedRows([ten24, ten, nine], by: TableSort(columnID: "destination"))
        #expect(sorted.map(\.destinationText) == ["9.0.0.0/8", "10.0.0.0/8", "10.0.0.0/24"])
    }

    @Test func neighborAddressSortsNumerically() throws {
        let definition = NeighborSurface()
        let nine = try neighbor("9.0.0.1")
        let ten = try neighbor("10.0.0.1")
        let sorted = definition.sortedRows([ten, nine], by: TableSort(columnID: "address"))
        #expect(sorted.map(\.address.description) == ["9.0.0.1", "10.0.0.1"])
    }

    @Test func socketPortsSortNumerically() throws {
        let definition = SocketSurface()
        let nineThousand = try socket(
            process: "same",
            pid: 100,
            connected: true,
            state: .established,
            localPort: 9000,
            remotePort: 10000
        )
        let tenThousand = try socket(
            process: "same",
            pid: 200,
            connected: true,
            state: .established,
            localPort: 10000,
            remotePort: 9000
        )
        let byLocal = definition.sortedRows([tenThousand, nineThousand], by: TableSort(columnID: "local"))
        #expect(byLocal.map(\.process.pid) == [100, 200])
        let byRemote = definition.sortedRows([tenThousand, nineThousand], by: TableSort(columnID: "remote"))
        #expect(byRemote.map(\.process.pid) == [200, 100])
    }

    @Test func routeFilterNormalizesAnUnsupportedScope() throws {
        let definition = RouteSurface(family: .v4)
        let route = try route("10.0.0.0", prefix: 24, gateway: "10.0.0.1", interface: "en1")
        let rows = definition.preparedRows(
            from: snapshot(routes: [route]),
            events: [],
            query: SurfaceQuery(text: "10.0.0.1", scope: .process),
            sort: definition.defaultSort
        )
        #expect(rows.map(\.destinationText) == ["10.0.0.0/24"])
    }

    @Test func routeSortUsesColumnThenDestinationInterfaceTieBreak() throws {
        let definition = RouteSurface(family: .v4)
        let first = try route("10.0.0.0", prefix: 24, gateway: "192.168.1.1", interface: "en2", index: 2)
        let second = try route("10.0.0.0", prefix: 24, gateway: "192.168.1.1", interface: "en1", index: 1)
        let sorted = definition.sortedRows([first, second], by: TableSort(columnID: "gateway"))
        #expect(sorted.map(\.interfaceText) == ["en1", "en2"])
    }

    @Test func socketProcessSortLowercasesWithPidTieBreak() throws {
        let definition = SocketSurface()
        let beta = try socket(process: "beta", pid: 300, connected: false, state: .listen)
        let alphaUpper = try socket(process: "Alpha", pid: 200, connected: false, state: .listen)
        let alphaLower = try socket(process: "alpha", pid: 100, connected: false, state: .listen)
        let sorted = definition.sortedRows([beta, alphaUpper, alphaLower], by: TableSort(columnID: "process"))
        #expect(sorted.map(\.process.pid) == [100, 200, 300])
        let descending = definition.sortedRows(
            [beta, alphaUpper, alphaLower],
            by: TableSort(columnID: "process", ascending: false)
        )
        #expect(descending.map(\.process.pid) == [300, 200, 100])
    }

    @Test func socketEndpointSortsUseEndpointKeys() throws {
        let definition = SocketSurface()
        let first = try socket(process: "same", pid: 100, connected: true, state: .established, localPort: 9000, remotePort: 8443)
        let second = try socket(process: "same", pid: 200, connected: true, state: .established, localPort: 8000, remotePort: 443)
        let byLocal = definition.sortedRows([first, second], by: TableSort(columnID: "local"))
        #expect(byLocal.map(\.process.pid) == [200, 100])
        let byRemote = definition.sortedRows([first, second], by: TableSort(columnID: "remote"))
        #expect(byRemote.map(\.process.pid) == [200, 100])
    }

    @Test func interfaceStatusSortPutsDownInterfacesFirst() throws {
        let definition = InterfaceSurface()
        let up = try interface(name: "aaa0", up: true, running: true)
        let down = try interface(name: "zzz0", up: false, running: false)
        let sorted = definition.sortedRows([up, down], by: TableSort(columnID: "status"))
        #expect(sorted.map(\.name) == ["zzz0", "aaa0"])
    }

    @Test func filterQueryDoesNotMatchAcrossFieldBoundaries() {
        let fields = FilterFields(all: ["ab", "cd"])
        #expect(SurfaceQuery(text: "b\nc", scope: .all).matches(fields) == false)
        #expect(SurfaceQuery(text: "AB", scope: .all).matches(fields) == true)
        #expect(SurfaceQuery(text: "cd", scope: .all).matches(fields) == true)
        #expect(SurfaceQuery(text: "abcd", scope: .all).matches(fields) == false)
        #expect(SurfaceQuery(text: "b\r\nc", scope: .all).matches(FilterFields(all: ["ab\r", "cd"])) == false)
        #expect(SurfaceQuery(text: "a\nb", scope: .all).matches(FilterFields(all: ["a\nb"])) == true)
    }

    @Test func filterQueryContainingTheSeparatorSearchesFieldsIndividually() {
        #expect(SurfaceQuery(text: "b\u{0}c", scope: .all).matches(FilterFields(all: ["ab", "cd"])) == false)
        #expect(SurfaceQuery(text: "b\u{0}c", scope: .all).matches(FilterFields(all: ["ab\u{0}cd"])) == true)
    }

    @Test func interfaceSortKeepsMissingValuesLastWhenAscending() throws {
        let definition = InterfaceSurface()
        let absent = try interface(name: "aaa0", up: true, running: true, macAddress: nil)
        let present = try interface(name: "zzz0", up: true, running: true, macAddress: "3c:22:fb:aa:bb:cc")
        let ascending = definition.sortedRows([absent, present], by: TableSort(columnID: "mac"))
        #expect(ascending.map(\.name) == ["zzz0", "aaa0"])

        let descending = definition.sortedRows(
            [absent, present],
            by: TableSort(columnID: "mac", ascending: false)
        )
        #expect(descending.map(\.name) == ["aaa0", "zzz0"])
    }

    @Test func routeIdentityDistinguishesFlagVariants() throws {
        let local = try route("192.168.1.1", prefix: 32, flags: [.up, .host, .local])
        let cloned = try route("192.168.1.1", prefix: 32, flags: [.up, .cloning, .static])
        #expect(local.id != cloned.id)
        #expect(cloned.hasStableIdentity(local.id))
    }

    @Test func selectionPrefersExactIdentityAndFollowsOneFlagChange() throws {
        let local = try route("192.168.1.1", prefix: 32, flags: [.up, .host, .local])
        let clone = try route("192.168.1.1", prefix: 32, flags: [.up, .cloning])
        let selected = SurfaceSelection.route(local.id)
        let definition = RouteSurface(family: .v4)
        let both = SurfaceContent.routes(definition, [clone, local])
        #expect(both.reconciledSelection(selected, in: snapshot(routes: [clone, local])) == selected)

        let changed = SurfaceContent.routes(definition, [clone])
        #expect(changed.reconciledSelection(selected, in: snapshot(routes: [clone])) == .route(clone.id))
        #expect(changed.reconciledSelection(selected, in: snapshot(routes: [clone, local])) == nil)
    }

    @Test func filteringCannotDisambiguateOrResurrectASelection() throws {
        let original = try route("10.0.0.0", prefix: 24, flags: [.up])
        let first = try route("10.0.0.0", prefix: 24, flags: [.up, .static])
        let second = try route("10.0.0.0", prefix: 24, flags: [.up, .cloning])
        let selected = SurfaceSelection.route(original.id)
        let definition = RouteSurface(family: .v4)
        let visible = SurfaceContent.routes(definition, [first])
        let ambiguous = snapshot(routes: [first, second])
        #expect(visible.reconciledSelection(selected, in: ambiguous) == nil)

        let hidden = SurfaceContent.routes(definition, [])
        #expect(hidden.reconciledSelection(selected, in: snapshot(routes: [first])) == nil)
        #expect(hidden.reconciledSelection(selected, in: .empty) == nil)
        #expect(SurfaceContent.events(EventSurface(), []).reconciledSelection(selected, in: ambiguous) == nil)
    }

    @Test func unknownSortColumnFallsBackToDefault() throws {
        let definition = RouteSurface(family: .v4)
        let address = try route("10.0.0.0", prefix: 24)
        let defaultRoute = try route("0.0.0.0", prefix: 0)
        let sorted = definition.sortedRows(
            [address, defaultRoute],
            by: TableSort(columnID: "missing", ascending: false)
        )
        #expect(sorted.map(\.destinationText) == ["0.0.0.0/0", "10.0.0.0/24"])
    }

    @Test func routeCopyProjectionsAreStable() throws {
        let definition = RouteSurface(family: .v4)
        let route = try route(
            "0.0.0.0",
            prefix: 0,
            gateway: "192.168.1.1",
            interface: "en0",
            flags: [.up, .gateway, .static]
        )
        #expect(definition.copyTSV(route) == "0.0.0.0/0\t192.168.1.1\ten0\tUP GATEWAY STATIC")
        #expect(definition.copyCIDR(route) == "0.0.0.0/0")
        let json = definition.json(for: route)
        #expect(json["kind"] as? String == "route")
        #expect(json["schemaVersion"] as? Int == 1)
        #expect(json["gateway"] as? String == "192.168.1.1")
        #expect(json["interfaceIndex"] as? Int == 1)
        #expect(json["refCount"] as? Int == 1)
    }

    @Test func jsonExportsCarrySchemaVersionAndIdentity() throws {
        let socket = try socket(process: "Safari", pid: 100, connected: true, state: .established)
        let socketJSON = SocketSurface().json(for: socket)
        #expect(socketJSON["schemaVersion"] as? Int == 1)
        #expect(socketJSON["fileDescriptor"] as? Int == 3)
        #expect(socketJSON["addressFamily"] as? String == "IPv4")

        let event = try event(sequence: 7, timestamp: 1_800_000_000.123456)
        let eventJSON = EventSurface().json(for: event)
        #expect(eventJSON["schemaVersion"] as? Int == 1)
        #expect(eventJSON["sequence"] as? Int == 7)
        #expect((eventJSON["time"] as? String)?.contains(".") == true)
    }

    @Test func decodedBadgePrioritizesDangerAndReportsHiddenFlags() {
        #expect(decodedBadgeText([], rawValue: 0) == "0x0")
        #expect(decodedBadgeText(["UP"], rawValue: 1) == "UP")
        #expect(decodedBadgeText(["UP", "GATEWAY"], rawValue: 3) == "GATEWAY")
        #expect(
            decodedBadgeText(["UP", "GATEWAY", "STATIC", "REJECT"], rawValue: 0x803)
                == "REJECT GATEWAY +1"
        )
    }

    @Test func emptyStateTracksNormalizedFilterPresence() {
        let definition = RouteSurface(family: .v4)
        #expect(definition.emptyState(for: SurfaceQuery(text: "", scope: .all)).title == "Waiting for routes")
        #expect(definition.emptyState(for: SurfaceQuery(text: "   ", scope: .all)).title == "Waiting for routes")
        #expect(definition.emptyState(for: SurfaceQuery(text: "en1", scope: .interface)).title == "No matching routes")
    }

    @Test func interfaceStatusTextComesFromOneRule() throws {
        let up = try interface(name: "en0", up: true, running: true)
        let idle = try interface(name: "en1", up: true, running: false)
        let down = try interface(name: "en2", up: false, running: false)

        #expect(up.statusText == "Up")
        #expect(idle.statusText == "Up, idle")
        #expect(down.statusText == "Down")
        #expect(InterfaceSurface.statusTone(up) == .success)
        #expect(InterfaceSurface.statusTone(idle) == .warning)
        #expect(InterfaceSurface.statusTone(down) == .danger)
    }

    @Test func routeRowsAreDerivedFromTheSelectedFamily() throws {
        let v4 = try route("10.0.0.0", prefix: 24)
        let v6 = try route("2001:db8::", prefix: 64)
        let snapshot = snapshot(routes: [v4, v6])

        #expect(RouteSurface(family: .v4).rows(from: snapshot, events: []).count == 1)
        #expect(RouteSurface(family: .v6).rows(from: snapshot, events: []).count == 1)
    }

    @Test func filterFieldsAgreeWithAdvertisedCapabilities() throws {
        let routeV4 = try route("0.0.0.0", prefix: 0, gateway: "192.168.1.1", interface: "en0")
        let routeV6 = try route("2001:db8::", prefix: 64, gateway: "fe80::1", interface: "en0")
        let interface = try interface(name: "en0", up: true, running: true)
        let neighbor = try neighbor("192.168.1.20", interface: "en0")
        let socket = try socket(process: "sshd", pid: 101, connected: true, state: .established)
        let event = try event(
            sequence: 1,
            timestamp: 1_800_000_000,
            destination: "10.0.0.1",
            gateway: "192.168.1.1",
            interface: "en0"
        )

        let cases: [(Surface, FilterFields)] = [
            (.routesV4, RouteSurface(family: .v4).filterFields(for: routeV4)),
            (.routesV6, RouteSurface(family: .v6).filterFields(for: routeV6)),
            (.interfaces, InterfaceSurface().filterFields(for: interface)),
            (.neighbors, NeighborSurface().filterFields(for: neighbor)),
            (.sockets, SocketSurface().filterFields(for: socket)),
            (.events, EventSurface().filterFields(for: event))
        ]

        for (surface, fields) in cases {
            let all = Set(fields.all)
            for scope in surface.supportedFilterScopes {
                let terms = fields.values(for: scope)
                #expect(!terms.isEmpty, "\(surface) advertises \(scope)")
                #expect(all.isSuperset(of: terms), "\(surface) omits \(scope) terms from All Fields")
            }
            for scope in FilterScope.allCases where !surface.supportedFilterScopes.contains(scope) {
                #expect(fields.values(for: scope).isEmpty, "\(surface) hides \(scope)")
            }
        }
    }

    @Test func interfaceFilterUsesAddressAndInterfaceScopes() throws {
        let definition = InterfaceSurface()
        let addressed = try interface(name: "en0", up: true, running: true)
        let bare = try interface(name: "gif0", up: true, running: true, address: nil)
        let snapshot = snapshot(interfaces: [addressed, bare])

        let byAddress = definition.preparedRows(
            from: snapshot,
            events: [],
            query: SurfaceQuery(text: "192.168", scope: .address),
            sort: definition.defaultSort
        )
        #expect(byAddress.map(\.name) == ["en0"])

        let byInterface = definition.preparedRows(
            from: snapshot,
            events: [],
            query: SurfaceQuery(text: "gif", scope: .interface),
            sort: definition.defaultSort
        )
        #expect(byInterface.map(\.name) == ["gif0"])
        #expect(definition.filterFields(for: bare).address.isEmpty)
    }

    @Test func neighborFilterUsesAddressAndInterfaceScopes() throws {
        let definition = NeighborSurface()
        let first = try neighbor("192.168.1.20", interface: "en0")
        let second = try neighbor("10.0.0.1", interface: "en1")
        let snapshot = snapshot(neighbors: [first, second])

        let byAddress = definition.preparedRows(
            from: snapshot,
            events: [],
            query: SurfaceQuery(text: "10.0", scope: .address),
            sort: definition.defaultSort
        )
        #expect(byAddress.map(\.address.description) == ["10.0.0.1"])

        let byInterface = definition.preparedRows(
            from: snapshot,
            events: [],
            query: SurfaceQuery(text: "en0", scope: .interface),
            sort: definition.defaultSort
        )
        #expect(byInterface.map(\.address.description) == ["192.168.1.20"])
    }

    @Test func eventFilterUsesAddressAndInterfaceScopes() throws {
        let definition = EventSurface()
        let withAddress = try event(
            sequence: 1,
            timestamp: 1_800_000_000,
            destination: "10.0.0.1",
            gateway: "192.168.1.1",
            interface: "en0"
        )
        let withoutAddress = try event(
            sequence: 2,
            timestamp: 1_800_000_001,
            destination: nil,
            gateway: nil,
            interface: nil,
            index: 0
        )

        let byAddress = definition.preparedRows(
            from: .empty,
            events: [withAddress, withoutAddress],
            query: SurfaceQuery(text: "10.0.0.1", scope: .address),
            sort: definition.defaultSort
        )
        #expect(byAddress.map(\.id.sequence) == [1])

        let byInterface = definition.preparedRows(
            from: .empty,
            events: [withAddress, withoutAddress],
            query: SurfaceQuery(text: "en0", scope: .interface),
            sort: definition.defaultSort
        )
        #expect(byInterface.map(\.id.sequence) == [1])

        #expect(definition.filterFields(for: withoutAddress).address.isEmpty)
        #expect(definition.filterFields(for: withoutAddress).interface.isEmpty)
        #expect(!definition.filterFields(for: withoutAddress).all.isEmpty)
    }

    @Test func socketSearchDistinguishesMissingDataFromLiteralPaths() throws {
        let definition = SocketSurface()
        func row(_ pid: Int32, _ host: SocketEndpoint.Host, transport: SocketTransport = .unix) -> SocketEntry {
            SocketEntry(
                process: ProcessIdentity(pid: pid, name: "example", executablePath: ""),
                fileDescriptor: 3, addressFamily: transport == .unix ? .unix : .ipv4,
                transport: transport, state: nil, local: SocketEndpoint(host: host),
                remote: nil, receiveBufferBytes: 0, sendBufferBytes: 0
            )
        }
        let udp = row(73129, .unspecified, transport: .udp)
        let rows = [
            udp,
            row(2, .unixPath("")),
            row(3, .unixPath("/tmp/—*(unbound)")),
            row(4, .ip(try ip("0.0.0.0")), transport: .udp)
        ]
        let source = snapshot(sockets: rows)

        func matches(_ text: String, _ scope: FilterScope) -> [Int32] {
            definition.preparedRows(
                from: source, events: [], query: SurfaceQuery(text: text, scope: scope), sort: definition.defaultSort
            ).map(\.process.pid)
        }

        for term in ["—", "*", "(unbound)"] {
            #expect(matches(term, .all) == [3])
            #expect(matches(term, .address) == [3])
        }
        #expect(matches("73129", .all) == [73129])
        #expect(matches("73129", .address).isEmpty)
        #expect(matches("0.0.0.0", .address) == [4])
        #expect(matches("udp", .all) == [4, 73129])
        #expect(!definition.filterFields(for: udp).process.contains(""))
    }

    @Test func hiddenNeighborAddressesAreExcludedFromSearch() throws {
        let address = "3c:22:fb:aa:bb:cc"
        let visible = try neighbor("192.168.1.20", link: address)
        let hidden = try neighbor("192.168.1.20", link: address, hidden: true)
        let query = SurfaceQuery(text: address, scope: .all)
        #expect(query.matches(NeighborSurface().filterFields(for: visible)))
        #expect(!query.matches(NeighborSurface().filterFields(for: hidden)))
    }

    @Test func interfaceFiltersUseRealNamesOrNonzeroIndexes() throws {
        let definition = RouteSurface(family: .v4)
        let unknown = try route("10.0.0.0", prefix: 24, interface: nil, index: 0)
        #expect(!definition.availableActions(for: unknown).contains(.filterInterface))
        #expect(!SurfaceQuery(text: "#0", scope: .all).matches(definition.filterFields(for: unknown)))

        let indexed = try route("10.0.0.0", prefix: 24, interface: "", index: 7)
        let query = SurfaceQuery(text: "#7", scope: .interface)
        #expect(definition.resolve(.filterInterface, for: indexed) == .filter(query))
        #expect(query.matches(definition.filterFields(for: indexed)))
    }

    @Test func displayPlaceholdersAreNotSearchable() throws {
        let route = try route("10.0.0.0", prefix: 24)
        let routeFields = RouteSurface(family: .v4).filterFields(for: route)
        #expect(!routeFields.values(for: .address).contains("—"))
        #expect(!routeFields.values(for: .all).contains("—"))

        let listeningSocket = try socket(process: "sshd", pid: 101, connected: false, state: .listen)
        let socketFields = SocketSurface().filterFields(for: listeningSocket)
        #expect(!socketFields.values(for: .address).contains("*"))
        #expect(!socketFields.values(for: .all).contains("*"))

        let neighbor = try neighbor("192.168.1.20", link: nil)
        let neighborFields = NeighborSurface().filterFields(for: neighbor)
        #expect(!neighborFields.values(for: .all).contains("—"))

        let event = try event(sequence: 1, timestamp: 1_800_000_000, interface: nil, index: 0)
        let eventFields = EventSurface().filterFields(for: event)
        #expect(!eventFields.values(for: .all).contains("—"))
        #expect(!eventFields.values(for: .address).contains("—"))

        let bareInterface = try interface(
            name: "gif0",
            up: true,
            running: true,
            address: nil,
            macAddress: nil
        )
        #expect(!InterfaceSurface().filterFields(for: bareInterface).values(for: .all).contains(""))

        let bareSocket = try socket(
            process: "agent",
            pid: 200,
            connected: false,
            state: .listen,
            includeExecutablePath: false
        )
        #expect(bareSocket.process.executablePath == nil)
        #expect(!SocketSurface().filterFields(for: bareSocket).values(for: .process).contains(""))
    }

    @Test func copyActionsFollowTheSurfaceCapability() {
        #expect(
            SurfaceContent.routes(RouteSurface(family: .v4), []).copyActions
                == [.copyTSV, .copyCIDR, .copyJSON]
        )
        #expect(
            SurfaceContent.interfaces(InterfaceSurface(), []).copyActions
                == [.copyTSV, .copyCIDR, .copyJSON]
        )
        #expect(
            SurfaceContent.neighbors(NeighborSurface(), []).copyActions
                == [.copyTSV, .copyJSON]
        )
        #expect(
            SurfaceContent.sockets(SocketSurface(), []).copyActions
                == [.copyTSV, .copyJSON]
        )
        #expect(
            SurfaceContent.events(EventSurface(), []).copyActions
                == [.copyTSV, .copyJSON]
        )
    }

    @Test func interfaceActionsRequireAnAddressForCIDR() throws {
        let surface = InterfaceSurface()
        let empty = try interface(name: "gif0", up: false, running: false, address: nil)
        let selected = SelectedRow.interface(surface, empty)
        #expect(surface.availableActions(for: empty) == [.copyTSV, .copyJSON, .filterInterface])
        #expect(selected.copyActions == [.copyTSV, .copyJSON])
        #expect(selected.resolve(.copyCIDR) == nil)
        #expect(selected.resolve(.copyTSV) == .copy(surface.copyTSV(empty)))

        let assigned = try interface(name: "en0", up: true, running: true)
        #expect(surface.availableActions(for: assigned) == surface.contextActions)
        #expect(surface.resolve(.copyCIDR, for: assigned) == .copy("192.168.1.10/24"))
    }

    @Test func socketActionsRequireAPathToRevealTheProcess() throws {
        let surface = SocketSurface()
        let restricted = try socket(
            process: "sshd", pid: 100, connected: false, state: .listen, includeExecutablePath: false
        )
        let blank = try socket(process: "sshd", pid: 101, connected: false, state: .listen, executablePath: "")
        for row in [restricted, blank] {
            #expect(surface.availableActions(for: row) == [.copyTSV, .copyJSON, .filterProcess])
            #expect(surface.resolve(.revealProcess, for: row) == nil)
            #expect(surface.resolve(.filterProcess, for: row) == .filter(SurfaceQuery(text: "sshd", scope: .process)))
        }
        let known = try socket(process: "curl", pid: 102, connected: true, state: .established)
        #expect(surface.availableActions(for: known) == surface.contextActions)
        #expect(surface.resolve(.revealProcess, for: known) == .reveal(URL(fileURLWithPath: "/usr/bin/curl")))
        #expect(surface.resolve(.filterInterface, for: known) == nil)
    }

    @Test func eventInterfaceFilterUsesOnlySearchableValues() throws {
        let surface = EventSurface()
        let missing = try event(sequence: 1, timestamp: 1, interface: nil, index: 0)
        #expect(surface.availableActions(for: missing) == [.copyTSV, .copyJSON])
        #expect(surface.resolve(.filterInterface, for: missing) == nil)

        let indexed = try event(sequence: 2, timestamp: 2, interface: nil, index: 7)
        let query = SurfaceQuery(text: "#7", scope: .interface)
        #expect(surface.resolve(.filterInterface, for: indexed) == .filter(query))
        #expect(query.matches(surface.filterFields(for: indexed)))
    }

    @Test func selectedRowProjectsTheSurfaceRow() throws {
        let route = try route(
            "0.0.0.0",
            prefix: 0,
            gateway: "192.168.1.1",
            flags: [.up, .gateway, .static]
        )
        let selected = SelectedRow.route(RouteSurface(family: .v4), route)
        #expect(selected.summary == "0.0.0.0/0")
        #expect(selected.copyCIDR() == "0.0.0.0/0")
        #expect(selected.json()["kind"] as? String == "route")
        let json = try JSONSerialization.data(withJSONObject: selected.json(), options: [.prettyPrinted, .sortedKeys])
        #expect(selected.resolve(.copyJSON) == .copy(String(decoding: json, as: UTF8.self)))
    }

    @Test func selectedRowOnlyCopiesCIDRWhenTheSurfaceSupportsIt() throws {
        let neighborRow = try neighbor("192.168.1.20")
        #expect(SelectedRow.neighbor(NeighborSurface(), neighborRow).copyCIDR() == nil)

        let socketRow = try socket(process: "Safari", pid: 100, connected: true, state: .established)
        #expect(SelectedRow.socket(SocketSurface(), socketRow).copyCIDR() == nil)

        let eventRow = try event(sequence: 1, timestamp: 1_800_000_000)
        #expect(SelectedRow.event(EventSurface(), eventRow).copyCIDR() == nil)

        let interfaceRow = try interface(name: "en0", up: true, running: true)
        #expect(SelectedRow.interface(InterfaceSurface(), interfaceRow).copyCIDR() == "192.168.1.10/24")
    }

    @Test func everySurfaceDefaultSortReferencesAnExistingColumn() {
        let definitions: [(Surface, [String])] = [
            (.routesV4, RouteSurface(family: .v4).columns.map(\.id)),
            (.routesV6, RouteSurface(family: .v6).columns.map(\.id)),
            (.interfaces, InterfaceSurface().columns.map(\.id)),
            (.neighbors, NeighborSurface().columns.map(\.id)),
            (.sockets, SocketSurface().columns.map(\.id)),
            (.events, EventSurface().columns.map(\.id))
        ]

        for (surface, columnIDs) in definitions {
            #expect(columnIDs.contains(surface.defaultSort.columnID))
        }
    }

    // MARK: - Fixtures

    private func ip(_ text: String) throws -> IPAddress {
        try #require(IPAddress(parsing: text))
    }

    private func route(
        _ destination: String,
        prefix: Int,
        gateway: String? = nil,
        interface: String? = "en0",
        index: UInt16 = 1,
        flags: RouteFlags = [.up, .static],
        hopCount: UInt32? = nil
    ) throws -> RouteEntry {
        let address = try ip(destination)
        let gatewayAddress = try gateway.map { try ip($0) }
        return RouteEntry(
            family: address.family,
            destination: address,
            gateway: gatewayAddress,
            netmask: nil,
            prefixLength: prefix,
            interfaceIndex: index,
            interfaceName: interface,
            flags: flags,
            refCount: 1,
            expireAt: nil,
            mtu: nil,
            hopCount: hopCount,
            packetsSent: nil,
            isDefault: prefix == 0 && address.isUnspecified
        )
    }

    private func interface(
        name: String,
        up: Bool,
        running: Bool,
        address: String? = "192.168.1.10",
        macAddress: String? = "3c:22:fb:aa:bb:cc"
    ) throws -> InterfaceSnapshot {
        var flags: InterfaceFlags = []
        if up { flags.insert(.up) }
        if running { flags.insert(.running) }
        let addresses: [InterfaceAddress]
        if let address {
            addresses = [InterfaceAddress(
                address: try ip(address),
                prefixLength: 24,
                netmask: nil
            )]
        } else {
            addresses = []
        }
        return InterfaceSnapshot(
            name: name,
            index: 1,
            kind: .ethernet,
            flags: flags,
            mtu: 1500,
            baudRate: 1_000_000_000,
            macAddress: macAddress,
            addresses: addresses,
            counters: InterfaceCounters(
                receivedBytes: 100,
                sentBytes: 200,
                receivedPackets: 1,
                sentPackets: 2,
                receiveErrors: 0,
                sendErrors: 0,
                inputDrops: 0,
                collisions: 0
            ),
            rates: .zero,
            history: InterfaceHistory(),
            lastChange: nil
        )
    }

    private func neighbor(
        _ address: String,
        interface: String = "en0",
        link: String? = "3c:22:fb:aa:bb:cc",
        hidden: Bool = false
    ) throws -> NeighborEntry {
        NeighborEntry(
            address: try ip(address),
            interfaceIndex: interface == "en0" ? 1 : 2,
            interfaceName: interface,
            linkLayerAddress: link,
            linkLayerAddressHidden: hidden,
            flags: [.linkInfo],
            state: .reachable,
            expireAt: nil,
            isRouter: false
        )
    }

    private func socket(
        process: String,
        pid: Int32,
        connected: Bool,
        state: TCPState,
        localPort: UInt16 = 8080,
        remotePort: UInt16 = 443,
        executablePath: String? = nil,
        includeExecutablePath: Bool = true
    ) throws -> SocketEntry {
        let local = SocketEndpoint(host: .ip(try ip("127.0.0.1")), port: localPort)
        let remote = connected
            ? SocketEndpoint(host: .ip(try ip("10.0.0.1")), port: remotePort)
            : nil
        return SocketEntry(
            process: ProcessIdentity(
                pid: pid,
                name: process,
                executablePath: includeExecutablePath ? (executablePath ?? "/usr/bin/\(process)") : nil
            ),
            fileDescriptor: 3,
            addressFamily: .ipv4,
            transport: .tcp,
            state: state,
            local: local,
            remote: remote,
            receiveBufferBytes: 65_536,
            sendBufferBytes: 65_536
        )
    }

    private func event(
        sequence: UInt64,
        timestamp: TimeInterval,
        destination: String? = nil,
        gateway: String? = nil,
        interface: String? = "en0",
        index: UInt16 = 1
    ) throws -> RouteEvent {
        RouteEvent(
            id: RouteEvent.ID(sequence: sequence),
            kind: .add,
            rawType: 3,
            timestamp: Date(timeIntervalSince1970: timestamp),
            monotonicNanos: sequence,
            interfaceIndex: index,
            interfaceName: interface,
            destination: try destination.map { try ip($0) },
            gateway: try gateway.map { try ip($0) },
            flags: [.up],
            messageLength: 92,
            rawMessage: []
        )
    }

    private func snapshot(
        routes: [RouteEntry] = [],
        interfaces: [InterfaceSnapshot] = [],
        neighbors: [NeighborEntry] = [],
        sockets: [SocketEntry] = []
    ) -> TelemetrySnapshot {
        TelemetrySnapshot(
            routes: routes,
            neighbors: neighbors,
            interfaces: interfaces,
            path: .unknown,
            sockets: SocketInventory(
                sockets: sockets,
                restrictedProcesses: [],
                stats: .empty,
                capturedAt: .distantPast
            ),
            capturedAt: .distantPast,
            captureDuration: 0,
            issues: []
        )
    }
}
