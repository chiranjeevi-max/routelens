import Foundation
import RouteLensCore

/// ARP and NDP neighbor-table schema.
public struct NeighborSurface: SurfaceDefinition, Sendable {
    public typealias Row = NeighborEntry

    public static let supportedFilterScopes: Set<FilterScope> = [.all, .address, .interface]

    public init() {}

    public var surface: Surface { .neighbors }

    public var contextActions: [TableContextAction] {
        [.copyTSV, .copyJSON, .filterInterface]
    }

    public var columns: [Column<NeighborEntry>] {
        let builder = ColumnBuilder<NeighborEntry> { lhs, rhs in
            let address = order(IPAddressKey(lhs.address), IPAddressKey(rhs.address))
            return address == .orderedSame ? order(lhs.interfaceIndex, rhs.interfaceIndex) : address
        }
        return [
            builder.column(
                id: "address",
                title: "Address",
                width: 270,
                key: { IPAddressKey($0.address) },
                cell: { .monospaced($0.address.description) }
            ),
            builder.column(
                id: "link",
                title: "Link Address",
                width: 150,
                key: { $0.linkLayerAddress },
                cell: { .monospaced($0.linkLayerText) }
            ),
            builder.column(
                id: "interface",
                title: "Interface",
                width: 92,
                key: { $0.interfaceText },
                cell: { .text($0.interfaceText) }
            ),
            builder.column(
                id: "state",
                title: "State",
                width: 100,
                key: { $0.state.rawValue },
                cell: { .badge($0.state.rawValue, Self.stateTone($0.state)) }
            ),
            builder.column(
                id: "expires",
                title: "Expires",
                width: 92,
                key: { $0.expireAt },
                cell: { .secondary(Format.expiry($0.expireAt)) }
            ),
            builder.column(
                id: "flags",
                title: "Flags",
                width: 168,
                key: { $0.flags.description },
                cell: { neighbor in
                    let text = decodedBadgeText(neighbor.flags.decodedNames, rawValue: neighbor.flags.rawValue)
                    return .badge(text, .neutral)
                }
            )
        ]
    }

    public func rows(from snapshot: TelemetrySnapshot, events: [RouteEvent]) -> [NeighborEntry] {
        snapshot.neighbors
    }

    public func filterFields(for neighbor: NeighborEntry) -> FilterFields {
        var allValues = [
            neighbor.address.description,
            neighbor.interfaceText,
            neighbor.state.rawValue,
            neighbor.flags.description
        ]
        if let linkLayerAddress = neighbor.linkLayerAddress {
            allValues.append(linkLayerAddress)
        }
        return FilterFields(
            all: allValues,
            address: [neighbor.address.description],
            interface: [neighbor.interfaceText],
            process: []
        )
    }

    public func copyTSV(_ neighbor: NeighborEntry) -> String {
        [
            neighbor.address.description,
            neighbor.linkLayerText,
            neighbor.interfaceText,
            neighbor.state.rawValue
        ].joined(separator: "\t")
    }

    public func json(for neighbor: NeighborEntry) -> [String: Any] {
        [
            "schemaVersion": 1,
            "kind": "neighbor",
            "address": neighbor.address.description,
            "linkLayer": neighbor.linkLayerAddress ?? NSNull(),
            "linkLayerHidden": neighbor.linkLayerAddressHidden,
            "interface": neighbor.interfaceText,
            "interfaceIndex": Int(neighbor.interfaceIndex),
            "state": neighbor.state.rawValue,
            "flags": neighbor.flags.decodedNames,
            "isRouter": neighbor.isRouter,
            "expires": neighbor.expireAt.map(Format.iso8601) ?? NSNull()
        ]
    }

    public func emptyState(for query: SurfaceQuery) -> SurfaceEmptyState {
        if !query.isActive {
            return SurfaceEmptyState(
                symbol: "point.3.connected.trianglepath.dotted",
                title: "No cached neighbors",
                message: "ARP and NDP entries appear after link-layer traffic."
            )
        }
        return SurfaceEmptyState(
            symbol: "point.3.connected.trianglepath.dotted",
            title: "No matching neighbors",
            message: "No neighbor matches “\(query.text)”."
        )
    }

    public func filterValue(for action: TableContextAction, row: NeighborEntry) -> (scope: FilterScope, text: String)? {
        guard action == .filterInterface else { return nil }
        return (.interface, row.interfaceText)
    }

    public static func stateTone(_ state: NeighborEntry.State) -> BadgeTone {
        switch state {
        case .reachable: .success
        case .stale: .warning
        case .permanent: .info
        case .incomplete: .danger
        case .unknown: .neutral
        }
    }
}
