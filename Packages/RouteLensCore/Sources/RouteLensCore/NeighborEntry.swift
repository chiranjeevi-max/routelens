import Darwin
import Foundation

public struct NeighborEntry: Identifiable, Hashable, Sendable {
    public struct ID: Hashable, Sendable {
        public let address: IPAddress
        public let interfaceIndex: UInt16

        public init(address: IPAddress, interfaceIndex: UInt16) {
            self.address = address
            self.interfaceIndex = interfaceIndex
        }
    }

    public enum State: String, Hashable, Sendable {
        case reachable = "Reachable"
        case stale = "Stale"
        case permanent = "Permanent"
        case incomplete = "Incomplete"
        case unknown = "Unknown"
    }

    public let id: ID
    public let address: IPAddress
    public let interfaceIndex: UInt16
    public let interfaceName: String?
    public let linkLayerAddress: String?
    public let linkLayerAddressHidden: Bool
    public let flags: RouteFlags
    public let state: State
    public let expireAt: Date?
    public let isRouter: Bool

    public init(
        address: IPAddress,
        interfaceIndex: UInt16,
        interfaceName: String?,
        linkLayerAddress: String?,
        linkLayerAddressHidden: Bool = false,
        flags: RouteFlags,
        state: State,
        expireAt: Date?,
        isRouter: Bool
    ) {
        self.address = address
        self.interfaceIndex = interfaceIndex
        self.interfaceName = interfaceName
        self.linkLayerAddress = linkLayerAddress
        self.linkLayerAddressHidden = linkLayerAddressHidden
        self.flags = flags
        self.state = state
        self.expireAt = expireAt
        self.isRouter = isRouter
        self.id = ID(address: address, interfaceIndex: interfaceIndex)
    }

    public var interfaceText: String {
        if let interfaceName { return interfaceName }
        return "#\(interfaceIndex)"
    }

    public var linkLayerText: String {
        if linkLayerAddressHidden { return "Hidden by macOS" }
        return linkLayerAddress ?? "—"
    }
}
