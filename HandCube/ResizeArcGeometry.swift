import Foundation

enum ResizeArcGeometry {
    static let size=0.10
    static let offset=0.0
    static let textureSize=512.0
    static let radius=0.018
    static let tail=0.032
    static let stroke=0.014 // Same 14 mm thickness as the bottom grab strip.
    static func contains(dx:Float,dy:Float)->Bool {
        let x=Double(dx),y=Double(dy)
        let right=hypot(x-radius,y-min(0,max(-tail,y)))
        let bottom=hypot(x-min(0,max(-tail,x)),y-radius)
        let curve=x>=0 && y>=0 ? abs(hypot(x,y)-radius) : Double.greatestFiniteMagnitude
        return min(right,min(bottom,curve)) <= stroke/2+0.005
    }
}
