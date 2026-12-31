"""Regenerate assets/: a synthetic landscape and its legacy-marked variants."""

from pathlib import Path

import numpy as np
from PIL import Image


ASSETS = Path(__file__).resolve().parents[1] / "assets"
WIDTH, HEIGHT = 960, 600
TEXT = "Watermark and Copyright by Euisuh John Jeong"
OLD_TEXT = "awefawawefefaawefwef0"


def ridge(rng, base, height, octaves):
    x = np.arange(WIDTH) / WIDTH
    line = sum(np.sin(2 * np.pi * (2 ** k * x + rng.random())) / 1.7 ** k
               for k in range(octaves))
    return base - height * line / 2


def landscape():
    rng = np.random.default_rng(2026)
    y, x = np.mgrid[:HEIGHT, :WIDTH].astype(float)
    blend = (y / 420).clip(0, 1)[..., None]
    image = np.array([52, 104, 168]) * (1 - blend) + np.array([246, 196, 150]) * blend
    distance = np.hypot(x - 690, y - 190)
    image += (70 * np.exp(-distance / 90))[..., None]
    image[distance < 42] = (255, 240, 205)
    for base, height, octaves, color in (
        (340, 70, 5, (122, 134, 168)),
        (410, 60, 6, (78, 102, 122)),
        (480, 45, 6, (44, 78, 74)),
        (550, 30, 7, (22, 46, 42)),
    ):
        depth = y - ridge(rng, base, height, octaves)
        shade = 1 + .25 * np.exp(-depth.clip(0) / 25)
        hill = np.array(color) * shade[..., None]
        image = np.where(depth[..., None] >= 0, hill, image)
    # Sensor-like noise gives the unmarked image random LSBs.
    image += rng.normal(0, 3, image.shape)
    return image.clip(0, 255).round().astype(np.uint8)


def bits(text, width):
    return "".join(f"{ord(char):0{width}b}" for char in text)


def tile(frame, shape):
    values = np.frombuffer(frame.encode(), dtype=np.uint8) - ord("0")
    return np.resize(values, shape)


def save(pixels, name, suffix=".tif"):
    image = Image.fromarray(pixels)
    image.save(ASSETS / (name + suffix), compression="packbits")
    image.save(ASSETS / f"{name}.jpg", quality=92)


def main():
    source = landscape()
    save(source, "input_image")

    marked = source & 254 | tile("1010101" + bits(TEXT, 7), source.shape)
    Image.fromarray(marked).save(ASSETS / "output100.tif", compression="packbits")
    for ratio in (50, 25, 10, 5):
        height, width = HEIGHT * ratio // 100, WIDTH * ratio // 100
        top, left = (HEIGHT - height) // 2, (WIDTH - width) // 2
        save(marked[top:top + height, left:left + width], f"output{ratio}")

    save(source & 254 | tile("10101010" + bits(OLD_TEXT, 8), source.shape), "output_lsb")
    save(source & 127 | tile(bits(OLD_TEXT, 8), source.shape) << 7, "output_msb", ".tiff")


if __name__ == "__main__":
    main()
