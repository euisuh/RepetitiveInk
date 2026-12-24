"""Python implementation of the RepetitiveInk frame format."""

import argparse
from collections import Counter
import re
from pathlib import Path

import numpy as np
from PIL import Image

SYNC = b"111100011010111001101001"
OVERHEAD = 40
MAX_PERIOD = OVERHEAD + 7 * 255
LOSSLESS = {".tif", ".tiff", ".png"}
BLIND_SEARCH_BITS = 4096
VOTE_BATCH = 65536
MIN_AGREEMENT = .85
DETECT_SAMPLES = 100_000
DETECT_THRESHOLD = .3  # LSB noise p scores about (1-2p)^2; unmarked images score near 0
PLANE_THRESHOLD = .9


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
        if max(image.size) > 1_000_000 or image.width * image.height > 32_000_000:
            raise ValueError("Image exceeds the supported dimensions")
        if image.mode not in {"L", "LA", "RGB", "RGBA"} or "transparency" in image.info:
            raise ValueError("Use an opaque 8-bit grayscale or RGB image")
        if image.format == "PNG":
            # Pillow can expose a 16-bit RGB PNG as RGB before decoding.
            position = image.fp.tell()
            image.fp.seek(24)  # IHDR bit depth
            depth = image.fp.read(1)
            image.fp.seek(position)
            if depth != b"\x08":
                raise ValueError("Use an opaque 8-bit grayscale or RGB image")
        if image.format == "TIFF" and any(
                depth != 8 for depth in image.tag_v2.get(258, (1,))):
            raise ValueError("Use an opaque 8-bit grayscale or RGB image")
        if image.mode in {"LA", "RGBA"}:
            if image.getchannel("A").getextrema() != (255, 255):
                raise ValueError("Use an opaque 8-bit grayscale or RGB image")
            image = image.convert(image.mode[:-1])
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


def _row_scores(rows, max_period):
    height, width = rows.shape
    max_offset = min(max_period - 1, width - 16)
    if height < 2 or max_offset < 0:
        return np.array([], dtype=int), np.array([])
    pairs = np.unique(np.linspace(0, height - 2, min(16, height - 1)).round().astype(int))
    offsets = np.arange(-max_offset, max_offset + 1)
    scores = []
    for offset in offsets:
        first, last = max(0, -offset), min(width, width - offset) - 1
        overlap = np.linspace(first, last, min(256, last - first + 1), dtype=int)
        scores.append(np.mean(rows[np.ix_(pairs, overlap + offset)] ==
                              rows[np.ix_(pairs + 1, overlap)]))
    return offsets, np.array(scores)


