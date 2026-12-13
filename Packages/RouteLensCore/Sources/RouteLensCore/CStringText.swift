import Darwin

enum CStringText {
    static func decode(_ pointer: UnsafePointer<CChar>) -> String {
        let length = strlen(pointer)
        let raw = UnsafeRawBufferPointer(start: pointer, count: length)
        return String(decoding: raw, as: UTF8.self)
    }

    static func buffer(_ buffer: [CChar]) -> String {
        let count = buffer.firstIndex(of: 0) ?? buffer.count
        let bytes = buffer[..<count].map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
