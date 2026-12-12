import Foundation

/// Learn the first deliberate signal, not companion keys emitted during release.
struct ControllerGameInput {
    struct Binding: Equatable {
        let source: String
        let input: String
        let axis: Int
        let sign: Float
        static func learn(_ capture: ControllerTestRecord.Capture) -> Binding? {
            guard !capture.truncated else { return nil }
            for sample in capture.samples {
                // Relative mouse deltas have no held/neutral state.
                if sample.input == "delta X/Y" { continue }
                let values = sample.input.hasSuffix(" X/Y") ? sample.values : Array(sample.values.prefix(1))
                guard let axis = values.indices.max(by: { abs(values[$0]) < abs(values[$1]) }), abs(values[axis]) > 0.4 else { continue }
                let binding = Binding(source: sample.source, input: sample.input, axis: axis, sign: values[axis] > 0 ? 1 : -1)
                // Require the complete press/release (or deflection/neutral) sequence.
                guard let last = capture.samples.last(where: { $0.source == binding.source && $0.input == binding.input }),
                      last.values.indices.contains(axis), abs(last.values[axis]) < 0.15 else { return nil }
                return binding
            }
            return nil
        }
        func value(_ sample: ControllerTestRecord.Sample) -> Float? {
            guard sample.source == source, sample.input == input, sample.values.indices.contains(axis) else { return nil }
            let value = sample.values[axis] * sign
            return value > 0.2 ? min(1, value) : 0
        }
    }
    var bindings: [Int: Binding] = [:]
    var held: [Int: Float] = [:]
    var missing: [String] = []
    init(captures: [ControllerTestRecord.Capture]) {
        for index in [0, 1, 2, 3, 5, 6, 7, 8] {
            let control = ControllerTestRecord.controls[index]
            if let capture = captures.first(where: { $0.control == control }), let binding = Binding.learn(capture) {
                bindings[index] = binding
            } else if index < 4 { missing.append(control) }
        }
        // A shared signal cannot unambiguously control different physical actions.
        let candidates = bindings
        for (index, binding) in candidates where candidates.contains(where: { $0.key != index && $0.value == binding }) {
            bindings.removeValue(forKey: index)
            if index < 4 { missing.append(ControllerTestRecord.controls[index] + " (совпадает с другой кнопкой)") }
        }
    }
    mutating func receive(_ sample: ControllerTestRecord.Sample) {
        for (index, binding) in bindings {
            if let value = binding.value(sample) { held[index] = value }
        }
    }
    var x: Float { (held[1] ?? 0) - (held[3] ?? 0) }
    var y: Float { (held[2] ?? 0) - (held[0] ?? 0) }
    mutating func releaseAll() { held.removeAll() }
}
