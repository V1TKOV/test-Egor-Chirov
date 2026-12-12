import Foundation
import simd

/// Confirmed physical mode B from the user's report (tester slot 2).
struct HelicopterInput {
    enum Command: Equatable { case land, reset }
    private(set) var pressed: Set<Int> = []
    private var suppressed: Set<Int> = []
    mutating func key(_ code: Int, down: Bool) -> Command? {
        guard [4, 26, 7, 27, 24, 11, 28, 13].contains(code) else { return nil }
        if !down { pressed.remove(code); suppressed.remove(code); return nil }
        guard !suppressed.contains(code), pressed.insert(code).inserted else { return nil }
        return code == 28 ? .land : (code == 13 ? .reset : nil)
    }
    private func value(_ code: Int) -> Float { pressed.contains(code) ? 1 : 0 }
    var forward: Float { value(4) - value(7) }
    var right: Float { value(26) - value(27) }
    var lift: Float { value(24) - value(11) }
    mutating func pause() { suppressed.formUnion(pressed); pressed.removeAll() }
}

struct HelicopterMotion {
    var position = SIMD3<Float>.zero
    var velocity = SIMD3<Float>.zero
    var home = SIMD3<Float>.zero
    var landing = false
    mutating func reset(to point: SIMD3<Float>) { home = point; position = point; pause() }
    mutating func pause() { velocity = .zero; landing = false }
    mutating func step(input: HelicopterInput, cameraForward: SIMD3<Float>, ground: Float, dt: Float) {
        let dt = min(0.05, max(0, dt))
        let flat = SIMD3<Float>(cameraForward.x, 0, cameraForward.z)
        let forward = simd_length(flat) > 0.1 ? simd_normalize(flat) : SIMD3<Float>(0, 0, -1)
        let right = simd_cross(forward, SIMD3<Float>(0, 1, 0))
        var horizontal = forward * input.forward + right * input.right
        if simd_length(horizontal) > 1 { horizontal = simd_normalize(horizontal) }
        if input.lift != 0 || simd_length(horizontal) > 0 { landing = false }
        var desired = horizontal * 0.65 + SIMD3<Float>(0, landing ? -0.25 : input.lift * 0.45, 0)
        if position.y <= ground + 0.002 && input.lift <= 0 { desired = .zero }
        velocity += (desired - velocity) * (1 - exp(-7 * dt))
        position += velocity * dt
        let offset = SIMD3<Float>(position.x - home.x, 0, position.z - home.z)
        if simd_length(offset) > 4 {
            let limited = simd_normalize(offset) * 4
            position.x = home.x + limited.x; position.z = home.z + limited.z
            velocity.x = 0; velocity.z = 0
        }
        if position.y <= ground { position.y = ground; velocity.y = 0; landing = false }
        if position.y >= home.y + 3 { position.y = home.y + 3; velocity.y = 0 }
    }
}
