import XCTest
@testable import HandCube

final class ControllerGameInputTests: XCTestCase {
    private func key(_ code: Int, _ value: Float) -> ControllerTestRecord.Sample {
        .init(time: Date(), source: "Keyboard", input: "HID key \(code)", values: [value])
    }
    func testCompanionReleaseKeyDoesNotReplacePrimaryOrKeepMoving() throws {
        let capture = ControllerTestRecord.Capture(control: "Стик ↑", devices: "Keyboard",
            samples: [key(24, 1), key(9, 1), key(24, 0), key(9, 0)])
        let binding = try XCTUnwrap(ControllerGameInput.Binding.learn(capture))
        XCTAssertEqual(binding.input, "HID key 24")
        var input = ControllerGameInput(captures: [capture])
        input.receive(key(24, 1)); XCTAssertEqual(input.y, -1)
        input.receive(key(9, 1)); XCTAssertEqual(input.y, -1)
        input.receive(key(24, 0)); XCTAssertEqual(input.y, 0)
        input.receive(key(9, 0)); XCTAssertEqual(input.y, 0)
    }
    func testIncompleteAndRelativeMouseCapturesAreNotLearned() {
        XCTAssertNil(ControllerGameInput.Binding.learn(.init(control: "Стик ↑", devices: "Keyboard", samples: [key(24, 1)])))
        XCTAssertNil(ControllerGameInput.Binding.learn(.init(control: "Стик ↑", devices: "Mouse", samples: [
            .init(time: Date(), source: "Mouse", input: "delta X/Y", values: [0, 4]),
            .init(time: Date(), source: "Mouse", input: "delta X/Y", values: [0, 0])
        ])))
    }
    func testRotatedAnalogAxisAndReset() throws {
        func sample(_ x: Float, _ y: Float) -> ControllerTestRecord.Sample {
            .init(time: Date(), source: "Gamepad", input: "Left Thumbstick X/Y", values: [x, y])
        }
        let capture = ControllerTestRecord.Capture(control: "Стик →", devices: "Gamepad", samples: [sample(0, -1), sample(0, 0)])
        var input = ControllerGameInput(captures: [capture])
        XCTAssertEqual(try XCTUnwrap(input.bindings[1]).axis, 1)
        input.receive(sample(0, -0.75)); XCTAssertEqual(input.x, 0.75)
        input.receive(sample(0, 1)); XCTAssertEqual(input.x, 0)
        input.receive(sample(0, -1)); input.releaseAll(); XCTAssertEqual(input.x, 0)
    }
    func testDuplicateSignalsRequireNewRecording() {
        let samples = [key(24, 1), key(24, 0)]
        let input = ControllerGameInput(captures: [
            .init(control: "Стик ↑", devices: "Keyboard", samples: samples),
            .init(control: "Стик →", devices: "Keyboard", samples: samples)
        ])
        XCTAssertNil(input.bindings[0]); XCTAssertNil(input.bindings[1])
        XCTAssertEqual(input.missing.count, 4)
    }
}
