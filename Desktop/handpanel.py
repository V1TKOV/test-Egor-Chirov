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
  if(ended||active||!w||!h||performance.now()-last<75)return;
  active=true;last=performance.now();
  try {
    const s=Math.min(1,1440/w,900/h);
    const width=Math.max(1,Math.round(w*s)),height=Math.max(1,Math.round(h*s));
    if(canvas.width!==width||canvas.height!==height){canvas.width=width;canvas.height=height}
    ctx.drawImage(source,0,0,width,height);
    canvas.hidden=false;
    const jpeg=await new Promise(resolve=>canvas.toBlob(resolve,'image/jpeg',0.79));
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
      reader=new MediaStreamTrackProcessor({track}).readable.getReader();
      while(!ended){
        const {done,value}=await reader.read();
        if(done)break;
        try{await publish(value,value.displayWidth,value.displayHeight)}finally{value.close()}
      }
      return;
    }catch(e){if(ended)return}
  }
  video.srcObject=stream;
  await video.play();
  while(!ended){
    await publish(video,video.videoWidth,video.videoHeight);
    await new Promise(resolve=>setTimeout(resolve,80));
  }
}
start.onclick=async()=>{
  start.disabled=true;
  try{
    stream=await navigator.mediaDevices.getDisplayMedia({video:{frameRate:{ideal:15,max:20}},audio:false});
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
    def __init__(self):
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
                page = BROWSER_PAGE.encode()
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
                elif secrets.compare_digest(self.path, "/frame/" + source.token):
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
        print("Выбери экран в браузере. Если вкладка не открылась, открой на этом ноутбуке:", url, flush=True)
        webbrowser.open(url, new=2)
        self.ready.wait()
        if self.stopped.is_set():
            raise SystemExit("Показ завершён.")

    def submit(self, jpeg):
        with Image.open(io.BytesIO(jpeg), formats=["JPEG"]) as image:
            if image.width > 1440 or image.height > 900:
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
    def __init__(self, capture, monitor, primary):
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
        image.thumbnail((1440, 900), Image.Resampling.BILINEAR)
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
        self.read().save(buf, "JPEG", quality=76)
        return buf.getvalue()


def stream(client, aes, screen, mouse):
    client.settimeout(4)
    paired = False
    while True:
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
        if mouse and not screen.black and 0 <= x <= 1 and 0 <= y <= 1:
            width, height = mouse.size()
            mouse.click(round(x * (width - 1)), round(y * (height - 1)))
        jpeg = screen.read_jpeg()
        nonce = secrets.token_bytes(12)
        payload = bytes([int(mouse is not None)]) + jpeg
        packet = nonce + aes.encrypt(nonce, payload, challenge + request[:12])
        client.sendall(struct.pack("!I", len(packet)) + packet)
        time.sleep(0.075)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("ip", type=ipaddress.IPv4Address, help="LAN IPv4 of this computer")
    parser.add_argument("--control", action="store_true", help="also allow left clicks")
    parser.add_argument("--monitor", type=int, help="monitor number, starting at 1")
    parser.add_argument("--test", action="store_true", help="send animated colours without screen capture")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--browser", action="store_true", help="share a screen via a local browser tab (Wayland)")
    mode.add_argument("--mss", action="store_true", help="native screen capture (X11)")
    args = parser.parse_args()
    wayland = sys.platform.startswith("linux") and (
        os.getenv("XDG_SESSION_TYPE", "").lower() == "wayland" or bool(os.getenv("WAYLAND_DISPLAY")))
    browser = args.browser or (wayland and not args.mss and not args.test)
    if browser and (args.test or args.control or args.monitor is not None):
        parser.error("В режиме браузера выбери экран в системном окне. Доступен только просмотр.")

    if args.test and (args.control or args.monitor is not None):
        parser.error("--test cannot be combined with --control or --monitor")
    if not any(args.ip in ipaddress.ip_network(net) for net in
               ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")):
        parser.error("Use the private IPv4 address of your Wi-Fi network")
    source = BrowserScreen() if browser else (nullcontext() if args.test else mss.mss())
    with socket.socket() as server, source as capture:
        server.bind((str(args.ip), 0))
        if browser:
            capture.launch()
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
        if args.control:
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
                    screen = capture if browser else Screen(capture, monitor, primary)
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

