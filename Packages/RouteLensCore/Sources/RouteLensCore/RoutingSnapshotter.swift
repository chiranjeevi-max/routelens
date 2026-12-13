import Darwin
import Foundation

public struct RoutingSnapshot: Hashable, Sendable {
    public let routes: [RouteEntry]
    public let neighbors: [NeighborEntry]
    public let capturedAt: Date

    public init(routes: [RouteEntry], neighbors: [NeighborEntry], capturedAt: Date) {
        self.routes = routes
        self.neighbors = neighbors
        self.capturedAt = capturedAt
    }

    public var defaultRoute: RouteEntry? {
        routes.first { $0.isDefault && $0.flags.contains(.up) }
    }

    public var defaultGateway: IPAddress? {
        defaultRoute?.gateway
    }

    public var defaultInterfaceName: String? {
        defaultRoute?.interfaceName
    }
}

public struct RoutingSnapshotter: Sendable {
    public init() {}

    public func capture() throws -> RoutingSnapshot {
        let names = Self.interfaceNames()
        let routes = try captureRoutes(interfaceNames: names)
        let neighbors = try captureNeighbors(interfaceNames: names)
        return RoutingSnapshot(routes: routes, neighbors: neighbors, capturedAt: Date())
    }

    public func captureRoutes(interfaceNames: [UInt16: String]? = nil) throws -> [RouteEntry] {
        let names = interfaceNames ?? Self.interfaceNames()
        let buffer = try Sysctl.read([CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_DUMP2, 0])
        return try buffer.withUnsafeBytes { raw in
            try KernelRouteParser.parseRouteDump(
                RawSpan(_unsafeBytes: raw),
                interfaceNames: names
            )
        }
    }

    public func captureNeighbors(interfaceNames: [UInt16: String]? = nil) throws -> [NeighborEntry] {
        let names = interfaceNames ?? Self.interfaceNames()
        // NET_RT_FLAGS returns link-layer addresses that macOS redacts to
        // 02:00:00:00:00:00 for unentitled processes. The parser turns that
        // sentinel into linkLayerAddressHidden instead of a fabricated MAC.
        let buffer = try Sysctl.read([CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_FLAGS, RTF_LLINFO])
        return try buffer.withUnsafeBytes { raw in
            try KernelRouteParser.parseNeighborDump(
                RawSpan(_unsafeBytes: raw),
                interfaceNames: names,
                now: Date()
            )
        }
    }

    public static func interfaceNames() -> [UInt16: String] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return [:] }
        defer { freeifaddrs(head) }

        var names: [UInt16: String] = [:]
        var cursor: UnsafeMutablePointer<ifaddrs>? = head
        while let interface = cursor {
            defer { cursor = interface.pointee.ifa_next }
            guard let address = interface.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK) else {
                continue
            }
            let name = CStringText.decode(interface.pointee.ifa_name)
            let link = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_dl.self).pointee
            if link.sdl_index != 0 {
                names[link.sdl_index] = name
            }
        }
        return names
    }
}
