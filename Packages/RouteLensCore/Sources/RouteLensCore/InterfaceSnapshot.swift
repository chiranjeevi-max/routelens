import Darwin
import Foundation

public struct InterfaceAddress: Identifiable, Hashable, Sendable {
    public var id: String { "\(address.description)/\(prefixLength ?? -1)" }
    public let address: IPAddress
    public let prefixLength: Int?
    public let netmask: IPAddress?

    public init(address: IPAddress, prefixLength: Int?, netmask: IPAddress?) {
        self.address = address
        self.prefixLength = prefixLength
        self.netmask = netmask
    }

    public var cidr: CIDR? {
        guard let prefixLength else { return nil }
        return CIDR(address: address, prefixLength: prefixLength)
    }

    public var cidrText: String {
        if let prefixLength { return "\(address)/\(prefixLength)" }
        return address.description
    }
}

public struct InterfaceFlags: OptionSet, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let up          = InterfaceFlags(rawValue: 0x0000_0001)
    public static let broadcast   = InterfaceFlags(rawValue: 0x0000_0002)
    public static let debug       = InterfaceFlags(rawValue: 0x0000_0004)
    public static let loopback    = InterfaceFlags(rawValue: 0x0000_0008)
    public static let pointToPoint = InterfaceFlags(rawValue: 0x0000_0010)
    public static let noTrailers  = InterfaceFlags(rawValue: 0x0000_0020)
    public static let running     = InterfaceFlags(rawValue: 0x0000_0040)
    public static let noARP       = InterfaceFlags(rawValue: 0x0000_0080)
    public static let promiscuous = InterfaceFlags(rawValue: 0x0000_0100)
    public static let allMulticast = InterfaceFlags(rawValue: 0x0000_0200)
    public static let outputActive = InterfaceFlags(rawValue: 0x0000_0400)
    public static let simplex     = InterfaceFlags(rawValue: 0x0000_0800)
    public static let multicast   = InterfaceFlags(rawValue: 0x0000_8000)

    public var decodedNames: [String] {
        var names: [String] = []
        if contains(.up) { names.append("UP") }
        if contains(.running) { names.append("RUNNING") }
        if contains(.loopback) { names.append("LOOPBACK") }
        if contains(.pointToPoint) { names.append("POINTOPOINT") }
        if contains(.broadcast) { names.append("BROADCAST") }
        if contains(.multicast) { names.append("MULTICAST") }
        if contains(.promiscuous) { names.append("PROMISC") }
        if contains(.noARP) { names.append("NOARP") }
        if contains(.simplex) { names.append("SIMPLEX") }
        return names
    }

    public var description: String {
        let names = decodedNames
        return names.isEmpty ? "0x\(String(rawValue, radix: 16))" : names.joined(separator: " ")
    }
}

public enum InterfaceKind: Hashable, Sendable {
    case loopback
    case ethernet
    case pointToPoint
    case tunnel
    case bridge
    case virtual
    case other(UInt8)

    public var name: String {
        switch self {
        case .loopback: "Loopback"
        case .ethernet: "Ethernet"
        case .pointToPoint: "Point-to-Point"
        case .tunnel: "Tunnel"
        case .bridge: "Bridge"
        case .virtual: "Virtual"
        case .other: "Other"
        }
    }

    public static func classify(name: String, type: UInt8) -> InterfaceKind {
        if type == 0x18 || name.hasPrefix("lo") { return .loopback }
        if name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("gif") || name.hasPrefix("stf") {
            return .tunnel
        }
        if name.hasPrefix("bridge") { return .bridge }
        if name.hasPrefix("awdl") || name.hasPrefix("llw") || name.hasPrefix("anpi") {
            return .virtual
        }
        if type == 0x06 { return .ethernet }
        if type == 0x17 { return .pointToPoint }
        return .other(type)
    }
}

public struct InterfaceCounters: Hashable, Sendable {
    public let receivedBytes: UInt64
    public let sentBytes: UInt64
    public let receivedPackets: UInt64
    public let sentPackets: UInt64
    public let receiveErrors: UInt64
    public let sendErrors: UInt64
    public let inputDrops: UInt64
    public let collisions: UInt64

    public init(
        receivedBytes: UInt64,
        sentBytes: UInt64,
        receivedPackets: UInt64,
        sentPackets: UInt64,
        receiveErrors: UInt64,
        sendErrors: UInt64,
        inputDrops: UInt64,
        collisions: UInt64
    ) {
        self.receivedBytes = receivedBytes
        self.sentBytes = sentBytes
        self.receivedPackets = receivedPackets
        self.sentPackets = sentPackets
        self.receiveErrors = receiveErrors
        self.sendErrors = sendErrors
        self.inputDrops = inputDrops
        self.collisions = collisions
    }

    public static let zero = InterfaceCounters(
        receivedBytes: 0,
        sentBytes: 0,
        receivedPackets: 0,
        sentPackets: 0,
        receiveErrors: 0,
        sendErrors: 0,
        inputDrops: 0,
        collisions: 0
    )

