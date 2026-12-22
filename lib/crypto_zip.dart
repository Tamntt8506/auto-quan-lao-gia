import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Pure-Dart SHA-256, salted password hashing, secure random tokens,
/// and minimal PKZIP / XLSX reader & writer (zero external dependencies).
class CryptoUtil {
  static final _rng = Random.secure();

  static const _k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  static int _rotr(int x, int n) => ((x & 0xffffffff) >>> n) | ((x << (32 - n)) & 0xffffffff);

  static Uint8List sha256Bytes(List<int> input) {
    final bitLen = input.length * 8;
    final paddedLen = ((input.length + 9 + 63) ~/ 64) * 64;
    final data = Uint8List(paddedLen);
    data.setRange(0, input.length, input);
    data[input.length] = 0x80;
    final bd = ByteData.sublistView(data);
    bd.setUint32(paddedLen - 8, (bitLen ~/ 0x100000000) & 0xffffffff, Endian.big);
    bd.setUint32(paddedLen - 4, bitLen & 0xffffffff, Endian.big);

    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    final w = Uint32List(64);
    for (var offset = 0; offset < paddedLen; offset += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = bd.getUint32(offset + i * 4, Endian.big);
      }
      for (var i = 16; i < 64; i++) {
        final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }
      var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
      for (var i = 0; i < 64; i++) {
        final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final ch = (e & f) ^ ((~e & 0xffffffff) & g);
        final temp1 = (h + s1 + ch + _k[i] + w[i]) & 0xffffffff;
        final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;
        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }
      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }

