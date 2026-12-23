# RepetitiveInk

[![MATLAB tests](https://github.com/euisuh/RepetitiveInk/actions/workflows/matlab.yml/badge.svg)](https://github.com/euisuh/RepetitiveInk/actions/workflows/matlab.yml)

RepetitiveInk hides text in the least significant bits of an image by repeating
a frame that contains a sync word, the message length, and a CRC-8 checksum.
The decoder estimates the row-to-row shift and combines fragments into a
complete frame. The sample watermark has a regression case for a lossless
crop retaining 5% of the original width and height.

![cover](cover.jpg)

## Run

Run from the repository root with MATLAB R2017b or later. No additional
toolboxes are required. GNU Octave is unsupported. CI uses MATLAB R2024b.
On releases without `matlab -batch`, run the MATLAB commands directly in the
Command Window.

```matlab
processor = embedText('assets/input_image.tif', 'Watermark and Copyright by Euisuh John Jeong', 'marked.png');
processor.saveCrop('cropped.png', 0.25);
disp(extractText('cropped.png'));
% Watermark and Copyright by Euisuh John Jeong
```

Inputs are 8-bit RGB or grayscale images without palettes or transparency. Text can contain 1–255 ASCII
characters, including leading and trailing spaces. Save marked images as TIFF
or PNG. The image must fit at least one frame.

Run `main` to generate full-size and cropped TIFFs under `results/` and plot
save the 50% crop autocorrelation plot as `results/period.png`. Detection
mean-centers numeric LSBs per
row and computes normalized autocorrelation using only within-row pairs. It
reports the first strong positive peak (348 bits for the demo's new frame).
The committed 50% legacy crop peaks at 315 bits.

## How it works

```mermaid
flowchart LR
    A[Repeat text frame in image LSBs] --> B[Crop image]
    B --> C[Find sync and length]
    C --> D[Estimate shift and vote across rows]
    D --> E[Validate CRC-8 and recover text]
```

The text API writes this bit sequence in row, column, channel order, with
the most significant bit first in each field.

| Field | Encoding |
| --- | --- |
| Sync | `111100011010111001101001` |
| Length | 8-bit ASCII character count |
| Payload | 7 bits per ASCII character |
| Checksum | CRC-8 over the length and payload bits, polynomial `0x07`, initial and final XOR values zero, no reflection |

An exact stream starting at the first bit takes precedence. For crops,
extraction looks for sync and length, estimates how much the frame shifts
between adjacent rows, then votes at each frame position. It can use rows
whose sync is outside the crop. When the row shift is ambiguous, it votes
using rows whose sync identifies their phase. The decoded frame must agree
with its length and checksum. Embedding rejects duplicate sync-plus-length
headers in a repeated frame. A missing, invalid, or ambiguous frame raises
`RepetitiveInk:NoWatermark`.

The committed TIFFs use the original 7-bit marker and have no length or
checksum. Decode them with the known payload length:

```matlab
text = wm2Char(extractWatermark('assets/output5.tif', 308, '1010101'));
```

The legacy decoder requires agreement between repeated observations. Bits with
insufficient observations or tied votes become `?`, and any character
containing an unknown bit becomes `?`. Use the framed API for new text.

## Crop results

The regression suite checks exact recovery of
`Watermark and Copyright by Euisuh John Jeong` at these crop sizes, both from
the committed legacy TIFFs and from freshly embedded text frames.

| Width and height kept | Crop size | Legacy TIFF | Text frame |
| --- | --- | --- | --- |
| 100% | 960 × 600 | Exact | Exact |
| 50% | 480 × 300 | Exact | Exact |
| 25% | 240 × 150 | Exact | Exact |
| 10% | 96 × 60 | Exact | Exact |
| 5% | 48 × 30 | Exact | Exact |

Run `robustness` for the seeded distortion benchmark. It samples five crop
offsets per size down to 1% of the original width and height. Each crop is
tested clean, with independent LSB flips at 0.1%, 1%, and 5%, and with 10% of
rows and columns randomly deleted. The exact recovery plot is saved as
`results/robustness.png`. The per-trial data in
`results/robustness_results.csv` includes exact recovery and character accuracy
(one minus normalized edit distance, clipped at zero). CI uploads both
plots and the CSV in the `watermark-plots` artifact for each successful
[MATLAB CI run](https://github.com/euisuh/RepetitiveInk/actions/workflows/matlab.yml).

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
```

GitHub Actions runs the same test suite on pushes to `main` and on pull requests.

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
