import Foundation
import RouteLensCore

/// Process-socket-table schema.
public struct SocketSurface: SurfaceDefinition, Sendable {
    public typealias Row = SocketEntry

    public static let supportedFilterScopes: Set<FilterScope> = [.all, .address, .process]

    public init() {}

    public var surface: Surface { .sockets }

    public var contextActions: [TableContextAction] {
        [.copyTSV, .copyJSON, .revealProcess, .filterProcess]
    }

    public var columns: [Column<SocketEntry>] {
        let builder = ColumnBuilder<SocketEntry> { lhs, rhs in
            let pid = order(lhs.process.pid, rhs.process.pid)
            return pid == .orderedSame ? order(lhs.fileDescriptor, rhs.fileDescriptor) : pid
        }
        return [
            builder.column(
                id: "process",
                title: "Process",
                width: 180,
                key: { $0.process.name.lowercased() },
                cell: { .text($0.process.name) }
            ),
            builder.column(
                id: "pid",
                title: "PID",
                width: 66,
                alignment: .trailing,
                key: { $0.process.pid },
                cell: { .monospacedSecondary("\($0.process.pid)") }
            ),
            builder.column(
                id: "transport",
                title: "Proto",
                width: 68,
                key: { $0.transport.name },
                cell: { .badge($0.transport.name, $0.transport == .tcp ? .info : .neutral) }
            ),
            builder.column(
                id: "state",
                title: "State",
                width: 112,
                key: { $0.stateText },
                cell: { .badge($0.stateText, Self.stateTone($0.state)) }
            ),
            builder.column(
                id: "local",
                title: "Local Endpoint",
                width: 270,
                key: { SocketEndpointKey($0.local) },
                cell: { .monospaced($0.local.description) }
            ),
            builder.column(
                id: "remote",
                title: "Remote Endpoint",
                width: 270,
                key: { $0.remote.map(SocketEndpointKey.init) },
                cell: { .monospaced($0.remoteText) }
            ),
            builder.column(
                id: "receiveBuffer",
                title: "RX Buf",
                width: 82,
                alignment: .trailing,
                key: { $0.receiveBufferBytes },
                cell: { .monospacedSecondary(Format.bytes(UInt64($0.receiveBufferBytes))) }
            ),
            builder.column(
                id: "sendBuffer",
                title: "TX Buf",
                width: 82,
                alignment: .trailing,
                key: { $0.sendBufferBytes },
                cell: { .monospacedSecondary(Format.bytes(UInt64($0.sendBufferBytes))) }
            )
        ]
    }

    public func rows(from snapshot: TelemetrySnapshot, events: [RouteEvent]) -> [SocketEntry] {
        snapshot.sockets.sockets
    }

    public func filterFields(for socket: SocketEntry) -> FilterFields {
        var addressValues = [socket.local.description]
        var allValues = [
            socket.process.name,
            socket.transport.name,
            socket.stateText,
            socket.local.description,
            socket.addressFamily.name
        ]
        if let executablePath = socket.process.executablePath {
            allValues.append(executablePath)
        }
        if let remote = socket.remote {
            addressValues.append(remote.description)
            allValues.append(remote.description)
        }
        var processValues = [socket.process.name, "\(socket.process.pid)"]
        if let executablePath = socket.process.executablePath {
            processValues.append(executablePath)
        }
        return FilterFields(
            all: allValues,
            address: addressValues,
            interface: [],
            process: processValues
        )
    }

    public func copyTSV(_ socket: SocketEntry) -> String {
        [
            socket.process.name,
            "\(socket.process.pid)",
            socket.transport.name,
            socket.stateText,
            socket.local.description,
            socket.remoteText
        ].joined(separator: "\t")
    }

    public func json(for socket: SocketEntry) -> [String: Any] {
        [
            "schemaVersion": 1,
            "kind": "socket",
            "process": socket.process.name,
            "pid": Int(socket.process.pid),
            "executable": socket.process.executablePath ?? NSNull(),
            "fileDescriptor": Int(socket.fileDescriptor),
            "addressFamily": socket.addressFamily.name,
            "transport": socket.transport.name,
            "state": socket.stateText,
            "local": socket.local.description,
            "remote": socket.remote?.description ?? NSNull(),
            "receiveBuffer": Int(socket.receiveBufferBytes),
            "sendBuffer": Int(socket.sendBufferBytes)
        ]
    }

    public func emptyState(for query: SurfaceQuery) -> SurfaceEmptyState {
        if !query.isActive {
            return SurfaceEmptyState(
                symbol: "cable.connector.slash",
                title: "Waiting for socket scan",
                message: "Socket attribution appears after the first successful process scan."
            )
        }
        return SurfaceEmptyState(
            symbol: "cable.connector.slash",
            title: "No matching sockets",
            message: "No socket matches “\(query.text)”."
        )
    }

    public func filterValue(for action: TableContextAction, row: SocketEntry) -> (scope: FilterScope, text: String)? {
        guard action == .filterProcess else { return nil }
        return (.process, row.process.name)
    }

    public func revealURL(for action: TableContextAction, row: SocketEntry) -> URL? {
        guard action == .revealProcess, let path = row.process.executablePath, !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: false)
    }

    public static func stateTone(_ state: TCPState?) -> BadgeTone {
        switch state {
        case .listen: .info
        case .established: .success
        case .timeWait, .closeWait, .finWait1, .finWait2, .closing, .lastAck: .warning
        case .synSent, .synReceived: .accent
        case .closed, .unknown, nil: .neutral
        }
    }
}
