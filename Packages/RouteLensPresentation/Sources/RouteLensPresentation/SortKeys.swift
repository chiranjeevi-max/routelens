import RouteLensCore

/// Numeric ordering for addresses. Display strings sort lexicographically,
/// which puts `10.0.0.0` before `9.0.0.0`; the table must order by address value.
struct IPAddressKey: Comparable {
    let family: UInt8
    let bytes: [UInt8]
    let scope: UInt32

    init(_ address: IPAddress) {
        family = address.family.rawValue
        var storage: [UInt8] = []
        storage.reserveCapacity(16)
        for index in 0..<16 {
            storage.append(address.bytes[index])
        }
        bytes = storage
        scope = address.effectiveScopeID
    }

    static func < (lhs: IPAddressKey, rhs: IPAddressKey) -> Bool {
        if lhs.family != rhs.family { return lhs.family < rhs.family }
        if lhs.bytes != rhs.bytes { return lhs.bytes.lexicographicallyPrecedes(rhs.bytes) }
        return lhs.scope < rhs.scope
    }
}

/// An address and prefix length. The prefix is the final tie-break so
/// `10.0.0.0/8` sorts before `10.0.0.0/24`.
struct AddressPrefixKey: Comparable {
    let address: IPAddressKey
    let prefix: Int

    init(_ address: IPAddress, prefix: Int?) {
        self.address = IPAddressKey(address)
        self.prefix = prefix ?? -1
    }

    static func < (lhs: AddressPrefixKey, rhs: AddressPrefixKey) -> Bool {
        if lhs.address != rhs.address { return lhs.address < rhs.address }
        return lhs.prefix < rhs.prefix
    }
}

/// Numeric ordering for socket endpoints. IP endpoints sort by address and
/// port; Unix paths sort separately; the wildcard endpoint sorts last.
struct SocketEndpointKey: Comparable {
    private enum Kind: Int {
        case ip
        case unix
        case unspecified
    }

    private let kind: Kind
    private let address: IPAddressKey?
    private let path: String
    private let port: UInt16?

    init(_ endpoint: SocketEndpoint) {
        switch endpoint.host {
        case .ip(let address):
            kind = .ip
            self.address = IPAddressKey(address)
            path = ""
        case .unixPath(let path):
            kind = .unix
            address = nil
            self.path = path
        case .unspecified:
            kind = .unspecified
            address = nil
            path = ""
        }
        port = endpoint.port
    }

    static func < (lhs: SocketEndpointKey, rhs: SocketEndpointKey) -> Bool {
        if lhs.kind != rhs.kind { return lhs.kind.rawValue < rhs.kind.rawValue }
        switch (lhs.address, rhs.address) {
        case let (lhs?, rhs?) where lhs != rhs:
            return lhs < rhs
        default:
            break
        }
        if lhs.path != rhs.path { return lhs.path < rhs.path }
        switch (lhs.port, rhs.port) {
        case (nil, _), (_, nil): return lhs.port != nil && rhs.port == nil
        case let (lhs?, rhs?): return lhs < rhs
        }
    }
}
