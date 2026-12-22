import 'dart:convert';
import 'dart:typed_data';

/// Nodo ASN.1 (DER, y BER con longitud indefinida) que conserva los bytes
/// originales: las firmas se calculan sobre ellos, nunca sobre una recodificación.
class Der {
  Der._(this._src, this._start, this.tag, this._cStart, this._cEnd, this._end);

  final Uint8List _src;
  final int _start, _cStart, _cEnd, _end;
  final int tag;

  factory Der.parse(Uint8List bytes) => _read(bytes, 0, bytes.length, 0);

  bool get isConstructed => tag & 0x20 != 0;
  Uint8List get raw => Uint8List.sublistView(_src, _start, _end);
  Uint8List get content => Uint8List.sublistView(_src, _cStart, _cEnd);

  late final List<Der> children = _children();

  List<Der> _children() {
    final out = <Der>[];
    var p = _cStart;
    while (p < _cEnd) {
      final n = _read(_src, p, _cEnd, 0);
      out.add(n);
      p = n._end;
    }
    return out;
  }

  Der operator [](int i) {
    if (i >= children.length) throw const FormatException('ASN.1 incompleto');
    return children[i];
  }

  /// Primer hijo con la etiqueta dada, o null.
  Der? child(int tag) {
    for (final c in children) {
      if (c.tag == tag) return c;
    }
    return null;
  }

  static Der _read(Uint8List b, int p, int limit, int depth) {
    if (depth > 64) throw const FormatException('ASN.1 demasiado anidado');
    final start = p;
    int next() {
      if (p >= limit) throw const FormatException('ASN.1 truncado');
      return b[p++];
    }

    final tag = next();
    if (tag & 0x1f == 0x1f) {
      throw const FormatException('Etiqueta ASN.1 no soportada');
    }
    final l = next();
    if (l == 0x80) {
      if (tag & 0x20 == 0) throw const FormatException('Longitud inválida');
      final cStart = p;
      while (true) {
        if (p + 1 < limit && b[p] == 0 && b[p + 1] == 0) {
          return Der._(b, start, tag, cStart, p, p + 2);
        }
        p = _read(b, p, limit, depth + 1)._end;
      }
    }
    var len = l;
    if (l > 0x80) {
      final n = l & 0x7f;
      if (n > 4) throw const FormatException('Longitud ASN.1 inválida');
      len = 0;
      for (var i = 0; i < n; i++) {
        len = (len << 8) | next();
      }
    }
    if (p + len > limit) throw const FormatException('ASN.1 truncado');
    return Der._(b, start, tag, p, p + len, p + len);
  }

  BigInt get integer {
    if (tag != 0x02 && tag != 0x0a) {
      throw const FormatException('Se esperaba INTEGER');
    }
    final v = bytesToBigInt(content);
    return content.isNotEmpty && content[0] >= 0x80
        ? v - (BigInt.one << (8 * content.length))
        : v;
  }

  String get oid {
    if (tag != 0x06) throw const FormatException('Se esperaba OID');
    final parts = <BigInt>[];
    var v = BigInt.zero;
    for (final b in content) {
      v = (v << 7) | BigInt.from(b & 0x7f);
      if (b & 0x80 == 0) {
        parts.add(v);
        v = BigInt.zero;
      }
    }
    if (parts.isEmpty) throw const FormatException('OID vacío');
    final f = parts.first.toInt();
    final a = f < 40 ? 0 : (f < 80 ? 1 : 2);
    return [a, f - 40 * a, ...parts.skip(1)].join('.');
  }

  /// Contenido de un OCTET STRING (también BER fragmentado o con etiqueta implícita).
  Uint8List get octets {
    if (!isConstructed) return content;
    final b = BytesBuilder();
    for (final c in children) {
      b.add(c.octets);
    }
    return b.toBytes();
  }

  Uint8List get bitString {
    if (tag != 0x03 || content.isEmpty) {
      throw const FormatException('Se esperaba BIT STRING');
    }
    return Uint8List.sublistView(content, 1);
  }

  String get text {
    switch (tag & 0x1f) {
      case 0x0c:
        return utf8.decode(content, allowMalformed: true);
      case 0x1e:
        return String.fromCharCodes([
          for (var i = 0; i + 1 < content.length; i += 2)
            (content[i] << 8) | content[i + 1],
        ]);
      default:
        return latin1.decode(content);
    }
  }

  /// UTCTime o GeneralizedTime, en UTC.
  DateTime get time {
    final m = RegExp(
      r'^(\d{2}|\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})?(?:[.,]\d+)?(Z|[+-]\d{4})?$',
    ).firstMatch(latin1.decode(content));
    if (m == null || (m[1]!.length == 2) != (tag == 0x17)) {
      throw const FormatException('Fecha ASN.1 inválida');
    }
    var y = int.parse(m[1]!);
    if (tag == 0x17) y += y < 50 ? 2000 : 1900;
    final t = DateTime.utc(y, int.parse(m[2]!), int.parse(m[3]!),
        int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6] ?? '0'));
    final z = m[7];
    if (z == null || z == 'Z') return t;
    final off = Duration(
        hours: int.parse(z.substring(1, 3)),
        minutes: int.parse(z.substring(3, 5)));
    return z[0] == '+' ? t.subtract(off) : t.add(off);
  }
}

BigInt bytesToBigInt(Uint8List b) {
  if (b.isEmpty) return BigInt.zero;
  return BigInt.parse(hex(b), radix: 16);
}

String hex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

bool bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var d = 0;
  for (var i = 0; i < a.length; i++) {
    d |= a[i] ^ b[i];
  }
  return d == 0;
}

/// Codifica un elemento DER.
Uint8List derEncode(int tag, List<int> content) {
  final n = content.length;
  final len = <int>[];
  if (n < 0x80) {
    len.add(n);
  } else {
    for (var v = n; v > 0; v >>= 8) {
      len.insert(0, v & 0xff);
    }
    len.insert(0, 0x80 | len.length);
  }
  return Uint8List.fromList([tag, ...len, ...content]);
}
