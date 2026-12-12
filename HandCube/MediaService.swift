import UIKit
import WebKit

enum MediaKind:String,CaseIterable {
    case youtube,spotify
    var title:String { self == .youtube ? "YouTube" : "Spotify" }
    var home:URL { URL(string:self == .youtube ? "https://www.youtube.com" : "https://open.spotify.com")! }
}

final class MediaService:NSObject,WKNavigationDelegate,WKUIDelegate {
    let kind:MediaKind
    let web:WKWebView
    var onPlaybackStarted:(()->Void)?
    private var returnVideoURL:URL?
    private var expanding=false
    private var lastPlaybackRecovery:TimeInterval=0
    var isExpanded:Bool { kind == .youtube && web.url?.path.hasPrefix("/embed/")==true }
    var onPhoneRequest:(()->Void)?
    var onIssue:((String?)->Void)?
    private(set) var issue:String?
    private var attempt=0
    var wantsResume=false
    init(kind:MediaKind) {
        self.kind=kind;web=InlineWeb.make(size:CGSize(width:1280,height:720))
        super.init();web.navigationDelegate=self;web.uiDelegate=self
        if kind == .youtube,let inline=web as? InlineMediaWebView {
            web.configuration.userContentController.addUserScript(WKUserScript(source:MediaPageScripts.youtubeInlineStart,injectionTime:.atDocumentStart,forMainFrameOnly:false))
            inline.onFullscreenRequest={ [weak self] in self?.showPlayer() }
            inline.onPlaybackStarted={ [weak self] in
                guard let self else { return };let now=CACurrentMediaTime()
                guard now-self.lastPlaybackRecovery>1 else { return };self.lastPlaybackRecovery=now
                self.onPlaybackStarted?()
            }
        }
        web.isOpaque=true;web.backgroundColor = .black
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) { onIssue?(issue) }
    func loadHomeIfNeeded() { if web.url==nil { web.load(URLRequest(url:kind.home)) } }
    func preservePlayback(during update:@escaping (@escaping ()->Void)->Void) {
        let token=attempt
        web.requestMediaPlaybackState { [weak self] state in
            guard let self,self.attempt==token else { return }
            update { [weak self] in
                guard let self,state == .playing,self.attempt==token else { return }
                self.web.evaluateJavaScript("(()=>{const v=document.querySelector('video,audio');if(v&&v.paused)v.play().catch(()=>{});})()",completionHandler:nil)
            }
        }
    }
    func pause() { attempt+=1;web.pauseAllMediaPlayback(completionHandler:nil) }
    func focus(_ active:Bool,completion:(()->Void)?=nil) { if !active { attempt+=1 };web.setAllMediaPlaybackSuspended(!active,completionHandler:completion) }
    func resumeIfWanted() {
        guard wantsResume else { return };wantsResume=false
        if kind == .youtube {
            web.evaluateJavaScript("document.querySelector('video')?.play().catch(()=>{})",completionHandler:nil)
        } else {
            web.requestMediaPlaybackState { [weak self] state in if state != .playing { self?.toggle() } }
        }
    }
    func report(_ message:String?) { issue=message;onIssue?(message) }
    func showPlayer() {
        if kind == .youtube {
            guard !expanding else { return }
            if web.url?.path.hasPrefix("/embed/")==true,let original=returnVideoURL {
                expanding=true
                web.evaluateJavaScript("document.querySelector('video')?.currentTime || 0") { [weak self] value,_ in
                    guard let self else { return };self.expanding=false;self.returnVideoURL=nil
                    self.web.load(URLRequest(url:YouTubeVideoURL.returnURL(original,time:value as? Double ?? 0)))
                }
                return
            }
            guard let url=web.url,let id=YouTubeVideoURL.id(from:url) else { report("Сначала открой ролик.");return }
            expanding=true
            web.evaluateJavaScript("(()=>{const v=document.querySelector('video');return v?{time:v.currentTime,playing:!v.paused}:null;})()") { [weak self] value,_ in
                guard let self else { return };self.expanding=false
                guard self.web.url==url else { return }
                let state=value as? [String:Any]
                self.returnVideoURL=url
                let target=YouTubeVideoURL.embed(id:id,time:state?["time"] as? Double ?? 0,playing:state?["playing"] as? Bool ?? true)
                var request=URLRequest(url:target)
                request.setValue("https://"+(Bundle.main.bundleIdentifier ?? "dev.v1tkov.handcube"),forHTTPHeaderField:"Referer")
                self.report(nil);self.web.load(request)
            }
        } else {
            web.evaluateJavaScript(MediaPageScripts.spotifyPlayer) { [weak self] value,_ in
                if value as? Bool != true { self?.toggle() }
            }
        }
    }
    func skip(_ forward:Bool) {
        let id=forward ? "control-button-skip-forward" : "control-button-skip-back"
        web.evaluateJavaScript("document.querySelector('[data-testid=\"\(id)\"]')?.click()",completionHandler:nil)
    }
    func toggle() {
        report(nil);attempt+=1;let token=attempt
        web.requestMediaPlaybackState { [weak self] state in
            guard let self else { return }
            let wasPlaying=state == .playing
            let script=self.kind == .spotify ? MediaPageScripts.spotifyToggle : """
            (()=>{const v=document.querySelector('video,audio');
            if(v){if(v.paused)return v.play().then(()=>'media').catch(e=>'error:'+e.name);v.pause();return 'media';}
            const p=document.getElementById('movie_player');
            if(p&&typeof p.playVideo==='function'){if(p.getPlayerState&&p.getPlayerState()===1)p.pauseVideo();else p.playVideo();return 'player';}
            return 'missing';})()
            """
            self.web.evaluateJavaScript(script) { [weak self] result,_ in
                guard let self else { return }
                if let result=result as? String,result.hasPrefix("error:") {
                    self.report("WebKit не запустил видео: "+String(result.dropFirst(6))+". Попробуй кнопку сайта в режиме «На телефоне».")
                } else if result as? String == "missing" {
                    self.report(self.kind == .spotify ? "Spotify ещё не показал плеер. Открой трек или начни его в режиме «На телефоне»." : "Плеер ещё загружается. Подожди и нажми ▶ ещё раз.")
                } else if self.kind == .spotify && !wasPlaying {
                    DispatchQueue.main.asyncAfter(deadline:.now()+2.5) { [weak self] in
                        guard let self,self.attempt==token else { return }
                        self.web.requestMediaPlaybackState { [weak self] state in
                            guard let self,state != .playing,self.attempt==token else { return }
                            self.web.evaluateJavaScript("[...document.querySelectorAll('[role=alert]')].map(e=>e.textContent.trim()).filter(Boolean).join(' ').slice(0,240)") { [weak self] error,_ in
                                guard let self,self.attempt==token else { return }
                                let text=(error as? String)?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
                                self.report(text.isEmpty ? "Spotify не запустил звук на этом устройстве. Попробуй начать трек кнопкой сайта в режиме «На телефоне»." : text)
                            }
                        }
                    }
                }
            }
        }
    }
    func scroll(_ down:Bool) {
        web.evaluateJavaScript("""
        (()=>{let e=document.elementFromPoint(innerWidth/2,innerHeight/2);while(e){
        if(e.scrollHeight>e.clientHeight+20){e.scrollBy(0,\(down ? "1" : "-1")*innerHeight*0.6);return;}e=e.parentElement;}
        window.scrollBy(0,\(down ? "1" : "-1")*innerHeight*0.6);})()
        """,completionHandler:nil)
    }
    func click(x:Double,y:Double) {
        report(nil);attempt+=1
        web.evaluateJavaScript("""
        (()=>{const x=\(x)/1280*innerWidth,y=\(y)/720*innerHeight;
        const e=document.elementFromPoint(x,y);if(!e)return false;
        const t=e.closest('input,textarea,[contenteditable=true],button,a,[role=button]')||e;
        const needsText=\(MediaPageScripts.textInputPredicate);
        if(needsText(t))return true;
        t.click();return false;})()
        """) { [weak self] result,_ in
            if result as? Bool==true { self?.onPhoneRequest?() }
        }
    }
    func webView(_ webView:WKWebView,decidePolicyFor navigationAction:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void) {
        let scheme=navigationAction.request.url?.scheme?.lowercased()
        // Keep service links in this window; never launch native YouTube/Spotify or another player.
        decisionHandler(scheme=="https" || scheme=="about" ? .allow : .cancel)
    }
    func webView(_ webView:WKWebView,createWebViewWith configuration:WKWebViewConfiguration,for navigationAction:WKNavigationAction,windowFeatures:WKWindowFeatures)->WKWebView? {
        if navigationAction.request.url?.scheme=="https" { webView.load(navigationAction.request) }
        return nil
    }
}

