"""Verify the synthetic A4 label PDF at 300 dpi; never opens a user vault."""
import json
import pathlib
import subprocess
import sys
import tempfile
from PIL import Image

pdf = pathlib.Path(sys.argv[1])
expected = json.loads(pathlib.Path(str(pdf) + ".uris.json").read_text())
assert len(expected) == 19, "fixture should contain 19 labels over two pages"
with tempfile.TemporaryDirectory() as temporary:
    directory = pathlib.Path(temporary)
    prefix = directory / "page"
    subprocess.run(["pdftoppm", "-r", "300", "-png", str(pdf), str(prefix)], check=True)
    pages = sorted(directory.glob("page-*.png"), key=lambda p: int(p.stem.split("-")[-1]))
    assert len(pages) == 2, f"expected two A4 pages, found {len(pages)}"
    images = [Image.open(path) for path in pages]
    try:
        for index, uri in enumerate(expected):
            page, slot = divmod(index, 18)
            image = images[page]
            sx, sy = image.width / 210.0, image.height / 297.0
            x = 10 + (slot % 3) * 65 + 1.5
            y = 26 + (slot // 3) * 40 + 3.5
            # Include the 27 mm QR and a 1 mm margin without adjacent text.
            box = (round((x - 1) * sx), round((y - 1) * sy),
                   round((x + 28) * sx), round((y + 28) * sy))
            crop = directory / f"qr-{index+1}.png"
            image.crop(box).save(crop)
            result = subprocess.run(["zbarimg", "--quiet", "--raw", str(crop)],
                                    capture_output=True, text=True)
            actual = result.stdout.strip()
            if result.returncode or actual != uri:
                raise RuntimeError(f"label {index+1}: QR decode mismatch; rc={result.returncode} expected={uri!r} actual={actual!r}")
            print(f"Label {index+1:02d}: QR matches exact Obsidian URI")
    finally:
        for image in images:
            image.close()
print("19/19 QR labels decoded from two A4 PDF pages at 300 dpi")