    public var totalErrors: UInt64 { receiveErrors + sendErrors }
    public var totalPackets: UInt64 { receivedPackets + sentPackets }
}

public struct InterfaceRates: Hashable, Sendable {
    public let receiveBytesPerSecond: UInt64
    public let transmitBytesPerSecond: UInt64
    public let receivePacketsPerSecond: UInt64
    public let transmitPacketsPerSecond: UInt64

    public init(
        receiveBytesPerSecond: UInt64,
        transmitBytesPerSecond: UInt64,
        receivePacketsPerSecond: UInt64,
        transmitPacketsPerSecond: UInt64
    ) {
        self.receiveBytesPerSecond = receiveBytesPerSecond
        self.transmitBytesPerSecond = transmitBytesPerSecond
        self.receivePacketsPerSecond = receivePacketsPerSecond
        self.transmitPacketsPerSecond = transmitPacketsPerSecond
    }

    public static let zero = InterfaceRates(
        receiveBytesPerSecond: 0,
        transmitBytesPerSecond: 0,
        receivePacketsPerSecond: 0,
        transmitPacketsPerSecond: 0
    )
}

public struct InterfaceHistory: Hashable, Sendable {
    public var receiveBytes: ThroughputRingBuffer
    public var transmitBytes: ThroughputRingBuffer
    public var receivePackets: ThroughputRingBuffer
    public var transmitPackets: ThroughputRingBuffer

    public init() {
        receiveBytes = ThroughputRingBuffer()
        transmitBytes = ThroughputRingBuffer()
        receivePackets = ThroughputRingBuffer()
        transmitPackets = ThroughputRingBuffer()
    }
}

public struct InterfaceSnapshot: Identifiable, Hashable, Sendable {
    public typealias ID = String

    public var id: String { name }
    public let name: String
    public let index: UInt16
    public let kind: InterfaceKind
    public let flags: InterfaceFlags
    public let mtu: UInt32
    public let baudRate: UInt64
    public let macAddress: String?
    public let addresses: [InterfaceAddress]
    public let counters: InterfaceCounters
    public let rates: InterfaceRates
    public let history: InterfaceHistory
    public let lastChange: Date?

    public init(
        name: String,
        index: UInt16,
        kind: InterfaceKind,
        flags: InterfaceFlags,
        mtu: UInt32,
        baudRate: UInt64,
        macAddress: String?,
        addresses: [InterfaceAddress],
        counters: InterfaceCounters,
        rates: InterfaceRates,
        history: InterfaceHistory,
        lastChange: Date?
    ) {
        self.name = name
        self.index = index
        self.kind = kind
        self.flags = flags
        self.mtu = mtu
        self.baudRate = baudRate
        self.macAddress = macAddress
        self.addresses = addresses
        self.counters = counters
        self.rates = rates
        self.history = history
        self.lastChange = lastChange
    }

    public var isUp: Bool { flags.contains(.up) }
    public var isRunning: Bool { flags.contains(.running) }
    public var isLoopback: Bool { flags.contains(.loopback) }

    public var ipv4Addresses: [InterfaceAddress] {
        addresses.filter { $0.address.family == .v4 }
    }

    public var ipv6Addresses: [InterfaceAddress] {
        addresses.filter { $0.address.family == .v6 }
    }

    public var primaryAddressText: String {
        if let address = ipv4Addresses.first { return address.cidrText }
        if let address = ipv6Addresses.first { return address.cidrText }
        return "—"
    }

    public var statusText: String {
        if isUp && isRunning { return "Up" }
        if isUp { return "Up, idle" }
        return "Down"
    }
}

public struct InterfaceRawCounters: Hashable, Sendable {
    public let receivedBytes: UInt64
    public let sentBytes: UInt64
    public let receivedPackets: UInt64
    public let sentPackets: UInt64
    public let receiveErrors: UInt64
    public let sendErrors: UInt64
    public let inputDrops: UInt64
    public let collisions: UInt64

    public init(
        receivedBytes: UInt64,
        sentBytes: UInt64,
        receivedPackets: UInt64,
        sentPackets: UInt64,
        receiveErrors: UInt64,
        sendErrors: UInt64,
        inputDrops: UInt64,
        collisions: UInt64
    ) {
        self.receivedBytes = receivedBytes
        self.sentBytes = sentBytes
        self.receivedPackets = receivedPackets
        self.sentPackets = sentPackets
        self.receiveErrors = receiveErrors
        self.sendErrors = sendErrors
        self.inputDrops = inputDrops
        self.collisions = collisions
    }

    public init(_ data: if_data) {
        self.init(
            receivedBytes: UInt64(data.ifi_ibytes),
            sentBytes: UInt64(data.ifi_obytes),
            receivedPackets: UInt64(data.ifi_ipackets),
            sentPackets: UInt64(data.ifi_opackets),
            receiveErrors: UInt64(data.ifi_ierrors),
            sendErrors: UInt64(data.ifi_oerrors),
            inputDrops: UInt64(data.ifi_iqdrops),
            collisions: UInt64(data.ifi_collisions)
        )
    }
}

