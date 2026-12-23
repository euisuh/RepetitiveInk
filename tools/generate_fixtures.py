"""Regenerate the packed RGB samples used by the conformance tests."""

import json
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
from PIL import Image

from repetitiveink import embed


ROOT = Path(__file__).resolve().parents[1]
CASES = ROOT / "tests/fixtures"


def main():
    manifest = []
    with TemporaryDirectory() as folder:
        source = Path(folder) / "source.png"
        marked = Path(folder) / "marked.png"
        for name, width, crop, text, noise in (
            ("crop-noise-1", 3000, (401, 277, 1401, 1077), "Hello world", 1),
            ("crop-noise-5", 3000, (401, 277, 1401, 1077), "Hello world", 5),
            ("narrow-tall", 401, (3, 7, 13, 1007), "Hello world", 0),
            ("bad-crc", 47, (0, 0, 47, 16), "U", 0),
        ):
            Image.new("RGB", (width, crop[3])).save(source)
            embed(source, text, marked)
            with Image.open(marked) as image:
                pixels = np.array(image.crop(crop))
            if noise:
                rng = np.random.default_rng(314)
                flips = rng.choice(pixels.size, pixels.size * noise // 100, replace=False)
                pixels.flat[flips] ^= 1
            if name == "bad-crc":
                pixels.reshape(-1)[46::47] ^= 1
            (CASES / f"{name}.bits").write_bytes(np.packbits(pixels).tobytes())
            manifest.append(dict(name=name, width=pixels.shape[1], height=pixels.shape[0],
                                 sourceWidth=width, text=None if name == "bad-crc" else text))
    (CASES / "frames.json").write_text(json.dumps(manifest, indent=2) + "\n")


if __name__ == "__main__":
    main()
