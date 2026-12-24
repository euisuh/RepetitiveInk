"""Verify the CLI's wire format against MATLAB's vectors and legacy TIFFs."""

import csv
import io
from pathlib import Path
import re
import runpy
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
from time import perf_counter
import unittest
from unittest.mock import patch
import zlib

import numpy as np
from PIL import Image

import repetitiveink
from repetitiveink import _row_scores, _vote, detect, embed, extract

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
        for text, vector in zip(("U", " U "), vectors[:2], strict=True):
            with self.subTest(text=text):
                bits = np.array([[int(bit) for bit in vector]], dtype=np.uint8)
                Image.fromarray(bits).save(self.input)
                self.assertEqual(extract(self.input), text)
                Image.fromarray(np.zeros_like(bits)).save(self.input)
                embed(self.input, text, self.output)
                with Image.open(self.output) as marked:
                    np.testing.assert_array_equal(np.asarray(marked), bits)

    def test_crop_below_two_frame_bound(self):
        vector = (ROOT / "tests/frame-v1.txt").read_text().splitlines()[2]
        pixels = np.array(list(vector), dtype=np.uint8).reshape(3, 10, 3)
        Image.fromarray(pixels).save(self.input)
        with self.assertRaisesRegex(ValueError, "No complete watermark"):
            extract(self.input)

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
            Image.new(mode, (401, 1007)).save(self.input)
            embed(self.input, "Hello world", self.output)
            for height in (100, 300, 1000):
                with self.subTest(mode=mode, height=height):
                    with Image.open(self.output) as marked:
                        marked.crop((3, 7, 3 + width, 7 + height)).save(self.input)
                    self.assertEqual(extract(self.input), "Hello world")

    def test_opaque_rgba_png_round_trip(self):
        Image.new("RGB", (64, 16)).save(self.input)
        embed(self.input, "Hello world", self.output)
        with Image.open(self.output) as image:
            rgba = image.convert("RGBA")
        rgba.save(self.input)
        self.assertEqual(extract(self.input), "Hello world")
        embed(self.input, "U", self.output)
        self.assertEqual(extract(self.output), "U")
        rgba.putpixel((0, 0), (0, 0, 0, 254))
        rgba.save(self.input)
        with self.assertRaisesRegex(ValueError, "opaque 8-bit"):
            extract(self.input)

    def test_input_modes(self):
        for mode, color in (("L", 0), ("LA", (0, 255)), ("RGB", (0, 0, 0)), ("RGBA", (0, 0, 0, 255))):
            with self.subTest(mode=mode):
                Image.new(mode, (64, 16), color).save(self.input)
                embed(self.input, "Hello", self.output)
                self.assertEqual(extract(self.output), "Hello")
                Image.new(mode, (64, 16), color[:-1] + (254,) if mode.endswith("A") else color).save(self.input)
                if mode.endswith("A"):
                    with self.assertRaisesRegex(ValueError, "opaque 8-bit"):
                        extract(self.input)

    def test_marker_requires_legacy_length(self):
        for args in (["--marker", "1100"], ["--marker", "1010101"]):
            result = subprocess.run([sys.executable, "-m", "repetitiveink", "extract", "x.png", *args],
                                    capture_output=True, text=True, cwd=ROOT / "python")
            self.assertEqual(result.returncode, 2)
            self.assertIn("--marker requires --legacy-length", result.stderr)

    def test_detect_ignores_flat_images(self):
        Image.fromarray(np.full((100, 100, 3), 128, np.uint8)).save(self.input)
        self.assertEqual(detect(self.input), (0, 0.0))
        rng = np.random.default_rng(1)
        flat = np.full((200, 200, 3), 128, np.uint8)
        flat[:5] = rng.integers(0, 256, (5, 200, 3), dtype=np.uint8)
        Image.fromarray(flat).save(self.input)
        self.assertLess(detect(self.input)[1], repetitiveink.DETECT_THRESHOLD)

    def test_detect_rejects_content_repetition(self):
        gradient = np.tile(np.arange(200, dtype=np.uint8)[None, :, None], (200, 1, 3))
        Image.fromarray(gradient).save(self.input)
        self.assertEqual(detect(self.input), (0, 0.0))
        row = np.random.default_rng(2).integers(0, 256, (1, 200, 3), dtype=np.uint8)
        Image.fromarray(np.repeat(row, 150, axis=0)).save(self.input)
        self.assertEqual(detect(self.input), (0, 0.0))

    def test_detect_flags_repeating_lsbs(self):
        rng = np.random.default_rng(0)
        Image.fromarray(rng.integers(0, 256, (60, 60, 3), dtype=np.uint8)).save(self.input)
        lag, match = detect(self.input)
        self.assertLess(match, repetitiveink.DETECT_THRESHOLD)
        embed(self.input, "Hello", self.output)
        lag, match = detect(self.output)
        self.assertEqual((lag % 75, match), (0, 1.0))
        result = subprocess.run([sys.executable, "-m", "repetitiveink", "detect", str(self.output)],
                                capture_output=True, text=True, cwd=ROOT / "python")
        self.assertIn("repeating LSB stream", result.stdout)
        self.assertNotIn("no repeating", result.stdout)
        self.assertEqual(result.returncode, 0)
        # smallest lag, not a multiple of the period
        self.assertEqual(lag, 75)
        # 5% LSB noise still scores as a stream
        with Image.open(self.output) as marked:
            noisy = np.array(marked)
        flips = rng.random(noisy.shape) < .05
        Image.fromarray(noisy ^ flips.astype(np.uint8)).save(self.input)
        self.assertGreaterEqual(detect(self.input)[1], repetitiveink.DETECT_THRESHOLD)
        # narrow crop: rows shorter than SYNC
        Image.fromarray(noisy[:, 3:10]).save(self.input)
        self.assertGreaterEqual(detect(self.input)[1], repetitiveink.DETECT_THRESHOLD)
        Image.fromarray(rng.integers(0, 256, (60, 60, 3), dtype=np.uint8)).save(self.input)
        result = subprocess.run([sys.executable, "-m", "repetitiveink", "detect", str(self.input)],
                                capture_output=True, text=True, cwd=ROOT / "python")
        self.assertEqual(result.returncode, 2)

    def test_constants_match_format_table(self):
        table = dict(re.findall(r"^\| (.+?) \| (.+?) \|$", (ROOT / "FORMAT.md").read_text(), re.M))
        self.assertEqual(float(table["Minimum agreement"]), repetitiveink.MIN_AGREEMENT)
        self.assertEqual(int(table["Blind-search sample bits (crop narrower than the header)"]),
                         repetitiveink.BLIND_SEARCH_BITS)
        self.assertEqual(int(table["Vote batch size"]), repetitiveink.VOTE_BATCH)
        self.assertEqual(table["Work budget"], "`2000000 + 8 * samples`")
        self.assertIn("2_000_000 + 8 * rows.size", (ROOT / "python/repetitiveink/__init__.py").read_text())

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
        for name in ("full.png", "narrow.png", "nested.png", "python-rgb.png", "noise-10.png",
                     "crop-noise-1.png", "crop-noise-5.png", "narrow-tall.png"):
            self.assertEqual(cases[name]["python"], "exact")
        self.assertEqual(cases["bad-crc.png"]["python"], "no_watermark")
        self.assertEqual(cases["resize.png"]["expected"], "informational")

    def test_unmarked_search_finishes_under_one_second(self):
        rng = np.random.default_rng(2026)
        for shape in ((256, 16), (1, 4096), (256, 16, 3)):
            with self.subTest(shape=shape):
                pixels = rng.integers(0, 2, shape, dtype=np.uint8)
                if len(shape) == 3:
                    pixels.fill(0)
                Image.fromarray(pixels).save(self.input)
                started = perf_counter()
                with self.assertRaisesRegex(ValueError, "No complete watermark"):
                    extract(self.input)
                self.assertLess(perf_counter() - started, 1)

    def test_rejects_sparse_marked_rows(self):
        Image.new("L", (47, 2)).save(self.input)
        embed(self.input, "U", self.output)
        pixels = np.zeros((1000, 47), dtype=np.uint8)
        with Image.open(self.output) as image:
            pixels[499:501] = np.asarray(image)
        Image.fromarray(pixels).save(self.input)
        with self.assertRaisesRegex(ValueError, "No complete watermark"):
            extract(self.input)

    def test_legacy_rejects_sparse_marked_rows(self):
        marker = "1110001"
        frame = marker + f"{ord('B'):07b}"
        pixels = np.zeros((1000, 56), dtype=np.uint8)
        pixels[499:501] = np.array(list(frame * 4), dtype=np.uint8)
        Image.fromarray(pixels).save(self.input)
        with self.assertRaisesRegex(ValueError, "No complete watermark"):
            extract(self.input, legacy_length=7, marker=marker)

    def test_wide_votes_are_batched(self):
        marker = b"11110001101011100110100100000001"
        frame = (ROOT / "tests/frame-v1.txt").read_bytes().splitlines()[0]
        rows = np.resize(np.frombuffer(frame, dtype=np.uint8) - 48, (2, 47 * 3000))
        with patch("repetitiveink.np.bincount", wraps=np.bincount) as bincount:
            self.assertEqual(_vote(rows, len(frame), marker), (frame, 1))
        self.assertGreater(bincount.call_count, 2)
        self.assertLessEqual(max(call.args[0].size for call in bincount.call_args_list), 65536)

    def test_cli_embed_and_custom_legacy_marker(self):
        Image.new("L", (64, 16)).save(self.input)
        command = [sys.executable, "-m", "repetitiveink"]
        subprocess.run([*command, "embed", self.input, " U ", self.output], check=True)
        decoded = subprocess.check_output([*command, "extract", self.output], text=True)
        self.assertEqual(decoded, " U \n")
        marker = "1110001"
        frame = marker + f"{ord('B'):07b}"
        pixels = np.tile([int(bit) for bit in frame], (8, 4)).astype(np.uint8)
        Image.fromarray(pixels).save(self.input)
        decoded = subprocess.check_output(
            [*command, "extract", self.input, "--legacy-length", "7", "--marker", marker],
            text=True,
        )
        self.assertEqual(decoded, "B\n")

    def test_benchmark_fails_lossless_mismatches_and_matlab_disagreement(self):
        benchmark = runpy.run_path(str(ROOT / "tools/benchmark.py"))
        main = benchmark["main"]
        cases = [("full.png", "U"), ("resize.png", "U")]
        for arguments, decoded, matlab, expected in (
            ([], "wrong", [], 1),
            (["--matlab"], "U", ["wrong", "exact"], 1),
            (["--matlab"], "U", ["exact", "no_watermark"], 0),
        ):
            with (self.subTest(arguments=arguments, matlab=matlab),
                  patch.dict(main.__globals__, {
                      "fixtures": lambda _: cases,
                      "extract": lambda _: decoded,
                      "matlab_results": lambda *_: matlab,
                  }),
                  patch.object(sys, "argv", ["benchmark.py", *arguments]),
                  patch.object(sys, "stdout", io.StringIO())):
                self.assertEqual(main(), expected)

    def test_benchmark_checks_results_from_separate_matlab_run(self):
        command = [sys.executable, str(ROOT / "tools/benchmark.py")]
        folder = self.directory / "benchmark"
        subprocess.run([*command, "--prepare-matlab", folder], check=True)
        self.assertTrue((folder / "compare_extractors.m").is_file())
        report = subprocess.check_output(command, text=True)
        rows = list(csv.DictReader(io.StringIO(report)))
        results = [f"rink-bench {row['python']}\n" for row in rows]
        output = folder / "matlab.txt"
        for lines, expected in ((results, 0), (["rink-bench wrong\n", *results[1:]], 1),
                                (results[:-1], 1)):
            with self.subTest(expected=expected, lines=len(lines)):
                output.write_text("".join(lines))
                run = subprocess.run([*command, "--matlab-results", folder],
                                     capture_output=True, text=True)
                self.assertEqual(run.returncode, expected, run.stderr)
                if len(lines) < len(results):
                    self.assertIn("MATLAB did not report a result for every fixture", run.stderr)

    def test_rejects_oversized_dimensions_before_loading(self):
        with (patch.object(Image, "open") as opened,
              patch("repetitiveink.np.array") as array,
              self.assertRaisesRegex(ValueError, "supported dimensions")):
            image = opened.return_value.__enter__.return_value
            image.size = (1_000_001, 1)
            image.width, image.height = image.size
            extract(self.input)
        array.assert_not_called()

    def test_rejects_indexed_input(self):
        indexed = Image.new("P", (16, 16))
        indexed.putpalette([0, 0, 0, 255, 255, 255])
        indexed.save(self.input)
        with self.assertRaisesRegex(ValueError, "opaque 8-bit"):
            embed(self.input, "U", self.output)
        with self.assertRaisesRegex(ValueError, "opaque 8-bit"):
            extract(self.input)
