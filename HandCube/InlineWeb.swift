import WebKit
import UIKit

final class InlineMediaWebView:WKWebView {
    var onFullscreenRequest:(()->Void)?
    var onPlaybackStarted:(()->Void)?
}

private final class InlineMediaMessage:NSObject,WKScriptMessageHandler {
    weak var web:WKWebView?
    func userContentController(_ userContentController:WKUserContentController,didReceive message:WKScriptMessage) {
        guard let kind=message.body as? String else { return }
        if kind=="request" { (web as? InlineMediaWebView)?.onFullscreenRequest?() }
        else if kind=="playing" { (web as? InlineMediaWebView)?.onPlaybackStarted?() }
        else { web?.closeAllMediaPresentations(completionHandler:nil) }
    }
}

enum InlineWeb {
    static func make(size:CGSize,userActionRequired:Bool=false)->WKWebView {
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback=true
        config.allowsPictureInPictureMediaPlayback=false
        config.allowsAirPlayForMediaPlayback=false // The app owns the separate spectator display.
        config.mediaTypesRequiringUserActionForPlayback=userActionRequired ? .all : []
        config.preferences.isElementFullscreenEnabled=false
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        let script="""
        (()=>{
          const fix=v=>{if(!v||v.tagName!=='VIDEO')return;v.playsInline=true;
            v.setAttribute('playsinline','');v.setAttribute('webkit-playsinline','');
            v.disablePictureInPicture=true;
            if(!v.__hpInline){v.__hpInline=true;v.addEventListener('webkitbeginfullscreen',()=>{
              try{v.webkitExitFullscreen();}catch(e){}
              try{window.webkit.messageHandlers.hpInline.postMessage('exit');}catch(e){}
            });}
          };
          const send=kind=>{try{window.webkit.messageHandlers.hpInline.postMessage(kind);}catch(e){}};
          const noFullscreen=function(){send('request');return Promise.resolve();};
          document.addEventListener('click',e=>{if(e.target.closest&&e.target.closest('.ytp-fullscreen-button')){e.preventDefault();e.stopImmediatePropagation();send('request');}},true);
          let lastPlaying='';
          document.addEventListener('playing',e=>{if(e.target.tagName!=='VIDEO')return;
            const key=location.href+'|'+e.target.currentSrc;
            if(key!==lastPlaying){lastPlaying=key;send('playing');}},true);
          try{Element.prototype.requestFullscreen=noFullscreen;}catch(e){}
          try{Element.prototype.webkitRequestFullscreen=noFullscreen;Element.prototype.webkitRequestFullScreen=noFullscreen;}catch(e){}
          try{HTMLVideoElement.prototype.webkitEnterFullscreen=noFullscreen;}catch(e){}
          try{HTMLVideoElement.prototype.webkitEnterFullScreen=noFullscreen;}catch(e){}
          try{const setMode=HTMLVideoElement.prototype.webkitSetPresentationMode;
            if(setMode)HTMLVideoElement.prototype.webkitSetPresentationMode=function(){return setMode.call(this,'inline');};
          }catch(e){}
          const update=()=>document.querySelectorAll('video').forEach(fix);
          let queued=false;
          new MutationObserver(()=>{if(!queued){queued=true;requestAnimationFrame(()=>{queued=false;update();});}})
            .observe(document,{childList:true,subtree:true});
          document.addEventListener('play',e=>fix(e.target),true);
          document.addEventListener('DOMContentLoaded',update);update();
        })();
        """
        config.userContentController.addUserScript(WKUserScript(source:script,injectionTime:.atDocumentStart,forMainFrameOnly:false))
        let handler=InlineMediaMessage();config.userContentController.add(handler,name:"hpInline")
        let web=InlineMediaWebView(frame:CGRect(origin:.zero,size:size),configuration:config)
        handler.web=web
        web.allowsBackForwardNavigationGestures=true
        return web
    }
}
