import 'dart:typed_data';

import 'der.dart';
import 'x509.dart';

const _attrMessageDigest = '1.2.840.113549.1.9.4';
const _attrSigningTime = '1.2.840.113549.1.9.5';
const _attrTimestamp = '1.2.840.113549.1.9.16.2.14';
const _tstInfo = '1.2.840.113549.1.9.16.1.4';

/// SignedData de CMS/PKCS#7 con un único firmante, como exige PDF.
class CmsSignature {
  CmsSignature(Uint8List bytes) {
    final ci = Der.parse(bytes);
    if (ci[0].oid != '1.2.840.113549.1.7.2') {
      throw const FormatException('No es SignedData');
    }
    final sd = ci[1][0];
    contentType = sd[2][0].oid;
    content = sd[2].children.length > 1 ? sd[2][1][0].octets : null;
    for (final c in sd.child(0xa0)?.children ?? const <Der>[]) {
      if (c.tag == 0x30) certificates.add(X509Cert(c.raw));
    }
    final infos = sd.children.last;
    if (infos.tag != 0x31 || infos.children.length != 1) {
      throw const FormatException('Se esperaba un único firmante');
    }
    final si = infos[0];
    final sid = si[1];
    digestOid = si[2][0].oid;
    var i = 3;
    if (si[i].tag == 0xa0) _signedAttrs = si[i++];
    _algorithm = si[i++];
    signature = si[i++].octets;
    if (i < si.children.length && si[i].tag == 0xa1) _unsignedAttrs = si[i];

    signer = certificates.where((c) {
      if (sid.tag == 0x30) {
        return bytesEqual(c.issuer.raw, sid[0].raw) && c.serial == sid[1].integer;
      }
      final ski = c.extensions['2.5.29.14'];
      return ski != null && bytesEqual(Der.parse(ski).octets, sid.octets);
    }).firstOrNull;
  }

  late final String contentType, digestOid;
  late final Uint8List? content;
  late final Uint8List signature;
  late final X509Cert? signer;
  final List<X509Cert> certificates = [];
  Der? _signedAttrs, _unsignedAttrs;
  late final Der _algorithm;

  bool get isTimestampToken => contentType == _tstInfo;

  static Der? _attr(Der? set, String oid) {
    for (final a in set?.children ?? const <Der>[]) {
      if (a[0].oid == oid) return a[1][0];
    }
    return null;
  }

  DateTime? get signingTime => _attr(_signedAttrs, _attrSigningTime)?.time;

  /// Comprueba criptográficamente que [data] es lo que firmó [signer].
  bool verify(List<Uint8List> data) {
    final cert = signer;
    if (cert == null) return false;
    final hash = digestName(digestOid);

    var signed = data;
    if (isTimestampToken) {
      if (!bytesEqual(_imprint(data), _tst[2][1].octets)) return false;
      signed = [content!];
    } else if (content != null && content!.isNotEmpty) {
      // adbe.pkcs7.sha1: el contenido firmado es el SHA-1 del documento.
      if (!bytesEqual(content!, digest('SHA-1', data))) return false;
      signed = [content!];
    }

    final attrs = _signedAttrs;
    final Uint8List toVerify;
    if (attrs != null) {
      final md = _attr(attrs, _attrMessageDigest);
      if (md == null || !bytesEqual(md.octets, digest(hash, signed))) return false;
      // Se firma la codificación SET (0x31), no la etiqueta implícita [0].
      toVerify = Uint8List.fromList(attrs.raw)..[0] = 0x31;
    } else {
      toVerify = Uint8List.fromList([for (final p in signed) ...p]);
    }
    return verifySignature(
      algorithm: _algorithm,
      spki: cert.spki,
      data: toVerify,
      signature: signature,
      digestOid: digestOid,
    );
  }

  late final Der _tst = Der.parse(content!);
  Uint8List _imprint(List<Uint8List> data) =>
      digest(digestName(_tst[2][0][0].oid), data);

  /// Hora declarada por el token (sólo si [isTimestampToken]).
  DateTime get timestampTime => _tst[4].time;

  /// Sello de tiempo de la firma, si existe y corresponde a ella.
  CmsSignature? get validTimestamp {
    final t = _attr(_unsignedAttrs, _attrTimestamp);
    if (t == null) return null;
    try {
      final token = CmsSignature(t.raw);
      return token.isTimestampToken && token.verify([signature]) ? token : null;
    } on FormatException {
      return null;
    } on UnsupportedAlgorithm {
      return null;
    }
  }
}
