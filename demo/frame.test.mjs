import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { coverage, embed, extract } from "../dist/demo/frame.js";

function image(width, height) {
    const data = new Uint8ClampedArray(width * height * 4);
    for (let index = 3; index < data.length; index += 4) data[index] = 255;
    return { width, height, data };
}

test("uses the shared v1 vectors in RGB channel order", () => {
    const vectors = readFileSync(new URL("../tests/frame-v1.txt", import.meta.url), "utf8").trim().split(/\r?\n/);
    for (const [index, text] of ["U", " U "].entries()) {
        const pixels = image(Math.ceil(vectors[index].length / 3), 1);
        embed(pixels, text);
        const bits = [...pixels.data].filter((_, channel) => channel % 4 !== 3).join("");
        assert.equal(bits.slice(0, vectors[index].length), vectors[index]);
        assert.equal(extract(pixels), text);
    }
});

test("checks coverage, narrow crop recovery and CRC", () => {
    const source = image(401, 100);
    const period = embed(source, "Hello world");
    const crop = { x: 3, y: 7, width: 7, height: 93 };
    const cropped = image(crop.width, crop.height);
    for (let row = 0; row < crop.height; row++) {
        const start = ((row + crop.y) * source.width + crop.x) * 4;
        cropped.data.set(source.data.subarray(start, start + crop.width * 4), row * crop.width * 4);
    }
    assert.ok(coverage(period, source.width, crop).every(count => count > 1));
    assert.equal(extract(cropped, source.width), "Hello world");
    assert.equal(extract(image(32, 32)), null);
    const corrupt = image(47, 1);
    embed(corrupt, "U");
    for (let bit = 46; bit < 141; bit += 47) corrupt.data[bit + Math.floor(bit / 3)] ^= 1;
    assert.equal(extract(corrupt), null);
});

test("decodes shared noisy and narrow crops and rejects a bad CRC", () => {
    const folder = new URL("../tests/fixtures/", import.meta.url);
    const cases = JSON.parse(readFileSync(new URL("frames.json", folder), "utf8"));
    for (const { name, width, height, sourceWidth, text } of cases) {
        const packed = readFileSync(new URL(name + ".bits", folder));
        const pixels = image(width, height);
        for (let bit = 0; bit < 3 * width * height; bit++) {
            pixels.data[bit + Math.floor(bit / 3)] = (packed[bit >> 3] >> (7 - bit % 8)) & 1;
        }
        assert.equal(extract(pixels, sourceWidth), text, name);
    }
});

test("recovers noisy crops when the source width is unknown", () => {
    const folder = new URL("../tests/fixtures/", import.meta.url);
    const cases = JSON.parse(readFileSync(new URL("frames.json", folder), "utf8"));
    for (const { name, width, height, text } of cases.filter(c => c.name.startsWith("crop-noise"))) {
        const packed = readFileSync(new URL(name + ".bits", folder));
        const pixels = image(width, height);
        for (let bit = 0; bit < 3 * width * height; bit++) {
            pixels.data[bit + Math.floor(bit / 3)] = (packed[bit >> 3] >> (7 - bit % 8)) & 1;
        }
        assert.equal(extract(pixels), text, name);
    }
});

test("rejects crop voting below two frames while allowing an exact single frame", () => {
    const vectors = readFileSync(new URL("../tests/frame-v1.txt", import.meta.url), "utf8").trim().split(/\r?\n/);
    const crop = image(10, 3);
    for (const [bit, value] of [...vectors[2]].entries()) {
        crop.data[bit + Math.floor(bit / 3)] = Number(value);
    }
    assert.equal(extract(crop, 11), null);
    const full = image(16, 1);
    embed(full, "U");
    assert.equal(extract(full), "U");
});

test("uses the known period when a 33-bit row contains no header", () => {
    const source = image(401, 100);
    const period = embed(source, "Hello world");
    const cropped = image(11, 100);
    for (let row = 0; row < cropped.height; row++) {
        const start = (row * source.width + 3) * 4;
        cropped.data.set(source.data.subarray(start, start + cropped.width * 4), row * cropped.width * 4);
    }
    assert.equal(extract(cropped, source.width, period), "Hello world");
});

test("decoder constants match the FORMAT.md table", () => {
    const format = readFileSync(new URL("../FORMAT.md", import.meta.url), "utf8");
    const source = readFileSync(new URL("../demo/frame.ts", import.meta.url), "utf8");
    assert.match(format, /\| Minimum agreement \| 0\.85 \|/);
    assert.match(format, /\| Work budget \| `2000000 \+ 8 \* samples` \|/);
    assert.ok(source.includes("matches / size < 0.85"));
    assert.ok(source.includes("2_000_000 + 8 * size"));
});

test("narrow crop with unknown source width is not decoded (CLI-only, README)", () => {
    const folder = new URL("../tests/fixtures/", import.meta.url);
    const { width, height, text } = JSON.parse(readFileSync(new URL("frames.json", folder), "utf8"))
        .find(c => c.name === "narrow-tall");
    const packed = readFileSync(new URL("narrow-tall.bits", folder));
    const pixels = image(width, height);
    for (let bit = 0; bit < 3 * width * height; bit++) {
        pixels.data[bit + Math.floor(bit / 3)] = (packed[bit >> 3] >> (7 - bit % 8)) & 1;
    }
    assert.equal(extract(pixels), null);
    assert.equal(extract(pixels, 401), text);
});
