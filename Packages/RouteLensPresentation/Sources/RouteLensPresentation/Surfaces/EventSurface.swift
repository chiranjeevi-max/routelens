import Foundation
import RouteLensCore

/// Live kernel-event-table schema.
public struct EventSurface: SurfaceDefinition, Sendable {
    public typealias Row = RouteEvent

    public static let supportedFilterScopes: Set<FilterScope> = [.all, .address, .interface]

    public init() {}

    public var surface: Surface { .events }

    public var contextActions: [TableContextAction] {
        [.copyTSV, .copyJSON, .filterInterface]
    }

    public var columns: [Column<RouteEvent>] {
        let builder = ColumnBuilder<RouteEvent> { lhs, rhs in
            order(lhs.id.sequence, rhs.id.sequence)
        }
        return [
            builder.column(
                id: "time",
                title: "Time",
                width: 112,
                key: { $0.timestamp },
                cell: { .monospacedSecondary(Format.timestamp($0.timestamp)) }
            ),
            builder.column(
                id: "kind",
                title: "Type",
                width: 92,
                key: { $0.kind.rawValue },
                cell: { .badge($0.kind.rawValue, Self.kindTone($0.kind)) }
            ),
            builder.column(
                id: "interface",
                title: "Interface",
                width: 92,
                key: { $0.interfaceText },
                cell: { .text($0.interfaceText) }
            ),
            builder.column(
                id: "destination",
                title: "Destination",
                width: 260,
                key: { $0.destination.map(IPAddressKey.init) },
                cell: { .monospaced($0.destinationText) }
            ),
            builder.column(
                id: "gateway",
                title: "Gateway",
                width: 200,
                key: { $0.gateway.map(IPAddressKey.init) },
                cell: { .monospaced($0.gateway?.description ?? "—") }
            ),
            builder.column(
                id: "flags",
                title: "Flags",
                width: 172,
                key: { $0.eventFlags.description },
                cell: { event in
                    let text = decodedBadgeText(event.eventFlags.decodedNames, rawValue: event.eventFlags.rawValue)
                    return .badge(text, .neutral)
                }
            ),
            builder.column(
                id: "length",
                title: "Bytes",
                width: 64,
                alignment: .trailing,
                key: { $0.messageLength },
                cell: { .monospacedSecondary("\($0.messageLength)") }
            )
        ]
    }

    public func rows(from snapshot: TelemetrySnapshot, events: [RouteEvent]) -> [RouteEvent] {
        events
    }

    public func filterFields(for event: RouteEvent) -> FilterFields {
        let interfaceValues = interfaceFilter(for: event).map { [$0] } ?? []

        var addressValues: [String] = []
        if let destination = event.destination {
            addressValues.append(destination.description)
        }
        if let gateway = event.gateway {
            addressValues.append(gateway.description)
        }

        return FilterFields(
            all: [event.kind.rawValue, event.eventFlags.description] + interfaceValues + addressValues,
            address: addressValues,
            interface: interfaceValues,
            process: []
        )
    }

    public func copyTSV(_ event: RouteEvent) -> String {
        [
            Format.iso8601(event.timestamp),
            event.kind.rawValue,
            event.interfaceText,
            event.destinationText,
            event.gateway?.description ?? ""
        ].joined(separator: "\t")
    }

    public func json(for event: RouteEvent) -> [String: Any] {
        [
            "schemaVersion": 1,
            "kind": "event",
            "sequence": Int(event.id.sequence),
            "type": event.kind.rawValue,
            "rawType": Int(event.rawType),
            "time": Format.iso8601(event.timestamp),
            "monotonicNanos": Int(event.monotonicNanos),
            "interface": event.interfaceText,
            "interfaceIndex": Int(event.interfaceIndex),
            "destination": event.destination?.description ?? NSNull(),
            "gateway": event.gateway?.description ?? NSNull(),
            "flagNamespace": event.eventFlags.namespace,
            "flags": event.eventFlags.decodedNames,
            "rawFlags": Int(event.eventFlags.rawValue),
            "bytes": Int(event.messageLength)
        ]
    }

    public func emptyState(for query: SurfaceQuery) -> SurfaceEmptyState {
        if !query.isActive {
            return SurfaceEmptyState(
                symbol: "waveform.path.ecg",
                title: "Event stream is quiet",
                message: "PF_ROUTE adds, deletes, and changes appear here in real time."
            )
        }
        return SurfaceEmptyState(
            symbol: "waveform.path.ecg",
            title: "No matching events",
            message: "No event matches “\(query.text)”."
        )
    }

    public func filterValue(for action: TableContextAction, row: RouteEvent) -> (scope: FilterScope, text: String)? {
        guard action == .filterInterface, let text = interfaceFilter(for: row) else { return nil }
        return (.interface, text)
    }

    private func interfaceFilter(for event: RouteEvent) -> String? {
        if let name = event.interfaceName, !name.isEmpty { return name }
        return event.interfaceIndex == 0 ? nil : "#\(event.interfaceIndex)"
    }

    public static func kindTone(_ kind: RouteEvent.Kind) -> BadgeTone {
        switch kind {
        case .add, .addressAdd: .success
        case .delete, .addressDelete: .danger
        case .change: .warning
        case .interfaceInfo: .accent
        default: .neutral
        }
    }
}
