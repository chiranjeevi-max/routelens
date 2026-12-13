import Foundation
import RouteLensCore

/// Interface-table schema.
public struct InterfaceSurface: SurfaceDefinition, Sendable {
    public typealias Row = InterfaceSnapshot

    public static let supportedFilterScopes: Set<FilterScope> = [.all, .address, .interface]

    public init() {}

    public var surface: Surface { .interfaces }

    public var contextActions: [TableContextAction] {
        [.copyTSV, .copyCIDR, .copyJSON, .filterInterface]
    }

    public var columns: [Column<InterfaceSnapshot>] {
        let builder = ColumnBuilder<InterfaceSnapshot> { lhs, rhs in
            order(lhs.name, rhs.name)
        }
        return [
            builder.column(
                id: "name",
                title: "Interface",
                width: 92,
                key: { $0.name },
                cell: { .text($0.name) }
            ),
            builder.column(
                id: "status",
                title: "Status",
                width: 84,
                // Ascending puts down interfaces first so failures are visible
                // without a click; the test pins this product decision.
                key: { $0.isUp ? 1 : 0 },
                cell: { .badge($0.statusText, Self.statusTone($0)) }
            ),
            builder.column(
                id: "ipv4",
                title: "IPv4",
                width: 168,
                key: { $0.ipv4Addresses.first.map { AddressPrefixKey($0.address, prefix: $0.prefixLength) } },
                cell: { .monospaced($0.ipv4Addresses.first?.cidrText ?? "—") }
            ),
            builder.column(
                id: "ipv6",
                title: "IPv6",
                width: 260,
                key: { $0.ipv6Addresses.first.map { AddressPrefixKey($0.address, prefix: $0.prefixLength) } },
                cell: { .monospaced($0.ipv6Addresses.first?.cidrText ?? "—") }
            ),
            builder.column(
                id: "mac",
                title: "MAC",
                width: 142,
                key: { $0.macAddress },
                cell: { .monospaced($0.macAddress ?? "—") }
            ),
            builder.column(
                id: "mtu",
                title: "MTU",
                width: 62,
                alignment: .trailing,
                key: { $0.mtu },
                cell: { .monospaced("\($0.mtu)") }
            ),
            builder.column(
                id: "rx",
                title: "RX",
                width: 102,
                alignment: .trailing,
                key: { $0.rates.receiveBytesPerSecond },
                cell: { .monospaced(Format.rate($0.rates.receiveBytesPerSecond)) }
            ),
            builder.column(
                id: "tx",
                title: "TX",
                width: 102,
                alignment: .trailing,
                key: { $0.rates.transmitBytesPerSecond },
                cell: { .monospaced(Format.rate($0.rates.transmitBytesPerSecond)) }
            ),
            builder.column(
                id: "errors",
                title: "Errors",
                width: 70,
                alignment: .trailing,
                key: { $0.counters.totalErrors },
                cell: { .monospacedSecondary("\($0.counters.totalErrors)") }
            ),
            builder.column(
                id: "drops",
                title: "Drops",
                width: 68,
                alignment: .trailing,
                key: { $0.counters.inputDrops },
                cell: { .monospacedSecondary("\($0.counters.inputDrops)") }
            )
        ]
    }

    public func rows(from snapshot: TelemetrySnapshot, events: [RouteEvent]) -> [InterfaceSnapshot] {
        snapshot.interfaces
    }

    public func filterFields(for interface: InterfaceSnapshot) -> FilterFields {
        let addresses = interface.addresses.map(\.cidrText)
        var allValues = [interface.name, interface.kind.name, interface.flags.description]
        if let macAddress = interface.macAddress {
            allValues.append(macAddress)
        }
        allValues.append(contentsOf: addresses)
        return FilterFields(
            all: allValues,
            address: addresses,
            interface: [interface.name],
            process: []
        )
    }

    public func copyTSV(_ interface: InterfaceSnapshot) -> String {
        [
            interface.name,
            interface.statusText,
            interface.addresses.map(\.cidrText).joined(separator: " "),
            interface.macAddress ?? "",
            "\(interface.mtu)"
        ].joined(separator: "\t")
    }

    /// One CIDR per assigned address, newline-separated.
    public func copyCIDR(_ interface: InterfaceSnapshot) -> String? {
        let values = interface.addresses.map(\.cidrText)
        return values.isEmpty ? nil : values.joined(separator: "\n")
    }

    public func json(for interface: InterfaceSnapshot) -> [String: Any] {
        [
            "schemaVersion": 1,
            "kind": "interface",
            "name": interface.name,
            "status": interface.statusText,
            "interfaceKind": interface.kind.name,
            "index": Int(interface.index),
            "mtu": Int(interface.mtu),
            "baudRate": String(interface.baudRate),
            "mac": interface.macAddress ?? NSNull(),
            "addresses": interface.addresses.map(\.cidrText),
            "receivedBytes": Int(clamping: interface.counters.receivedBytes),
            "sentBytes": Int(clamping: interface.counters.sentBytes),
            "receivedPackets": Int(clamping: interface.counters.receivedPackets),
            "sentPackets": Int(clamping: interface.counters.sentPackets),
            "receiveErrors": Int(clamping: interface.counters.receiveErrors),
            "sendErrors": Int(clamping: interface.counters.sendErrors),
            "inputDrops": Int(clamping: interface.counters.inputDrops),
            "collisions": Int(clamping: interface.counters.collisions),
            "lastChange": interface.lastChange.map(Format.iso8601) ?? NSNull()
        ]
    }

    public func emptyState(for query: SurfaceQuery) -> SurfaceEmptyState {
        if !query.isActive {
            return SurfaceEmptyState(
                symbol: "network.slash",
                title: "No interfaces",
                message: "Interface telemetry has not been sampled yet."
            )
        }
        return SurfaceEmptyState(
            symbol: "network.slash",
            title: "No matching interfaces",
            message: "No interface matches “\(query.text)”."
        )
    }

    public func filterValue(for action: TableContextAction, row: InterfaceSnapshot) -> (scope: FilterScope, text: String)? {
        guard action == .filterInterface else { return nil }
        return (.interface, row.name)
    }

    public static func statusTone(_ interface: InterfaceSnapshot) -> BadgeTone {
        if interface.isUp && interface.isRunning { return .success }
        if interface.isUp { return .warning }
        return .danger
    }
}