    final out = Uint8List(32);
    final obd = ByteData.sublistView(out);
    obd.setUint32(0, h0, Endian.big);
    obd.setUint32(4, h1, Endian.big);
    obd.setUint32(8, h2, Endian.big);
    obd.setUint32(12, h3, Endian.big);
    obd.setUint32(16, h4, Endian.big);
    obd.setUint32(20, h5, Endian.big);
    obd.setUint32(24, h6, Endian.big);
    obd.setUint32(28, h7, Endian.big);
    return out;
  }

  static String sha256Hex(String input) =>
      bytesToHex(sha256Bytes(utf8.encode(input)));

  static String bytesToHex(List<int> bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.write((b & 0xff).toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  static String randomHex([int byteLen = 16]) {
    final bytes = List<int>.generate(byteLen, (_) => _rng.nextInt(256));
    return bytesToHex(bytes);
  }

  static String hashPassword(String password, {String? salt}) {
    final s = salt ?? randomHex(12);
    var hash = sha256Bytes(utf8.encode('$s:$password'));
    // 2048 rounds of key stretching (fast enough for tests, strong against rainbow tables)
    for (var i = 0; i < 2048; i++) {
      hash = sha256Bytes([...hash, ...utf8.encode(s)]);
    }
    return '$s\$${bytesToHex(hash)}';
  }

  static bool verifyPassword(String password, String stored) {
    final parts = stored.split('\$');
    if (parts.length != 2) return false;
    final candidate = hashPassword(password, salt: parts[0]);
    if (candidate.length != stored.length) return false;
    var diff = 0;
    for (var i = 0; i < candidate.length; i++) {
      diff |= candidate.codeUnitAt(i) ^ stored.codeUnitAt(i);
    }
    return diff == 0;
  }
}

/// Minimal pure-Dart ZIP reader & writer supporting Store (0) and Deflate (8)
/// for reading and generating standard Excel `.xlsx` spreadsheets.
class MiniZip {
  static final _crcTable = _buildCrcTable();

  static Uint32List _buildCrcTable() {
    final table = Uint32List(256);
    for (var n = 0; n < 256; n++) {
      var c = n;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
      }
      table[n] = c & 0xffffffff;
    }
    return table;
  }

  static int crc32(List<int> data) {
    var c = 0xffffffff;
    for (final b in data) {
      c = _crcTable[(c ^ b) & 0xff] ^ (c >>> 8);
    }
    return (c ^ 0xffffffff) & 0xffffffff;
  }

  /// Writes a valid uncompressed (STORE) ZIP archive from filename -> UTF-8 bytes.
  static Uint8List buildArchive(Map<String, List<int>> files) {
    final out = BytesBuilder(copy: false);
    final central = BytesBuilder(copy: false);
    var offset = 0;

    for (final entry in files.entries) {
      final nameBytes = utf8.encode(entry.key);
      final data = entry.value;
      final crc = crc32(data);

      final local = ByteData(30);
      local.setUint32(0, 0x04034b50, Endian.little);
      local.setUint16(4, 20, Endian.little);
      local.setUint16(6, 0, Endian.little);
      local.setUint16(8, 0, Endian.little); // STORE
      local.setUint16(10, 0, Endian.little);
      local.setUint16(12, 0, Endian.little);
      local.setUint32(14, crc, Endian.little);
      local.setUint32(18, data.length, Endian.little);
      local.setUint32(22, data.length, Endian.little);
      local.setUint16(26, nameBytes.length, Endian.little);
      local.setUint16(28, 0, Endian.little);

      out.add(local.buffer.asUint8List());
      out.add(nameBytes);
      out.add(data);

      final cd = ByteData(46);
      cd.setUint32(0, 0x02014b50, Endian.little);
      cd.setUint16(4, 20, Endian.little);
      cd.setUint16(6, 20, Endian.little);
      cd.setUint16(8, 0, Endian.little);
      cd.setUint16(10, 0, Endian.little);
      cd.setUint16(12, 0, Endian.little);
      cd.setUint16(14, 0, Endian.little);
      cd.setUint32(16, crc, Endian.little);
      cd.setUint32(20, data.length, Endian.little);
      cd.setUint32(24, data.length, Endian.little);
      cd.setUint16(28, nameBytes.length, Endian.little);
      cd.setUint16(30, 0, Endian.little);
      cd.setUint16(32, 0, Endian.little);
      cd.setUint16(34, 0, Endian.little);
      cd.setUint16(36, 0, Endian.little);
      cd.setUint32(38, 0, Endian.little);
      cd.setUint32(42, offset, Endian.little);

      central.add(cd.buffer.asUint8List());
      central.add(nameBytes);

      offset += 30 + nameBytes.length + data.length;
    }

    final centralBytes = central.toBytes();
    out.add(centralBytes);

    final eocd = ByteData(22);
    eocd.setUint32(0, 0x06054b50, Endian.little);
    eocd.setUint16(4, 0, Endian.little);
    eocd.setUint16(6, 0, Endian.little);
    eocd.setUint16(8, files.length, Endian.little);
    eocd.setUint16(10, files.length, Endian.little);
    eocd.setUint32(12, centralBytes.length, Endian.little);
    eocd.setUint32(16, offset, Endian.little);
    eocd.setUint16(20, 0, Endian.little);
    out.add(eocd.buffer.asUint8List());
    return out.toBytes();
  }

  /// Extracts all entries from a standard ZIP archive (STORE or DEFLATE).
  static Map<String, Uint8List> readArchive(Uint8List bytes) {
    final result = <String, Uint8List>{};
    if (bytes.length < 22) return result;
    final bd = ByteData.sublistView(bytes);

    // Find End of Central Directory signature 0x06054b50.
    var eocdPos = -1;
    final minPos = max(0, bytes.length - 65557);
    for (var i = bytes.length - 22; i >= minPos; i--) {
      if (bd.getUint32(i, Endian.little) == 0x06054b50) {
        eocdPos = i;
        break;
      }
    }
    if (eocdPos < 0) return result;

    final count = bd.getUint16(eocdPos + 10, Endian.little);
    var cdPos = bd.getUint32(eocdPos + 16, Endian.little);

    for (var i = 0; i < count && cdPos + 46 <= bytes.length; i++) {
      if (bd.getUint32(cdPos, Endian.little) != 0x02014b50) break;
      final method = bd.getUint16(cdPos + 10, Endian.little);
      final compSize = bd.getUint32(cdPos + 20, Endian.little);
      final nameLen = bd.getUint16(cdPos + 28, Endian.little);
      final extraLen = bd.getUint16(cdPos + 30, Endian.little);
      final commentLen = bd.getUint16(cdPos + 32, Endian.little);
      final localOffset = bd.getUint32(cdPos + 42, Endian.little);
      final name = utf8.decode(
        bytes.sublist(cdPos + 46, cdPos + 46 + nameLen),
        allowMalformed: true,
      );
      cdPos += 46 + nameLen + extraLen + commentLen;

      if (localOffset + 30 > bytes.length) continue;
      if (bd.getUint32(localOffset, Endian.little) != 0x04034b50) continue;
      final localNameLen = bd.getUint16(localOffset + 26, Endian.little);
      final localExtraLen = bd.getUint16(localOffset + 28, Endian.little);
      final dataStart = localOffset + 30 + localNameLen + localExtraLen;
      if (dataStart + compSize > bytes.length) continue;
      final rawData = bytes.sublist(dataStart, dataStart + compSize);

      if (method == 0) {
        result[name] = Uint8List.fromList(rawData);
      } else if (method == 8) {
        try {
          final decoded = ZLibDecoder(raw: true).convert(rawData);
          result[name] = Uint8List.fromList(decoded);
        } catch (_) {}
      }
    }
    return result;
  }
}
