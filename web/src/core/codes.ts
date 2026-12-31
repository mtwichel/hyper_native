/** Rows of modules, where true is dark. A barcode has one row. */
export type Code = readonly (readonly boolean[])[];

/** How many light modules must be around it for a scanner to find it. */
export const quietZone = { qr: 4, "code-128": 10 };
export type CodeKind = keyof typeof quietZone;

/** Undefined if the value doesn't fit in this kind of code. */
export function codeOf(kind: string, value: string): Code | undefined {
  if (!value) return undefined;
  return kind === "qr" ? qrCode(value) : kind === "code-128" ? code128(value) : undefined;
}

/** The dark parts, as many modules in one go as there are: `[x, y, width]`. */
export const barsOf = (code: Code) => code.flatMap((row, y) => {
  const bars: [x: number, y: number, width: number][] = [];
  row.forEach((isDark, x) => {
    if (!isDark) return;
    if (row[x - 1]) bars.at(-1)![2]++;
    else bars.push([x, y, 1]);
  });
  return bars;
});

// Code 128

/** The widths of the bars and gaps for each symbol but the last, six digits for each. */
const symbols = [
  "212222222122222221121223121322131222122213122312132212221213221312231212112232122132122231113222",
  "123122123221223211221132221231213212223112312131311222321122321221312212322112322211212123212321",
  "232121111323131123131321112313132113132311211313231113231311112133112331132131113123113321133121",
  "313121211331231131213113213311213131311123311321331121312113312311332111314111221411431111111224",
  "111422121124121421141122141221112214112412122114122411142112142211241211221114413111241112134111",
  "111242121142121241114212124112124211411212421112421211212141214121412121111143111341131141114113",
  "114311411113411311113141114131311141411131211412211214211232",
].join("");
const stop = "2331112";

/** Printable ASCII only. Pairs of digits take half the space. */
function code128(value: string): Code | undefined {
  if (!/^[ -~]{1,80}$/.test(value)) return undefined;
  const digitsAt = (index: number) => /^\d*/.exec(value.slice(index))![0].length;
  let isPairs = digitsAt(0) >= 4 || /^\d\d$/.test(value);
  const codes = [isPairs ? 105 : 104];
  for (let i = 0; i < value.length;) {
    const digits = digitsAt(i);
    if (isPairs && digits >= 2) {
      codes.push(Number(value.slice(i, i + 2)));
      i += 2;
    } else if (isPairs) {
      isPairs = false;
      codes.push(100);
    } else if (digits % 2 === 0 && (digits >= 6 || (digits >= 4 && i + digits === value.length))) {
      isPairs = true;
      codes.push(99);
    } else codes.push(value.charCodeAt(i++) - 32);
  }
  codes.push(codes.reduce((sum, code, index) => sum + code * Math.max(1, index)) % 103);
  const widths = codes.map((code) => symbols.slice(code * 6, code * 6 + 6)).join("") + stop;
  return [[...widths].flatMap((width, index) => Array<boolean>(Number(width)).fill(index % 2 === 0))];
}

// QR code, as in ISO/IEC 18004: the bytes of the text in UTF-8, with error correction level M.

/** For each version from 1: the error correction bytes in a block, and the number of blocks. */
const correction = [
  10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28, 28, 26, 26, 26,
  26, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28,
];
const blockCounts = [
  1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10, 11, 13, 14, 16,
  17, 17, 18, 20, 21, 23, 25, 26, 28, 29, 31, 33, 35, 37, 38, 40, 43, 45, 47, 49,
];

/** All bytes that a version has room for, with those for error correction. */
function capacity(version: number) {
  let modules = (16 * version + 128) * version + 64;
  if (version >= 2) {
    const marks = Math.floor(version / 7) + 2;
    modules -= (25 * marks - 10) * marks - 55;
    if (version >= 7) modules -= 36;
  }
  return Math.floor(modules / 8);
}

