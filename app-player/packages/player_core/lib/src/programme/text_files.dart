// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The small readers the programme and playlist imports need (0.33.0, P11y): text in UTF-8 (with or
/// without a byte-order mark) or, when it is not UTF-8, the Greek Windows code page 1253 (the CSV older
/// Greek Excel writes); a ZIP archive's files (an XLSX is one); a minimal XML reader for the parts of
/// XLSX, XSPF and ASX files the player reads. No package beyond dart:io.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Windows-1253 (Greek) bytes 0x80..0xFF as Unicode (0 = not defined).
const _cp1253 = [
  0x20AC, 0, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0, 0x2030, 0, 0x2039, 0, 0, 0, 0, //
  0, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0, 0x2122, 0, 0x203A, 0, 0, 0, 0,
  0x00A0, 0x0385, 0x0386, 0x00A3, 0x00A4, 0x00A5, 0x00A6, 0x00A7, 0x00A8, 0x00A9, 0, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x2015,
  0x00B0, 0x00B1, 0x00B2, 0x00B3, 0x0384, 0x00B5, 0x00B6, 0x00B7, 0x0388, 0x0389, 0x038A, 0x00BB, 0x038C, 0x00BD, 0x038E, 0x038F,
  0x0390, 0x0391, 0x0392, 0x0393, 0x0394, 0x0395, 0x0396, 0x0397, 0x0398, 0x0399, 0x039A, 0x039B, 0x039C, 0x039D, 0x039E, 0x039F,
  0x03A0, 0x03A1, 0, 0x03A3, 0x03A4, 0x03A5, 0x03A6, 0x03A7, 0x03A8, 0x03A9, 0x03AA, 0x03AB, 0x03AC, 0x03AD, 0x03AE, 0x03AF,
  0x03B0, 0x03B1, 0x03B2, 0x03B3, 0x03B4, 0x03B5, 0x03B6, 0x03B7, 0x03B8, 0x03B9, 0x03BA, 0x03BB, 0x03BC, 0x03BD, 0x03BE, 0x03BF,
  0x03C0, 0x03C1, 0x03C2, 0x03C3, 0x03C4, 0x03C5, 0x03C6, 0x03C7, 0x03C8, 0x03C9, 0x03CA, 0x03CB, 0x03CC, 0x03CD, 0x03CE, 0,
];

/// [bytes] as text: UTF-8 (a byte-order mark skipped), else Windows-1253. Also tells which.
({String text, String encoding}) decodeText(List<int> bytes) {
  var b = bytes;
  if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) {
    return (text: utf8.decode(b.sublist(3), allowMalformed: true), encoding: 'utf-8 (BOM)');
  }
  if (b.length >= 2 && b[0] == 0xFF && b[1] == 0xFE) {
    // UTF-16 LE (Excel's "Unicode text")
    final u = Uint8List.fromList(b.sublist(2));
    final codes = [for (var i = 0; i + 1 < u.length; i += 2) u[i] | (u[i + 1] << 8)];
    return (text: String.fromCharCodes(codes), encoding: 'utf-16');
  }
  try {
    return (text: utf8.decode(b), encoding: 'utf-8');
  } on FormatException {
    final out = StringBuffer();
    for (final x in b) {
      if (x < 0x80) {
        out.writeCharCode(x);
      } else {
        final c = _cp1253[x - 0x80];
        out.writeCharCode(c == 0 ? 0xFFFD : c);
      }
    }
    return (text: out.toString(), encoding: 'windows-1253');
  }
}

String readTextFile(String path) => decodeText(File(path).readAsBytesSync()).text;

// ---- ZIP ------------------------------------------------------------------------------------------

