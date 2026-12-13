import Darwin
import Testing
@testable import RouteLensCore

@Suite
struct InterfaceMonitorTests {
    @Test func linkAddressReadsPastTheInlineSockaddrData() {
        let name = Array("bridge0".utf8)
        let mac: [UInt8] = [0x00, 0x11, 0x22, 0x33, 0x44, 0x55]
        var bytes = [UInt8](repeating: 0, count: 8 + name.count + mac.count)
        bytes[0] = UInt8(bytes.count)
        bytes[1] = UInt8(AF_LINK)
        bytes[5] = UInt8(name.count)
        bytes[6] = UInt8(mac.count)
        for (index, byte) in name.enumerated() {
            bytes[8 + index] = byte
        }
        for (index, byte) in mac.enumerated() {
            bytes[8 + name.count + index] = byte
        }

        let address = bytes.withUnsafeBytes { raw in
            InterfaceMonitor.linkAddress(raw.baseAddress!, length: bytes.count)
        }

        #expect(address == "00:11:22:33:44:55")
    }
}
