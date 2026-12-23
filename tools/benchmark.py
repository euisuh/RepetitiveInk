"""Compare Python and MATLAB extraction on identical image files."""

import argparse
import csv
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

import numpy as np
from PIL import Image

from repetitiveink import embed, extract

ROOT = Path(__file__).resolve().parents[1]
INFORMATIONAL = {"jpeg-95.jpg", "jpeg-75.jpg", "jpeg-50.jpg", "resize.png"}


def fixtures(folder):
    source = folder / "source.png"
    full = folder / "full.png"
    message = "Hello world"
    with Image.open(ROOT / "assets/input_image.tif") as image:
        image.convert("L").save(source)
    embed(source, message, full)
    with Image.open(full) as image:
        image.crop((3, 7, 23, 107)).save(folder / "narrow.png")
        for quality in (95, 75, 50):
            image.save(folder / f"jpeg-{quality}.jpg", quality=quality)
        image.resize((480, 300), Image.Resampling.BICUBIC).save(folder / "resize.png")
    cases = [(name, message) for name in
             ("full.png", "narrow.png", "jpeg-95.jpg", "jpeg-75.jpg", "jpeg-50.jpg", "resize.png")]

    rgb = folder / "python-rgb.png"
    Image.new("RGB", (300, 200)).save(source)
    embed(source, " U ", rgb)
    cases.append((rgb.name, " U "))
    with Image.open(rgb) as image:
        pixels = np.array(image)
    flips = np.random.default_rng(314).choice(pixels.size, pixels.size // 10, replace=False)
    pixels.flat[flips] ^= 1
    Image.fromarray(pixels).save(folder / "noise-10.png")
    cases.append(("noise-10.png", " U "))

    vector = (ROOT / "tests/frame-v1.txt").read_text().splitlines()[0] * 7
    nested = "".join(chr(int(vector[i:i + 7], 2)) for i in range(0, len(vector), 7)) + "A"
    Image.new("L", (377, 8)).save(source)
    embedded = folder / "embedded.png"
    embed(source, nested, embedded)
    with Image.open(embedded) as image:
        image.crop((0, 0, 376, 8)).save(folder / "nested.png")

    cases.append(("nested.png", nested))

    shared = ROOT / "tests/fixtures"
    for case in json.loads((shared / "frames.json").read_text()):
        shape = (case["height"], case["width"], 3)
        packed = np.frombuffer((shared / f"{case['name']}.bits").read_bytes(), dtype=np.uint8)
        pixels = np.unpackbits(packed, count=int(np.prod(shape))).reshape(shape)
        name = f"{case['name']}.png"
        Image.fromarray(pixels).save(folder / name)
        cases.append((name, case["text"]))
    return cases


def matlab_results(folder, cases):
    def quote(path):
        return "'" + str(path).replace("'", "''") + "'"

    lines = []
    for name, expected in cases:
        chars = " ".join(str(ord(char)) for char in (expected or ""))
        lines.extend([
            "try",
            f"    decoded = extractText({quote(folder / name)});",
            "    result = 'wrong';",
            f"    if isequal(decoded, char([{chars}]))",
            "        result = 'exact';",
            "    end",
            "catch failure",
            "    if ~strcmp(failure.identifier, 'RepetitiveInk:NoWatermark')",
            "        rethrow(failure);",
            "    end",
            "    result = 'no_watermark';",
            "end",
            r"fprintf('rink-bench %s\n', result);",
        ])
    script = folder / "compare_extractors.m"
    script.write_text("\n".join(lines) + "\n")
    result = subprocess.run(
        ["matlab", "-batch", f"addpath({quote(ROOT)}); run({quote(script)})"],
        check=True, stdout=subprocess.PIPE, text=True,
    )
    statuses = [line.removeprefix("rink-bench ") for line in result.stdout.splitlines()
                if line.startswith("rink-bench ")]
    if len(statuses) != len(cases):
        raise RuntimeError("MATLAB did not report a result for every fixture")
    return statuses


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--matlab", action="store_true", help="Also run MATLAB in batch mode")
    args = parser.parse_args()
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(["fixture", "expected", "python"] + (["matlab"] if args.matlab else []))
    failed = False
    with TemporaryDirectory() as directory:
        folder = Path(directory)
        cases = fixtures(folder)
        matlab = matlab_results(folder, cases) if args.matlab else [None] * len(cases)
        for (name, expected), matlab_status in zip(cases, matlab, strict=True):
            try:
                actual = "exact" if extract(folder / name) == expected else "wrong"
            except ValueError as error:
                if str(error) != "No complete watermark passed validation":
                    raise
                actual = "no_watermark"
            target = "exact" if expected is not None else "no_watermark"
            if name in INFORMATIONAL:
                target = "informational"
            elif actual != target or (args.matlab and matlab_status != target):
                failed = True
            writer.writerow([name, target, actual] + ([matlab_status] if args.matlab else []))

    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
