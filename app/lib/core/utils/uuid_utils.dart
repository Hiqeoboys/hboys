import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

final RegExp _kUuidRegExp = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// Menghasilkan UUID v4 acak secara kriptografis aman.
String generateUuidV4([math.Random? rng]) {
  final random = rng ?? math.Random.secure();
  final bytes = Uint8List(16);
  for (var i = 0; i < 16; i++) {
    bytes[i] = random.nextInt(256);
  }
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  String hex2(int b) => b.toRadixString(16).padLeft(2, '0');
  final h = bytes.map(hex2).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
      '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
}

/// Memeriksa apakah string berbentuk UUID kanonik (`8-4-4-4-12`).
bool isValidUuid(String? value) =>
    value != null && _kUuidRegExp.hasMatch(value.trim());

/// Mengonversi string sembarang (termasuk ID lama berprefiks seperti `sos-...`)
/// menjadi UUIDv5 kanonik lowercase agar kompatibel dengan kolom `uuid`.
String normalizeToUuid(String raw) {
  final trimmed = raw.trim();
  if (isValidUuid(trimmed)) {
    return trimmed.toLowerCase();
  }
  const namespaceHex = '9f4b2c71a8e24d6f8c3a5e71d2904b12';
  final nsBytes = <int>[
    for (var i = 0; i < namespaceHex.length; i += 2)
      int.parse(namespaceHex.substring(i, i + 2), radix: 16),
  ];
  final digest = _sha1(<int>[...nsBytes, ...utf8.encode(trimmed)]);
  final uuidBytes = digest.sublist(0, 16);
  uuidBytes[6] = (uuidBytes[6] & 0x0f) | 0x50;
  uuidBytes[8] = (uuidBytes[8] & 0x3f) | 0x80;

  String hex2(int b) => b.toRadixString(16).padLeft(2, '0');
  final h = uuidBytes.map(hex2).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
      '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
}

Uint8List _sha1(List<int> input) {
  int rotl(int n, int bits) => ((n << bits) | (n >>> (32 - bits))) & 0xffffffff;

  final bitLen = input.length * 8;
  final bytes = <int>[...input, 0x80];
  while ((bytes.length % 64) != 56) {
    bytes.add(0);
  }
  for (var shift = 56; shift >= 0; shift -= 8) {
    bytes.add((bitLen >>> shift) & 0xff);
  }

  var h0 = 0x67452301;
  var h1 = 0xefcdab89;
  var h2 = 0x98badcfe;
  var h3 = 0x10325476;
  var h4 = 0xc3d2e1f0;

  final w = List<int>.filled(80, 0);
  for (var i = 0; i < bytes.length; i += 64) {
    for (var j = 0; j < 16; j++) {
      final base = i + j * 4;
      w[j] = ((bytes[base] << 24) |
              (bytes[base + 1] << 16) |
              (bytes[base + 2] << 8) |
              bytes[base + 3]) &
          0xffffffff;
    }
    for (var j = 16; j < 80; j++) {
      w[j] = rotl(w[j - 3] ^ w[j - 8] ^ w[j - 14] ^ w[j - 16], 1);
    }

    var a = h0;
    var b = h1;
    var c = h2;
    var d = h3;
    var e = h4;

    for (var j = 0; j < 80; j++) {
      final int f;
      final int k;
      if (j < 20) {
        f = (b & c) | ((~b & 0xffffffff) & d);
        k = 0x5a827999;
      } else if (j < 40) {
        f = b ^ c ^ d;
        k = 0x6ed9eba1;
      } else if (j < 60) {
        f = (b & c) | (b & d) | (c & d);
        k = 0x8f1bbcdc;
      } else {
        f = b ^ c ^ d;
        k = 0xca62c1d6;
      }
      final temp = (rotl(a, 5) + f + e + k + w[j]) & 0xffffffff;
      e = d;
      d = c;
      c = rotl(b, 30);
      b = a;
      a = temp;
    }

    h0 = (h0 + a) & 0xffffffff;
    h1 = (h1 + b) & 0xffffffff;
    h2 = (h2 + c) & 0xffffffff;
    h3 = (h3 + d) & 0xffffffff;
    h4 = (h4 + e) & 0xffffffff;
  }

  final out = Uint8List(20);
  final bd = ByteData.view(out.buffer);
  bd.setUint32(0, h0);
  bd.setUint32(4, h1);
  bd.setUint32(8, h2);
  bd.setUint32(12, h3);
  bd.setUint32(16, h4);
  return out;
}
