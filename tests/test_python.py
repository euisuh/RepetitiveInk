"""Verify the CLI's wire format against MATLAB's vectors and legacy TIFFs."""

import csv
from pathlib import Path
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
import zlib

import numpy as np
from PIL import Image

from repetitiveink import _row_scores, embed, extract

ROOT = Path(__file__).resolve().parents[1]
TEXT = "Watermark and Copyright by Euisuh John Jeong"


class InteroperabilityTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)
        self.input = self.directory / "input.png"
        self.output = self.directory / "marked.png"

    def test_frame_vectors(self):
        vectors = (ROOT / "tests/frame-v1.txt").read_text().splitlines()
        for text, vector in zip(("U", " U "), vectors, strict=True):
            with self.subTest(text=text):
                bits = np.array([[int(bit) for bit in vector]], dtype=np.uint8)
                Image.fromarray(bits).save(self.input)
                self.assertEqual(extract(self.input), text)
                Image.fromarray(np.zeros_like(bits)).save(self.input)
                embed(self.input, text, self.output)
                with Image.open(self.output) as marked:
                    np.testing.assert_array_equal(np.asarray(marked), bits)

    def test_committed_legacy_crops(self):
        for ratio in (100, 50, 25, 10, 5):
            with self.subTest(ratio=ratio):
                self.assertEqual(extract(ROOT / f"assets/output{ratio}.tif", 308), TEXT)

    def test_narrow_offset_crop(self):
        Image.new("RGB", (953, 600)).save(self.input)
        crop = self.directory / "crop.png"
        embed(self.input, TEXT[:43], self.output)
        with Image.open(self.output) as marked:
            marked.crop((451, 283, 499, 313)).save(crop)
        self.assertEqual(extract(crop), TEXT[:43])

    def test_exact_stream_beats_nested_frame(self):
        vector = (ROOT / "tests/frame-v1.txt").read_text().splitlines()[0] * 7
        text = "".join(chr(int(vector[i:i + 7], 2)) for i in range(0, len(vector), 7)) + "A"
        Image.new("L", (376, 8)).save(self.input)
        embed(self.input, text, self.output)
        self.assertEqual(extract(self.output), text)

    def test_crop_beats_nested_frame(self):
        vector = (ROOT / "tests/frame-v1.txt").read_text().splitlines()[0] * 7
        text = "".join(chr(int(vector[i:i + 7], 2)) for i in range(0, len(vector), 7)) + "A"
        Image.new("L", (377, 8)).save(self.input)
        embed(self.input, text, self.output)
        with Image.open(self.output) as marked:
            marked.crop((0, 0, 376, 8)).save(self.input)
        self.assertEqual(extract(self.input), text)

    def test_crop_narrower_than_header(self):
        for mode, width in (("L", 20), ("RGB", 10)):
            with self.subTest(mode=mode):
                Image.new(mode, (401, 300)).save(self.input)
                embed(self.input, "Hello world", self.output)
                with Image.open(self.output) as marked:
                    marked.crop((3, 7, 3 + width, 107)).save(self.input)
                self.assertEqual(extract(self.input), "Hello world")

    def test_rejects_16_bit_rgb_png(self):
        def chunk(kind, data):
            return (struct.pack(">I", len(data)) + kind + data
                    + struct.pack(">I", zlib.crc32(kind + data)))

        header = struct.pack(">IIBBBBB", 16, 16, 16, 2, 0, 0, 0)
        self.input.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
                               + chunk(b"IDAT", zlib.compress(bytes(16 * (1 + 16 * 6))))
                               + chunk(b"IEND", b""))
        with self.assertRaisesRegex(ValueError, "opaque 8-bit"):
            embed(self.input, "U", self.output)
        with self.assertRaisesRegex(ValueError, "opaque 8-bit"):
            extract(self.input)

    def test_unmarked_and_corrupted(self):
        with self.assertRaisesRegex(ValueError, "No complete watermark"):
            extract(ROOT / "assets/input_image.tif")
        Image.new("L", (47, 16)).save(self.input)
        embed(self.input, "U", self.output)
        with Image.open(self.output) as marked:
            pixels = np.array(marked)
        pixels[:, -1] ^= 1
        Image.fromarray(pixels).save(self.input)
        with self.assertRaisesRegex(ValueError, "No complete watermark"):
            extract(self.input)

    def test_invalid_text(self):
        for invalid in ("A" * 256, "é"):
            with self.subTest(text=invalid):
                with self.assertRaisesRegex(ValueError, "1 to 255 ASCII"):
                    embed(self.input, invalid, self.output)

    def test_cli_output_and_error(self):
        Image.new("L", (64, 16)).save(self.input)
        embed(self.input, "A\x1b\n", self.output)
        command = [sys.executable, "-m", "repetitiveink", "extract"]
        escaped = subprocess.run([*command, self.output], capture_output=True, text=True)
        self.assertEqual((escaped.returncode, escaped.stdout), (0, "A\\x1b\\x0a\n"))
        raw = subprocess.run([*command, self.output, "--raw"], capture_output=True, text=True)
        self.assertEqual((raw.returncode, raw.stdout), (0, "A\x1b\n\n"))
        failed = subprocess.run([*command, self.input], capture_output=True, text=True)
        self.assertEqual(failed.returncode, 1)
        self.assertTrue(failed.stderr.startswith("rink:"))

    def test_cli_handles_decompression_bomb(self):
        from repetitiveink import main

        Image.new("L", (64, 16)).save(self.input)
        with (patch.object(Image, "MAX_IMAGE_PIXELS", 10),
              patch.object(sys, "argv", ["rink", "extract", str(self.input)]),
              patch.object(sys, "stderr") as stderr,
              self.assertRaises(SystemExit) as raised):
            main()
        self.assertEqual(raised.exception.code, 1)
        self.assertTrue(stderr.write.call_args.args[0].startswith("rink:"))

    def test_row_correlation_work_is_bounded(self):
        rows = np.zeros((32, 8192), dtype=np.uint8)
        with patch("repetitiveink.np.mean", wraps=np.mean) as mean:
            offsets, _ = _row_scores(rows, 1825)
        self.assertEqual(len(offsets), 3649)
        self.assertEqual(mean.call_count, len(offsets))
        self.assertLessEqual(max(call.args[0].size for call in mean.call_args_list), 16 * 256)

    def test_benchmark_reports_recovery_and_rejection(self):
        result = subprocess.run([sys.executable, ROOT / "tools/benchmark.py"],
                                check=True, capture_output=True, text=True)
        cases = {row["fixture"]: row for row in csv.DictReader(result.stdout.splitlines())}
        for name in ("full.png", "narrow.png", "nested.png"):
            self.assertEqual(cases[name]["python"], "exact")
        self.assertEqual(cases["bad-crc.png"]["python"], "no_watermark")

    def test_rejects_indexed_input(self):
        indexed = Image.new("P", (16, 16))
        indexed.putpalette([0, 0, 0, 255, 255, 255])
        indexed.save(self.input)
        with self.assertRaisesRegex(ValueError, "opaque 8-bit"):
            embed(self.input, "U", self.output)
        with self.assertRaisesRegex(ValueError, "opaque 8-bit"):
            extract(self.input)
