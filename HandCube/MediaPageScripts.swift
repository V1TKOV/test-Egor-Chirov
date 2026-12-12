import Foundation

// Kept as regular DOM/CSS: no native fullscreen presentation and no stream extraction.
enum MediaPageScripts {
    static let textInputPredicate = """
    (e=>{if(e.matches('textarea,[contenteditable=true]'))return true;
    if(!e.matches('input'))return false;
    return !['button','submit','reset','checkbox','radio','range','color','file','hidden','image'].includes((e.type||'text').toLowerCase());})
    """
    static let youtubeInlineStart = """
    (()=>{
      if(!location.pathname.startsWith('/embed/')||new URLSearchParams(location.search).get('autoplay')!=='1')return;
      const attempted=new WeakSet();
      const start=e=>{const v=e.target;if(v.tagName!=='VIDEO'||attempted.has(v))return;
        attempted.add(v);v.play().catch(()=>{});};
      document.addEventListener('loadeddata',start,true);
      document.addEventListener('canplay',start,true);
    })();
    """
    static let youtubePlayer = """
    (()=>{const video=document.querySelector('video');if(!video)return false;
    const player=video.closest('.html5-video-player')||video;
    player.scrollIntoView({block:'center',inline:'nearest'});return true;})()
    """
    static let spotifyToggle = """
    (()=>{
      const visible=e=>e&&!e.disabled&&e.getBoundingClientRect().width>0&&e.getBoundingClientRect().height>0;
      const footer=document.querySelector('[data-testid="control-button-playpause"]');
      if(visible(footer)){footer.click();return 'footer';}
      const selectors=['main button[data-testid="play-button"]','button[data-testid="play-button"]',
        'main button[aria-label^="Play"]','main button[aria-label^="Слушать"]','main button[aria-label^="Воспроизвести"]'];
      for(const selector of selectors){const button=[...document.querySelectorAll(selector)].find(visible);
        if(button){button.click();return 'context';}}
      const media=document.querySelector('audio,video');
      if(media){if(media.paused)media.play().catch(()=>{});else media.pause();return 'media';}
      return 'missing';
    })()
    """
    static let spotifyPlayer = """
    (()=>{const bar=document.querySelector('[data-testid="now-playing-bar"],[data-testid="player-controls"]');
      if(bar){bar.scrollIntoView({block:'end'});return true;}
      return false;})()
    """
}
