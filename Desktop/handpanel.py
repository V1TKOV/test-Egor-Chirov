"""HandPanel local screen sender. Stop with Ctrl+C. Requires Python 3.10+."""
import argparse
import io
import ipaddress
import secrets
import socket
import struct
import time
import sys
from contextlib import nullcontext

import mss
import qrcode
from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from PIL import Image, ImageDraw, ImageGrab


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
            print("Подключено. Трансляция активна. Ctrl+C для остановки.")
            paired = True
        if mouse and not screen.black and 0 <= x <= 1 and 0 <= y <= 1:
            width, height = mouse.size()
            mouse.click(round(x * (width - 1)), round(y * (height - 1)))
        image = screen.read()
        buf = io.BytesIO()
        image.save(buf, "JPEG", quality=76)
        nonce = secrets.token_bytes(12)
        payload = bytes([int(mouse is not None)]) + buf.getvalue()
        packet = nonce + aes.encrypt(nonce, payload, challenge + request[:12])
        client.sendall(struct.pack("!I", len(packet)) + packet)
        time.sleep(0.075)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("ip", type=ipaddress.IPv4Address, help="LAN IPv4 of this computer")
    parser.add_argument("--control", action="store_true", help="also allow left clicks")
    parser.add_argument("--monitor", type=int, help="monitor number, starting at 1")
    parser.add_argument("--test", action="store_true", help="send animated colours without screen capture")
    args = parser.parse_args()
    if args.test and (args.control or args.monitor is not None):
        parser.error("--test cannot be combined with --control or --monitor")
    if not any(args.ip in ipaddress.ip_network(net) for net in
               ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")):
        parser.error("Use the private IPv4 address of your Wi-Fi network")
    with socket.socket() as server, (nullcontext() if args.test else mss.mss()) as capture:
        if args.test:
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
        server.bind((str(args.ip), 0))
        server.listen(1)
        while True:
            key = secrets.token_bytes(32)
            qr = qrcode.QRCode(border=3, error_correction=qrcode.constants.ERROR_CORRECT_L)
            qr.add_data(f"hpdesk1|{args.ip}|{server.getsockname()[1]}|{key.hex()}")
            print("Один экран ·", "КЛИКИ РАЗРЕШЕНЫ" if mouse else "Только просмотр")
            print("Не показывай QR другим. После подключения сверни терминал.")
            qr.print_ascii(invert=True)
            client, _ = server.accept()
            with client:
                try:
                    stream(client, AESGCM(key), Screen(capture, monitor, primary), mouse)
                except mss.exception.ScreenShotError as exc:
                    print("Не удалось получить кадр:", exc)
                except (EOFError, OSError, InvalidTag):
                    print("Отключено. Для нового сеанса отсканируй новый код.")


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("Трансляция остановлена.")

