import Foundation

public struct RouteEvent: Identifiable, Hashable, Sendable {
    public struct ID: Hashable, Sendable {
        public let sequence: UInt64

        public init(sequence: UInt64) {
            self.sequence = sequence
        }
    }

    public enum Kind: String, Hashable, Sendable {
        case add = "Add"
        case delete = "Delete"
        case change = "Change"
        case interfaceInfo = "Interface"
        case addressAdd = "Address Add"
        case addressDelete = "Address Delete"
        case redirect = "Redirect"
        case miss = "Miss"
        case other = "Other"
    }

    /// Kernel flags are namespaced by message type. Route messages carry
    /// `RTF_*`, interface messages carry `IFF_*`, and address messages carry
    /// `IFA_F_*`; decoding all three as route flags would show false labels.
    public enum EventFlags: Hashable, Sendable {
        case route(RouteFlags)
        case interface(InterfaceFlags)
        case address(UInt32)

        public var namespace: String {
            switch self {
            case .route: "route"
            case .interface: "interface"
            case .address: "address"
            }
        }

        public var rawValue: UInt32 {
            switch self {
            case .route(let flags): flags.rawValue
            case .interface(let flags): flags.rawValue
            case .address(let value): value
            }
        }

        public var decodedNames: [String] {
            switch self {
            case .route(let flags): flags.decodedNames
            case .interface(let flags): flags.decodedNames
            case .address: []
            }
        }

        public var description: String {
            let names = decodedNames
            return names.isEmpty ? "0x\(String(rawValue, radix: 16))" : names.joined(separator: " ")
        }
    }

    public let id: ID
    public let kind: Kind
    public let rawType: UInt8
    public let timestamp: Date
    public let monotonicNanos: UInt64
    public let interfaceIndex: UInt16
    public let interfaceName: String?
    public let destination: IPAddress?
    public let gateway: IPAddress?
    public let eventFlags: EventFlags
    public let messageLength: UInt16
    public let rawMessage: [UInt8]

    /// Route flags when this event came from a route message; empty otherwise.
    public var flags: RouteFlags {
        if case .route(let flags) = eventFlags { return flags }
        return []
    }

    public init(
        id: ID,
        kind: Kind,
        rawType: UInt8,
        timestamp: Date,
        monotonicNanos: UInt64,
        interfaceIndex: UInt16,
        interfaceName: String?,
        destination: IPAddress?,
        gateway: IPAddress?,
        eventFlags: EventFlags,
        messageLength: UInt16,
        rawMessage: [UInt8] = []
    ) {
        self.id = id
        self.kind = kind
        self.rawType = rawType
        self.timestamp = timestamp
        self.monotonicNanos = monotonicNanos
        self.interfaceIndex = interfaceIndex
        self.interfaceName = interfaceName
        self.destination = destination
        self.gateway = gateway
        self.eventFlags = eventFlags
        self.messageLength = messageLength
        self.rawMessage = rawMessage
    }

    public init(
        id: ID,
        kind: Kind,
        rawType: UInt8,
        timestamp: Date,
        monotonicNanos: UInt64,
        interfaceIndex: UInt16,
        interfaceName: String?,
        destination: IPAddress?,
        gateway: IPAddress?,
        flags: RouteFlags,
        messageLength: UInt16,
        rawMessage: [UInt8] = []
    ) {
        self.init(
            id: id,
            kind: kind,
            rawType: rawType,
            timestamp: timestamp,
            monotonicNanos: monotonicNanos,
            interfaceIndex: interfaceIndex,
            interfaceName: interfaceName,
            destination: destination,
            gateway: gateway,
            eventFlags: .route(flags),
            messageLength: messageLength,
            rawMessage: rawMessage
        )
    }

    public var interfaceText: String {
        if let interfaceName { return interfaceName }
        return interfaceIndex == 0 ? "—" : "#\(interfaceIndex)"
    }

    public var destinationText: String {
        destination?.description ?? "—"
    }

    public var summary: String {
        switch kind {
        case .interfaceInfo:
            return "Interface \(interfaceText) state changed"
        case .addressAdd, .addressDelete:
            return "\(kind.rawValue) \(destinationText) on \(interfaceText)"
        default:
            if let destination {
                return "\(kind.rawValue) \(destination) via \(gateway?.description ?? interfaceText)"
            }
            return "\(kind.rawValue) on \(interfaceText)"
        }
    }
}
