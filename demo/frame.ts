const sync = "111100011010111001101001";
const binary = (value: number, width: number) => value.toString(2).padStart(width, "0");

type Pixels = Pick<ImageData, "width" | "height" | "data">;
export type Crop = { x: number; y: number; width: number; height: number };

function frame(text: string): string {
    if (!text.length || text.length > 255 || /[^\x00-\x7f]/.test(text)) {
        throw new Error("Enter 1–255 ASCII characters.");
    }
    const body = binary(text.length, 8) + Array.from(text, char => binary(char.charCodeAt(0), 7)).join("");
    let crc = 0;
    for (const bit of body) {
        const feedback = (crc >> 7) ^ Number(bit);
        crc = ((crc << 1) & 255) ^ (feedback ? 7 : 0);
    }
    return sync + body + binary(crc, 8);
}

export function embed(image: Pixels, text: string): number {
    const bits = frame(text);
    const header = bits.slice(0, 32);
    if ((bits + bits.slice(0, 31)).indexOf(header, 1) !== -1) {
        throw new Error("The frame header repeats. Try different text.");
    }
    if (image.width * image.height * 3 < bits.length) {
        throw new Error("The image is too small for this text.");
    }
    for (let index = 3; index < image.data.length; index += 4) {
        if (image.data[index] !== 255) throw new Error("Choose an opaque image.");
    }
    let position = 0;
    for (let index = 0; index < image.data.length; index += 4) {
        for (let channel = 0; channel < 3; channel++) {
            image.data[index + channel] = (image.data[index + channel] & 254) | Number(bits[position]);
            position = (position + 1) % bits.length;
        }
    }
    return bits.length;
}

export function coverage(period: number, sourceWidth: number, crop: Crop): Uint32Array {
    const counts = new Uint32Array(period);
    for (let row = crop.y; row < crop.y + crop.height; row++) {
        const start = ((row * sourceWidth + crop.x) * 3) % period;
        const width = crop.width * 3;
        for (let column = 0; column < width; column++) counts[(start + column) % period]++;
    }
    return counts;
}

export function extract(image: Pixels, sourceWidth = image.width, knownPeriod = 0): string | null {
    const width = image.width * 3;
    const stride = sourceWidth * 3;
    const size = width * image.height;
    const read = (index: number) => image.data[index + Math.floor(index / 3)] & 1;
    let budget = 2_000_000 + 8 * size;
    const hits = new Map<number, number>();
    const knownCount = (knownPeriod - 40) / 7;
    let window = 0;
    const header = parseInt(sync, 2);

    // Mirrors Python _row_scores: the offset where row r+1 matches row r best, mod period.
    const rowShift = (period: number): number | null => {
        const maxOffset = Math.min(period - 1, width - 16);
        if (image.height < 2 || maxOffset < 0) return null;
        const pairs = Math.min(16, image.height - 1);
        let top = 0;
        const scores = new Map<number, number>();
        for (let offset = -maxOffset; offset <= maxOffset; offset++) {
            const first = Math.max(0, -offset);
            const last = Math.min(width, width - offset) - 1;
            const samples = Math.min(256, last - first + 1);
            let equal = 0;
            let total = 0;
            for (let pair = 0; pair < pairs; pair++) {
                const row = pairs === 1 ? 0 : Math.round(pair * (image.height - 2) / (pairs - 1));
                for (let step = 0; step < samples; step++) {
                    const column = first + (samples === 1 ? 0 : Math.floor(step * (last - first) / (samples - 1)));
                    equal += Number(read(row * width + column + offset) === read((row + 1) * width + column));
                    total++;
                }
            }
            scores.set(offset, equal / total);
            top = Math.max(top, equal / total);
        }
        if (top < 0.85) return null;
        const phases = new Set<number>();
        for (const [offset, score] of scores) if (score >= top - 0.01) phases.add(((offset % period) + period) % period);
        return phases.size === 1 ? [...phases][0] : null;
    };

    // A full image can have a header crossing row boundaries.
    for (let index = 0; index < size; index++) {
        const column = index % width;
        if (stride !== width && !column) window = 0;
        window = ((window << 1) | read(index)) & 0xffffff;
        if (window !== header || index < 23 || index + 8 >= size ||
            (stride !== width && (column < 23 || column + 8 >= width))) continue;
        let count = 0;
        for (let bit = 1; bit <= 8; bit++) count = (count << 1) | read(index + bit);
        const start = index - 23;
        const period = 40 + 7 * count;
        if (!count) continue;
        if (stride === width && start < period && start + period <= size) {
            let bits = "";
            for (let bit = start; bit < start + period; bit++) bits += read(bit);
            const text = decode(bits);
            if (text !== null) {
                let bit = period;
                while (bit < size && read(bit) === read(bit - period)) bit++;
                if (bit === size) return text;
            }
        }
        if (period <= size / 2) hits.set(count, (hits.get(count) ?? 0) + 1);
    }
    const lengths: number[] = [];
    if (Number.isInteger(knownCount) && knownCount >= 1 && knownCount <= 255 && knownPeriod <= size / 2) {
        lengths.push(knownCount);
        hits.delete(knownCount);
    }
    const ranked = [...hits.entries()].sort((a, b) => b[1] - a[1]);
    lengths.push(...ranked.map(([count]) => count));
    if (!lengths.length && width < 32) {
        for (let count = 1; count <= 255 && 40 + 7 * count <= size / 2; count++) lengths.push(count);
    }
    let best: string | null = null;
    let agreement = 0;
    for (const count of lengths) {
        if (budget < size) break;
        const period = 40 + 7 * count;
        const marker = sync + binary(count, 8);
        const strides = [stride];
        // Unknown source width: estimate the per-row phase shift from adjacent rows.
        const shift = stride === width ? rowShift(period) : null;
        if (stride === width) budget -= 2 * period * 4096; // rowShift comparisons
        if (shift !== null && shift !== stride % period) strides.push(shift);
        for (const rowStride of strides) {
            budget -= size;
            const zeros = new Uint32Array(period);
            const ones = new Uint32Array(period);
            for (let row = 0; row < image.height; row++) {
                for (let column = 0; column < width; column++) {
                    const position = (row * rowStride + column) % period;
                    (read(row * width + column) ? ones : zeros)[position]++;
                }
            }
            let bits = "";
            let matches = 0;
            for (let position = 0; position < period; position++) {
                bits += zeros[position] + ones[position] < 2 || zeros[position] === ones[position]
                    ? "?" : Number(ones[position] > zeros[position]);
                matches += Math.max(ones[position], zeros[position]);
            }
            if (matches / size < 0.85 || matches <= agreement || bits.includes("?")) continue;
            const wrapped = bits + bits.slice(0, 31);
            const start = wrapped.indexOf(marker);
            if (start < 0 || wrapped.indexOf(marker, start + 1) >= 0) continue;
            const text = decode(bits.slice(start) + bits.slice(0, start));
            if (text !== null) {
                best = text;
                agreement = matches;
            }
        }
        if (agreement === size) break;
    }
    return best;
}

function decode(bits: string): string | null {
    let text = "";
    for (let bit = 32; bit < bits.length - 8; bit += 7) {
        text += String.fromCharCode(parseInt(bits.slice(bit, bit + 7), 2));
    }
    return frame(text) === bits ? text : null;
}
