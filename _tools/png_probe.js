// Замер непрозрачных пикселей: старые спрайты 32×32 vs кадры атласа v2 48×48.
// Запуск: node png_probe.js
const fs = require("fs");
const path = require("path");
const zlib = require("zlib");

function decodePng(file) {
  const buf = fs.readFileSync(file);
  if (buf.readUInt32BE(0) !== 0x89504e47) throw new Error("not png: " + file);
  let off = 8;
  let width = 0, height = 0, bitDepth = 0, colorType = 0;
  const idat = [];
  while (off < buf.length) {
    const len = buf.readUInt32BE(off);
    const type = buf.toString("ascii", off + 4, off + 8);
    const data = buf.subarray(off + 8, off + 8 + len);
    if (type === "IHDR") {
      width = data.readUInt32BE(0);
      height = data.readUInt32BE(4);
      bitDepth = data[8];
      colorType = data[9];
    } else if (type === "IDAT") {
      idat.push(data);
    } else if (type === "IEND") {
      break;
    }
    off += 12 + len;
  }
  if (bitDepth !== 8 || colorType !== 6) {
    throw new Error(`${file}: unsupported png (depth=${bitDepth}, color=${colorType})`);
  }
  const raw = zlib.inflateSync(Buffer.concat(idat));
  const bpp = 4;
  const stride = width * bpp;
  const out = Buffer.alloc(height * stride);
  let p = 0;
  for (let y = 0; y < height; y++) {
    const filter = raw[p++];
    const row = raw.subarray(p, p + stride);
    p += stride;
    const prev = y > 0 ? out.subarray((y - 1) * stride, y * stride) : null;
    const cur = out.subarray(y * stride, (y + 1) * stride);
    for (let x = 0; x < stride; x++) {
      const a = x >= bpp ? cur[x - bpp] : 0;
      const b = prev ? prev[x] : 0;
      const c = x >= bpp && prev ? prev[x - bpp] : 0;
      let v = row[x];
      switch (filter) {
        case 0: break;
        case 1: v = (v + a) & 0xff; break;
        case 2: v = (v + b) & 0xff; break;
        case 3: v = (v + ((a + b) >> 1)) & 0xff; break;
        case 4: {
          const pa = Math.abs(b - c), pb = Math.abs(a - c), pc = Math.abs(a + b - 2 * c);
          const pred = pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
          v = (v + pred) & 0xff;
          break;
        }
        default: throw new Error("filter " + filter);
      }
      cur[x] = v;
    }
  }
  return { width, height, data: out, stride };
}

// Габарит непрозрачных пикселей в области кадра.
function bbox(img, fx, fy, fw, fh) {
  let minX = Infinity, minY = Infinity, maxX = -1, maxY = -1;
  for (let y = fy; y < fy + fh; y++) {
    for (let x = fx; x < fx + fw; x++) {
      if (img.data[y * img.stride + x * 4 + 3] > 8) {
        if (x < minX) minX = x;
        if (y < minY) minY = y;
        if (x > maxX) maxX = x;
        if (y > maxY) maxY = y;
      }
    }
  }
  return maxX < 0 ? null : { w: maxX - minX + 1, h: maxY - minY + 1, minX, minY };
}

const base = "d:/Товер_Дефенс/товер-дефенс/assets_improved";
const atlas = JSON.parse(fs.readFileSync(path.join(base, "sprites_v2/units_v2_blue.json"), "utf8"));
const v2 = decodePng(path.join(base, "sprites_v2/units_v2_blue.png"));

console.log("=== Старые спрайты 32x32 (pixel_native/units) ===");
for (const name of ["militia", "swordsman", "archer", "spearman", "crossbowman", "light_cavalry", "heavy_cavalry"]) {
  const f = path.join(base, `pixel_native/units/${name}_blue.png`);
  if (!fs.existsSync(f)) { console.log(`${name}: нет файла`); continue; }
  const img = decodePng(f);
  const b = bbox(img, 0, 0, img.width, img.height);
  console.log(`${name}: ${img.width}x${img.height} фигура ${b.w}x${b.h} (y ${b.minY}..${b.minY + b.h - 1})`);
}

console.log("=== Атлас v2 48x48 (кадры) ===");
for (const key of ["militia/s/idle0", "swordsman/s/idle0", "spearman/s/idle0", "archer/s/idle0",
  "crossbowman/s/idle0", "light_cavalry/s/idle0", "heavy_cavalry/s/idle0",
  "militia/s/walk2", "heavy_cavalry/s/walk2", "militia/e/idle0", "militia/n/idle0",
  "militia/s/dead", "heavy_cavalry/s/dead"]) {
  const fr = atlas.frames[key];
  if (!fr) { console.log(`${key}: нет кадра`); continue; }
  const [x, y, w, h] = fr.frame;
  const b = bbox(v2, x, y, w, h);
  console.log(`${key}: rect=[${x},${y},${w},${h}] фигура ${b.w}x${b.h} (абс. x ${b.minX}, y ${b.minY}..${b.minY + b.h - 1})`);
}
