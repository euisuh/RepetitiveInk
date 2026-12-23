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
