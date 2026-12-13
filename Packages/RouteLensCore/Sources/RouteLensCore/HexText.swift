/// Lowercase hex rendering for kernel byte strings.
enum HexText {
    static func colonHex(_ octets: [UInt8]) -> String {
        var result = ""
        result.reserveCapacity(octets.count * 3)
        for (index, octet) in octets.enumerated() {
            if index > 0 { result.append(":") }
            result.append(digits[Int(octet >> 4)])
            result.append(digits[Int(octet & 0x0F)])
        }
        return result
    }

    private static let digits: [Character] = [
        "0", "1", "2", "3", "4", "5", "6", "7",
        "8", "9", "a", "b", "c", "d", "e", "f"
    ]
}