function qrCode(value: string): Code | undefined {
  const text = new TextEncoder().encode(value);
  for (let version = 1; version <= 40; version++) {
    const room = capacity(version) - correction[version - 1] * blockCounts[version - 1];
    const lengthBits = version < 10 ? 8 : 16;
    if (4 + lengthBits + text.length * 8 > room * 8) continue;
    const bits: number[] = [];
    const add = (value: number, count: number) => {
      for (let i = count - 1; i >= 0; i--) bits.push((value >> i) & 1);
    };
    add(4, 4);
    add(text.length, lengthBits);
    for (const byte of text) add(byte, 8);
    add(0, Math.min(4, room * 8 - bits.length));
    while (bits.length % 8) bits.push(0);
    const data = Array.from({ length: bits.length / 8 }, (_, i) => parseInt(bits.slice(i * 8, i * 8 + 8).join(""), 2));
    for (let i = 0; data.length < room; i++) data.push(i % 2 ? 0x11 : 0xec);
    return draw(version, withCorrection(version, data));
  }
  return undefined;
}

/** Splits the data into blocks, adds to each what repairs it, and takes a byte from each in turn. */
function withCorrection(version: number, data: number[]): number[] {
  const [count, length] = [blockCounts[version - 1], correction[version - 1]];
  const total = capacity(version);
  const shortBlocks = count - (total % count);
  const shortLength = Math.floor(total / count) - length;
  const divisor = divisorOf(length);
  const blocks: number[][] = [];
  const repairs: number[][] = [];
  for (let i = 0, start = 0; i < count; i++) {
    const block = data.slice(start, (start += shortLength + (i < shortBlocks ? 0 : 1)));
    blocks.push(block);
    repairs.push(remainder(block, divisor));
  }
  const inTurn = (parts: number[][], length: number) =>
    Array.from({ length }, (_, i) => parts.flatMap((part) => (i < part.length ? [part[i]] : []))).flat();
  return [...inTurn(blocks, shortLength + 1), ...inTurn(repairs, length)];
}

/** In the field of 256 numbers that QR codes use. */
function multiply(a: number, b: number) {
  let product = 0;
  for (let i = 7; i >= 0; i--) product = (product << 1) ^ ((product >> 7) * 0x11d) ^ (((b >> i) & 1) * a);
  return product;
}

function divisorOf(degree: number) {
  const result = Array<number>(degree).fill(0);
  result[degree - 1] = 1;
  let root = 1;
  for (let i = 0; i < degree; i++) {
    for (let j = 0; j < degree; j++) result[j] = multiply(result[j], root) ^ (result[j + 1] ?? 0);
    root = multiply(root, 2);
  }
  return result;
}

function remainder(data: number[], divisor: number[]) {
  const result = divisor.map(() => 0);
  for (const byte of data) {
    const factor = byte ^ result.shift()!;
    result.push(0);
    divisor.forEach((each, i) => (result[i] ^= multiply(each, factor)));
  }
  return result;
}

const masks: ((x: number, y: number) => boolean)[] = [
  (x, y) => (x + y) % 2 === 0,
  (_, y) => y % 2 === 0,
  (x) => x % 3 === 0,
  (x, y) => (x + y) % 3 === 0,
  (x, y) => (Math.floor(x / 3) + Math.floor(y / 2)) % 2 === 0,
  (x, y) => ((x * y) % 2) + ((x * y) % 3) === 0,
  (x, y) => (((x * y) % 2) + ((x * y) % 3)) % 2 === 0,
  (x, y) => (((x + y) % 2) + ((x * y) % 3)) % 2 === 0,
];

