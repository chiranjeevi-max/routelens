import Darwin

/// A network address held in a fixed 16-byte store.
///
/// The store is always in network byte order. IPv4 occupies the first four
/// bytes and leaves the remainder zeroed. IPv6 uses all sixteen bytes.
public struct IPAddress: Hashable, Sendable, CustomStringConvertible {
    public enum Family: UInt8, Sendable, CaseIterable {
        case v4 = 4
        case v6 = 6

        public var addressFamily: Int32 {
            switch self {
            case .v4: AF_INET
            case .v6: AF_INET6
            }
        }
    }

    public private(set) var family: Family
    public internal(set) var bytes: InlineArray<16, UInt8>
    public private(set) var scopeID: UInt32

    public init(family: Family, bytes: InlineArray<16, UInt8>, scopeID: UInt32 = 0) {
        var storage = bytes
        var effectiveScope = scopeID

        if family == .v4 {
            for index in 4..<16 {
                storage[index] = 0
            }
            effectiveScope = 0
        } else if storage[0] == 0xFE, storage[1] & 0xC0 == 0x80 {
            // KAME embeds the scope index in bytes 2–3 of link-local addresses
            // when the explicit scope field is absent. Canonicalize it so
            // kernel, interface, and socket addresses compare and render alike.
            let embedded = (UInt32(storage[2]) << 8) | UInt32(storage[3])
            if embedded != 0 {
                if effectiveScope == 0 {
                    effectiveScope = embedded
                }
                storage[2] = 0
                storage[3] = 0
            }
        }

        self.family = family
        self.bytes = storage
        self.scopeID = effectiveScope
    }

    public init(v4 networkOrder: UInt32) {
        var storage = InlineArray<16, UInt8>(repeating: 0)
        withUnsafeBytes(of: networkOrder) { raw in
            for index in 0..<4 {
                storage[index] = raw[index]
            }
        }
        self.init(family: .v4, bytes: storage)
    }

    public init(v6 address: in6_addr, scopeID: UInt32 = 0) {
        var storage = InlineArray<16, UInt8>(repeating: 0)
        withUnsafeBytes(of: address) { raw in
            for index in 0..<16 {
                storage[index] = raw[index]
            }
        }
        self.init(family: .v6, bytes: storage, scopeID: scopeID)
    }

    public init(v4InIPv6 address: in4in6_addr) {
        let networkOrder = withUnsafeBytes(of: address) { raw in
            raw.loadUnaligned(fromByteOffset: 12, as: UInt32.self)
        }
        self.init(v4: networkOrder)
    }

    /// Parses a textual address. A numeric scope suffix (`%4`) or an interface
    /// name suffix (`%en0`) is accepted for IPv6 link-local addresses.
    public init?(parsing text: String) {
        var host = text
        var scope: UInt32 = 0

        if let separator = host.lastIndex(of: "%") {
            let suffix = String(host[host.index(after: separator)...])
            host = String(host[..<separator])
            if let numeric = UInt32(suffix) {
                scope = numeric
            } else {
                let index = if_nametoindex(suffix)
                guard index != 0 else { return nil }
                scope = index
            }
        }

        if host.contains(":") {
            var address = in6_addr()
            let result = host.withCString { pointer in
                inet_pton(AF_INET6, pointer, &address)
            }
            guard result == 1 else { return nil }
            self.init(v6: address, scopeID: scope)
        } else {
            var address = in_addr()
            let result = host.withCString { pointer in
                inet_pton(AF_INET, pointer, &address)
            }
            guard result == 1 else { return nil }
            self.init(v4: address.s_addr)
        }
    }

    public static func any(_ family: Family) -> IPAddress {
        IPAddress(family: family, bytes: InlineArray(repeating: 0))
    }

    public var description: String {
        switch family {
        case .v4:
            let b = bytes
            return "\(b[0]).\(b[1]).\(b[2]).\(b[3])"
        case .v6:
            var storage = bytes
            var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            withUnsafeBytes(of: &storage) { raw in
                guard let base = raw.baseAddress else { return }
                _ = inet_ntop(AF_INET6, base, &text, socklen_t(INET6_ADDRSTRLEN))
            }
            var rendered = CStringText.buffer(text)
            if scopeID != 0 {
                rendered += "%\(scopeID)"
            }
            return rendered
        }
    }

    public var isUnspecified: Bool {
        for index in 0..<16 where bytes[index] != 0 {
            return false
        }
        return true
    }

    public var isLoopback: Bool {
        switch family {
        case .v4:
            return bytes[0] == 127
        case .v6:
            for index in 0..<15 where bytes[index] != 0 {
                return false
            }
            return bytes[15] == 1
        }
    }

    public var isLinkLocal: Bool {
        switch family {
        case .v4:
            return bytes[0] == 169 && bytes[1] == 254
        case .v6:
            return bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80
        }
    }

    public var isMulticast: Bool {
        switch family {
        case .v4:
            return (bytes[0] & 0xF0) == 0xE0
        case .v6:
            return bytes[0] == 0xFF
        }
    }

    /// The scope identifier encoded in the second and third bytes of an IPv6
    /// address by the KAME stack, if one is present.
    public var embeddedIPv6Scope: UInt32? {
        guard family == .v6, isLinkLocal else { return nil }
        let value = (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
        return value == 0 ? nil : value
    }

    public var effectiveScopeID: UInt32 {
        if scopeID != 0 { return scopeID }
        return embeddedIPv6Scope ?? 0
    }

    public func withIPBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
        try Swift.withUnsafeBytes(of: bytes, body)
    }

    public static func == (lhs: IPAddress, rhs: IPAddress) -> Bool {
        guard lhs.family == rhs.family, lhs.scopeID == rhs.scopeID, lhs.effectiveScopeID == rhs.effectiveScopeID else {
            return false
        }
        for index in 0..<16 where lhs.bytes[index] != rhs.bytes[index] {
            return false
        }
        return true
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(family)
        hasher.combine(effectiveScopeID)
        for index in 0..<16 {
            hasher.combine(bytes[index])
        }
    }
}
