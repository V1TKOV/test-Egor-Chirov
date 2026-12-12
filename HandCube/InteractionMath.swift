import Foundation

enum InteractionMath {
    // Image coordinates: zero points up, positive degrees rotate towards screen right.
    // This is a calibrated 2D pointer; it does not claim a measured 3D hand direction.
    static func calibratedAxis(degrees: Double) -> (Double, Double) {
        let radians=min(150,max(-150,degrees))*Double.pi/180
        return (sin(radians),-cos(radians))
    }
    static func uniformScale(initial: Double, width: Double, height: Double, dx: Double, dy: Double) -> Double {
        let w=width*initial,h=height*initial
        let factor=1+(dx*w-dy*h)/max(0.001,w*w+h*h)
        return min(3,max(0.55,initial*factor))
    }
}
