import XCTest
import UIKit
import SwiftUI
@testable import Animuse

final class PhoneDiagnosticsTests: XCTestCase {
    func testMonochromeInterfaceAccent() throws {
        for hex in ["#5AC8FA", "#FF9F0A", "#000000", "#FFFFFF"] {
            let color = UIColor(Theme.monochromeAccent(hex))
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            XCTAssertTrue(color.getRed(&r, green: &g, blue: &b, alpha: &a))
            XCTAssertEqual(r, g, accuracy: 0.002)
            XCTAssertEqual(g, b, accuracy: 0.002)
            XCTAssertGreaterThanOrEqual(r, 0.719)
            XCTAssertEqual(a, 1, accuracy: 0.002)
        }
    }

    func testConfigValidation() throws {
        let sample = try PhoneLiveConfig.decode(Data(PhoneLiveConfig.sample.utf8))
        XCTAssertEqual(sample.brushWidth, 16)
        XCTAssertEqual(sample.onionOpacity, 0.35)
        XCTAssertEqual(try PhoneLiveConfig.decode(JSONEncoder().encode(sample)), sample)
        for bad in [
            #"{"schemaVersion":2}"#,
            #"{"schemaVersion":1,"apiKey":"secret"}"#,
            #"{"schemaVersion":1,"cloudBaseURL":"https://example.com"}"#,
            #"{"schemaVersion":1,"onionOpacity":2}"#,
            #"{"schemaVersion":1,"brushWidth":0}"#,
            #"{"schemaVersion":1,"accentHex":"red"}"#,
            #"{"schemaVersion":1,"suggestions":[]}"#
        ] { XCTAssertThrowsError(try PhoneLiveConfig.decode(Data(bad.utf8))) }
        XCTAssertThrowsError(try PhoneLiveConfig.decode(Data(repeating: 0, count: PhoneLiveConfig.maximumBytes + 1)))
        XCTAssertNoThrow(try PhoneLiveConfig.approvedURL("https://example.com/config.json"))
        XCTAssertThrowsError(try PhoneLiveConfig.approvedURL("http://example.com/config"))
        XCTAssertThrowsError(try PhoneLiveConfig.approvedURL("https://user:pass@example.com/config"))
        XCTAssertThrowsError(try PhoneLiveConfig.approvedURL("https://example.com/config?key=secret"))
    }

    func testCrashJournalRecoveryAndRetention() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = PhoneCrashJournal(directory: dir)
        try journal.recoverPrevious()
        try journal.markActive()
        try journal.markInactive()
        try journal.recoverPrevious()
        XCTAssertTrue(try journal.reports().isEmpty)
        try journal.markActive()
        let next = PhoneCrashJournal(directory: dir)
        try next.recoverPrevious()
        XCTAssertEqual(try next.reports().map(\.lastPathComponent), ["previous-session.txt"])
        for _ in 0..<7 { try next.recordDiagnostic(Data("{}".utf8)) }
        XCTAssertEqual(try next.reports().count, 6)
        try next.clearReports()
        XCTAssertTrue(try next.reports().isEmpty)
    }
}
