import Darwin

/// A network prefix. IPv4 and IPv6 share the same 128-bit byte math; the
/// unused bytes of an IPv4 address stay zero.
public struct CIDR: Hashable, Sendable, CustomStringConvertible {
    public let address: IPAddress
    public let prefixLength: Int

    public init?(address: IPAddress, prefixLength: Int) {
        let maximum = address.family == .v4 ? 32 : 128
        guard (0...maximum).contains(prefixLength) else { return nil }
        self.address = address
        self.prefixLength = prefixLength
    }

    public init?(parsing text: String) {
        let parts = text.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard let address = IPAddress(parsing: String(parts[0])) else { return nil }
        if parts.count == 2 {
            guard let prefix = Int(parts[1]) else { return nil }
            self.init(address: address, prefixLength: prefix)
        } else {
            self.init(address: address, prefixLength: address.family == .v4 ? 32 : 128)
        }
    }

    public var networkAddress: IPAddress {
        var result = address
        applyMask(to: &result, inverted: false)
        return result
    }

    public var lastAddress: IPAddress {
        var result = address
        applyMask(to: &result, inverted: true)
        return result
    }

    public var broadcastAddress: IPAddress? {
        guard address.family == .v4 else { return nil }
        return lastAddress
    }

    public var subnetMask: IPAddress {
        Self.mask(family: address.family, prefixLength: prefixLength)
    }

    /// The inclusive range of unicast host addresses. IPv4 follows the
    /// conventional exclusion of network and broadcast addresses; /31 and /32
    /// keep every address usable.
    public var hostRange: (first: IPAddress, last: IPAddress)? {
        guard address.family == .v4 else { return nil }
        let network = networkAddress
        let last = lastAddress
        switch prefixLength {
        case 32:
            return (network, network)
        case 31:
            return (network, last)
        default:
            return (Self.offset(network, by: 1), Self.offset(last, by: -1))
        }
    }

    public var addressCountText: String {
        switch address.family {
        case .v4:
            let count = UInt64(1) << UInt64(32 - prefixLength)
            return String(count)
        case .v6:
            if prefixLength == 0 { return "2^128" }
            let count = UInt128(1) << UInt128(128 - prefixLength)
            return String(count)
        }
    }

    public var description: String {
        "\(address)/\(prefixLength)"
    }

    public static func prefixLength(fromMask mask: IPAddress) -> Int? {
        let limit = mask.family == .v4 ? 32 : 128
        var prefix = 0
        var sawZero = false
        for bit in 0..<limit {
            let byte = mask.bytes[bit / 8]
            let isSet = (byte & (0x80 >> UInt8(bit % 8))) != 0
            if isSet {
                if sawZero { return nil }
                prefix += 1
            } else {
                sawZero = true
            }
        }
        return prefix
    }

    public static func mask(family: IPAddress.Family, prefixLength: Int) -> IPAddress {
        let maximum = family == .v4 ? 32 : 128
        let clamped = min(max(prefixLength, 0), maximum)
        var storage = InlineArray<16, UInt8>(repeating: 0)
        for bit in 0..<clamped {
            storage[bit / 8] |= 0x80 >> UInt8(bit % 8)
        }
        return IPAddress(family: family, bytes: storage)
    }

    private func applyMask(to address: inout IPAddress, inverted: Bool) {
        let limit = address.family == .v4 ? 4 : 16
        let mask = Self.mask(family: address.family, prefixLength: prefixLength)
        for bit in 0..<(limit * 8) {
            let byteIndex = bit / 8
            let addressMask: UInt8 = 0x80 >> UInt8(bit % 8)
            let addressBit = (address.bytes[byteIndex] & addressMask) != 0
            let maskBit = (mask.bytes[byteIndex] & addressMask) != 0
            let result = inverted ? (addressBit || !maskBit) : (addressBit && maskBit)
            if result {
                address.bytes[byteIndex] |= addressMask
            } else {
                address.bytes[byteIndex] &= ~addressMask
            }
        }
    }

    private static func offset(_ address: IPAddress, by delta: Int) -> IPAddress {
        var result = address
        let limit = address.family == .v4 ? 4 : 16
        if delta >= 0 {
            var carry = UInt16(delta)
            var index = limit - 1
            while carry > 0, index >= 0 {
                let sum = UInt16(result.bytes[index]) + carry
                result.bytes[index] = UInt8(truncatingIfNeeded: sum)
                carry = sum >> 8
                index -= 1
            }
        } else {
            var borrow = UInt16(-delta)
            var index = limit - 1
            while borrow > 0, index >= 0 {
                let value = Int16(result.bytes[index]) - Int16(borrow)
                if value < 0 {
                    result.bytes[index] = UInt8(truncatingIfNeeded: value &+ 256)
                    borrow = 1
                } else {
                    result.bytes[index] = UInt8(value)
                    borrow = 0
                }
                index -= 1
            }
        }
        return result
    }
}