/// The files of a ZIP archive (stored or deflated), by name. Throws [FormatException].
Map<String, List<int>> readZip(List<int> data) {
  final b = data is Uint8List ? data : Uint8List.fromList(data);
  final bd = ByteData.sublistView(b);
  // The end of central directory record: within the last 64 KiB + 22 bytes.
  var eocd = -1;
  for (var i = b.length - 22; i >= 0 && i >= b.length - 65557; i--) {
    if (bd.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw const FormatException('not a ZIP archive (an XLSX file is one)');
  final count = bd.getUint16(eocd + 10, Endian.little);
  var p = bd.getUint32(eocd + 16, Endian.little);
  final out = <String, List<int>>{};
  for (var n = 0; n < count; n++) {
    if (p + 46 > b.length || bd.getUint32(p, Endian.little) != 0x02014b50) throw const FormatException('a damaged ZIP directory');
    final method = bd.getUint16(p + 10, Endian.little);
    final csize = bd.getUint32(p + 20, Endian.little);
    final nameLen = bd.getUint16(p + 28, Endian.little);
    final extraLen = bd.getUint16(p + 30, Endian.little);
    final commentLen = bd.getUint16(p + 32, Endian.little);
    final local = bd.getUint32(p + 42, Endian.little);
    final name = utf8.decode(b.sublist(p + 46, p + 46 + nameLen), allowMalformed: true);
    p += 46 + nameLen + extraLen + commentLen;
    if (bd.getUint32(local, Endian.little) != 0x04034b50) throw FormatException('a damaged ZIP entry: $name');
    final lName = bd.getUint16(local + 26, Endian.little);
    final lExtra = bd.getUint16(local + 28, Endian.little);
    final start = local + 30 + lName + lExtra;
    final raw = b.sublist(start, start + csize);
    if (method == 0) {
      out[name] = raw;
    } else if (method == 8) {
      out[name] = ZLibDecoder(raw: true).convert(raw);
    } else {
      throw FormatException('$name: ZIP method $method is not read here');
    }
  }
  return out;
}

/// A ZIP archive of [files] (deflated): the tests' XLSX files.
List<int> writeZip(Map<String, List<int>> files) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  var count = 0;
  for (final e in files.entries) {
    final name = utf8.encode(e.key);
    final data = e.value;
    final comp = ZLibEncoder(raw: true).convert(data);
    final crc = _crc32(data);
    final offset = out.length;
    final lh = ByteData(30)
      ..setUint32(0, 0x04034b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint16(8, 8, Endian.little)
      ..setUint32(14, crc, Endian.little)
      ..setUint32(18, comp.length, Endian.little)
      ..setUint32(22, data.length, Endian.little)
      ..setUint16(26, name.length, Endian.little);
    out
      ..add(lh.buffer.asUint8List())
      ..add(name)
      ..add(comp);
    final ch = ByteData(46)
      ..setUint32(0, 0x02014b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint16(6, 20, Endian.little)
      ..setUint16(10, 8, Endian.little)
      ..setUint32(16, crc, Endian.little)
      ..setUint32(20, comp.length, Endian.little)
      ..setUint32(24, data.length, Endian.little)
      ..setUint16(28, name.length, Endian.little)
      ..setUint32(42, offset, Endian.little);
    central
      ..add(ch.buffer.asUint8List())
      ..add(name);
    count++;
  }
  final cdOffset = out.length;
  final cd = central.takeBytes();
  out.add(cd);
  final end = ByteData(22)
    ..setUint32(0, 0x06054b50, Endian.little)
    ..setUint16(8, count, Endian.little)
    ..setUint16(10, count, Endian.little)
    ..setUint32(12, cd.length, Endian.little)
    ..setUint32(16, cdOffset, Endian.little);
  out.add(end.buffer.asUint8List());
  return out.takeBytes();
}

int _crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final x in data) {
    c ^= x;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (c >> 1) ^ 0xEDB88320 : c >> 1;
    }
  }
  return c ^ 0xFFFFFFFF;
}

// ---- a minimal XML reader -------------------------------------------------------------------------

/// An XML element: its local name (prefix dropped), attributes (local names), children and text.
class XmlNode {
  XmlNode(this.name, this.attrs);

  final String name;
  final Map<String, String> attrs;
  final children = <XmlNode>[];
  final _text = StringBuffer();

  /// The text directly inside it (entities decoded).
  String get text => _text.toString();

  /// All text inside it, children included.
  String get allText {
    final b = StringBuffer(_text.toString());
    for (final c in children) {
      b.write(c.allText);
    }
    return b.toString();
  }

