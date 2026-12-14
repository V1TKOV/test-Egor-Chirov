"""HandPanel local screen sender. Stop with Ctrl+C. Requires Python 3.10+."""
import argparse
import io
import ipaddress
import secrets
import socket
import struct
import time
import sys
import os
import threading
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from contextlib import nullcontext

import mss
import qrcode
from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from PIL import Image, ImageDraw, ImageGrab


BROWSER_PAGE = """<!doctype html><html lang="ru"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>HandPanel · Экран ПК</title>
<style>
body.sharing>p:first-of-type{display:none}
body.sharing{margin:2vh auto}
body.sharing h1{font-size:25px;display:inline-block;margin:0 16px 0 0}
body.sharing small{display:block;margin-bottom:8px}
body{color:#f5f5fb;background:#11121b;font:17px/1.5 system-ui;max-width:920px;margin:4vh auto;padding:0 24px}
small{color:#8debc9;letter-spacing:.12em}h1{font-size:36px;margin:.25em 0}
button{background:#beff76;color:#15161a;border:0;padding:14px 21px;border-radius:14px;font:bold 16px system-ui;cursor:pointer}
button:disabled{opacity:.45}#stop{background:#ffacaa}canvas{width:100%;max-height:46vh;object-fit:contain;border-radius:12px}
p{color:#c7cbd9}video{width:1px;height:1px;position:absolute;opacity:0}
#connection{display:flex;align-items:center;gap:24px;flex-wrap:wrap}
#connection canvas{flex:2 1 340px;min-width:0;border-radius:14px}
#pair{flex:1 1 255px;max-width:min(350px,52vh);margin:auto;text-align:center;background:#212332;padding:18px;border-radius:20px}
#pair img{display:block;width:100%;image-rendering:pixelated;border-radius:10px;margin:12px auto}
#pair span{color:#c7cbd9;font-size:15px}
#info{min-height:1.5em}
</style>
<small>HANDPANEL / WI-FI</small><h1>Экран ноутбука</h1>
<p>Выбери экран или окно приложения. Закрой личные уведомления. Если выбрать эту вкладку, картинка будет повторяться.</p>
<button id="start">Выбрать экран</button> <button id="stop" hidden>Остановить показ</button>
<p id="info">Только просмотр. Вкладка передаёт изображение локальному скрипту.</p>
<video muted playsinline></video>
<div id="connection"><canvas hidden></canvas>
<section id="pair" hidden><b>Подключить iPhone</b>
<img id="code" alt="QR-код для подключения HandPanel">
<span>Открой «Экран ПК» и наведи камеру на код. Не показывай его другим.</span></section></div>
<script>
const el=id=>document.getElementById(id), start=el('start'), stop=el('stop'), info=el('info');
const video=document.querySelector('video'), canvas=document.querySelector('canvas');
const ctx=canvas.getContext('2d',{alpha:false});
const key=location.hash.slice(1);
const pair=el('pair'),code=el('code');
let qrURL=null,paired=false;
function hideQR(){
  pair.hidden=true;code.removeAttribute('src');
  if(qrURL)URL.revokeObjectURL(qrURL);
  qrURL=null;
}
let stream, ended=false, active=false, reader, last=0;
function finish(message){
  if(ended)return;
  ended=true;hideQR();
  if(reader)reader.cancel().catch(()=>{});
  if(stream)stream.getTracks().forEach(t=>t.stop());
  video.srcObject=null;canvas.hidden=true;stop.hidden=true;
  info.textContent=message;
  navigator.sendBeacon('/stop/'+key,'');
}
stop.onclick=()=>finish('Показ остановлен. Для нового сеанса запусти скрипт заново.');
window.addEventListener('pagehide',()=>{if(stream)finish('Показ остановлен')});
async function publish(source,w,h){
  if(ended||active||!w||!h||performance.now()-last<38)return;
  active=true;last=performance.now();
  try {
    const s=Math.min(1,__WIDTH__/w,(__WIDTH__*0.75)/h);
    const width=Math.max(1,Math.round(w*s)),height=Math.max(1,Math.round(h*s));
    if(canvas.width!==width||canvas.height!==height){canvas.width=width;canvas.height=height}
    ctx.drawImage(source,0,0,width,height);
    canvas.hidden=false;
    const jpeg=await new Promise(resolve=>canvas.toBlob(resolve,'image/jpeg',0.68));
    if(ended)return;
    if(!jpeg)throw Error();
    const response=await fetch('/frame/'+key,{method:'POST',body:jpeg,cache:'no-store',headers:{'X-Request-QR':qrURL||paired?'0':'1'}});
    if(!response.ok)throw Error();
    if(ended)return;
    if(response.headers.get('X-Connected')==='1'){
      if(!paired){paired=true;hideQR();info.textContent='iPhone подключён · Оставь вкладку открытой.'}
    }else if(response.status===200 && !qrURL){
      const png=await response.blob();
      if(ended)return;
      qrURL=URL.createObjectURL(png);code.src=qrURL;pair.hidden=false;
      info.textContent='Проверь превью и отсканируй QR-код рядом с ним.';
    }
  } catch(e){finish('Нет связи со скриптом. Запусти его заново.')}
  finally{active=false}
}
async function pump(track){
  if(typeof MediaStreamTrackProcessor!=='undefined'){
    try{
      reader=new MediaStreamTrackProcessor({track,maxBufferSize:1}).readable.getReader();
      while(!ended){
        const {done,value}=await reader.read();
        if(done)break;
        try{void publish(value,value.displayWidth,value.displayHeight)}finally{value.close()}
      }
      return;
    }catch(e){if(ended)return}
  }
  video.srcObject=stream;
  await video.play();
  while(!ended){
    await publish(video,video.videoWidth,video.videoHeight);
    await new Promise(resolve=>setTimeout(resolve,42));
  }
}
start.onclick=async()=>{
  start.disabled=true;
  try{
    stream=await navigator.mediaDevices.getDisplayMedia({video:{frameRate:{ideal:24,max:30}},audio:false});
    const track=stream.getVideoTracks()[0];
    track.onmute=()=>finish("Показ приостановлен системой. Запусти команду заново.");
    track.onended=()=>finish('Показ завершён.');
    start.hidden=true;stop.hidden=false;document.body.classList.add('sharing');
    info.textContent='Жду первый кадр…';
    // PipeWire may send no new buffers while a screen is completely still.
    const heartbeat=setInterval(()=>{
      if(!ended&&!track.muted&&track.readyState==='live'&&!canvas.hidden&&performance.now()-last>1100)
        publish(canvas,canvas.width,canvas.height);
    },1300);
    try{await pump(track)}finally{clearInterval(heartbeat)}
    if(!ended)finish('Показ завершён.');
  }catch(e){
    if(stream)finish('Не удалось прочитать кадры. Попробуй другой браузер.');
    else{start.disabled=false;info.textContent='Показ не начался. Разреши доступ к экрану в Chrome, Chromium или Firefox. '+e.name}
  }
};
</script></html>"""


