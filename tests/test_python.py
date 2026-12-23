"""Verify the CLI's wire format against MATLAB's vectors and legacy TIFFs."""

from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np
from PIL import Image

from repetitiveink import embed, extract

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

    def test_rejects_indexed_input(self):
        indexed = Image.new("P", (16, 16))
        indexed.putpalette([0, 0, 0, 255, 255, 255])
        indexed.save(self.input)
        with self.assertRaisesRegex(ValueError, "opaque 8-bit"):
            embed(self.input, "U", self.output)
        with self.assertRaisesRegex(ValueError, "opaque 8-bit"):
            extract(self.input)
