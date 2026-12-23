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

## Recovery

1. Check for an exact periodic stream containing a CRC-valid frame. A single
   complete frame can pass this check. Exact repetition takes precedence
   over candidate headers found inside a payload.
2. For voting, require a candidate period no larger than half the available
   channel samples. Rank observed lengths by header frequency. The browser
   can also prioritize the period it just embedded.
3. A rectangular crop retains the original stride between row starts.
   The frame phase advances by that stride modulo the period. The browser
   uses the known source width for crops made in the demo. Python and MATLAB
   estimate the shift from adjacent rows. For narrow crops they can test shift
   and length on a sample, then confirm with all rows. Rows with unambiguous
   headers can also identify their own phase.
4. Vote at each position and require at least two observations with a clear
   majority. A candidate needs a unique header, at least 85% agreement across
   the crop, and a valid CRC. Unmatched rows contribute to the denominator.
   Search stops when the work budget runs out.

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
