"""Compare Python and MATLAB extraction on identical image files."""

import argparse
from contextlib import nullcontext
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


def quote(path):
    return "'" + str(path).replace("'", "''") + "'"


def write_matlab_script(folder, cases):
    lines = [f"addpath({quote(ROOT)});"]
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
    return script


def matlab_results(folder, cases):
    script = write_matlab_script(folder, cases)
    result = subprocess.run(
        ["matlab", "-batch", f"run({quote(script)})"],
        check=True, stdout=subprocess.PIPE, text=True,
    )
    return parse_matlab_results(result.stdout, cases)


def parse_matlab_results(output, cases):
    statuses = [line.removeprefix("rink-bench ") for line in output.splitlines()
                if line.startswith("rink-bench ")]
    if len(statuses) != len(cases):
        raise RuntimeError("MATLAB did not report a result for every fixture")
    return statuses


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--matlab", action="store_true", help="Also run MATLAB in batch mode")
    modes.add_argument("--prepare-matlab", type=Path, metavar="DIR",
                       help="Write fixtures and a MATLAB script for a separate runner")
    modes.add_argument("--matlab-results", type=Path, metavar="DIR",
                       help="Compare against matlab.txt from the prepared directory")
    args = parser.parse_args()
    if args.prepare_matlab:
        folder = args.prepare_matlab.resolve()
        folder.mkdir()
        cases = fixtures(folder)
        write_matlab_script(folder, cases)
        (folder / "cases.json").write_text(json.dumps(cases))
        return 0

    compare_matlab = args.matlab or args.matlab_results is not None
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(["fixture", "expected", "python"] + (["matlab"] if compare_matlab else []))
    failed = False
    directory_context = nullcontext(args.matlab_results) if args.matlab_results else TemporaryDirectory()
    with directory_context as directory:
        folder = Path(directory)
        if args.matlab_results:
            cases = json.loads((folder / "cases.json").read_text())
            matlab = parse_matlab_results((folder / "matlab.txt").read_text(), cases)
        else:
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
            elif actual != target or (compare_matlab and matlab_status != target):
                failed = True
            writer.writerow([name, target, actual] + ([matlab_status] if compare_matlab else []))

    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