def _vote(rows, period, marker, correlations=None, budget=None):
    _, width = rows.shape
    exhaustive = correlations is not None
    offsets, scores = correlations if exhaustive else _row_scores(rows, period)
    eligible = np.abs(offsets) < period
    offsets, scores = offsets[eligible], scores[eligible]

    def read_votes(votes, total):
        zeros, ones = votes.reshape(period, 2).T
        frame = np.full(period, ord("?"), dtype=np.uint8)
        enough = zeros + ones >= 2
        frame[enough & (zeros > ones)] = ord("0")
        frame[enough & (ones > zeros)] = ord("1")
        return frame.tobytes(), np.maximum(zeros, ones).sum() / max(1, total)

    def accumulate(votes, sample, shift, origin=0):
        for left in range(0, width, VOTE_BATCH):
            right = min(left + VOTE_BATCH, width)
            columns = np.arange(left, right) + origin
            batch_size = VOTE_BATCH // len(columns)
            for first in range(0, len(sample), batch_size):
                batch = sample[first:first + batch_size, left:right]
                phase = (columns + np.arange(first, first + len(batch))[:, None] * shift) % period
                votes += np.bincount((phase * 2 + batch).ravel(), minlength=2 * period)

    def shifted(sample, shift):
        votes = np.zeros(2 * period, dtype=np.int64)
        if budget is not None:
            if budget[0] < sample.size:
                return b"?" * period, 0
            budget[0] -= sample.size
        accumulate(votes, sample, shift)
        frame, agreement = read_votes(votes, sample.size)
        if exhaustive and agreement < MIN_AGREEMENT:
            return frame, 0
        markers = list(_starts(frame + frame[:len(marker) - 1], marker))
        if len(markers) == 1:
            start = markers[0]
            return frame[start:] + frame[:start], agreement
        return frame, 0

    shifts = []
    if scores.size and scores.max() >= MIN_AGREEMENT:
        phases = set(offsets[scores >= scores.max() - .01] % period)
        if len(phases) == 1:
            shifts.append(phases.pop())
    if exhaustive and width >= period and width % period not in shifts:
        shifts.append(width % period)
    best_frame, best_score = b"?" * period, 0
    if exhaustive and width < len(marker):
        shifts = []
    for shift in shifts:
        frame, agreement = shifted(rows, shift)
        if not exhaustive and agreement >= MIN_AGREEMENT:
            return frame, agreement
        if exhaustive and agreement > best_score and _decode(frame) is not None:
            best_frame, best_score = frame, agreement
            if agreement == 1:
                return frame, agreement

    if exhaustive and width < period + 15:
        sample_height = max(32, (4 * period + width - 1) // width)
        if width < len(marker):
            sample_height = min(sample_height, BLIND_SEARCH_BITS // width)
        sample = rows[:sample_height]
        sample_score, best_shift = 0, None
        for shift in range(period):
            if budget[0] < sample.size:
                break
            frame, score = shifted(sample, shift)
            if score > sample_score and _decode(frame) is not None:
                sample_score, best_shift = score, shift
                if score == 1:
                    break
        if best_shift is not None:
            frame, agreement = shifted(rows, best_shift)
            if agreement > best_score and _decode(frame) is not None:
                best_frame, best_score = frame, agreement
                if agreement == 1:
                    return frame, agreement

    if width < len(marker):
        return best_frame, best_score
    if exhaustive:
        if budget[0] < rows.size:
            return best_frame, best_score
        budget[0] -= rows.size
    votes = np.zeros(2 * period, dtype=np.int64)
    for row in rows:
        phases = {start % period for start in _starts((row + ord("0")).tobytes(), marker)}
        if len(phases) == 1:
            accumulate(votes, row[None, :], 0, -phases.pop())
    frame, agreement = read_votes(votes, rows.size)
    if exhaustive and (agreement < MIN_AGREEMENT or agreement <= best_score
                       or _decode(frame) is None):
        return best_frame, best_score
    return frame, agreement


def _correlation(bits, lag):
    a, b = bits[lag:], bits[:-lag]
    denom = np.sqrt(np.dot(a, a) * np.dot(b, b))
    return np.dot(a, b) / denom if denom > 1e-9 else 0.0


def detect(input_path):
    """Find a repeating LSB stream without decoding it.

    Returns (lag, score): the lag in raveled samples whose mean-centered LSBs
    correlate best with themselves (Pearson, -1..1). Unmarked images score near
    0, a repeated frame near 1. Flat LSBs (constant planes) return (0, 0.0)
    because correlation is undefined. On crops the lag is not a frame period
    (row breaks create stride lags); only the score is reliable. A chi-square
    pairs-of-values test does not work here: the frame is not bit-balanced.
    Image content that repeats (gradients, identical rows) also repeats the
    LSBs, so a result needs a SYNC hit in the LSB stream and a second-lowest
    bit plane that does not repeat at the same lag; otherwise (0, 0.0). The SYNC
    hit is skipped when a row holds fewer than 24 samples (it cannot fit).
    The lag is the smallest one within 0.02 of the best score, not a multiple.
    """
    pixels = _pixels(input_path)
    row_samples = pixels.size // pixels.shape[0]
    samples = pixels.ravel()[:DETECT_SAMPLES]
    bits = (samples & 1).astype(np.float64)
    lags = range(OVERHEAD + 7, min(MAX_PERIOD, bits.size // 2) + 1)
    if not lags:
        raise ValueError("Image too small to test for repetition")
    raw = bits.astype(np.uint8) + ord("0")
    bits -= bits.mean()
    if np.dot(bits, bits) < 1e-9:
        return 0, 0.0
    scores = [_correlation(bits, lag) for lag in lags]
    best = int(np.argmax(np.array(scores) >= max(scores) - .02))
    lag, score = lags[best], float(scores[best])
    if score >= DETECT_THRESHOLD:
        plane = ((samples >> 1) & 1).astype(np.float64)
        plane -= plane.mean()
        if ((row_samples >= 24 and SYNC not in raw.tobytes())
                or _correlation(plane, lag) >= PLANE_THRESHOLD):
            return 0, 0.0
    return lag, score


def extract(input_path, legacy_length=None, marker="1010101"):
    """Recover text, optionally using the original marker and payload bit count."""
    pixels = _pixels(input_path)
    rows = (pixels & 1).reshape(pixels.shape[0], -1)
    if legacy_length is not None:
        if legacy_length <= 0 or legacy_length % 7 or not re.fullmatch("[01]+", marker):
            raise ValueError("Legacy text needs a positive multiple of seven bits and a binary marker")
        marker = marker.encode("ascii")
        period = legacy_length + len(marker)
        if len(marker) < period <= rows.size:
            frame, agreement = _vote(rows, period, marker)
            payload = frame[len(marker):]
            markers = list(_starts(frame + frame[:len(marker) - 1], marker))
            if agreement >= MIN_AGREEMENT and markers == [0] and payload.strip(b"?"):
                return "".join("?" if b"?" in bits else chr(int(bits, 2))
                               for bits in (payload[i:i + 7] for i in range(0, len(payload), 7)))
    else:
        if rows.min() == rows.max():
            raise ValueError("No complete watermark passed validation")
        bits = rows + ord("0")
        text = _exact_text(bits.tobytes())
        if text is not None:
            return text
        hits = Counter()
        for row in bits:
            row = row.tobytes()
            for start in _starts(row, SYNC):
                if start + 32 <= len(row):
                    hits[int(row[start + 24:start + 32], 2)] += 1
        max_count = min(255, (rows.size // 2 - OVERHEAD) // 7)
        lengths = [count for count, _ in hits.most_common() if 1 <= count <= max_count]
        if not lengths and rows.shape[1] < 32:
            lengths = range(1, max_count + 1)
        best_text, best_agreement = None, 0
        # shortcut: finite search can miss a late candidate, raise the budget if recovery requires it.
        budget = [2_000_000 + 8 * rows.size]
        correlations = _row_scores(rows, OVERHEAD + 7 * max(lengths)) if lengths else None
        for count in lengths:
            if budget[0] < rows.size:
                break
            period = OVERHEAD + 7 * count
            frame, agreement = _vote(rows, period, SYNC + f"{count:08b}".encode(), correlations, budget)
            if agreement > best_agreement:
                text = _decode(frame)
                if text is not None:
                    best_text, best_agreement = text, agreement
                    if agreement == 1:
                        break
        if best_text is not None:
            return best_text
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
    reader.add_argument("--marker")
    scanner = commands.add_parser("detect", help="Report whether the LSBs repeat like an embedded frame")
    scanner.add_argument("input")
    reader.add_argument("--raw", action="store_true", help="Print ASCII control characters verbatim")
    args = parser.parse_args()
    if args.command == "extract" and args.legacy_length is None and args.marker is not None:
        parser.error("--marker requires --legacy-length")
    try:
        if args.command == "embed":
            embed(args.input, args.text, args.output)
        elif args.command == "detect":
            lag, match = detect(args.input)
            found = match >= DETECT_THRESHOLD
            print(f"lag={lag} score={match:.3f} "
                  + ("repeating LSB stream" if found else "no repeating LSB stream"))
            if not found:
                parser.exit(2)
        else:
            text = extract(args.input, args.legacy_length, args.marker or "1010101")
            print(text if args.raw else re.sub(r"[\x00-\x1f\x7f]",
                                               lambda match: f"\\x{ord(match[0]):02x}", text))
    except (OSError, ValueError, Image.DecompressionBombError) as error:
        parser.exit(1, f"rink: {error}\n")
