import Foundation

enum BimanualScale {
    static func value(initialScale:Float,initialDistance:Float,distance:Float,edge:Float)->Float {
        guard initialDistance>0.045,edge>0,distance.isFinite else { return initialScale }
        return min(min(4,1.5/edge),max(max(0.25,0.03/edge),initialScale*distance/initialDistance))
    }
}
