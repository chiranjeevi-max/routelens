import Foundation
import RouteLensCore

/// The last usable socket inventory can predate the current telemetry tick.
public struct SocketScanStatus: Sendable {
    private enum State {
        case waiting, failed, empty, populated
    }

    private let state: State
    private let stats: SocketScanStats
    private let sample: [RestrictedProcess]

    public init(snapshot: TelemetrySnapshot) {
        let inventory = snapshot.sockets
        stats = inventory.stats
        sample = inventory.restrictedProcesses
        if !inventory.sockets.isEmpty {
            state = .populated
        } else if inventory.capturedAt == .distantPast {
            state = snapshot.issues.contains { $0.source == .sockets } ? .failed : .waiting
        } else {
            state = .empty
        }
    }

    public var isRestricted: Bool { stats.processesDenied > 0 }

    private var notice: String? {
        switch state {
        case .waiting: return "Waiting for socket scan"
        case .failed: return "Socket scan failed"
        case .empty, .populated:
            if isRestricted {
                let count = stats.processesDenied
                return count == 1 ? "1 unreadable process" : "\(Format.count(count)) unreadable processes"
            }
            if stats.hitSocketLimit { return "Socket limit reached" }
            if stats.socketReadFailures > 0 && state == .empty { return "No visible sockets" }
            return nil
        }
    }

    private var processCount: String {
        let total = stats.processesTotal
        if total == 0 { return "0 processes" }
        if total == 1 && stats.processesReadable == 1 { return "1 process" }
        return "\(Format.count(stats.processesReadable))/\(Format.count(total)) processes"
    }

    public var statusLine: String {
        notice ?? "Socket scan \(Format.duration(stats.duration)) · \(processCount)"
    }

    public var sidebarLine: String {
        notice ?? "\(processCount) · \(Format.duration(stats.duration))"
    }

    public var restrictionSummary: String? {
        guard isRestricted else { return nil }
        let names = sample.prefix(6).map(Self.processLabel).joined(separator: ", ")
        return names.isEmpty ? statusLine : "\(statusLine) · \(names)"
    }

    public var restrictionTooltip: String {
        sample.map(Self.processLabel).joined(separator: "\n")
    }

    private static func processLabel(_ process: RestrictedProcess) -> String {
        guard let name = process.name, !name.isEmpty else { return "PID \(process.pid)" }
        return "PID \(process.pid) \(name)"
    }

    func emptyState(for query: SurfaceQuery) -> SurfaceEmptyState {
        switch state {
        case .waiting:
            return SurfaceEmptyState(
                symbol: "cable.connector.slash", title: statusLine,
                message: "RouteLens hasn’t completed a process scan yet."
            )
        case .failed:
            return SurfaceEmptyState(
                symbol: "exclamationmark.triangle", title: statusLine,
                message: "Refresh to try the scan again."
            )
        case .empty:
            if stats.hitSocketLimit {
                return SurfaceEmptyState(
                    symbol: "exclamationmark.triangle", title: "Socket limit reached",
                    message: "The scan stopped before it could record any sockets."
                )
            }
            if isRestricted || stats.socketReadFailures > 0 {
                return SurfaceEmptyState(
                    symbol: "lock", title: "No visible sockets",
                    message: "The scan could not read all processes or sockets."
                )
            }
            return SurfaceEmptyState(
                symbol: "cable.connector.slash", title: "No sockets found",
                message: "The last successful scan found no open sockets."
            )
        case .populated:
            return SurfaceEmptyState(
                symbol: "cable.connector.slash", title: "No matching sockets",
                message: "No socket matches “\(query.text)”."
            )
        }
    }
}
