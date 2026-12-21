"""Mengompres ulang sketsa panduan Flutter (Panduan Pemula, P3K, Survival) menjadi aset native.

Jalankan setiap kali ../app/assets/guides atau field_sketch_spec.dart berubah, lalu sinkronkan data P3K:
    python tools/compress-guides.py
    node tools/sync-first-aid.mjs
Butuh Pillow dengan dukungan WebP di mesin dev. Pillow bukan dependensi build; hasilnya di-commit.
"""
import io
import re
import sys
from pathlib import Path

from PIL import Image

MAX_WIDTH = 960  # Layar tetap men-decode dengan downsample ke ±1080 px; 960 px menjaga label tulisan tangan terbaca.
QUALITY = 70
SKIP = {"home_beginner_preview"}  # Kartu Beranda Flutter tidak di-port.

root = Path(__file__).resolve().parent.parent
flutter = root.parent / "app"
spec = (flutter / "lib" / "features" / "guides" / "domain" / "field_sketch_spec.dart").read_text(encoding="utf-8")
slugs = [s for s in re.findall(r"^\s+[a-zA-Z0-9]+\('([a-z0-9_]+)'\)[,;]", spec, re.M) if s not in SKIP]
source = flutter / "assets" / "guides"
target = root / "app" / "src" / "main" / "assets" / "guides"

if not slugs:
    sys.exit("Tidak ada slug FieldSketchId di field_sketch_spec.dart")
missing = [s for s in slugs if not (source / f"{s}.webp").is_file()]
if missing:
    sys.exit(f"Aset Flutter hilang: {', '.join(missing)}")

before = after = 0
for slug in slugs:
    path = source / f"{slug}.webp"
    image = Image.open(path).convert("RGB")
    if image.width > MAX_WIDTH:
        image = image.resize((MAX_WIDTH, round(image.height * MAX_WIDTH / image.width)), Image.LANCZOS)
    out = io.BytesIO()
    image.save(out, "WEBP", quality=QUALITY, method=6)
    (target / f"{slug}.webp").write_bytes(out.getvalue())
    before += path.stat().st_size
    after += out.tell()

print(f"{len(slugs)} sketsa ditulis ke {target}: {before / 1e6:.2f} MB -> {after / 1e6:.2f} MB")
