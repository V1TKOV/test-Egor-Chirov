import Foundation

enum CameraImageMapping {
    struct Affine {
        let a:Double,b:Double,c:Double,d:Double,tx:Double,ty:Double
        func point(_ x:Double,_ y:Double)->(Double,Double) { (a*x+c*y+tx,b*x+d*y+ty) }
    }
    // Top-left normalized AR display coordinates -> bottom-left CI pixel coordinates.
    static func transform(sourceWidth:Double,sourceHeight:Double,width:Double,height:Double,a:Double,b:Double,c:Double,d:Double,tx:Double,ty:Double)->Affine {
        .init(a:width*a/sourceWidth,b:-height*b/sourceWidth,c:-width*c/sourceHeight,d:height*d/sourceHeight,tx:width*(c+tx),ty:height*(1-d-ty))
    }
}