class BrowserScreen:
    """A consented browser share on loopback. Never serve frames over HTTP."""
    native = False

    def __init__(self, width=960):
        self.width = width
        self.token = secrets.token_urlsafe(32)
        self.pair_png = None
        self.connected = False
        self.ready = threading.Event()
        self.stopped = threading.Event()
        self.lock = threading.Lock()
        self.latest = None
        self.black = 0
        self.last = 0.0

    def __enter__(self):
        source = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass  # Do not log the session token.

            def do_GET(self):
                if self.headers.get("Host") != source.host or self.path != "/":
                    self.send_error(404)
                    return
                if source.native:
                    page = portal_page(source.control, source.virtual).encode()
                else:
                    page = BROWSER_PAGE.replace("__WIDTH__", str(source.width)).encode()
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(page)))
                self.send_header("Cache-Control", "no-store")
                self.send_header("Referrer-Policy", "no-referrer")
                self.send_header("Content-Security-Policy",
                                 "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; "
                                 "connect-src 'self'; img-src blob:; frame-ancestors 'none'; base-uri 'none'")
                self.end_headers()
                self.wfile.write(page)

            def do_POST(self):
                if (self.headers.get("Host") != source.host or
                        self.headers.get("Origin") != "http://" + source.host or
                        source.stopped.is_set()):
                    self.send_error(403)
                    return
                if secrets.compare_digest(self.path, "/stop/" + source.token):
                    source.stop()
                elif source.native and secrets.compare_digest(self.path, "/state/" + source.token):
                    pass
                elif not source.native and secrets.compare_digest(self.path, "/frame/" + source.token):
                    try:
                        size = int(self.headers.get("Content-Length", "0"))
                        if not 0 < size <= 2_900_000:
                            raise ValueError
                        self.connection.settimeout(3)
                        jpeg = self.rfile.read(size)
                        if len(jpeg) != size:
                            raise ValueError
                        source.submit(jpeg)
                    except (ValueError, OSError, Image.DecompressionBombError):
                        self.send_error(400)
                        return
                else:
                    self.send_error(403)
                    return
                with source.lock:
                    png = source.pair_png if self.headers.get("X-Request-QR") == "1" else None
                    connected = source.connected
                self.send_response(200 if png else 204)
                self.send_header("Cache-Control", "no-store")
                self.send_header("X-Connected", "1" if connected else "0")
                if png:
                    self.send_header("Content-Type", "image/png")
                    self.send_header("Content-Length", str(len(png)))
                self.end_headers()
                if png:
                    self.wfile.write(png)

        self.http = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.host = "127.0.0.1:" + str(self.http.server_port)
        threading.Thread(target=self.http.serve_forever, daemon=True).start()
        return self

    def show_code(self, qr):
        output = io.BytesIO()
        qr.make_image().save(output, format="PNG")
        with self.lock:
            if not self.stopped.is_set() and not self.connected:
                self.pair_png = output.getvalue()

    def paired(self):
        with self.lock:
            self.pair_png = None
            self.connected = True

    def launch(self):
        url = "http://" + self.host + "/#" + self.token
        print("Если вкладка не открылась, открой на этом ноутбуке:", url, flush=True)
        webbrowser.open(url, new=2)
        self.ready.wait()
        if self.stopped.is_set():
            raise SystemExit("Показ завершён.")

    def submit(self, jpeg):
        with Image.open(io.BytesIO(jpeg), formats=["JPEG"]) as image:
            if image.width > 1440 or image.height > 1080:
                raise ValueError
            image.draft("RGB", (160, 90))
            dark = max(hi for _, hi in image.convert("RGB").getextrema()) <= 5
        with self.lock:
            if self.stopped.is_set():
                return
            self.black = self.black + 1 if dark else 0
            if self.black == 4:
                print("В браузере чёрный кадр. Проверь превью и выбранный экран.", flush=True)
            self.latest = jpeg
            self.last = time.monotonic()
            self.ready.set()

    def read_jpeg(self):
        with self.lock:
            if self.stopped.is_set() or self.latest is None or time.monotonic()-self.last > 6:
                raise EOFError
            return self.latest

    def stop(self):
        with self.lock:
            self.stopped.set()
            self.pair_png = None
            self.latest = None
            self.ready.set()

    def __exit__(self, *args):
        self.stop()
        self.http.shutdown()
        self.http.server_close()



