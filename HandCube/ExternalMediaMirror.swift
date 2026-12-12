import UIKit
import WebKit

struct ExternalMediaFrame {
    let kind:MediaKind
    let service:MediaService
    let quad:[CGPoint]
    let mask:[CGRect]
    let cursor:CGPoint?
}

// An optional second official web client on the spectator display. It is muted;
// only the phone client owns audio. Public WebKit snapshots cannot capture video.
final class ExternalMediaMirror {
    let surface=LiveMediaSurface(frame:.zero)
    private let web=InlineWeb.make(size:CGSize(width:1280,height:720))
    private var loaded:URL?
    private var lastSync:TimeInterval=0
    private var busy=false
    init(kind:MediaKind) {
        surface.setInstances(1);surface.mount(web)
        let mute="""
        (()=>{const mute=()=>document.querySelectorAll('video,audio').forEach(v=>{v.muted=true;v.volume=0;});
        document.addEventListener('play',mute,true);new MutationObserver(mute).observe(document,{childList:true,subtree:true});mute();})();
        """
        web.configuration.userContentController.addUserScript(WKUserScript(source:mute,injectionTime:.atDocumentStart,forMainFrameOnly:false))
        if kind == .spotify { web.setAllMediaPlaybackSuspended(true,completionHandler:nil) }
    }
    func update(_ frame:ExternalMediaFrame,canvas:CGRect,cameraRect:CGRect,time:TimeInterval,clipRect:CGRect?=nil) {
        surface.frame=canvas
        surface.update(quad:frame.quad.map{CGPoint(x:cameraRect.minX+$0.x*cameraRect.width,y:cameraRect.minY+$0.y*cameraRect.height)},replicaOffset:.zero,clipRect:clipRect ?? cameraRect)
        surface.mask(frame.mask);surface.showCursor(frame.cursor)
        guard !busy,time-lastSync>0.5 else { return }
        lastSync=time
        if let url=frame.service.web.url,url != loaded {
            // Never copy authentication forms or credentials to the spectator client.
            let host=url.host?.lowercased() ?? ""
            guard host=="www.youtube.com" || host=="youtube.com" || host=="m.youtube.com" || host=="open.spotify.com" else { return }
            loaded=url;web.load(URLRequest(url:url))
        }
        guard frame.kind == .youtube else { return }
        busy=true
        frame.service.web.evaluateJavaScript("""
        (()=>{const v=document.querySelector('video');return v?{time:v.currentTime,paused:v.paused,rate:v.playbackRate}:null;})()
        """) { [weak self] value,_ in
            guard let self else { return };self.busy=false
            guard let value=value as? [String:Any],let time=value["time"] as? Double,let paused=value["paused"] as? Bool,time.isFinite else { return }
            let rate=min(4,max(0.25,value["rate"] as? Double ?? 1))
            self.web.evaluateJavaScript("""
            (()=>{const v=document.querySelector('video');if(!v)return;v.muted=true;v.volume=0;
            if(v.readyState>=2&&Math.abs(v.currentTime-\(time))>0.8)v.currentTime=\(time);
            v.playbackRate=\(rate);if(\(paused ? "true" : "false"))v.pause();else v.play().catch(()=>{});})()
            """,completionHandler:nil)
        }
    }
    func close() { web.setAllMediaPlaybackSuspended(true,completionHandler:nil);web.stopLoading();surface.removeFromSuperview() }
}
