import Foundation
import simd

struct ThrowEstimator {
    private var samples: [(TimeInterval, SIMD3<Float>)] = []
    mutating func reset() { samples = [] }
    mutating func add(position: SIMD3<Float>, time: TimeInterval) {
        if let last = samples.last, time <= last.0 { return }
        samples.append((time, position))
        samples.removeAll { time - $0.0 > 0.14 }
    }
    func velocity(at time: TimeInterval) -> SIMD3<Float> {
        guard samples.count >= 2, let first = samples.first, let last = samples.last,
              time - last.0 < 0.18, last.0 - first.0 >= 0.03 else { return .zero }
        let value = (last.1 - first.1) / Float(last.0 - first.0)
        let speed = simd_length(value)
        guard speed.isFinite else { return .zero }
        return speed > 4 ? value * (4 / speed) : value
    }
}