/// Maintains wrap-aware 32-bit interface counters and a 60-sample history.
/// Darwin's `if_data` counters are 32-bit and can wrap between samples; a gap
/// longer than one wrap is indistinguishable from a small delta, so the tracker
/// resets its baselines after a pause and emits a zero-rate sample.
public struct InterfaceRateTracker: Hashable, Sendable {
    private var receivedBytes = MonotonicCounter(width: .w32)
    private var sentBytes = MonotonicCounter(width: .w32)
    private var receivedPackets = MonotonicCounter(width: .w32)
    private var sentPackets = MonotonicCounter(width: .w32)
    private var receiveErrors = MonotonicCounter(width: .w32)
    private var sendErrors = MonotonicCounter(width: .w32)
    private var inputDrops = MonotonicCounter(width: .w32)
    private var collisions = MonotonicCounter(width: .w32)
    private var lastSampleNanos: UInt64?
    private var history = InterfaceHistory()

    public init() {}

    public mutating func sample(raw: InterfaceRawCounters, at nanoseconds: UInt64) -> (counters: InterfaceCounters, rates: InterfaceRates, history: InterfaceHistory) {
        // A pause or sleep can hide more than one 32-bit wrap. Treat a long gap
        // as a discontinuity: keep the accumulated totals, reset the raw
        // baselines, and publish a zero-rate sample instead of a bogus delta.
        let discontinuous = lastSampleNanos.map {
            nanoseconds <= $0 || nanoseconds - $0 > 2_500_000_000
        } ?? false

        if discontinuous {
            receivedBytes.resetBaseline(to: raw.receivedBytes)
            sentBytes.resetBaseline(to: raw.sentBytes)
            receivedPackets.resetBaseline(to: raw.receivedPackets)
            sentPackets.resetBaseline(to: raw.sentPackets)
            receiveErrors.resetBaseline(to: raw.receiveErrors)
            sendErrors.resetBaseline(to: raw.sendErrors)
            inputDrops.resetBaseline(to: raw.inputDrops)
            collisions.resetBaseline(to: raw.collisions)
            lastSampleNanos = nanoseconds

            history.receiveBytes.append(0)
            history.transmitBytes.append(0)
            history.receivePackets.append(0)
            history.transmitPackets.append(0)

            return (
                counters: InterfaceCounters(
                    receivedBytes: receivedBytes.total,
                    sentBytes: sentBytes.total,
                    receivedPackets: receivedPackets.total,
                    sentPackets: sentPackets.total,
                    receiveErrors: receiveErrors.total,
                    sendErrors: sendErrors.total,
                    inputDrops: inputDrops.total,
                    collisions: collisions.total
                ),
                rates: .zero,
                history: history
            )
        }

        let receivedByteDelta = receivedBytes.accumulate(raw.receivedBytes)
        let sentByteDelta = sentBytes.accumulate(raw.sentBytes)
        let receivedPacketDelta = receivedPackets.accumulate(raw.receivedPackets)
        let sentPacketDelta = sentPackets.accumulate(raw.sentPackets)
        receiveErrors.accumulate(raw.receiveErrors)
        sendErrors.accumulate(raw.sendErrors)
        inputDrops.accumulate(raw.inputDrops)
        collisions.accumulate(raw.collisions)

        let elapsed: Double
        if let lastSampleNanos, nanoseconds > lastSampleNanos {
            elapsed = Double(nanoseconds - lastSampleNanos) / 1_000_000_000
        } else {
            elapsed = 0
        }
        lastSampleNanos = nanoseconds

        let divisor = max(elapsed, 0.001)
        let rates = InterfaceRates(
            receiveBytesPerSecond: elapsed > 0 ? UInt64(Double(receivedByteDelta) / divisor) : 0,
            transmitBytesPerSecond: elapsed > 0 ? UInt64(Double(sentByteDelta) / divisor) : 0,
            receivePacketsPerSecond: elapsed > 0 ? UInt64(Double(receivedPacketDelta) / divisor) : 0,
            transmitPacketsPerSecond: elapsed > 0 ? UInt64(Double(sentPacketDelta) / divisor) : 0
        )

        history.receiveBytes.append(rates.receiveBytesPerSecond)
        history.transmitBytes.append(rates.transmitBytesPerSecond)
        history.receivePackets.append(rates.receivePacketsPerSecond)
        history.transmitPackets.append(rates.transmitPacketsPerSecond)

        let counters = InterfaceCounters(
            receivedBytes: receivedBytes.total,
            sentBytes: sentBytes.total,
            receivedPackets: receivedPackets.total,
            sentPackets: sentPackets.total,
            receiveErrors: receiveErrors.total,
            sendErrors: sendErrors.total,
            inputDrops: inputDrops.total,
            collisions: collisions.total
        )

        return (counters, rates, history)
    }
}
