import Foundation

struct ControllerTestRecord: Codable {
    struct Sample: Codable {
        let time: Date
        let source: String
        let input: String
        let values: [Float]
    }
    struct Capture: Codable {
        let control: String
        let devices: String
        var samples: [Sample] = []
        var truncated = false
    }
    var modes: [[Capture]] = Array(repeating: [], count: 4)
    mutating func save(_ capture: Capture, mode: Int) {
        guard modes.indices.contains(mode) else { return }
        // Repeat a physical control to replace its previous attempt only in this mode.
        modes[mode].removeAll { $0.control == capture.control }
        modes[mode].append(capture)
    }
    static let controls = ["Стик ↑", "Стик →", "Стик ↓", "Стик ←", "Нажатие стика",
                           "Кнопка A / 1", "Кнопка B / 2", "Кнопка C / 3", "Кнопка D / 4",
                           "Курок 1 (верхний)", "Курок 2 (нижний)", "Другая кнопка", "Кнопка @"]
}
