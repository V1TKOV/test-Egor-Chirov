let id="abcdefghijk"
for raw in ["https://www.youtube.com/watch?v=abcdefghijk","https://youtu.be/abcdefghijk?t=20","https://m.youtube.com/shorts/abcdefghijk","https://www.youtube.com/embed/abcdefghijk"] {
    precondition(YouTubeVideoURL.id(from:URL(string:raw)!)==id)
}
for raw in ["https://evil.example/watch?v=abcdefghijk","https://youtube.com.evil.example/watch?v=abcdefghijk","https://www.youtube.com/watch?v=short","http://www.youtube.com/watch?v=abcdefghijk"] {
    precondition(YouTubeVideoURL.id(from:URL(string:raw)!)==nil)
}
let target=YouTubeVideoURL.embed(id:id,time:42.9,playing:true)
let values=URLComponents(url:target,resolvingAgainstBaseURL:false)!.queryItems!
precondition(target.path=="/embed/abcdefghijk")
precondition(values.contains{ $0.name=="start" && $0.value=="42" })
precondition(values.contains{ $0.name=="playsinline" && $0.value=="1" })
let back=YouTubeVideoURL.returnURL(URL(string:"https://www.youtube.com/watch?v=abcdefghijk&list=PLtest&t=3")!,time:90)
let query=URLComponents(url:back,resolvingAgainstBaseURL:false)!.queryItems!
precondition(query.filter{$0.name=="t"}.count==1)
precondition(query.contains{$0.name=="t" && $0.value=="90"})
precondition(query.contains{$0.name=="list" && $0.value=="PLtest"})
print("YouTube official embed URL, allowed hosts and playback position checks passed")
