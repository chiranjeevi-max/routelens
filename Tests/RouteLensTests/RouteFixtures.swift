import Foundation
import RouteLensCore
import Testing

/// Route rows shared by the hosted app tests.
enum RouteFixtures {
    static func route(_ destination: String, prefix: Int?, refCount: Int32 = 1) throws -> RouteEntry {
        let address = try #require(IPAddress(parsing: destination))
        return RouteEntry(
            family: address.family,
            destination: address,
            gateway: nil,
            netmask: nil,
            prefixLength: prefix,
            interfaceIndex: 1,
            interfaceName: "en0",
            flags: [.up, .static],
            refCount: refCount,
            expireAt: nil,
            mtu: nil,
            hopCount: nil,
            packetsSent: nil,
            isDefault: prefix == 0 && address.isUnspecified
        )
    }
}