function draw(version: number, data: number[]): Code {
  const size = version * 4 + 17;
  const base = Array.from({ length: size }, () => Array<boolean>(size).fill(false));
  const isFixed = base.map((row) => [...row]);
  const set = (x: number, y: number, isDark: boolean, code = base) => {
    if (x < 0 || y < 0 || x >= size || y >= size) return;
    code[y][x] = isDark;
    isFixed[y][x] = true;
  };
  /** A square of rings around a point. `light` names the rings that are light. */
  const rings = (x: number, y: number, radius: number, light: number[]) => {
    for (let dy = -radius; dy <= radius; dy++) {
      for (let dx = -radius; dx <= radius; dx++) set(x + dx, y + dy, !light.includes(Math.max(Math.abs(dx), Math.abs(dy))));
    }
  };
  for (let i = 0; i < size; i++) {
    set(6, i, i % 2 === 0);
    set(i, 6, i % 2 === 0);
  }
  for (const [x, y] of [[3, 3], [size - 4, 3], [3, size - 4]]) rings(x, y, 4, [2, 4]);
  const marks = marksOf(version);
  const last = marks.length - 1;
  marks.forEach((x, i) => marks.forEach((y, j) => {
    // Not where the three large squares are.
    if (!((i === 0 && (j === 0 || j === last)) || (i === last && j === 0))) rings(x, y, 2, [1]);
  }));
  const format = (mask: number, code: boolean[][]) => {
    // Level M is 0.
    let rest = mask;
    for (let i = 0; i < 10; i++) rest = (rest << 1) ^ ((rest >> 9) * 0x537);
    const bits = ((mask << 10) | rest) ^ 0x5412;
    for (let i = 0; i < 15; i++) {
      const isDark = ((bits >> i) & 1) === 1;
      if (i < 8) set(8, i < 6 ? i : i + 1, isDark, code);
      else set(i === 8 ? 7 : 14 - i, 8, isDark, code);
      if (i < 8) set(size - 1 - i, 8, isDark, code);
      else set(8, size - 15 + i, isDark, code);
    }
    set(8, size - 8, true, code);
  };
  format(0, base);
  if (version >= 7) {
    let rest = version;
    for (let i = 0; i < 12; i++) rest = (rest << 1) ^ ((rest >> 11) * 0x1f25);
    const bits = (version << 12) | rest;
    for (let i = 0; i < 18; i++) {
      const [far, near] = [size - 11 + (i % 3), Math.floor(i / 3)];
      set(far, near, ((bits >> i) & 1) === 1);
      set(near, far, ((bits >> i) & 1) === 1);
    }
  }
  // Up and down in columns of two, from the lower right corner.
  let bit = 0;
  for (let right = size - 1; right >= 1; right -= 2) {
    if (right === 6) right = 5;
    const isUp = ((right + 1) & 2) === 0;
    for (let i = 0; i < size; i++) {
      const y = isUp ? size - 1 - i : i;
      for (const x of [right, right - 1]) {
        if (isFixed[y][x]) continue;
        base[y][x] = (((data[bit >> 3] ?? 0) >> (7 - (bit & 7))) & 1) === 1;
        bit++;
      }
    }
  }
  const candidates = masks.map((mask, index) => {
    const code = base.map((row, y) => row.map((isDark, x) => (isFixed[y][x] ? isDark : isDark !== mask(x, y))));
    format(index, code);
    return { code, penalty: penaltyOf(code) };
  });
  return candidates.reduce((best, each) => (each.penalty < best.penalty ? each : best)).code;
}

/** The middles of the small squares, across and down. */
function marksOf(version: number) {
  if (version === 1) return [];
  const count = Math.floor(version / 7) + 2;
  const step = version === 32 ? 26 : Math.ceil((version * 4 + 4) / (count * 2 - 2)) * 2;
  return [6, ...Array.from({ length: count - 1 }, (_, i) => version * 4 + 10 - (count - 2 - i) * step)];
}

/** How hard a code is to scan: long lines, blocks, what looks like a corner, and too much of one color. */
function penaltyOf(code: Code) {
  const size = code.length;
  let penalty = 0;
  let dark = 0;
  for (const isAcross of [true, false]) {
    for (let a = 0; a < size; a++) {
      let run = 0;
      let recent = 0;
      for (let b = 0; b < size; b++) {
        const isDark = isAcross ? code[a][b] : code[b][a];
        const isSame = b > 0 && isDark === ((recent & 1) === 1);
        run = isSame ? run + 1 : 1;
        if (run === 5) penalty += 3;
        else if (run > 5) penalty++;
        recent = ((recent << 1) | (isDark ? 1 : 0)) & 0x7ff;
        if (b >= 10 && (recent === 0b10111010000 || recent === 0b00001011101)) penalty += 40;
        if (!isAcross) continue;
        if (isDark) dark++;
        if (a > 0 && b > 0 && isDark === code[a - 1][b] && isDark === code[a][b - 1] && isDark === code[a - 1][b - 1]) penalty += 3;
      }
    }
  }
  return penalty + Math.floor(Math.abs(dark * 20 - size * size * 10) / (size * size)) * 10;
}
