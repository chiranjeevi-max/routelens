import Darwin
import Foundation

public enum SocketTransport: Hashable, Sendable {
    case tcp
    case udp
    case unix
    case other(Int32)

    public var name: String {
        switch self {
        case .tcp: "TCP"
        case .udp: "UDP"
        case .unix: "UNIX"
        case .other(let value): "IP \(value)"
        }
    }
}

public enum SocketAddressFamily: Hashable, Sendable {
    case ipv4
    case ipv6
    case unix
    case other(Int32)

    public var name: String {
        switch self {
        case .ipv4: "IPv4"
        case .ipv6: "IPv6"
        case .unix: "Unix"
        case .other(let value): "AF \(value)"
        }
    }
}

public enum TCPState: Hashable, Sendable {
    case closed
    case listen
    case synSent
    case synReceived
    case established
    case closeWait
    case finWait1
    case closing
    case lastAck
    case finWait2
    case timeWait
    case unknown(Int32)

    public init(rawValue: Int32) {
        switch rawValue {
        case 0: self = .closed
        case 1: self = .listen
        case 2: self = .synSent
        case 3: self = .synReceived
        case 4: self = .established
        case 5: self = .closeWait
        case 6: self = .finWait1
        case 7: self = .closing
        case 8: self = .lastAck
        case 9: self = .finWait2
        case 10: self = .timeWait
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: Int32 {
        switch self {
        case .closed: 0
        case .listen: 1
        case .synSent: 2
        case .synReceived: 3
        case .established: 4
        case .closeWait: 5
        case .finWait1: 6
        case .closing: 7
        case .lastAck: 8
        case .finWait2: 9
        case .timeWait: 10
        case .unknown(let value): value
        }
    }

    public var name: String {
        switch self {
        case .closed: "CLOSED"
        case .listen: "LISTEN"
        case .synSent: "SYN_SENT"
        case .synReceived: "SYN_RCVD"
        case .established: "ESTABLISHED"
        case .closeWait: "CLOSE_WAIT"
        case .finWait1: "FIN_WAIT_1"
        case .closing: "CLOSING"
        case .lastAck: "LAST_ACK"
        case .finWait2: "FIN_WAIT_2"
        case .timeWait: "TIME_WAIT"
        case .unknown(let value): "STATE \(value)"
        }
    }

    public var isListener: Bool { self == .listen }
}

public struct SocketEndpoint: Hashable, Sendable, CustomStringConvertible {
    public enum Host: Hashable, Sendable {
        case ip(IPAddress)
        case unixPath(String)
        case unspecified
    }

    public let host: Host
    public let port: UInt16?

    public init(host: Host, port: UInt16? = nil) {
        self.host = host
        self.port = port
    }

    public static let any = SocketEndpoint(host: .unspecified)

    public var description: String {
        switch host {
        case .ip(let address):
            let hostText = address.family == .v6 ? "[\(address)]" : address.description
            if let port { return "\(hostText):\(port)" }
            return hostText
        case .unixPath(let path):
            return path.isEmpty ? "(unbound)" : path
        case .unspecified:
            return "*"
        }
    }
}

public struct ProcessIdentity: Identifiable, Hashable, Sendable {
    public var id: pid_t { pid }
    public let pid: pid_t
    public let name: String
    public let executablePath: String?

    public init(pid: pid_t, name: String, executablePath: String?) {
        self.pid = pid
        self.name = name
        self.executablePath = executablePath
    }

    public var displayName: String {
        executablePath ?? name
    }
}

public struct SocketEntry: Identifiable, Hashable, Sendable {
    public struct ID: Hashable, Sendable {
        public let pid: pid_t
        public let fileDescriptor: Int32

        public init(pid: pid_t, fileDescriptor: Int32) {
            self.pid = pid
            self.fileDescriptor = fileDescriptor
        }
    }

    public let id: ID
    public let process: ProcessIdentity
    public let fileDescriptor: Int32
    public let addressFamily: SocketAddressFamily
    public let transport: SocketTransport
    public let state: TCPState?
    public let local: SocketEndpoint
    public let remote: SocketEndpoint?
    public let receiveBufferBytes: UInt32
    public let sendBufferBytes: UInt32

    public init(
        process: ProcessIdentity,
        fileDescriptor: Int32,
        addressFamily: SocketAddressFamily,
        transport: SocketTransport,
        state: TCPState?,
        local: SocketEndpoint,
        remote: SocketEndpoint?,
        receiveBufferBytes: UInt32,
        sendBufferBytes: UInt32
    ) {
        self.process = process
        self.fileDescriptor = fileDescriptor
        self.addressFamily = addressFamily
        self.transport = transport
        self.state = state
        self.local = local
        self.remote = remote
        self.receiveBufferBytes = receiveBufferBytes
        self.sendBufferBytes = sendBufferBytes
        self.id = ID(pid: process.pid, fileDescriptor: fileDescriptor)
    }

    public var isListener: Bool {
        state?.isListener == true
    }

    public var stateText: String {
        state?.name ?? "—"
    }

    public var remoteText: String {
        remote?.description ?? "*"
    }
}

public struct RestrictedProcess: Identifiable, Hashable, Sendable {
    public var id: pid_t { pid }
    public let pid: pid_t
    public let name: String?

    public init(pid: pid_t, name: String?) {
        self.pid = pid
        self.name = name
    }
}

public struct SocketScanStats: Hashable, Sendable {
    public let processesTotal: Int
    public let processesReadable: Int
    public let processesDenied: Int
    public let fileDescriptorsExamined: Int
    public let socketsFound: Int
    public let socketReadFailures: Int
    public let pidListFailures: Int
    public let duration: TimeInterval
    public let hitSocketLimit: Bool
    public let systemError: String?

    public init(
        processesTotal: Int,
        processesReadable: Int,
        processesDenied: Int,
        fileDescriptorsExamined: Int,
        socketsFound: Int,
        socketReadFailures: Int,
        pidListFailures: Int,
        duration: TimeInterval,
        hitSocketLimit: Bool,
        systemError: String?
    ) {
        self.processesTotal = processesTotal
        self.processesReadable = processesReadable
        self.processesDenied = processesDenied
        self.fileDescriptorsExamined = fileDescriptorsExamined
        self.socketsFound = socketsFound
        self.socketReadFailures = socketReadFailures
        self.pidListFailures = pidListFailures
        self.duration = duration
        self.hitSocketLimit = hitSocketLimit
        self.systemError = systemError
    }

    public static let empty = SocketScanStats(
        processesTotal: 0,
        processesReadable: 0,
        processesDenied: 0,
        fileDescriptorsExamined: 0,
        socketsFound: 0,
        socketReadFailures: 0,
        pidListFailures: 0,
        duration: 0,
        hitSocketLimit: false,
        systemError: nil
    )
}

public struct SocketInventory: Hashable, Sendable {
    public let sockets: [SocketEntry]
    public let restrictedProcesses: [RestrictedProcess]
    public let stats: SocketScanStats
    public let capturedAt: Date

    public init(sockets: [SocketEntry], restrictedProcesses: [RestrictedProcess], stats: SocketScanStats, capturedAt: Date) {
        self.sockets = sockets
        self.restrictedProcesses = restrictedProcesses
        self.stats = stats
        self.capturedAt = capturedAt
    }

    public static let empty = SocketInventory(
        sockets: [],
        restrictedProcesses: [],
        stats: .empty,
        capturedAt: .distantPast
    )

    public var hasRestrictedProcesses: Bool {
        stats.processesDenied > 0
    }

    public var listenerCount: Int {
        sockets.reduce(into: 0) { count, socket in
            if socket.isListener { count += 1 }
        }
    }

    public var establishedCount: Int {
        sockets.reduce(into: 0) { count, socket in
            if socket.state == .established { count += 1 }
        }
    }
}
