"""HandPanel local screen sender. Stop with Ctrl+C. Requires Python 3.10+."""
import argparse
import io
import ipaddress
import secrets
import socket
import struct
import time

import mss
import qrcode
from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from PIL import Image


def read_exact(client, size):
    buf = bytearray()
    while len(buf) < size:
        data = client.recv(size - len(buf))
        if not data:
            raise EOFError
        buf.extend(data)
    return bytes(buf)


def stream(client, aes, capture, mouse):
    monitor = capture.monitors[1]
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
        if mouse and 0 <= x <= 1 and 0 <= y <= 1:
            width, height = mouse.size()
            mouse.click(round(x * (width - 1)), round(y * (height - 1)))
        shot = capture.grab(monitor)
        image = Image.frombytes("RGB", shot.size, shot.bgra, "raw", "BGRX")
        image.thumbnail((1440, 900), Image.Resampling.BILINEAR)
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
    args = parser.parse_args()
    if not any(args.ip in ipaddress.ip_network(net) for net in
               ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")):
        parser.error("Use the private IPv4 address of your Wi-Fi network")
    mouse = None
    if args.control:
        import pyautogui as mouse
    with socket.socket() as server, mss.mss() as capture:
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
                    stream(client, AESGCM(key), capture, mouse)
                except (EOFError, OSError, InvalidTag):
                    print("Отключено. Для нового сеанса отсканируй новый код.")


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("Трансляция остановлена.")

