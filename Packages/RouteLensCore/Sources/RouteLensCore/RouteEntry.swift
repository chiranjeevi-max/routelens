import Darwin
import Foundation

/// Route flags as reported in `rt_msghdr2.rtm_flags`.
public struct RouteFlags: OptionSet, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let up            = RouteFlags(rawValue: 0x0000_0001)
    public static let gateway       = RouteFlags(rawValue: 0x0000_0002)
    public static let host          = RouteFlags(rawValue: 0x0000_0004)
    public static let reject        = RouteFlags(rawValue: 0x0000_0008)
    public static let dynamic       = RouteFlags(rawValue: 0x0000_0010)
    public static let modified      = RouteFlags(rawValue: 0x0000_0020)
    public static let done          = RouteFlags(rawValue: 0x0000_0040)
    public static let deleteClone   = RouteFlags(rawValue: 0x0000_0080)
    public static let cloning       = RouteFlags(rawValue: 0x0000_0100)
    public static let externalResolve = RouteFlags(rawValue: 0x0000_0200)
    public static let linkInfo      = RouteFlags(rawValue: 0x0000_0400)
    public static let `static`      = RouteFlags(rawValue: 0x0000_0800)
    public static let blackhole     = RouteFlags(rawValue: 0x0000_1000)
    public static let noInterfaceReference = RouteFlags(rawValue: 0x0000_2000)
    public static let protocol2     = RouteFlags(rawValue: 0x0000_4000)
    public static let protocol1     = RouteFlags(rawValue: 0x0000_8000)
    public static let protocolCloning = RouteFlags(rawValue: 0x0001_0000)
    public static let wasCloned     = RouteFlags(rawValue: 0x0002_0000)
    public static let protocol3     = RouteFlags(rawValue: 0x0004_0000)
    public static let pinned        = RouteFlags(rawValue: 0x0010_0000)
    public static let local         = RouteFlags(rawValue: 0x0020_0000)
    public static let broadcast     = RouteFlags(rawValue: 0x0040_0000)
    public static let multicast     = RouteFlags(rawValue: 0x0080_0000)
    public static let interfaceScope = RouteFlags(rawValue: 0x0100_0000)
    public static let condemned     = RouteFlags(rawValue: 0x0200_0000)
    public static let interfaceReference = RouteFlags(rawValue: 0x0400_0000)
    public static let proxy         = RouteFlags(rawValue: 0x0800_0000)
    public static let router        = RouteFlags(rawValue: 0x1000_0000)
    public static let dead          = RouteFlags(rawValue: 0x2000_0000)
    public static let global        = RouteFlags(rawValue: 0x4000_0000)

    public static let decodedOrder: [(RouteFlags, String)] = [
        (.up, "UP"),
        (.gateway, "GATEWAY"),
        (.host, "HOST"),
        (.reject, "REJECT"),
        (.dynamic, "DYNAMIC"),
        (.modified, "MODIFIED"),
        (.done, "DONE"),
        (.cloning, "CLONING"),
        (.wasCloned, "WASCLONED"),
        (.linkInfo, "LLINFO"),
        (.static, "STATIC"),
        (.blackhole, "BLACKHOLE"),
        (.local, "LOCAL"),
        (.broadcast, "BROADCAST"),
        (.multicast, "MULTICAST"),
        (.interfaceScope, "IFSCOPE"),
        (.router, "ROUTER"),
        (.global, "GLOBAL"),
        (.proxy, "PROXY"),
        (.condemned, "CONDEMNED"),
        (.dead, "DEAD")
    ]

    public var decodedNames: [String] {
        Self.decodedOrder.compactMap { flag, name in
            contains(flag) ? name : nil
        }
    }

    public var description: String {
        let names = decodedNames
        return names.isEmpty ? "0x\(String(rawValue, radix: 16))" : names.joined(separator: " ")
    }
}

public struct RouteEntry: Identifiable, Hashable, Sendable {
    public struct ID: Hashable, Sendable {
        /// The diffable display identity. Flags are included so a local and a
        /// cloned route to the same destination remain distinct rows; use
        /// `hasStableIdentity` when selection should survive a flag update.
        public let family: IPAddress.Family
        public let destination: IPAddress
        public let prefixLength: Int
        public let interfaceIndex: UInt16
        public let rawFlags: Int32
        public let gateway: IPAddress?

        public init(
            family: IPAddress.Family,
            destination: IPAddress,
            prefixLength: Int,
            interfaceIndex: UInt16,
            rawFlags: Int32,
            gateway: IPAddress?
        ) {
            self.family = family
            self.destination = destination
            self.prefixLength = prefixLength
            self.interfaceIndex = interfaceIndex
            self.rawFlags = rawFlags
            self.gateway = gateway
        }
    }

    public let id: ID
    public let family: IPAddress.Family
    public let destination: IPAddress
    public let gateway: IPAddress?
    public let netmask: IPAddress?
    public let prefixLength: Int?
    public let interfaceIndex: UInt16
    public let interfaceName: String?
    public let flags: RouteFlags
    public let refCount: Int32
    public let expireAt: Date?
    public let mtu: UInt32?
    public let hopCount: UInt32?
    public let packetsSent: UInt32?
    public let isDefault: Bool

    public init(
        family: IPAddress.Family,
        destination: IPAddress,
        gateway: IPAddress?,
        netmask: IPAddress?,
        prefixLength: Int?,
        interfaceIndex: UInt16,
        interfaceName: String?,
        flags: RouteFlags,
        refCount: Int32,
        expireAt: Date?,
        mtu: UInt32?,
        hopCount: UInt32?,
        packetsSent: UInt32?,
        isDefault: Bool
    ) {
        self.family = family
        self.destination = destination
        self.gateway = gateway
        self.netmask = netmask
        self.prefixLength = prefixLength
        self.interfaceIndex = interfaceIndex
        self.interfaceName = interfaceName
        self.flags = flags
        self.refCount = refCount
        self.expireAt = expireAt
        self.mtu = mtu
        self.hopCount = hopCount
        self.packetsSent = packetsSent
        self.isDefault = isDefault
        self.id = ID(
            family: family,
            destination: destination,
            prefixLength: prefixLength ?? -1,
            interfaceIndex: interfaceIndex,
            rawFlags: Int32(bitPattern: flags.rawValue),
            gateway: gateway
        )
    }

    public var rawFlags: Int32 {
        Int32(bitPattern: flags.rawValue)
    }

    /// A route keeps this identity when only its flags change. The table uses
    /// the flag-sensitive `id` for diffable uniqueness and falls back to this
    /// identity to preserve selection across a flag update.
    public func hasStableIdentity(_ id: ID) -> Bool {
        family == id.family
            && destination == id.destination
            && (prefixLength ?? -1) == id.prefixLength
            && interfaceIndex == id.interfaceIndex
            && gateway == id.gateway
    }

    public var cidr: CIDR? {
        guard let prefixLength else { return nil }
        return CIDR(address: destination, prefixLength: prefixLength)
    }

    public var destinationText: String {
        guard let prefixLength else { return destination.description }
        return "\(destination)/\(prefixLength)"
    }

    public var gatewayText: String {
        gateway?.description ?? "—"
    }

    public var interfaceText: String {
        if let interfaceName { return interfaceName }
        return "#\(interfaceIndex)"
    }
}
