import 'dart:convert';
import 'dart:math';

/// Rows of modules, where true is dark. A barcode has one row.
typedef Code = List<List<bool>>;

/// [quiet] is how many light modules must be around it for a scanner to find it.
enum CodeKind {
  qr('qr', 4),
  code128('code-128', 10);

  const CodeKind(this.value, this.quiet);
  final String value;
  final int quiet;
}

/// Null if the value doesn't fit in this kind of code.
Code? codeOf(CodeKind? kind, String value) => switch (kind) {
  _ when value.isEmpty => null,
  CodeKind.qr => _qrCode(value),
  CodeKind.code128 => _code128(value),
  null => null,
};

/// Dark modules next to each other, in one go.
typedef Bar = ({int x, int y, int width});

List<Bar> barsOf(Code code) => [
  for (final (y, row) in code.indexed)
    for (var x = 0; x < row.length; x++)
      if (row[x] && (x == 0 || !row[x - 1]))
        (x: x, y: y, width: row.skip(x).takeWhile((isDark) => isDark).length),
];

// Code 128

/// The widths of the bars and gaps for each symbol but the last, six digits for each.
const _symbols =
    '212222222122222221121223121322131222122213122312132212221213221312231212112232122132122231113222'
    '123122123221223211221132221231213212223112312131311222321122321221312212322112322211212123212321'
    '232121111323131123131321112313132113132311211313231113231311112133112331132131113123113321133121'
    '313121211331231131213113213311213131311123311321331121312113312311332111314111221411431111111224'
    '111422121124121421141122141221112214112412122114122411142112142211241211221114413111241112134111'
    '111242121142121241114212124112124211411212421112421211212141214121412121111143111341131141114113'
    '114311411113411311113141114131311141411131211412211214211232';
const _stop = '2331112';

/// Printable ASCII only. Pairs of digits take half the space.
Code? _code128(String value) {
  if (!RegExp(r'^[ -~]{1,80}$').hasMatch(value)) return null;
  int digitsAt(int index) => RegExp(r'[0-9]*').matchAsPrefix(value, index)!.group(0)!.length;
  var isPairs = digitsAt(0) >= 4 || (value.length == 2 && digitsAt(0) == 2);
  final codes = [isPairs ? 105 : 104];
  for (var i = 0; i < value.length;) {
    final digits = digitsAt(i);
    if (isPairs && digits >= 2) {
      codes.add(int.parse(value.substring(i, i + 2)));
      i += 2;
    } else if (isPairs) {
      isPairs = false;
      codes.add(100);
    } else if (digits.isEven && (digits >= 6 || (digits >= 4 && i + digits == value.length))) {
      isPairs = true;
      codes.add(99);
    } else {
      codes.add(value.codeUnitAt(i++) - 32);
    }
  }
  var sum = 0;
  for (final (index, code) in codes.indexed) {
    sum += code * max(1, index);
  }
  codes.add(sum % 103);
  final widths = [for (final code in codes) _symbols.substring(code * 6, code * 6 + 6), _stop].join();
  return [
    [
      for (var i = 0; i < widths.length; i++)
        for (var j = 0; j < int.parse(widths[i]); j++) i.isEven,
    ],
  ];
}

// QR code, as in ISO/IEC 18004: the bytes of the text in UTF-8, with error correction level M.

/// For each version from 1: the error correction bytes in a block, and the number of blocks.
const _correction = [
  ...[10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28, 28, 26, 26, 26],
  ...[26, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28],
];
const _blockCounts = [
  ...[1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10, 11, 13, 14, 16],
  ...[17, 17, 18, 20, 21, 23, 25, 26, 28, 29, 31, 33, 35, 37, 38, 40, 43, 45, 47, 49],
];

/// All bytes that a version has room for, with those for error correction.
int _capacity(int version) {
  var modules = (16 * version + 128) * version + 64;
  if (version >= 2) {
    final marks = version ~/ 7 + 2;
    modules -= (25 * marks - 10) * marks - 55;
    if (version >= 7) modules -= 36;
  }
  return modules ~/ 8;
}

