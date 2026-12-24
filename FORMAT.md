# RepetitiveInk frame v1

Embedding repeats a binary frame through the least-significant bits of 8-bit
image samples. Samples run left to right, then top to bottom. A color pixel
contributes red, green, then blue. A grayscale pixel contributes one sample.
Alpha is excluded. The stream can end partway through a repetition.

| Field | Encoding |
| --- | --- |
| Sync | `111100011010111001101001` (24 bits) |
| Length | Unsigned ASCII character count, 1–255 (8 bits) |
| Text | One 7-bit value for each ASCII character |
| CRC | CRC-8 over the length and text bits (8 bits) |

Write each field most significant bit first. The CRC register starts at zero.
For each input bit, XOR it with the register's high bit, shift the register
left by one, and keep the low eight bits. XOR with `0x07` if the feedback bit
was 1. There is no reflection or final XOR. The period is `40 + 7 * length`
channel samples. Embedding requires room for one full frame, and the sync and
length together must be unique within the circular frame.

## Input images

Accepted: 8-bit grayscale (`L`), RGB, and grayscale or RGB with an alpha
channel that is 255 everywhere (`LA`, `RGBA`); alpha is dropped. Rejected:
indexed, 16-bit, any non-opaque alpha, and PNG `tRNS` transparency.
Python and MATLAB follow this rule, except that MATLAB cannot read an
opaque RGBA TIFF. Dimensions are capped at 1,000,000 per side and 32 million
pixels. The Python tests cover `L`, `LA`, `RGB` and `RGBA`.

## Decoder parameters

Python (`python/repetitiveink/__init__.py`), the browser (`demo/frame.ts`) and
MATLAB (`private/voteFrame.m`, `extractText.m`) must use these values. Each
language has a test that checks its source against this table.

| Parameter | Value |
| --- | --- |
| Minimum agreement | 0.85 |
| Work budget | `2000000 + 8 * samples` |
| Blind-search sample bits (crop narrower than the header) | 4096 |
| Vote batch size | 65536 |

## Recovery

1. Check for an exact periodic stream containing a CRC-valid frame. A single
   complete frame can pass this check. Exact repetition takes precedence
   over candidate headers found inside a payload.
2. For voting, require a candidate period no larger than half the available
   channel samples. Rank observed lengths by header frequency. The browser
   can also prioritize the period it just embedded.
3. A rectangular crop retains the original stride between row starts.
   The frame phase advances by that stride modulo the period. The browser
   uses the known source width for crops made in the demo. Python, MATLAB and
   the browser (when the source width is unknown) estimate the shift from
   adjacent rows. For narrow crops they can test shift
   and length on a sample, then confirm with all rows. Rows with unambiguous
   headers can also identify their own phase.
4. Vote at each position and require at least two observations with a clear
   majority. A candidate needs a unique header, at least 85% agreement across
   the crop, and a valid CRC. Unmatched rows contribute to the denominator.
   Search stops when the work budget runs out.

## Detection

Only Python's `detect` is normative; MATLAB `detectPeriod` is a per-row
heuristic and may disagree. `detect` takes the lowest bit of the first 100000
raveled samples, tests lags from 47 to 1825, and picks the lag with the
highest mean-centered correlation (the smallest lag within 0.02 of the best,
so a multiple of the period is not reported). A score of at least 0.3 counts as
a stream (LSB noise rate p scores about (1-2p)^2, unmarked images near 0). It
needs a `SYNC` hit in the LSB stream (skipped when a row holds fewer than 24
samples) and the second-lowest bit plane must not correlate at 0.9 or more at
that lag (otherwise image content such as
a gradient or repeated rows is repeating, not a watermark). Rejected images
return `(0, 0.0)`.

Legacy extraction takes the marker and payload length from the caller.
It also measures agreement across the whole crop and can return unknown
positions when an image preserves only part of the legacy payload.

## Conformance fixtures

The first two lines of [frame-v1.txt](tests/frame-v1.txt) encode `U` and
` U `. The third line is a rejected 10-by-3 RGB crop of `U` with a source
width of 11 pixels. Its 90 observations are below the 94 required for voting.

[frames.json](tests/fixtures/frames.json) gives dimensions, source widths,
and expected text for the shared crop fixtures. A null value means extraction
must reject the image. Each matching `.bits` file packs row-major RGB bits
most significant bit first. Ignore padding bits at the end. After installing
the Python package, regenerate them with `python tools/generate_fixtures.py`.
