import simd

struct SpatialHandSample {
    var identity: Int = 0
    let palm: SIMD3<Float>
    let index: SIMD3<Float>
    let thumb: SIMD3<Float>
    let pinchRatio: Float
    var joints:[SIMD3<Float>?] = []
    var palmFacing:Bool = false
}