Code? _qrCode(String value) {
  final text = utf8.encode(value);
  for (var version = 1; version <= 40; version++) {
    final room = _capacity(version) - _correction[version - 1] * _blockCounts[version - 1];
    final lengthBits = version < 10 ? 8 : 16;
    if (4 + lengthBits + text.length * 8 > room * 8) continue;
    final bits = <int>[];
    void add(int value, int count) {
      for (var i = count - 1; i >= 0; i--) {
        bits.add(value >> i & 1);
      }
    }

    add(4, 4);
    add(text.length, lengthBits);
    for (final byte in text) {
      add(byte, 8);
    }
    add(0, min(4, room * 8 - bits.length));
    while (bits.length % 8 != 0) {
      bits.add(0);
    }
    final data = [
      for (var i = 0; i < bits.length; i += 8) bits.sublist(i, i + 8).fold(0, (sum, bit) => sum * 2 + bit),
    ];
    for (var pad = 0xEC; data.length < room; pad ^= 0xEC ^ 0x11) {
      data.add(pad);
    }
    return _draw(version, _withCorrection(version, data));
  }
  return null;
}

/// Splits the data into blocks, adds to each what repairs it, and takes a byte from each in turn.
List<int> _withCorrection(int version, List<int> data) {
  final (count, length) = (_blockCounts[version - 1], _correction[version - 1]);
  final total = _capacity(version);
  final shortBlocks = count - total % count;
  final shortLength = total ~/ count - length;
  final divisor = _divisorOf(length);
  final blocks = <List<int>>[];
  for (var i = 0, start = 0; i < count; i++) {
    final end = start + shortLength + (i < shortBlocks ? 0 : 1);
    blocks.add(data.sublist(start, end));
    start = end;
  }
  final repairs = [for (final block in blocks) _remainder(block, divisor)];
  List<int> inTurn(List<List<int>> parts, int length) => [
    for (var i = 0; i < length; i++)
      for (final part in parts)
        if (i < part.length) part[i],
  ];
  return [...inTurn(blocks, shortLength + 1), ...inTurn(repairs, length)];
}

/// In the field of 256 numbers that QR codes use.
int _multiply(int a, int b) {
  var product = 0;
  for (var i = 7; i >= 0; i--) {
    product = (product << 1) ^ ((product >> 7) * 0x11D) ^ ((b >> i & 1) * a);
  }
  return product;
}

List<int> _divisorOf(int degree) {
  final result = List.filled(degree, 0)..last = 1;
  var root = 1;
  for (var i = 0; i < degree; i++) {
    for (var j = 0; j < degree; j++) {
      result[j] = _multiply(result[j], root) ^ (j + 1 < degree ? result[j + 1] : 0);
    }
    root = _multiply(root, 2);
  }
  return result;
}

List<int> _remainder(List<int> data, List<int> divisor) {
  final length = divisor.length;
  var result = List.filled(length, 0);
  for (final byte in data) {
    final factor = byte ^ result.first;
    result = [
      for (var i = 0; i < length; i++) (i + 1 < length ? result[i + 1] : 0) ^ _multiply(divisor[i], factor),
    ];
  }
  return result;
}

final _masks = <bool Function(int x, int y)>[
  (x, y) => (x + y) % 2 == 0,
  (x, y) => y % 2 == 0,
  (x, y) => x % 3 == 0,
  (x, y) => (x + y) % 3 == 0,
  (x, y) => (x ~/ 3 + y ~/ 2) % 2 == 0,
  (x, y) => x * y % 2 + x * y % 3 == 0,
  (x, y) => (x * y % 2 + x * y % 3) % 2 == 0,
  (x, y) => ((x + y) % 2 + x * y % 3) % 2 == 0,
];

