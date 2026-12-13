import Foundation
import RouteLensCore

/// Route-table schema for one address family.
public struct RouteSurface: SurfaceDefinition, Sendable {
    public typealias Row = RouteEntry

    public static let supportedFilterScopes: Set<FilterScope> = [.all, .address, .interface]

    public let family: IPAddress.Family

    public init(family: IPAddress.Family) {
        self.family = family
    }

    public var surface: Surface {
        family == .v4 ? .routesV4 : .routesV6
    }

    public var contextActions: [TableContextAction] {
        [.copyTSV, .copyCIDR, .copyJSON, .filterInterface]
    }

    public var columns: [Column<RouteEntry>] {
        let builder = ColumnBuilder<RouteEntry> { lhs, rhs in
            let destination = order(lhs.destinationText, rhs.destinationText)
            if destination != .orderedSame { return destination }
            let interface = order(lhs.interfaceIndex, rhs.interfaceIndex)
            if interface != .orderedSame { return interface }
            let gateway = orderOptional(lhs.gateway?.description, rhs.gateway?.description)
            if gateway != .orderedSame { return gateway }
            return order(lhs.rawFlags, rhs.rawFlags)
        }
        return [
            builder.column(
                id: "destination",
                title: "Destination",
                width: 260,
                key: { AddressPrefixKey($0.destination, prefix: $0.prefixLength) },
                cell: { .monospaced($0.destinationText) }
            ),
            builder.column(
                id: "gateway",
                title: "Gateway",
                width: 200,
                key: { $0.gateway.map(IPAddressKey.init) },
                cell: { .monospaced($0.gatewayText) }
            ),
            builder.column(
                id: "interface",
                title: "Interface",
                width: 96,
                key: { $0.interfaceText },
                cell: { .text($0.interfaceText) }
            ),
            builder.column(
                id: "flags",
                title: "Flags",
                width: 188,
                key: { $0.flags.description },
                cell: { route in
                    let text = decodedBadgeText(
                        route.flags.decodedNames,
                        rawValue: UInt32(bitPattern: route.rawFlags)
                    )
                    return .badge(text, Self.flagsTone(route.flags))
                }
            ),
            builder.column(
                id: "metric",
                title: "Metric",
                width: 70,
                alignment: .trailing,
                key: { $0.hopCount },
                cell: { .monospaced($0.hopCount.map(String.init) ?? "—") }
            ),
            builder.column(
                id: "expires",
                title: "Expires",
                width: 96,
                key: { $0.expireAt },
                cell: { .secondary(Format.expiry($0.expireAt)) }
            ),
            builder.column(
                id: "refs",
                title: "Refs",
                width: 58,
                alignment: .trailing,
                key: { $0.refCount },
                cell: { .monospacedSecondary("\($0.refCount)") }
            )
        ]
    }

    public func rows(from snapshot: TelemetrySnapshot, events: [RouteEvent]) -> [RouteEntry] {
        family == .v4 ? snapshot.ipv4Routes : snapshot.ipv6Routes
    }

    public func filterFields(for route: RouteEntry) -> FilterFields {
        var addressValues = [route.destinationText]
        var allValues = [route.destinationText, route.interfaceText, route.flags.description]
        if let gateway = route.gateway {
            addressValues.append(gateway.description)
            allValues.append(gateway.description)
        }
        return FilterFields(
            all: allValues,
            address: addressValues,
            interface: [route.interfaceText],
            process: []
        )
    }

    public func copyTSV(_ route: RouteEntry) -> String {
        [
            route.destinationText,
            route.gatewayText,
            route.interfaceText,
            route.flags.description
        ].joined(separator: "\t")
    }

    public func copyCIDR(_ route: RouteEntry) -> String? {
        route.cidr?.description
    }

    public func json(for route: RouteEntry) -> [String: Any] {
        [
            "schemaVersion": 1,
            "kind": "route",
            "family": route.family == .v4 ? "IPv4" : "IPv6",
            "destination": route.destinationText,
            "gateway": route.gateway?.description ?? NSNull(),
            "interface": route.interfaceText,
            "interfaceIndex": Int(route.interfaceIndex),
            "flags": route.flags.decodedNames,
            "rawFlags": route.rawFlags,
            "metric": route.hopCount.map { Int($0) } ?? NSNull(),
            "mtu": route.mtu.map { Int($0) } ?? NSNull(),
            "refCount": Int(route.refCount),
            "packetsSent": route.packetsSent.map { Int($0) } ?? NSNull(),
            "expires": route.expireAt.map(Format.iso8601) ?? NSNull()
        ]
    }

    public func emptyState(for query: SurfaceQuery) -> SurfaceEmptyState {
        if !query.isActive {
            return SurfaceEmptyState(
                symbol: "point.topleft.down.to.point.bottomright.curvepath",
                title: "Waiting for routes",
                message: "The kernel routing table has not returned rows yet."
            )
        }
        return SurfaceEmptyState(
            symbol: "point.topleft.down.to.point.bottomright.curvepath",
            title: "No matching routes",
            message: "No route matches “\(query.text)”."
        )
    }

    public func filterValue(for action: TableContextAction, row: RouteEntry) -> (scope: FilterScope, text: String)? {
        guard action == .filterInterface else { return nil }
        return (.interface, row.interfaceText)
    }

    public static func flagsTone(_ flags: RouteFlags) -> BadgeTone {
        flags.contains(.reject) || flags.contains(.blackhole) ? .danger : .neutral
    }
}