  Iterable<XmlNode> all(String n) sync* {
    for (final c in children) {
      if (c.name.toLowerCase() == n.toLowerCase()) yield c;
      yield* c.all(n);
    }
  }

  XmlNode? child(String n) => children.where((c) => c.name.toLowerCase() == n.toLowerCase()).firstOrNull;
  Iterable<XmlNode> childrenNamed(String n) => children.where((c) => c.name.toLowerCase() == n.toLowerCase());

  /// An attribute by name, any case (ASX writes HREF and href).
  String? attr(String n) {
    for (final e in attrs.entries) {
      if (e.key.toLowerCase() == n.toLowerCase()) return e.value;
    }
    return null;
  }
}

String xmlUnescape(String s) => s.replaceAllMapped(RegExp(r'&(#x[0-9A-Fa-f]+|#\d+|amp|lt|gt|quot|apos);'), (m) {
      final e = m[1]!;
      if (e.startsWith('#x')) return String.fromCharCode(int.parse(e.substring(2), radix: 16));
      if (e.startsWith('#')) return String.fromCharCode(int.parse(e.substring(1)));
      return const {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'"}[e]!;
    });

String xmlEscape(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

/// Parses [xml] into its root element. Lenient: comments, processing instructions, doctype and CDATA
/// handled; mismatched closing tags close up to the matching one. Throws [FormatException] when there
/// is no element.
XmlNode parseXml(String xml) {
  final root = XmlNode('#document', const {});
  final stack = <XmlNode>[root];
  var i = 0;
  final n = xml.length;
  String local(String q) {
    final c = q.indexOf(':');
    return c < 0 ? q : q.substring(c + 1);
  }

  while (i < n) {
    final lt = xml.indexOf('<', i);
    if (lt < 0) {
      stack.last._text.write(xmlUnescape(xml.substring(i)));
      break;
    }
    if (lt > i) stack.last._text.write(xmlUnescape(xml.substring(i, lt)));
    if (xml.startsWith('<!--', lt)) {
      final e = xml.indexOf('-->', lt);
      i = e < 0 ? n : e + 3;
    } else if (xml.startsWith('<![CDATA[', lt)) {
      final e = xml.indexOf(']]>', lt);
      stack.last._text.write(xml.substring(lt + 9, e < 0 ? n : e));
      i = e < 0 ? n : e + 3;
    } else if (xml.startsWith('<?', lt) || xml.startsWith('<!', lt)) {
      final e = xml.indexOf('>', lt);
      i = e < 0 ? n : e + 1;
    } else if (xml.startsWith('</', lt)) {
      final e = xml.indexOf('>', lt);
      final name = local(xml.substring(lt + 2, e < 0 ? n : e).trim());
      for (var k = stack.length - 1; k > 0; k--) {
        if (stack[k].name == name) {
          stack.removeRange(k, stack.length);
          break;
        }
      }
      i = e < 0 ? n : e + 1;
    } else {
      // a start tag: find its end outside quotes
      var j = lt + 1;
      String? q;
      while (j < n) {
        final ch = xml[j];
        if (q != null) {
          if (ch == q) q = null;
        } else if (ch == '"' || ch == "'") {
          q = ch;
        } else if (ch == '>') {
          break;
        }
        j++;
      }
      var body = xml.substring(lt + 1, j);
      final selfClosing = body.endsWith('/');
      if (selfClosing) body = body.substring(0, body.length - 1);
      final m = RegExp(r'^\s*([^\s/>]+)').firstMatch(body);
      if (m != null) {
        final attrs = <String, String>{};
        for (final a in RegExp(r'''([^\s=]+)\s*=\s*("([^"]*)"|'([^']*)')''').allMatches(body.substring(m.end))) {
          attrs[local(a[1]!)] = xmlUnescape(a[3] ?? a[4] ?? '');
        }
        final node = XmlNode(local(m[1]!), attrs);
        stack.last.children.add(node);
        if (!selfClosing) stack.add(node);
      }
      i = j + 1;
    }
  }
  final first = root.children.firstOrNull;
  if (first == null) throw const FormatException('no XML element');
  return first;
}
