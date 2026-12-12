import Foundation

enum YouTubeVideoURL {
    static func id(from url:URL)->String? {
        guard url.scheme=="https",let host=url.host?.lowercased(),["youtube.com","www.youtube.com","m.youtube.com","youtu.be"].contains(host) else { return nil }
        let parts=url.path.split(separator:"/").map(String.init)
        let id:String?
        if host=="youtu.be" { id=parts.first }
        else if parts.first=="watch" { id=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{$0.name=="v"})?.value }
        else if let kind=parts.first,["shorts","embed","live"].contains(kind),parts.count>=2 { id=parts[1] }
        else { id=nil }
        guard let id,id.count==11,id.utf8.allSatisfy({(65...90).contains($0)||(97...122).contains($0)||(48...57).contains($0)||$0==45||$0==95}) else { return nil }
        return id
    }
    static func returnURL(_ original:URL,time:Double)->URL {
        var parts=URLComponents(url:original,resolvingAgainstBaseURL:false)!
        var items=(parts.queryItems ?? []).filter{$0.name != "t" && $0.name != "start"}
        let seconds=time.isFinite ? Int(min(604800,max(0,time))) : 0
        items.append(URLQueryItem(name:"t",value:String(seconds)));parts.queryItems=items
        return parts.url ?? original
    }
    static func embed(id:String,time:Double,playing:Bool)->URL {
        var url=URLComponents(string:"https://www.youtube.com/embed/\(id)")!
        let seconds=time.isFinite ? Int(min(604800,max(0,time))) : 0
        url.queryItems=[URLQueryItem(name:"playsinline",value:"1"),URLQueryItem(name:"autoplay",value:playing ? "1" : "0"),URLQueryItem(name:"start",value:String(seconds)),URLQueryItem(name:"rel",value:"0")]
        return url.url!
    }
}
