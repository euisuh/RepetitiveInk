# RepetitiveInk

> Early project (2024): MATLAB course project on least-significant-bit image watermarking. Kept for reference; not maintained.

A MATLAB course project that hides a text watermark in the least significant
bits of an image, repeating it across every pixel so it can still be read back
after the image is cropped.

![cover](cover.jpg)

## How it works

`WatermarkProcessor.m` holds the image and does the embedding; `main.m` runs the
whole experiment.

1. **Encode.** The watermark string is converted to 7-bit ASCII and prefixed with
   the marker `1010101`.
2. **Inject.** Walking pixels in row, column, channel order, each 8-bit value gets
   its least significant bit set to the next watermark bit. When the bits run out
   the sequence starts again, so the watermark repeats over the whole image.
3. **Crop.** The marked image is saved at full size and as centred crops keeping
   50%, 25%, 10% and 5% of the width and height (`output100.tif` ... `output5.tif`).
4. **Extract.** For each image row, LSBs are read until the marker appears, then
   the next watermark-length bits are collected. If a row ends mid-watermark the
   partial copy is kept. The longest copy found after a marker is joined with the
   longest run of bits seen before a marker (the tail of a cut-off copy), which
   lets a crop that never holds a full copy still recover the start and end of
   the text.
5. **Detect.** The last section of `main.m` autocorrelates the LSB stream of the
   50% crop (`xcorr`, `findpeaks`) and prints the spacing between peaks, which
   is the repetition period.

Input assumptions: an 8-bit RGB or grayscale TIFF (the sample is 960x600 RGB)
and a watermark of about 50 characters. Longer watermarks need larger crops to
survive, because each image row must hold a full copy.

## Requirements

- MATLAB (base functions only for inject/extract)
- Signal Processing Toolbox for the detection section (`xcorr`, `findpeaks`)

## Run

From the repository root in MATLAB:

```matlab
main
```

This reads `assets/input_image.tif`, writes `output100.tif`, `output50.tif`,
`output25.tif`, `output10.tif` and `output5.tif` to the current folder, prints
the watermark extracted from `output25.tif` with injection and extraction times,
and plots the autocorrelation of the 50% crop. To test another crop, change the
file name in the `extractWatermark(...)` call in `main.m`.

## Robustness

From the repository root in MATLAB:

```matlab
robustness
```

`robustness.m` injects the same watermark, saves centred crops keeping 100%,
50%, 25%, 10% and 5% of the width and height to temporary files, extracts from
each and writes `results/robustness_results.csv` with one row per crop:
character accuracy (1 - edit distance / 44, clipped at 0; 1.0 is exact
recovery) and the recovered text. The CSV is not committed; it exists only
after the script has been run. The extraction and decoding code it shares with
`main.m` lives in `extractWatermark.m` and `wm2Char.m`.

## Results

From the author's original run (machine not recorded; timings will differ).
Injected watermark: `Watermark and Copyright by Euisuh John Jeong` (44 characters,
315 bits with the marker). Injection took about 10 seconds.

| Image kept | Size | Extracted watermark | Extract time |
| --- | --- | --- | --- |
| 100% | 960x600 | full text | 0.04 s |
| 50% | 480x300 | full text | 0.02 s |
| 25% | 240x150 | full text | 0.02 s |
| 10% | 96x60 | `Watermark and Cop Euisuh John Jeong` | 0.4 s |
| 5% | 48x30 | `Watermarohn Jeong` | 0.1 s |

At 10% and 5% a row (288 and 144 bits) is shorter than one watermark copy, so
only the beginning and end are recovered: roughly 15-20 and 7-10 characters
from each side.

The committed `assets/output100.tif`, `output50.tif` and `output25.tif` contain
complete copies of the marker plus watermark in their LSBs (5485, 1114 and 215
copies respectively, counted in pixel order); `output10.tif` and `output5.tif`
contain none, as expected from the row lengths above.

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

Centred crops of the LSB-marked image produced by `main.m`:

| 50% (480x300) | 25% (240x150) | 10% (96x60) | 5% (48x30) |
| --- | --- | --- | --- |
| ![output-50](assets/output50.jpg) | ![output-25](assets/output25.jpg) | ![output-10](assets/output10.jpg) | ![output-5](assets/output5.jpg) |

## License

MIT. See [`LICENSE`](LICENSE).
