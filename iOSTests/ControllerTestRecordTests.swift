import XCTest
@testable import HandCube

final class ControllerTestRecordTests: XCTestCase {
    func testModeIsolationReplacementAndPersistence() throws {
        var record = ControllerTestRecord()
        let sample = ControllerTestRecord.Sample(time: Date(timeIntervalSince1970: 123), source: "Keyboard", input: "HID key 82", values: [1])
        let first = ControllerTestRecord.Capture(control: "Стик →", devices: "Keyboard", samples: [sample])
        record.save(first, mode: 0)
        record.save(first, mode: 3)
        record.save(.init(control: "Стик →", devices: "Mouse"), mode: 0)
        let restored = try JSONDecoder().decode(ControllerTestRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(restored.modes.count, 4)
        XCTAssertEqual(restored.modes[0].count, 1)
        XCTAssertTrue(restored.modes[0][0].samples.isEmpty)
        XCTAssertTrue(restored.modes[1].isEmpty)
        XCTAssertEqual(restored.modes[3][0].samples[0].input, "HID key 82")
        XCTAssertEqual(restored.modes[3][0].samples[0].values, [1])
    }
}