def read_exact(client, size):
    buf = bytearray()
    while len(buf) < size:
        data = client.recv(size - len(buf))
        if not data:
            raise EOFError
        buf.extend(data)
    return bytes(buf)


def portal_page(control, virtual):
    title = "Дополнительный экран" if virtual else "Экран ноутбука"
    mode = "Клики разрешены в Zorin. Включи «Клики щипком» на iPhone." if control else "Только просмотр."
    return BROWSER_PAGE.split("<small>")[0] + f"""<body class="sharing"><small>HANDPANEL / PIPEWIRE</small>
<h1>{title}</h1><div>{mode}</div>
<button id="stop">Остановить показ</button>
<p id="info">Подготовка подключения…</p>
<div id="connection"><section id="pair" hidden><b>Подключить iPhone</b>
<img id="code" alt="QR для HandPanel">
<span>Сканируй код в «Экран ПК». Не показывай его другим.</span></section></div>""" + """
<script>
const key=location.hash.slice(1);
const pair=document.querySelector('#pair'),info=document.querySelector('#info'),code=document.querySelector('#code');
let ended=false,url=null;
function hide(){pair.hidden=true;code.removeAttribute('src');if(url)URL.revokeObjectURL(url);url=null}
function stop(){
  if(ended)return;
  ended=true;hide();document.querySelector('#stop').hidden=true;
  navigator.sendBeacon('/stop/'+key,'');info.textContent='Показ остановлен.';
}
document.querySelector('#stop').onclick=stop;
window.addEventListener('pagehide',stop);
async function poll(){
  if(ended)return;
  try{
    const response=await fetch('/state/'+key,{method:'POST',headers:{'X-Request-QR':url?'0':'1'},cache:'no-store'});
    if(!response.ok)throw Error();
    if(ended)return;
    if(response.headers.get('X-Connected')==='1'){
      hide();info.textContent='iPhone подключён. Оставь вкладку открытой.';
    }else if(response.status===200&&!url){
      const png=await response.blob();if(ended)return;
      url=URL.createObjectURL(png);code.src=url;pair.hidden=false;
      info.textContent='Экран выбран. Жду подключения iPhone.';
    }
    setTimeout(poll,500);
  }catch(e){stop()}
}
poll();
</script></html>"""



