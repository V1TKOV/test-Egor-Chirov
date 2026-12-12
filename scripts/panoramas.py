"""Prepare verified Poly Haven CC0 photos as ordinary iOS bundle resources."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import hashlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PHOTOS = {
    "misty_pines": "be0d43081f077326779ff9de4921acf04b4373c7c12f4b0d8e3fa0163496a111",
    "lakeside_sunrise": "0a905df7708990bdbe20001bc527081aea3e45903ed13d36f9504956f480adfb",
    "lago_disola": "547f7874c30830b9f3f19cf361d48fb3ba65b929adc468e20adccab5d2fd3e06",
}
URL = "https://dl.polyhaven.org/file/ph-assets/HDRIs/extra/Tonemapped%20JPG/"

def prepare(name):
    cache = ROOT / "build" / "panoramas"
    cache.mkdir(parents=True, exist_ok=True)
    jpg = cache / (name + ".jpg")
    output = ROOT / "HandCube" / ("pano_" + name + ".jpg")
    if not jpg.exists() or hashlib.sha256(jpg.read_bytes()).hexdigest() != PHOTOS[name]:
        with tempfile.TemporaryDirectory(dir=cache) as temp:
            path = Path(temp) / jpg.name
            subprocess.run(["curl", "-fsSL", "--retry", "3", "--max-time", "150",
                            URL + jpg.name, "-o", str(path)], check=True)
            if hashlib.sha256(path.read_bytes()).hexdigest() != PHOTOS[name]:
                raise ValueError("Unexpected panorama checksum: " + name)
            path.replace(jpg)
    subprocess.run(["sips", "-Z", "6144", "-s", "format", "jpeg", "-s",
                    "formatOptions", "91", str(jpg), "--out", str(output)], check=True)

with ThreadPoolExecutor(max_workers=2) as pool:
    list(pool.map(prepare, PHOTOS))
