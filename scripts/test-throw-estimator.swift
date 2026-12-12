var estimator = ThrowEstimator()
for i in 0...3 {
    let t = Double(i) * 0.04
    estimator.add(position: SIMD3<Float>(Float(t * 2), 1, 0), time: t)
}
precondition(abs(estimator.velocity(at: 0.13).x - 2) < 0.001, "Steady movement must preserve world-space speed")
precondition(simd_length(estimator.velocity(at: 1)) == 0, "Stale tracking must not produce a throw")
estimator.reset()
for i in 0...3 { estimator.add(position: SIMD3<Float>(0, 1, 0), time: Double(i) * 0.04) }
precondition(simd_length(estimator.velocity(at: 0.13)) == 0, "Stationary release must simply drop")
estimator.reset()
for i in 0...3 { let t = Double(i) * 0.04; estimator.add(position: SIMD3<Float>(Float(t * 20), 0, 0), time: t) }
precondition(abs(simd_length(estimator.velocity(at: 0.13)) - 4) < 0.001, "Tracking spikes must be speed-limited")
estimator.reset()
precondition(simd_length(estimator.velocity(at: 2)) == 0, "Empty capture must not throw")
print("Throw estimator checks passed")