class PortalScreen(BrowserScreen):
    """One user-selected PipeWire stream; pointer events use the same portal session."""
    native = True
    BUS = "org.freedesktop.portal.Desktop"
    PATH = "/org/freedesktop/portal/desktop"
    CAST = "org.freedesktop.portal.ScreenCast"
    REMOTE = "org.freedesktop.portal.RemoteDesktop"

    def __init__(self, virtual, control, width):
        super().__init__(width)
        self.virtual = virtual
        self.control = control
        self.session = self.pipe = self.fd = self.worker = None
        self.logical = None
        self.failure = None

    def dbus(self, interface, method, args, path=None):
        return self.bus.call_sync(self.BUS, path or self.PATH, interface, method, args,
                                  None, self.Gio.DBusCallFlags.NONE, 5000, None).unpack()

    def request(self, interface, method, signature, inputs=(), **options):
        V, Gio = self.GLib.Variant, self.Gio
        token = "hp" + secrets.token_hex(12)
        sender = self.bus.get_unique_name()[1:].replace(".", "_")
        expected = self.PATH + "/request/" + sender + "/" + token
        options["handle_token"] = V("s", token)
        response = []

        def received(bus, sender, path, iface, name, params, *unused):
            response.append(params.unpack())

        sub = self.bus.signal_subscribe(self.BUS, "org.freedesktop.portal.Request",
                                        "Response", expected, None, Gio.DBusSignalFlags.NONE, received)
        try:
            path, = self.dbus(interface, method, V(signature, inputs + (options,)))
            if path != expected:
                raise RuntimeError("Портал не поддерживает этот способ подключения.")
            until = time.monotonic() + 120
            while not response:
                if time.monotonic() > until:
                    raise RuntimeError("Истекло время выбора экрана.")
                self.GLib.MainContext.default().iteration(False)
                time.sleep(0.01)
            code, result = response[0]
            if code:
                raise RuntimeError("Показ отменён или недоступен. Для обычного просмотра используй --browser.")
            return result
        finally:
            self.bus.signal_unsubscribe(sub)

    def open_portal(self):
        # Zorin installs PyGObject for the distribution Python. A venv made
        # with that interpreter can use the distro bindings without pip builds.
        if "/usr/lib/python3/dist-packages" not in sys.path:
            sys.path.append("/usr/lib/python3/dist-packages")
        try:
            import gi
            gi.require_version("Gst", "1.0")
            from gi.repository import Gio, GLib, Gst
        except (ImportError, ValueError) as exc:
            raise RuntimeError("Нужны python3-gi и gir1.2-gstreamer-1.0 для системного Python.") from exc
        self.Gio, self.GLib, self.Gst = Gio, GLib, Gst
        Gst.init(None)
        if not Gst.ElementFactory.find("pipewiresrc"):
            raise RuntimeError("Установи gstreamer1.0-pipewire.")
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        V = GLib.Variant

        def property_value(name):
            return self.dbus("org.freedesktop.DBus.Properties", "Get", V("(ss)", (self.CAST, name)))[0]

        source_type = 4 if self.virtual else 1
        if not property_value("AvailableSourceTypes") & source_type:
            raise RuntimeError("Этот портал не поддерживает выбранный тип экрана. Повтори без --virtual.")
        interface = self.REMOTE if self.control else self.CAST
        self.session = self.request(interface, "CreateSession", "(a{sv})",
                                    session_handle_token=V("s", "handpanel"+secrets.token_hex(8)))["session_handle"]
        self.closed_sub = self.bus.signal_subscribe(
            self.BUS, "org.freedesktop.portal.Session", "Closed", self.session, None,
            Gio.DBusSignalFlags.NONE, lambda *args: self.stop())
        if self.control:
            self.request(interface, "SelectDevices", "(oa{sv})", (self.session,), types=V("u", 2))
        opts = {"types": V("u", source_type), "multiple": V("b", False)}
        if property_value("AvailableCursorModes") & 2:
            opts["cursor_mode"] = V("u", 2)
        self.request(self.CAST, "SelectSources", "(oa{sv})", (self.session,), **opts)
        print("Разреши показ экрана в окне Zorin OS.", flush=True)
        result = self.request(interface, "Start", "(osa{sv})", (self.session, ""))
        streams = result.get("streams", [])
        if len(streams) != 1:
            raise RuntimeError("Нужно выбрать один экран.")
        self.node, props = streams[0]
        if self.virtual and props.get("source_type", 4) != 4:
            raise RuntimeError("Портал не создал отдельный монитор.")
        self.logical = props.get("size")
        self.control = bool(self.control and result.get("devices", 0) & 2)
        if not self.control:
            print("Режим просмотра без управления указателем.")
        reply, fds = self.bus.call_with_unix_fd_list_sync(
            self.BUS, self.PATH, self.CAST, "OpenPipeWireRemote", V("(oa{sv})", (self.session, {})),
            None, Gio.DBusCallFlags.NONE, 5000, None, None)
        self.fd = fds.get(reply.unpack()[0])
        self.start_capture(f"pipewiresrc fd={self.fd} path={int(self.node)} do-timestamp=true")

    def start_capture(self, source):
        Gst = self.Gst
        w,h = self.logical or (1280, 720)
        scale = min(self.width / w, self.width * 0.75 / h, 1.0)
        dims = f"width={max(2,int(w*scale/2)*2)},height={max(2,int(h*scale/2)*2)}"
        self.pipe = Gst.parse_launch(
            source + " name=input ! queue max-size-buffers=1 leaky=downstream ! videorate drop-only=true max-rate=24 "
            "! videoscale add-borders=false ! videoconvert ! video/x-raw,format=I420,pixel-aspect-ratio=1/1," + dims +
            " ! jpegenc quality=68 ! appsink name=output max-buffers=1 drop=true sync=false")
        self.sink = self.pipe.get_by_name("output")
        if self.pipe.set_state(Gst.State.PLAYING) == Gst.StateChangeReturn.FAILURE:
            raise RuntimeError("Не удалось включить захват через PipeWire.")
        self.worker = threading.Thread(target=self.pump, daemon=True)
        self.worker.start()

    def pump(self):
        try:
            bus = self.pipe.get_bus()
            while not self.stopped.is_set():
                if self.GLib.MainContext.default().pending():
                    self.GLib.MainContext.default().iteration(False)
                msg = bus.pop_filtered(self.Gst.MessageType.ERROR | self.Gst.MessageType.EOS)
                if msg:
                    if msg.type == self.Gst.MessageType.ERROR:
                        raise RuntimeError(msg.parse_error()[0].message)
                    break
                sample = self.sink.emit("try-pull-sample", 100_000_000)
                if sample:
                    if not self.logical:
                        caps = self.pipe.get_by_name("input").get_static_pad("src").get_current_caps()
                        structure = caps.get_structure(0)
                        self.logical = (structure.get_value("width"), structure.get_value("height"))
                    buffer = sample.get_buffer()
                    self.submit(buffer.extract_dup(0, buffer.get_size()))
        except Exception as exc:
            self.failure = str(exc)
            print("Ошибка PipeWire:", exc, flush=True)
        finally:
            self.stop()

    def launch(self):
        self.open_portal()
        if not self.ready.wait(15) or self.stopped.is_set():
            raise RuntimeError(self.failure or "Нет кадра PipeWire. Попробуй --browser без --control.")
        super().launch()

    def read_jpeg(self):
        # PipeWire can stop emitting buffers for a static desktop. The session
        # Closed signal, EOS and error bus remain active during that interval.
        with self.lock:
            if self.stopped.is_set() or not self.latest:
                raise EOFError
            return self.latest

    def size(self):
        return self.logical

    def click(self, x, y):
        if not self.control or self.stopped.is_set():
            return
        V = self.GLib.Variant
        try:
            self.dbus(self.REMOTE, "NotifyPointerMotionAbsolute",
                      V("(oa{sv}udd)", (self.session, {}, self.node, float(x), float(y))))
            for pressed in (1, 0):
                self.dbus(self.REMOTE, "NotifyPointerButton",
                          V("(oa{sv}iu)", (self.session, {}, 272, pressed)))
        except self.GLib.Error as exc:
            print("Портал отключил клики:", exc)
            self.control = False

    def __exit__(self, *args):
        self.stop()
        if self.worker:
            self.worker.join(2)
        if self.pipe:
            self.pipe.set_state(self.Gst.State.NULL)
        if self.fd is not None:
            try:
                os.close(self.fd)
            except OSError:
                pass
        if self.session:
            self.bus.signal_unsubscribe(self.closed_sub)
            try:
                self.dbus("org.freedesktop.portal.Session", "Close", None, path=self.session)
            except self.GLib.Error:
                pass
        super().__exit__(*args)



