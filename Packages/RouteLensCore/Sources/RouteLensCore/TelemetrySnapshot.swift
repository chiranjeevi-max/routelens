import Foundation

public struct CaptureIssue: Identifiable, Hashable, Sendable {
    public enum Source: String, Hashable, Sendable {
        case routing = "Routing table"
        case neighbors = "Neighbor table"
        case interfaces = "Interfaces"
        case sockets = "Sockets"
        case path = "Network path"
        case events = "Kernel events"
    }

    public var id: String { "\(source.rawValue):\(message)" }
    public let source: Source
    public let message: String
    public let capturedAt: Date

    public init(source: Source, message: String, capturedAt: Date = Date()) {
        self.source = source
        self.message = message
        self.capturedAt = capturedAt
    }
}

public struct TelemetrySnapshot: Hashable, Sendable {
    public let routes: [RouteEntry]
    public let neighbors: [NeighborEntry]
    public let interfaces: [InterfaceSnapshot]
    public let path: NetworkPathSnapshot
    public let sockets: SocketInventory
    public let capturedAt: Date
    public let captureDuration: TimeInterval
    public let issues: [CaptureIssue]

    public init(
        routes: [RouteEntry],
        neighbors: [NeighborEntry],
        interfaces: [InterfaceSnapshot],
        path: NetworkPathSnapshot,
        sockets: SocketInventory,
        capturedAt: Date,
        captureDuration: TimeInterval,
        issues: [CaptureIssue]
    ) {
        self.routes = routes
        self.neighbors = neighbors
        self.interfaces = interfaces
        self.path = path
        self.sockets = sockets
        self.capturedAt = capturedAt
        self.captureDuration = captureDuration
        self.issues = issues
    }

    public static let empty = TelemetrySnapshot(
        routes: [],
        neighbors: [],
        interfaces: [],
        path: .unknown,
        sockets: .empty,
        capturedAt: .distantPast,
        captureDuration: 0,
        issues: []
    )

    public var defaultRoute: RouteEntry? {
        routes.first { $0.isDefault && $0.flags.contains(.up) }
    }

    public var defaultGateway: IPAddress? {
        defaultRoute?.gateway
    }

    public var defaultInterfaceName: String? {
        defaultRoute?.interfaceName
    }

    public var activeInterface: InterfaceSnapshot? {
        if let name = defaultInterfaceName, let match = interfaces.first(where: { $0.name == name }) {
            return match
        }
        return interfaces.first { $0.isUp && !$0.isLoopback }
    }

    public var ipv4Routes: [RouteEntry] {
        routes.filter { $0.family == .v4 }
    }

    public var ipv6Routes: [RouteEntry] {
        routes.filter { $0.family == .v6 }
    }

    public var defaultRouteHealth: DefaultRouteHealth {
        guard let route = defaultRoute else { return .missing }
        guard route.flags.contains(.up) else { return .down }
        guard let name = route.interfaceName,
              let interface = interfaces.first(where: { $0.name == name }) else {
            return .unknownInterface
        }
        if !interface.isUp || !interface.isRunning { return .down }
        if route.gateway == nil && !interface.flags.contains(.pointToPoint) && !interface.isLoopback {
            return .noGateway
        }
        return .healthy
    }

    public enum DefaultRouteHealth: String, Hashable, Sendable {
        case healthy = "Healthy"
        case missing = "No default route"
        case down = "Interface down"
        case noGateway = "Gateway unresolved"
        case unknownInterface = "Unknown interface"
    }
}