Code _draw(int version, List<int> data) {
  final size = version * 4 + 17;
  final base = [for (var i = 0; i < size; i++) List.filled(size, false)];
  final isFixed = [for (var i = 0; i < size; i++) List.filled(size, false)];
  void set(int x, int y, bool isDark, [Code? code]) {
    if (x < 0 || y < 0 || x >= size || y >= size) return;
    (code ?? base)[y][x] = isDark;
    isFixed[y][x] = true;
  }

  // A square of rings around a point. `light` names the rings that are light.
  void rings(int x, int y, int radius, Set<int> light) {
    for (var dy = -radius; dy <= radius; dy++) {
      for (var dx = -radius; dx <= radius; dx++) {
        set(x + dx, y + dy, !light.contains(max(dx.abs(), dy.abs())));
      }
    }
  }

  for (var i = 0; i < size; i++) {
    set(6, i, i.isEven);
    set(i, 6, i.isEven);
  }
  for (final (x, y) in [(3, 3), (size - 4, 3), (3, size - 4)]) {
    rings(x, y, 4, const {2, 4});
  }
  final marks = _marksOf(version);
  final last = marks.length - 1;
  for (final (i, x) in marks.indexed) {
    for (final (j, y) in marks.indexed) {
      // Not where the three large squares are.
      if (!((i == 0 && (j == 0 || j == last)) || (i == last && j == 0))) rings(x, y, 2, const {1});
    }
  }
  void format(int mask, Code code) {
    // Level M is 0.
    var rest = mask;
    for (var i = 0; i < 10; i++) {
      rest = (rest << 1) ^ ((rest >> 9) * 0x537);
    }
    final bits = ((mask << 10) | rest) ^ 0x5412;
    for (var i = 0; i < 15; i++) {
      final isDark = bits >> i & 1 == 1;
      if (i < 8) {
        set(8, i < 6 ? i : i + 1, isDark, code);
        set(size - 1 - i, 8, isDark, code);
      } else {
        set(i == 8 ? 7 : 14 - i, 8, isDark, code);
        set(8, size - 15 + i, isDark, code);
      }
    }
    set(8, size - 8, true, code);
  }

  format(0, base);
  if (version >= 7) {
    var rest = version;
    for (var i = 0; i < 12; i++) {
      rest = (rest << 1) ^ ((rest >> 11) * 0x1F25);
    }
    final bits = (version << 12) | rest;
    for (var i = 0; i < 18; i++) {
      final (far, near) = (size - 11 + i % 3, i ~/ 3);
      set(far, near, bits >> i & 1 == 1);
      set(near, far, bits >> i & 1 == 1);
    }
  }
  // Up and down in columns of two, from the lower right corner.
  var bit = 0;
  for (final right in [for (var x = size - 1; x >= 8; x -= 2) x, 5, 3, 1]) {
    final isUp = (right + 1) & 2 == 0;
    for (var i = 0; i < size; i++) {
      final y = isUp ? size - 1 - i : i;
      for (final x in [right, right - 1]) {
        if (isFixed[y][x]) continue;
        final byte = bit >> 3 < data.length ? data[bit >> 3] : 0;
        base[y][x] = byte >> (7 - (bit & 7)) & 1 == 1;
        bit++;
      }
    }
  }
  Code? best;
  int? least;
  for (final (index, mask) in _masks.indexed) {
    final code = [
      for (var y = 0; y < size; y++)
        [for (var x = 0; x < size; x++) isFixed[y][x] ? base[y][x] : base[y][x] != mask(x, y)],
    ];
    format(index, code);
    final penalty = _penaltyOf(code);
    if (least == null || penalty < least) (best, least) = (code, penalty);
  }
  return best!;
}

/// The middles of the small squares, across and down.
List<int> _marksOf(int version) {
  if (version == 1) return const [];
  final count = version ~/ 7 + 2;
  final step = version == 32 ? 26 : ((version * 4 + 4) / (count * 2 - 2)).ceil() * 2;
  return [6, for (var i = count - 2; i >= 0; i--) version * 4 + 10 - i * step];
}

/// How hard a code is to scan: long lines, blocks, what looks like a corner, and too much of one color.
int _penaltyOf(Code code) {
  final size = code.length;
  var penalty = 0;
  var dark = 0;
  for (final isAcross in [true, false]) {
    for (var a = 0; a < size; a++) {
      var run = 0;
      var recent = 0;
      for (var b = 0; b < size; b++) {
        final isDark = isAcross ? code[a][b] : code[b][a];
        run = b > 0 && isDark == (recent & 1 == 1) ? run + 1 : 1;
        if (run == 5) {
          penalty += 3;
        } else if (run > 5) {
          penalty++;
        }
        recent = (recent << 1 | (isDark ? 1 : 0)) & 0x7FF;
        if (b >= 10 && (recent == 0x5D0 || recent == 0x05D)) penalty += 40;
        if (!isAcross) continue;
        if (isDark) dark++;
        if (a > 0 &&
            b > 0 &&
            isDark == code[a - 1][b] &&
            isDark == code[a][b - 1] &&
            isDark == code[a - 1][b - 1]) {
          penalty += 3;
        }
      }
    }
  }
  return penalty + (dark * 20 - size * size * 10).abs() ~/ (size * size) * 10;
}
