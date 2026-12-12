import UIKit

enum Orbit {
    static let night = UIColor(red:0.04,green:0.04,blue:0.06,alpha:1)
    static let panel = UIColor(red:0.105,green:0.105,blue:0.14,alpha:1)
    static let tile = UIColor(red:0.135,green:0.149,blue:0.243,alpha:1)
    static let mint = UIColor(red:0.81,green:1,blue:0.38,alpha:1)
    static let lilac = UIColor(red:0.77,green:0.70,blue:1,alpha:1)
    static let peach = UIColor(red:1,green:0.73,blue:0.52,alpha:1)
    static let rose = UIColor(red:1,green:0.57,blue:0.64,alpha:1)
    static let muted = UIColor(red:0.73,green:0.76,blue:0.86,alpha:1)
    static func plate(_ rect:CGRect,_ color:UIColor,_ radius:CGFloat,edge:UIColor = UIColor.white.withAlphaComponent(0.10)) {
        let path=UIBezierPath(roundedRect:rect,cornerRadius:radius)
        color.setFill(); path.fill()
        edge.setStroke(); path.lineWidth=1.5; path.stroke()
    }
    static func label(_ text:String,_ rect:CGRect,_ size:CGFloat,_ color:UIColor,weight:UIFont.Weight = .semibold,left:Bool = false) {
        let str=text as NSString
        var font=UIFont.systemFont(ofSize:size,weight:weight)
        let natural=str.size(withAttributes:[.font:font]).width
        if natural>rect.width { font = .systemFont(ofSize:size*rect.width/natural,weight:weight) }
        let style=NSMutableParagraphStyle()
        style.alignment=left ? .left : .center
        let line=CGRect(x:rect.minX,y:rect.midY-font.lineHeight/2,width:rect.width,height:ceil(font.lineHeight)+2)
        str.draw(in:line,withAttributes:[.font:font,.foregroundColor:color,.paragraphStyle:style])
    }
    static func icon(_ name:String,_ rect:CGRect,_ color:UIColor) {
        let config=UIImage.SymbolConfiguration(pointSize:rect.height,weight:.medium)
        guard let image=UIImage(systemName:name,withConfiguration:config) else { return }
        let ratio=min(rect.width/image.size.width,rect.height/image.size.height)
        let w=image.size.width*ratio,h=image.size.height*ratio
        image.withTintColor(color,renderingMode:.alwaysOriginal).draw(in:CGRect(x:rect.midX-w/2,y:rect.midY-h/2,width:w,height:h))
    }
    static func hud(_ view:UIView) {
        view.backgroundColor=night.withAlphaComponent(0.86)
        view.layer.cornerCurve = .continuous
        view.layer.cornerRadius=14
        view.layer.borderWidth=1
        view.layer.borderColor=lilac.withAlphaComponent(0.32).cgColor
        view.clipsToBounds=true
    }
}

