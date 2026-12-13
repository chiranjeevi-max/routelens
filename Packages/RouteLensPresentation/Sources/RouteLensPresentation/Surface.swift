import RouteLensCore

/// The six inspected surfaces and their sidebar metadata.
public enum Surface: String, CaseIterable, Identifiable, Hashable, Sendable {
    case routesV4
    case routesV6
    case interfaces
    case neighbors
    case sockets
    case events

    public struct Group: Identifiable, Sendable {
        /// Stable identity, independent of the localized display title.
        public let id: String
        public let title: String
        public let surfaces: [Surface]

        public init(id: String, title: String, surfaces: [Surface]) {
            self.id = id
            self.title = title
            self.surfaces = surfaces
        }
    }

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .routesV4: "IPv4 Routes"
        case .routesV6: "IPv6 Routes"
        case .interfaces: "Interfaces"
        case .neighbors: "Neighbors"
        case .sockets: "Sockets"
        case .events: "Kernel Events"
        }
    }

    public var symbolName: String {
        switch self {
        case .routesV4: "4.circle"
        case .routesV6: "6.circle"
        case .interfaces: "network"
        case .neighbors: "point.3.connected.trianglepath.dotted"
        case .sockets: "cable.connector"
        case .events: "waveform.path.ecg"
        }
    }

    public var filterPlaceholder: String {
        switch self {
        case .routesV4, .routesV6: "Filter routes"
        case .interfaces: "Filter interfaces"
        case .neighbors: "Filter neighbors"
        case .sockets: "Filter sockets"
        case .events: "Filter kernel events"
        }
    }

    public var inspectorTitle: String {
        switch self {
        case .routesV4, .routesV6: "Route"
        case .interfaces: "Interface"
        case .neighbors: "Neighbor"
        case .sockets: "Socket"
        case .events: "Kernel Event"
        }
    }

    public var emptySelectionText: String {
        switch self {
        case .routesV4, .routesV6: "No route selected"
        case .interfaces: "No interface selected"
        case .neighbors: "No neighbor selected"
        case .sockets: "No socket selected"
        case .events: "No event selected"
        }
    }

    public var accessibilityLabel: String {
        switch self {
        case .routesV4, .routesV6: title
        case .interfaces: "Interfaces"
        case .neighbors: "ARP and NDP neighbors"
        case .sockets: "Process sockets"
        case .events: "Live kernel events"
        }
    }

    public var defaultSort: TableSort {
        switch self {
        case .routesV4, .routesV6: TableSort(columnID: "destination")
        case .interfaces: TableSort(columnID: "name")
        case .neighbors: TableSort(columnID: "address")
        case .sockets: TableSort(columnID: "process")
        case .events: TableSort(columnID: "time", ascending: false)
        }
    }

    public var supportedFilterScopes: Set<FilterScope> {
        Self.filterScopesBySurface[self] ?? []
    }

    private static let filterScopesBySurface: [Surface: Set<FilterScope>] = [
        .routesV4: RouteSurface.supportedFilterScopes,
        .routesV6: RouteSurface.supportedFilterScopes,
        .interfaces: InterfaceSurface.supportedFilterScopes,
        .neighbors: NeighborSurface.supportedFilterScopes,
        .sockets: SocketSurface.supportedFilterScopes,
        .events: EventSurface.supportedFilterScopes
    ]

    public var autosaveName: String {
        switch self {
        // Preserve the original key so existing IPv4 column state survives;
        // IPv6 previously shared it and now gets its own.
        case .routesV4: "RouteLens.routes"
        case .routesV6: "RouteLens.routesV6"
        case .interfaces: "RouteLens.interfaces"
        case .neighbors: "RouteLens.neighbors"
        case .sockets: "RouteLens.sockets"
        case .events: "RouteLens.events"
        }
    }

    public func normalizedFilterScope(_ scope: FilterScope) -> FilterScope {
        supportedFilterScopes.contains(scope) ? scope : .all
    }

    public func count(in snapshot: TelemetrySnapshot, events: [RouteEvent]) -> Int {
        switch self {
        case .routesV4: snapshot.ipv4Routes.count
        case .routesV6: snapshot.ipv6Routes.count
        case .interfaces: snapshot.interfaces.count
        case .neighbors: snapshot.neighbors.count
        case .sockets: snapshot.sockets.sockets.count
        case .events: events.count
        }
    }

    public static let sidebarGroups: [Group] = [
        Group(id: "routing", title: "Routing", surfaces: [.routesV4, .routesV6, .neighbors]),
        Group(id: "link-layer", title: "Link Layer", surfaces: [.interfaces]),
        Group(id: "process-sockets", title: "Process Sockets", surfaces: [.sockets]),
        Group(id: "kernel", title: "Kernel", surfaces: [.events])
    ]
}
