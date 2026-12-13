import Foundation
@testable import RouteLensPresentation
import Testing

@Test func timestampMatchesFixedLiteral() {
    let date = Date(timeIntervalSince1970: 1_800_000_000.123456)
    let utc = TimeZone(secondsFromGMT: 0)!
    #expect(Format.timestamp(date, timeZone: utc) == "08:00:00.123")
}

@Test func iso8601MatchesFixedLiteral() {
    let date = Date(timeIntervalSince1970: 1_800_000_000.123456)
    #expect(Format.iso8601(date) == "2027-01-15T08:00:00.123Z")
}

@Test func byteAndRateFormatting() {
    #expect(Format.bytes(0) == "0 B")
    #expect(Format.bytes(1_024) == "1.0 KiB")
    #expect(Format.bytes(1_048_575) == "1.0 MiB")
    #expect(Format.rate(1_536) == "1.5 kB/s")
    #expect(Format.rate(999_999) == "1.0 MB/s")
    #expect(Format.compactRate(1_500) == "1.5K")
    #expect(Format.duration(0) == "0 ms")
    #expect(Format.duration(0.5) == "500 ms")
    #expect(Format.duration(0.9999) == "1.00 s")
    #expect(Format.duration(1.25) == "1.25 s")
    #expect(Format.duration(.nan) == "—")
}

@Test func expiryUsesTheInjectedClock() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    #expect(Format.expiry(nil, now: now) == "—")
    #expect(Format.expiry(Date(timeIntervalSince1970: 1_799_999_999), now: now) == "Expired")
    #expect(Format.expiry(Date(timeIntervalSince1970: 1_800_000_030), now: now) == "30s")
    #expect(Format.expiry(Date(timeIntervalSince1970: 1_800_000_059.6), now: now) == "1m")
    #expect(Format.expiry(Date(timeIntervalSince1970: 1_800_003_599.9), now: now) == "1.0h")
    #expect(Format.expiry(Date(timeIntervalSince1970: 1_800_086_399), now: now) == "1.0d")
}

@Test func countUsesTheInjectedLocale() {
    #expect(Format.count(1_234_567, locale: Locale(identifier: "en_US")) == "1,234,567")
}