final class MediaPhoneController:UIViewController {
    private let service:MediaService
    private var finishing=false
    var onExit:((Bool)->Void)?
    init(service:MediaService) { self.service=service;super.init(nibName:nil,bundle:nil) }
    required init?(coder:NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var supportedInterfaceOrientations:UIInterfaceOrientationMask { [.portrait,.landscapeRight] }
    override func viewDidLoad() {
        super.viewDidLoad();view.backgroundColor = .systemBackground;title=service.kind.title
        navigationItem.leftBarButtonItems=[UIBarButtonItem(title:"Назад",style:.plain,target:self,action:#selector(close)),UIBarButtonItem(title:"←",style:.plain,target:self,action:#selector(back))]
        navigationItem.rightBarButtonItems=[UIBarButtonItem(title:"В MR",style:.done,target:self,action:#selector(enterMR))]
        if service.kind == .spotify {
            navigationItem.rightBarButtonItems?.append(UIBarButtonItem(title:"В Spotify",style:.plain,target:self,action:#selector(openSpotify)))
        }
        let web=service.web;web.removeFromSuperview();web.translatesAutoresizingMaskIntoConstraints=false;web.isUserInteractionEnabled=true
        view.addSubview(web)
        NSLayoutConstraint.activate([web.leadingAnchor.constraint(equalTo:view.leadingAnchor),web.trailingAnchor.constraint(equalTo:view.trailingAnchor),web.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor),web.bottomAnchor.constraint(equalTo:view.bottomAnchor)])
        service.loadHomeIfNeeded()
    }
    @objc private func openSpotify() {
        let current=service.web.url
        let path=current?.host == "open.spotify.com" ? (current?.path ?? "") : ""
        let native=URL(string:"spotify:"+path.split(separator:"/").joined(separator:":")) ?? URL(string:"spotify:")!
        UIApplication.shared.open(native,options:[:]) { [weak self] opened in
            guard !opened else { return }
            let alert=UIAlertController(title:"Spotify",message:"Приложение Spotify не открылось. Установи его, запусти музыку и вернись в HandPanel — звук сможет продолжаться в MR.",preferredStyle:.alert)
            alert.addAction(UIAlertAction(title:"OK",style:.default));self?.present(alert,animated:true)
        }
    }
    @objc private func back() { if service.web.canGoBack { service.web.goBack() } }
    private func finish(_ enter:Bool) {
        guard !finishing else { return };finishing=true
        service.web.endEditing(true);onExit?(enter)
    }
    @objc private func close() { finish(false) }
    @objc private func enterMR() { finish(true) }
}
