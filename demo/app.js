import { coverage, embed, extract } from "./frame.js";

const get = id => document.getElementById(id);
const canvas = get("image");
const context = canvas.getContext("2d", { willReadFrequently: true });
const preview = get("preview");
const selection = get("selection");
const status = get("status");
const result = get("result");
const summary = get("summary");
const positions = get("positions");
const fields = ["x", "y", "width", "height"].map(get);
let original;
let period = 0;
let origin;

function setCrop(...values) {
    fields.forEach((field, index) => { field.value = values[index]; });
}

function readCrop(decode) {
    const [x, y, width, height] = fields.map(field => field.valueAsNumber);
    if (![x, y, width, height].every(Number.isInteger) || x < 0 || y < 0 ||
        width < 1 || height < 1 || x + width > canvas.width || y + height > canvas.height) {
        selection.hidden = true;
        result.textContent = "Enter a crop within the image.";
        summary.textContent = "";
        positions.replaceChildren();
        return;
    }
    Object.assign(selection.style, {
        left: `${100 * x / canvas.width}%`, top: `${100 * y / canvas.height}%`,
        width: `${100 * width / canvas.width}%`, height: `${100 * height / canvas.height}%`,
    });
    selection.hidden = false;
    if (!decode) return;

    const crop = context.getImageData(x, y, width, height);
    const text = extract(crop, canvas.width, period);
    result.textContent = text === null ? "No complete frame recovered. Crops under 32 pixels wide need the CLI: rink extract." : `Recovered ${JSON.stringify(text)}`;
    if (period) {
        const counts = coverage(period, canvas.width, { x, y, width, height });
        const covered = counts.filter(count => count > 0).length;
        const repeated = counts.filter(count => count > 1).length;
        summary.textContent = `${covered} of ${period} frame bits covered · ${repeated} seen at least twice`;
        positions.replaceChildren(...Array.from(counts, count => {
            const bit = document.createElement("span");
            if (count) bit.className = count > 1 ? "repeated" : "seen";
            return bit;
        }));
    } else {
        summary.textContent = "";
        positions.replaceChildren();
    }
}

async function load(blob) {
    const image = await createImageBitmap(blob, { colorSpaceConversion: "none", premultiplyAlpha: "none" });
    try {
        if (image.width * image.height > 4_000_000 || Math.max(image.width, image.height) > 8192) {
            throw new Error("Choose an image up to 4 megapixels and 8192 pixels per side.");
        }
        canvas.width = image.width;
        canvas.height = image.height;
        context.drawImage(image, 0, 0);
        original = context.getImageData(0, 0, canvas.width, canvas.height);
        period = 0;
        get("download").disabled = true;
        get("mark").disabled = false;
        get("crop").disabled = false;
        setCrop(0, 0, canvas.width, canvas.height);
        status.textContent = `${canvas.width} × ${canvas.height} pixels`;
        readCrop(true);
    } finally {
        image.close();
    }
}

get("file").addEventListener("change", async event => {
    if (!event.target.files.length) return;
    try {
        await load(event.target.files[0]);
    } catch (error) {
        status.textContent = error.message;
    }
});
get("embed").addEventListener("submit", event => {
    event.preventDefault();
    if (!original) return;
    try {
        const marked = new ImageData(original.data.slice(), original.width, original.height);
        period = embed(marked, get("message").value);
        context.putImageData(marked, 0, 0);
        const readback = context.getImageData(0, 0, marked.width, marked.height).data;
        if (readback.some((value, index) => value !== marked.data[index])) {
            period = 0;
            get("download").disabled = true;
            status.textContent = "Browser altered pixel data (canvas privacy protection); results unreliable.";
            readCrop(true);
            return;
        }
        get("download").disabled = false;
        status.textContent = `Embedded a ${period}-bit frame. Drag on the image to try a crop.`;
        readCrop(true);
    } catch (error) {
        status.textContent = error.message;
    }
});
get("download").addEventListener("click", () => canvas.toBlob(blob => {
    if (!blob) return;
    const link = document.createElement("a");
    link.href = URL.createObjectURL(blob);
    link.download = "marked.png";
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href), 1000);
}, "image/png"));
get("crop").addEventListener("change", () => readCrop(true));

function point(event) {
    const bounds = preview.getBoundingClientRect();
    return [
        Math.max(0, Math.min(canvas.width - 1, Math.floor((event.clientX - bounds.left) * canvas.width / bounds.width))),
        Math.max(0, Math.min(canvas.height - 1, Math.floor((event.clientY - bounds.top) * canvas.height / bounds.height))),
    ];
}
preview.addEventListener("pointerdown", event => {
    if (!original || !event.isPrimary || event.button !== 0) return;
    origin = point(event);
    preview.setPointerCapture(event.pointerId);
});
function drag(event, done) {
    if (!origin || !event.isPrimary) return;
    const [x, y] = point(event);
    setCrop(Math.min(x, origin[0]), Math.min(y, origin[1]), Math.abs(x - origin[0]) + 1, Math.abs(y - origin[1]) + 1);
    if (done) origin = undefined;
    readCrop(done);
}
preview.addEventListener("pointermove", event => drag(event, false));
preview.addEventListener("pointerup", event => drag(event, true));
preview.addEventListener("pointercancel", () => { origin = undefined; readCrop(true); });

fetch("./sample.jpg").then(response => {
    if (!response.ok) throw new Error("Sample unavailable.");
    return response.blob();
}).then(blob => { if (!original) return load(blob); }).catch(() => {
    if (!original) status.textContent = "Choose an image to begin.";
});