def choose_monitor(capture, number):
    monitors = capture.monitors[1:]
    if not monitors:
        raise ValueError("Нет подключённых мониторов")
    primary = next((i for i, m in enumerate(monitors, 1) if m.get("is_primary")), None)
    if primary is None:
        primary = next((i for i, m in enumerate(monitors, 1)
                        if m["left"] == 0 and m["top"] == 0), 1)
    selected = primary if number is None else number
    for i, m in enumerate(monitors, 1):
        print(f"Монитор {i}: {m['width']}×{m['height']}",
              "основной" if i == primary else "", "← выбран" if i == selected else "")
    if not 1 <= selected <= len(monitors):
        raise ValueError("Укажи номер из списка мониторов")
    return monitors[selected - 1], selected == primary


def pattern(frame):
    image = Image.new("RGB", (960, 540))
    draw = ImageDraw.Draw(image)
    for i, color in enumerate(("#20D8B2", "#7551D6", "#FB7751", "#3990ED")):
        draw.rectangle((240*i, 0, 240*i+239, 539), fill=color)
    x = (frame * 12) % 900
    draw.rectangle((x, 230, x+60, 310), fill="white")
    return image


class Screen:
    def __init__(self, capture, monitor, primary, width=960):
        self.width = width
        self.capture = capture
        self.monitor = monitor
        self.can_retry = primary and sys.platform == "win32"
        self.use_pillow = False
        self.black = 0
        self.last_retry = -10.0
        self.frame = 0

    def grab(self):
        self.frame += 1
        if self.capture is None:
            return pattern(self.frame)
        if self.use_pillow:
            return ImageGrab.grab().convert("RGB")
        shot = self.capture.grab(self.monitor)
        return Image.frombytes("RGB", shot.size, shot.bgra, "raw", "BGRX")

    def read(self):
        try:
            image = self.grab()
        except (OSError, mss.exception.ScreenShotError) as exc:
            if not self.can_retry:
                raise
            self.use_pillow = not self.use_pillow
            print("Ошибка захвата. Пробую другой способ:", exc)
            image = self.grab()
        image.thumbnail((self.width, self.width*3//4), Image.Resampling.BILINEAR)
        dark = max(hi for _, hi in image.getextrema()) <= 5
        self.black = self.black + 1 if dark else 0
        if self.frame == 1:
            print(f"Отправка JPEG {image.width}×{image.height}", flush=True)
        if self.black == 4:
            print("Захват даёт чёрные кадры. Проверь выбранный монитор и разрешения.", flush=True)
        if self.black >= 4 and self.can_retry and time.monotonic() - self.last_retry > 5:
            self.last_retry = time.monotonic()
            self.use_pillow = not self.use_pillow
            print("Повторный захват основного монитора через",
                  "Pillow" if self.use_pillow else "MSS", flush=True)
        return image

    def read_jpeg(self):
        buf = io.BytesIO()
        self.read().save(buf, "JPEG", quality=68)
        return buf.getvalue()


def stream(client, aes, screen, mouse):
    client.settimeout(18)
    if client.family in (socket.AF_INET, socket.AF_INET6):
        client.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    paired = False
    while True:
        started = time.monotonic()
        challenge = secrets.token_bytes(16)
        client.sendall(challenge)
        request = read_exact(client, 36)
        coords = aes.decrypt(request[:12], request[12:], challenge)
        x, y = struct.unpack("!ff", coords)
        if not paired:
            if isinstance(screen, BrowserScreen):
                screen.paired()
            print("Подключено. Трансляция активна. Ctrl+C для остановки.")
            paired = True
        if isinstance(screen, PortalScreen) and not screen.control:
            mouse = None
        if mouse and not screen.black and 0 <= x <= 1 and 0 <= y <= 1:
            width, height = mouse.size()
            mouse.click(round(x * (width - 1)), round(y * (height - 1)))
        jpeg = screen.read_jpeg()
        nonce = secrets.token_bytes(12)
        payload = bytes([int(mouse is not None)]) + jpeg
        packet = nonce + aes.encrypt(nonce, payload, challenge + request[:12])
        client.sendall(struct.pack("!I", len(packet)) + packet)
        # Include network and capture time in the frame budget.
        delay = 1/24 - (time.monotonic() - started)
        if delay > 0:
            time.sleep(delay)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("ip", type=ipaddress.IPv4Address, help="LAN IPv4 of this computer")
    parser.add_argument("--control", action="store_true", help="also allow left clicks")
    parser.add_argument("--monitor", type=int, help="monitor number, starting at 1")
    parser.add_argument("--test", action="store_true", help="send animated colours without screen capture")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--browser", action="store_true", help="share a screen via a local browser tab (Wayland)")
    mode.add_argument("--mss", action="store_true", help="native screen capture (X11)")
    mode.add_argument("--portal", action="store_true", help="Zorin system screen picker and PipeWire")
    parser.add_argument("--virtual", action="store_true", help="request an extended desktop via the Linux portal")
    parser.add_argument("--width", type=int, choices=(720, 960, 1280, 1440), default=960)
    args = parser.parse_args()
    wayland = sys.platform.startswith("linux") and (
        os.getenv("XDG_SESSION_TYPE", "").lower() == "wayland" or bool(os.getenv("WAYLAND_DISPLAY")))
    portal = args.portal or args.virtual or (args.control and (wayland or args.browser) and not args.mss)
    if portal and (not sys.platform.startswith("linux") or args.mss or args.monitor is not None or args.test):
        parser.error("Для портала нужен Linux, без --mss, --monitor или --test.")
    browser = not portal and (args.browser or (wayland and not args.mss and not args.test))
    if browser and (args.test or args.control or args.monitor is not None):
        parser.error("В режиме браузера выбери экран в системном окне. Доступен только просмотр.")

    if args.test and (args.control or args.monitor is not None):
        parser.error("--test cannot be combined with --control or --monitor")
    if not any(args.ip in ipaddress.ip_network(net) for net in
               ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")):
        parser.error("Use the private IPv4 address of your Wi-Fi network")
    if portal:
        source = PortalScreen(args.virtual, args.control, args.width)
        browser = True  # The local browser page still owns QR and Stop.
    else:
        source = BrowserScreen(args.width) if browser else (nullcontext() if args.test else mss.mss())
    with socket.socket() as server, source as capture:
        server.bind((str(args.ip), 0))
        if browser:
            try:
                capture.launch()
            except Exception as exc:
                parser.error(f"Не удалось начать показ. {exc}")
            server.settimeout(0.5)
        elif args.test:
            print("Тестовые полосы. Захват экрана отключён.")
            monitor, primary = None, False
        else:
            try:
                monitor, primary = choose_monitor(capture, args.monitor)
            except ValueError as exc:
                parser.error(str(exc))
        mouse = None
        if portal:
            mouse = capture if capture.control else None
        elif args.control:
            if not primary:
                parser.error("Клики доступны только на основном мониторе")
            import pyautogui as mouse
        server.listen(1)
        while True:
            key = secrets.token_bytes(32)
            qr = qrcode.QRCode(border=4 if browser else 3, error_correction=qrcode.constants.ERROR_CORRECT_L)
            qr.add_data(f"hpdesk1|{args.ip}|{server.getsockname()[1]}|{key.hex()}")
            print("Один экран ·", "КЛИКИ РАЗРЕШЕНЫ" if mouse else "Только просмотр")
            if browser:
                capture.show_code(qr)
                print("Отсканируй QR-код рядом с превью в браузере.", flush=True)
            else:
                print("Не показывай QR другим. После подключения сверни терминал.")
                qr.print_ascii(invert=True)
            while True:
                if browser and capture.stopped.is_set():
                    return
                try:
                    client, _ = server.accept()
                    break
                except socket.timeout:
                    continue
            with client:
                try:
                    screen = capture if browser else Screen(capture, monitor, primary, args.width)
                    stream(client, AESGCM(key), screen, mouse)
                except mss.exception.ScreenShotError as exc:
                    print("Не удалось получить кадр:", exc)
                except (EOFError, OSError, InvalidTag):
                    if browser:
                        print("Соединение закрыто. Для нового сеанса запусти команду ещё раз.")
                        return
                    print("Отключено. Для нового сеанса отсканируй новый код.")


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("Трансляция остановлена.")

