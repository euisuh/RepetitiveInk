# RepetitiveInk

[![MATLAB tests](https://github.com/euisuh/RepetitiveInk/actions/workflows/matlab.yml/badge.svg)](https://github.com/euisuh/RepetitiveInk/actions/workflows/matlab.yml)

A MATLAB course project on least-significant-bit (LSB) watermarking. It repeats
a text frame across an image so that overlapping fragments from a lossless
crop can recover the text.

![cover](cover.jpg)

## Run

Use MATLAB with the repository root on the path. The demo and tests use base MATLAB.

```matlab
processor = embedText('assets/input_image.tif', 'Your text, including U', 'marked.png');
processor.saveCrop('cropped.png', 0.25);
text = extractText('cropped.png');
```

Use opaque 8-bit RGB or grayscale inputs. Indexed images are rejected. Images are limited to 32 megapixels and
1,000,000 pixels per side. Text can contain 1–255 ASCII
characters, including leading and trailing spaces. Save marked images as TIFF
or PNG. The image must fit at least one frame.

Run `main` to generate full-size and cropped TIFFs under `results/` and plot
the detected period in the 50% crop. Detection mean-centers numeric LSBs per
row and computes normalized autocorrelation using only within-row pairs. It
reports the first strong positive peak (348 bits for the demo's new frame).
The committed 50% legacy crop peaks at 315 bits.

## Frame and extraction

Frame v1 writes this bit sequence in row, column, channel order, with
the most significant bit first in each field.

| Field | Encoding |
| --- | --- |
| Sync | `111100011010111001101001` |
| Length | 8-bit ASCII character count |
| Payload | 7 bits per ASCII character |
| Checksum | CRC-8 over the length and payload bits, polynomial `0x07`, initial and final XOR values zero, no reflection |

Extraction first checks for an exact repetition across the full image stream.
For crops, it looks for sync and length, estimates the shift between rows,
then votes at each frame position. Row-shift scores are shared across length
candidates. Narrow crops can require testing every shift on a bounded row
sample. If the row is narrower than the 32-bit header, images with at most
4096 channel samples can also be searched for missing lengths. Crop voting has a shared search
budget, so hard cases may exhaust the search before a valid frame is found.
Uniform LSB streams are rejected early. When row
shifts do not resolve the frame, extraction votes using rows whose headers
identify their phase. It checks each proposed length and checksum, then
requires a crop candidate to explain at least 85% of all observed bits,
including rows without usable headers. Embedding
rejects a frame if its sync and length repeat
elsewhere in the frame, including across its end. A missing or invalid frame raises
`RepetitiveInk:NoWatermark`.

The committed TIFFs use the original 7-bit marker and have no length or
checksum. Decode them with the known payload length:

```matlab
text = wm2Char(extractWatermark('assets/output5.tif', 308, '1010101'));
```

The legacy decoder requires agreement between repeated observations. Bits with
insufficient observations or tied votes become `?`, and any character
containing an unknown bit becomes `?`. Use the framed API for new text.

## Python CLI

Install from this checkout with Python 3.11 or later. The package requires Pillow 13 or later to include the [TIFF decoding fix](https://github.com/advisories/GHSA-c6hw-5grf-ff96).

```sh
python -m pip install .
rink embed assets/input_image.tif "Your text, including U" marked.png
rink extract marked.png
rink extract assets/output5.tif --legacy-length 308
```

The Python CLI reads and writes the same framed format as MATLAB. Both test
suites use [frame v1 vectors](tests/frame-v1.txt), one binary frame per line
for `U` and ` U ` respectively, and decode the committed legacy TIFFs.
Use `--marker` when a legacy image uses a marker other than `1010101`.
Python returns ASCII text, so `--legacy-length` requires a multiple of seven.
MATLAB’s `extractWatermark` returns bits and accepts any positive bit count.
Use `python -m repetitiveink` as an alternative to `rink`. Extraction prints
ASCII control characters as hex escapes by default. Use `--raw` for verbatim
text.

## Crop results

The regression suite checks exact recovery of
`Watermark and Copyright by Euisuh John Jeong` at these crop sizes, both from
the committed legacy TIFFs and from freshly embedded text frames. These
results apply to this image and message. Recovery varies with image width,
text length, crop offset and the frame fragments that remain.

| Width and height kept | Crop size | Legacy TIFF | Text frame |
| --- | --- | --- | --- |
| 100% | 960 × 600 | Exact | Exact |
| 50% | 480 × 300 | Exact | Exact |
| 25% | 240 × 150 | Exact | Exact |
| 10% | 96 × 60 | Exact | Exact |
| 5% | 48 × 30 | Exact | Exact |

Run `robustness` to generate a crop accuracy curve in MATLAB and write its data
to `results/robustness_results.csv`. Accuracy is one minus character edit
distance divided by the original text length, clipped at zero.

## Interoperability benchmark

After installing the Python package, run from the checkout:

```sh
python tools/benchmark.py
python tools/benchmark.py --matlab > benchmark.csv
```

The benchmark feeds both extractors the same generated fixtures and reports
exact recovery, wrong text, or no watermark. It checks Python-embedded grayscale and RGB images, narrow and nested crops,
an RGB image with 10% seeded LSB flips, and a corrupted checksum. Any mismatch
on these fixtures exits nonzero. JPEG re-encoding and resizing are informational.
The second command requires MATLAB on `PATH` and runs in MATLAB CI.

## Browser demo

The GitHub Pages workflow builds a local-only demo for opaque RGB images.
Embed text, drag a crop or enter its coordinates, then inspect how many frame
positions are covered or repeated. Download the marked image as PNG for use
with Python or MATLAB. Crop recovery in the demo uses the original row width,
which is available when you crop inside the page. Use the Python or MATLAB
decoder for externally cropped files with an unknown original width.

To try locally with Node.js and Python:

```sh
npx --yes --package=typescript@5.9.3 tsc --strict --target ES2022 --module ES2022 --outDir dist/demo demo/frame.ts
node --test demo/frame.test.mjs
cp demo/index.html demo/app.js dist/demo/
cp assets/input_image.jpg dist/demo/sample.jpg
python -m http.server 8000 --directory dist/demo
```

Open `http://localhost:8000`. To publish from a fork, select **GitHub Actions**
as the Pages source and run the Browser demo workflow on `main`.

## Limitations

This is a steganography exercise. JPEG re-encoding, resizing, brightness
adjustments and noise can change the LSBs and destroy the watermark. The JPEGs
in `assets/` are previews. Use the reference TIFFs to test extraction. Even a
lossless crop can remove too much overlap or leave too few copies to recover
the complete text. The CRC checks accidental corruption. Anyone who can edit
the image can remove or replace the watermark.

## Tests

```sh
matlab -batch "assertSuccess(runtests('tests'))"
python -m pip wheel --no-deps --wheel-dir dist .
python -m pip install .
python -m unittest discover -s tests -p test_python.py
```

GitHub Actions runs MATLAB and Python 3.11/3.13 tests on pushes and pull requests.

## Sample images

Input, 960x600 RGB (`assets/input_image.tif`):

![input-image](assets/input_image.jpg)

LSB-marked output (`assets/output_lsb.tif`):

![output-lsb](assets/output_lsb.jpg)

MSB-marked output (`assets/output_msb.tiff`). Setting the most significant bit
changes pixel values by up to 128 (versus 1 for the LSB version):

![output-msb](assets/output_msb.jpg)

`output_lsb.tif` and `output_msb.tiff` come from an earlier version of the code
with a different watermark; the MSB variant is not in this repository and
`main.m` does not regenerate either file.

JPEG previews of the committed legacy crops:

| 50% (480x300) | 25% (240x150) | 10% (96x60) | 5% (48x30) |
| --- | --- | --- | --- |
| ![output-50](assets/output50.jpg) | ![output-25](assets/output25.jpg) | ![output-10](assets/output10.jpg) | ![output-5](assets/output5.jpg) |

## License

MIT. See [`LICENSE`](LICENSE).
