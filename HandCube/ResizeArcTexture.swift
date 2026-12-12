import UIKit

enum ResizeArcTexture {
    static func make()->UIImage {
        let format=UIGraphicsImageRendererFormat();format.scale=1
        return UIGraphicsImageRenderer(size:CGSize(width:512,height:512),format:format).image { _ in
            let unit=CGFloat(ResizeArcGeometry.textureSize/ResizeArcGeometry.size)
            let center=CGPoint(x:256,y:256),r=CGFloat(ResizeArcGeometry.radius)*unit,tail=CGFloat(ResizeArcGeometry.tail)*unit
            let path=UIBezierPath();path.move(to:CGPoint(x:center.x+r,y:center.y-tail))
            path.addLine(to:CGPoint(x:center.x+r,y:center.y))
            path.addArc(withCenter:center,radius:r,startAngle:0,endAngle:.pi/2,clockwise:true)
            path.addLine(to:CGPoint(x:center.x-tail,y:center.y+r))
            path.lineWidth=CGFloat(ResizeArcGeometry.stroke)*unit;path.lineCapStyle = .round
            Orbit.mint.setStroke();path.stroke()
        }
    }
}
