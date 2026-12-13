import Darwin
import Foundation
import Synchronization

/// Samples interfaces and addresses from `getifaddrs` and keeps a small
/// per-interface rate state. The monitor is safe to call from a single capture
/// queue or from multiple tasks; the tracker state is guarded by a mutex.
public final class InterfaceMonitor: @unchecked Sendable {
    private struct Accumulator {
        var name: String
        var index: UInt16?
        var kind: InterfaceKind
        var flags: InterfaceFlags
        var mtu: UInt32
        var baudRate: UInt64
        var macAddress: String?
        var lastChange: Date?
        var rawCounters: InterfaceRawCounters
        var addresses: [InterfaceAddress]
    }

    private let trackers = Mutex<[String: InterfaceRateTracker]>([:])

    public init() {}

    public func reset() {
        trackers.withLock { $0.removeAll(keepingCapacity: true) }
    }

    public func sample() throws -> [InterfaceSnapshot] {
        try sample(at: ContinuousClockValue.nanoseconds())
    }

    public func sample(at nanoseconds: UInt64) throws -> [InterfaceSnapshot] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else {
            throw RouteLensError.captureFailed(
                source: "getifaddrs",
                message: CStringText.decode(strerror(errno))
            )
        }
        guard let head else {
            throw RouteLensError.captureFailed(
                source: "getifaddrs",
                message: "No interfaces returned"
            )
        }
        defer { freeifaddrs(head) }

        var interfaces: [String: Accumulator] = [:]
        var cursor: UnsafeMutablePointer<ifaddrs>? = head

        while let interface = cursor {
            defer { cursor = interface.pointee.ifa_next }
            let name = CStringText.decode(interface.pointee.ifa_name)
            let flags = InterfaceFlags(rawValue: interface.pointee.ifa_flags)
            var accumulator = interfaces[name] ?? Accumulator(
                name: name,
                index: nil,
                kind: .other(0),
                flags: flags,
                mtu: 0,
                baudRate: 0,
                macAddress: nil,
                lastChange: nil,
                rawCounters: InterfaceRawCounters(
                    receivedBytes: 0, sentBytes: 0,
                    receivedPackets: 0, sentPackets: 0,
                    receiveErrors: 0, sendErrors: 0,
                    inputDrops: 0, collisions: 0
                ),
                addresses: []
            )
            accumulator.flags = flags

            guard let address = interface.pointee.ifa_addr else {
                interfaces[name] = accumulator
                continue
            }

            switch address.pointee.sa_family {
            case UInt8(AF_LINK):
                let link = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_dl.self).pointee
                if link.sdl_index != 0 {
                    accumulator.index = link.sdl_index
                }
                accumulator.kind = InterfaceKind.classify(name: name, type: link.sdl_type)
                accumulator.macAddress = Self.linkAddress(
                    UnsafeRawPointer(address),
                    length: Int(address.pointee.sa_len)
                )

                if let data = interface.pointee.ifa_data {
                    let statistics = UnsafeRawPointer(data).assumingMemoryBound(to: if_data.self).pointee
                    accumulator.mtu = statistics.ifi_mtu
                    accumulator.baudRate = UInt64(statistics.ifi_baudrate)
                    accumulator.rawCounters = InterfaceRawCounters(statistics)
                    let changed = statistics.ifi_lastchange
                    if changed.tv_sec > 0 {
                        accumulator.lastChange = Date(
                            timeIntervalSince1970: TimeInterval(changed.tv_sec) + TimeInterval(changed.tv_usec) / 1_000_000
                        )
                    }
                }

            case UInt8(AF_INET):
                let value = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in.self).pointee
                let ip = IPAddress(v4: value.sin_addr.s_addr)
                let mask = Self.ipv4Mask(interface.pointee.ifa_netmask)
                let prefix = mask.flatMap(CIDR.prefixLength(fromMask:))
                if !accumulator.addresses.contains(where: { $0.address == ip }) {
                    accumulator.addresses.append(InterfaceAddress(address: ip, prefixLength: prefix, netmask: mask))
                }

            case UInt8(AF_INET6):
                let value = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in6.self).pointee
                let ip = IPAddress(v6: value.sin6_addr, scopeID: value.sin6_scope_id)
                let mask = Self.ipv6Mask(interface.pointee.ifa_netmask)
                let prefix = mask.flatMap(CIDR.prefixLength(fromMask:))
                if !accumulator.addresses.contains(where: { $0.address == ip }) {
                    accumulator.addresses.append(InterfaceAddress(address: ip, prefixLength: prefix, netmask: mask))
                }

            default:
                break
            }

            interfaces[name] = accumulator
        }

        var snapshots: [InterfaceSnapshot] = []
        snapshots.reserveCapacity(interfaces.count)

        let sortedNames = interfaces.keys.sorted()

        trackers.withLock { trackers in
            for name in sortedNames {
                guard let accumulator = interfaces[name] else { continue }
                var tracker = trackers[name] ?? InterfaceRateTracker()
                let sample = tracker.sample(raw: accumulator.rawCounters, at: nanoseconds)
                trackers[name] = tracker

                let index = accumulator.index ?? UInt16(clamping: if_nametoindex(accumulator.name))
                snapshots.append(InterfaceSnapshot(
                    name: accumulator.name,
                    index: index,
                    kind: accumulator.kind,
                    flags: accumulator.flags,
                    mtu: accumulator.mtu,
                    baudRate: accumulator.baudRate,
                    macAddress: accumulator.macAddress,
                    addresses: accumulator.addresses,
                    counters: sample.counters,
                    rates: sample.rates,
                    history: sample.history,
                    lastChange: accumulator.lastChange
                ))
            }

            trackers = trackers.filter { interfaces[$0.key] != nil }
        }

        return snapshots
    }

    static func linkAddress(_ address: UnsafeRawPointer, length: Int) -> String? {
        guard length >= MemoryLayout<sockaddr_dl>.size else { return nil }
        let link = address.assumingMemoryBound(to: sockaddr_dl.self).pointee
        let nameLength = Int(link.sdl_nlen)
        let addressLength = Int(link.sdl_alen)
        guard addressLength > 0,
              addressLength <= 32,
              8 + nameLength + addressLength <= length else {
            return nil
        }

        // sockaddr_dl stores only a short inline data window. Long interface
        // names can push the link address past it, so read from the full record.
        let raw = UnsafeRawBufferPointer(start: address, count: length)
        var octets: [UInt8] = []
        octets.reserveCapacity(addressLength)
        for index in 0..<addressLength {
            octets.append(raw[8 + nameLength + index])
        }
        return HexText.colonHex(octets)
    }

    private static func ipv4Mask(_ pointer: UnsafeMutablePointer<sockaddr>?) -> IPAddress? {
        guard let pointer, pointer.pointee.sa_family == UInt8(AF_INET) else { return nil }
        let value = UnsafeRawPointer(pointer).assumingMemoryBound(to: sockaddr_in.self).pointee
        return IPAddress(v4: value.sin_addr.s_addr)
    }

    private static func ipv6Mask(_ pointer: UnsafeMutablePointer<sockaddr>?) -> IPAddress? {
        guard let pointer, pointer.pointee.sa_family == UInt8(AF_INET6) else { return nil }
        let value = UnsafeRawPointer(pointer).assumingMemoryBound(to: sockaddr_in6.self).pointee
        return IPAddress(v6: value.sin6_addr)
    }
}
