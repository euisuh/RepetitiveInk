"""Python implementation of the RepetitiveInk frame format."""

import argparse
import re
from pathlib import Path

import numpy as np
from PIL import Image

SYNC = b"111100011010111001101001"
OVERHEAD = 40
MAX_PERIOD = OVERHEAD + 7 * 255
LOSSLESS = {".tif", ".tiff", ".png"}


def _frame(text):
    if not 1 <= len(text) <= 255 or not text.isascii():
        raise ValueError("Text must contain 1 to 255 ASCII characters")
    body = f"{len(text):08b}" + "".join(f"{ord(char):07b}" for char in text)
    crc = 0
    for bit in body:
        feedback = (crc >> 7) ^ int(bit)
        crc = ((crc << 1) & 255) ^ (7 if feedback else 0)
    return SYNC + body.encode("ascii") + f"{crc:08b}".encode("ascii")


def _pixels(path):
    with Image.open(path) as image:
        if image.mode not in {"L", "RGB"} or "transparency" in image.info:
            raise ValueError("Use an opaque 8-bit grayscale or RGB image")
        return np.array(image)


def embed(input_path, text, output_path):
    """Embed a framed ASCII watermark and save it as PNG or TIFF."""
    frame = _frame(text)
    if list(_starts(frame + frame[:31], frame[:32])) != [0]:
        raise ValueError("Text frame header repeats within the frame")
    if Path(output_path).suffix.lower() not in LOSSLESS:
        raise ValueError("Output must be PNG or TIFF")
    pixels = _pixels(input_path)
    if pixels.size < len(frame):
        raise ValueError("Watermark too large for the image")
    bits = np.frombuffer(frame, dtype=np.uint8) - ord("0")
    pixels.flat = (pixels.ravel() & 254) | np.resize(bits, pixels.size)
    Image.fromarray(pixels).save(output_path)


def _starts(bits, marker):
    return (match.start() for match in re.finditer(b"(?=" + marker + b")", bits))


def _decode(frame):
    if b"?" in frame:
        return None
    text = "".join(chr(int(frame[start:start + 7], 2))
                   for start in range(32, len(frame) - 8, 7))
    return text if text and _frame(text) == frame else None


def _exact_text(stream):
    prefix = stream[:2 * MAX_PERIOD]
    for start in _starts(prefix[:MAX_PERIOD + len(SYNC) - 1], SYNC):
        header = prefix[start + 24:start + 32]
        if len(header) < 8:
            break
        count = int(header, 2)
        period = OVERHEAD + 7 * count
        if not count or start >= period or start + period > len(prefix):
            continue
        text = _decode(prefix[start:start + period])
        if text is not None and prefix[:-period] == prefix[period:]:
            return text if stream[:-period] == stream[period:] else None
    return None


def _vote(rows, period, marker, search_all=False):
    height, width = rows.shape
    columns = np.arange(width)
    pairs = np.unique(np.linspace(0, height - 2, min(16, height - 1)).round().astype(int))
    max_offset = min(period - 1, width - 16)
    offsets = range(-max_offset, max_offset + 1) if height >= 2 else ()
    scores = []
    for offset in offsets:
        overlap = columns[max(0, -offset):min(width, width - offset)]
        scores.append(np.mean(rows[np.ix_(pairs, overlap + offset)] ==
                              rows[np.ix_(pairs + 1, overlap)]))

    def read_votes(votes):
        zeros, ones = votes.reshape(period, 2).T
        frame = np.full(period, ord("?"), dtype=np.uint8)
        enough = zeros + ones >= 2
        frame[enough & (zeros > ones)] = ord("0")
        frame[enough & (ones > zeros)] = ord("1")
        return frame.tobytes(), np.maximum(zeros, ones).sum() / max(1, votes.sum())

    def shifted(sample, shift):
        phase = (columns + np.arange(len(sample))[:, None] * shift) % period
        votes = np.bincount((phase * 2 + sample).ravel(), minlength=2 * period)
        frame, agreement = read_votes(votes)
        markers = list(_starts(frame + frame[:len(marker) - 1], marker))
        if len(markers) == 1:
            start = markers[0]
            return frame[start:] + frame[:start], agreement
        return frame, 0

    if scores and max(scores) >= .85:
        best = max(scores)
        phases = {offset % period for offset, score in zip(offsets, scores)
                  if score >= best - .01}
        if len(phases) == 1:
            frame, agreement = shifted(rows, phases.pop())
            if agreement and (not search_all or b"?" not in frame):
                return frame, agreement

    if search_all and width < period + 15:
        sample = rows[:max(32, (4 * period + width - 1) // width)]
        best_score, best_shift = 0, None
        for shift in range(period):
            frame, score = shifted(sample, shift)
            if score > best_score and b"?" not in frame:
                best_score, best_shift = score, shift
        if best_shift is not None:
            frame, agreement = shifted(rows, best_shift)
            if agreement and b"?" not in frame:
                return frame, agreement

    votes = np.zeros(2 * period, dtype=np.int64)
    for row in rows:
        phases = {start % period for start in _starts((row + ord("0")).tobytes(), marker)}
        if len(phases) == 1:
            phase = (columns - phases.pop()) % period
            votes += np.bincount(phase * 2 + row, minlength=2 * period)
    return read_votes(votes)


def extract(input_path, legacy_length=None, marker="1010101"):
    """Recover text, optionally using the original marker and payload bit count."""
    pixels = _pixels(input_path)
    rows = (pixels & 1).reshape(pixels.shape[0], -1)
    if legacy_length is not None:
        if legacy_length <= 0 or legacy_length % 7 or not re.fullmatch("[01]+", marker):
            raise ValueError("Legacy text needs a positive multiple of seven bits and a binary marker")
        marker = marker.encode("ascii")
        period = legacy_length + len(marker)
        if period <= rows.size:
            frame, agreement = _vote(rows, period, marker)
            payload = frame[len(marker):]
            markers = list(_starts(frame + frame[:len(marker) - 1], marker))
            if agreement >= .85 and markers == [0] and payload.strip(b"?"):
                return "".join("?" if b"?" in bits else chr(int(bits, 2))
                               for bits in (payload[i:i + 7] for i in range(0, len(payload), 7)))
    else:
        bits = rows + ord("0")
        text = _exact_text(bits.tobytes())
        if text is not None:
            return text
        lengths = set()
        for row in bits:
            row = row.tobytes()
            for start in _starts(row, SYNC):
                if start + 32 <= len(row):
                    lengths.add(int(row[start + 24:start + 32], 2))
        for count in sorted(lengths - {0}):
            period = OVERHEAD + 7 * count
            if period <= rows.size:
                frame, _ = _vote(rows, period, SYNC + f"{count:08b}".encode(), True)
                text = _decode(frame)
                if text is not None:
                    return text
    raise ValueError("No complete watermark passed validation")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    writer = commands.add_parser("embed")
    writer.add_argument("input")
    writer.add_argument("text")
    writer.add_argument("output")
    reader = commands.add_parser("extract")
    reader.add_argument("input")
    reader.add_argument("--legacy-length", type=int, metavar="BITS")
    reader.add_argument("--marker", default="1010101")
    args = parser.parse_args()
    try:
        if args.command == "embed":
            embed(args.input, args.text, args.output)
        else:
            print(extract(args.input, args.legacy_length, args.marker))
    except (OSError, ValueError) as error:
        parser.exit(1, f"rink: {error}\n")
