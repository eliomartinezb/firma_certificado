import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'der.dart';

class UnsupportedAlgorithm implements Exception {
  UnsupportedAlgorithm(this.oid);
  final String oid;
  @override
  String toString() => 'Algoritmo no soportado ($oid)';
}

/// Certificado X.509 con lo necesario para mostrarlo y validarlo.
class X509Cert {
  X509Cert(Uint8List bytes) : this._(Der.parse(bytes));

  X509Cert._(Der cert) : raw = cert.raw, _cert = cert {
    final tbs = cert[0];
    var i = tbs[0].tag == 0xa0 ? 1 : 0;
    serial = tbs[i].integer;
    issuer = DistinguishedName(tbs[i + 2]);
    notBefore = tbs[i + 3][0].time;
    notAfter = tbs[i + 3][1].time;
    subject = DistinguishedName(tbs[i + 4]);
    spki = tbs[i + 5];
    final exts = tbs.child(0xa3);
    if (exts != null) {
      for (final e in exts[0].children) {
        extensions[e[0].oid] = e.children.last.octets;
      }
    }
  }

  final Uint8List raw;
  final Der _cert;
  late final BigInt serial;
  late final DistinguishedName issuer, subject;
  late final DateTime notBefore, notAfter;
  late final Der spki;
  final Map<String, Uint8List> extensions = {};

  String get commonName => subject['2.5.4.3'] ?? subject.toString();
  String get issuerName => issuer['2.5.4.3'] ?? issuer.toString();
  String? get organization => subject['2.5.4.10'];

  /// Cédula/RUC/pasaporte. Las entidades ecuatorianas suelen publicarlo en una
  /// extensión propia terminada en `.3.1`; si no, está en serialNumber del sujeto.
  String? get idNumber {
    for (final e in extensions.entries) {
      if (RegExp(r'^1\.3\.6\.1\.4\.1\.\d+\.3\.1$').hasMatch(e.key)) {
        try {
          final v = Der.parse(e.value).text.trim();
          if (RegExp(r'^[A-Za-z0-9-]{5,20}$').hasMatch(v)) return v;
        } on FormatException {
          // Extensión con otro formato: se usa el sujeto.
        }
      }
    }
    return subject['2.5.4.5'];
  }

  bool get isCA {
    final e = extensions['2.5.29.19'];
    if (e == null) return false;
    final c = Der.parse(e).children;
    return c.isNotEmpty && c[0].tag == 0x01 && c[0].content.first != 0;
  }

  bool get isOcspResponder {
    final e = extensions['2.5.29.37'];
    return e != null &&
        Der.parse(e).children.any((o) => o.oid == '1.3.6.1.5.5.7.3.9');
  }

  bool isValidAt(DateTime t) => !t.isBefore(notBefore) && !t.isAfter(notAfter);

  bool get isSelfIssued => bytesEqual(issuer.raw, subject.raw);

  /// ¿Fue emitido y firmado por [ca]?
  bool isIssuedBy(X509Cert ca) {
    if (!bytesEqual(issuer.raw, ca.subject.raw)) return false;
    try {
      return verifySignature(
        algorithm: _cert[1],
        spki: ca.spki,
        data: _cert[0].raw,
        signature: _cert[2].bitString,
      );
    } on UnsupportedAlgorithm {
      return false;
    }
  }

  List<Uri> get crlUrls {
    final e = extensions['2.5.29.31'];
    return e == null ? const [] : _httpUris(Der.parse(e));
  }

  List<Uri> get ocspUrls {
    final e = extensions['1.3.6.1.5.5.7.1.1'];
    if (e == null) return const [];
    return [
      for (final d in Der.parse(e).children)
        if (d[0].oid == '1.3.6.1.5.5.7.48.1') ..._httpUris(d),
    ];
  }

  static List<Uri> _httpUris(Der node) => [
        if (node.tag == 0x86)
          ...[Uri.tryParse(node.text.trim())]
              .whereType<Uri>()
              .where((u) => u.isScheme('http') || u.isScheme('https')),
        if (node.isConstructed)
          for (final c in node.children) ..._httpUris(c),
      ];

  @override
  bool operator ==(Object other) =>
      other is X509Cert && bytesEqual(raw, other.raw);
  @override
  int get hashCode => serial.hashCode;
}

class DistinguishedName {
  DistinguishedName(Der seq) : raw = seq.raw {
    for (final rdn in seq.children) {
      for (final a in rdn.children) {
        attributes.add((a[0].oid, a[1].text));
      }
    }
  }
  final Uint8List raw;
  final List<(String, String)> attributes = [];

  String? operator [](String oid) {
    for (final a in attributes) {
      if (a.$1 == oid) return a.$2;
    }
    return null;
  }

  @override
  String toString() => attributes.map((a) => a.$2).join(', ');
}

const _digests = {
  '1.3.14.3.2.26': 'SHA-1',
  '2.16.840.1.101.3.4.2.1': 'SHA-256',
  '2.16.840.1.101.3.4.2.2': 'SHA-384',
  '2.16.840.1.101.3.4.2.3': 'SHA-512',
};
const _signatureDigests = {
  '1.2.840.113549.1.1.5': 'SHA-1',
  '1.2.840.113549.1.1.11': 'SHA-256',
  '1.2.840.113549.1.1.12': 'SHA-384',
  '1.2.840.113549.1.1.13': 'SHA-512',
  '1.2.840.10045.4.1': 'SHA-1',
  '1.2.840.10045.4.3.2': 'SHA-256',
  '1.2.840.10045.4.3.3': 'SHA-384',
  '1.2.840.10045.4.3.4': 'SHA-512',
};
const _curves = {
  '1.2.840.10045.3.1.7': 'prime256v1',
  '1.3.132.0.34': 'secp384r1',
  '1.3.132.0.35': 'secp521r1',
};

String digestName(String oid) => _digests[oid] ?? (throw UnsupportedAlgorithm(oid));

Uint8List digest(String name, List<Uint8List> parts) {
  final d = Digest(name);
  for (final p in parts) {
    d.update(p, 0, p.length);
  }
  final out = Uint8List(d.digestSize);
  d.doFinal(out, 0);
  return out;
}

RSAPublicKey? rsaPublicKey(Der spki) {
  if (spki[0][0].oid != '1.2.840.113549.1.1.1') return null;
  final k = Der.parse(spki[1].bitString);
  return RSAPublicKey(k[0].integer, k[1].integer);
}

/// Verifica una firma RSA PKCS#1 v1.5 o ECDSA. [digestOid] se usa cuando el
/// algoritmo de CMS sólo dice "RSA" o "EC" sin indicar el hash.
bool verifySignature({
  required Der algorithm,
  required Der spki,
  required Uint8List data,
  required Uint8List signature,
  String? digestOid,
}) {
  final oid = algorithm[0].oid;
  var hash = _signatureDigests[oid];
  if (hash == null &&
      digestOid != null &&
      (oid == '1.2.840.113549.1.1.1' || oid == '1.2.840.10045.2.1')) {
    hash = digestName(digestOid);
  }
  if (hash == null) throw UnsupportedAlgorithm(oid);

  final rsa = rsaPublicKey(spki);
  if (rsa != null) {
    try {
      final s = Signer('$hash/RSA')
        ..init(false, PublicKeyParameter<RSAPublicKey>(rsa));
      return s.verifySignature(data, RSASignature(signature));
    } on ArgumentError {
      return false; // Firma con tamaño o relleno inválido.
    }
  }
  final keyOid = spki[0][0].oid;
  if (keyOid != '1.2.840.10045.2.1') throw UnsupportedAlgorithm(keyOid);
  final curveOid = spki[0][1].oid;
  final curve = _curves[curveOid] ?? (throw UnsupportedAlgorithm(curveOid));
  final params = ECDomainParameters(curve);
  try {
    final q = params.curve.decodePoint(spki[1].bitString);
    final s = Signer('$hash/ECDSA')
      ..init(false, PublicKeyParameter<ECPublicKey>(ECPublicKey(q, params)));
    final sig = Der.parse(signature);
    return s.verifySignature(data, ECSignature(sig[0].integer, sig[1].integer));
  } on ArgumentError {
    return false;
  } on FormatException {
    return false;
  }
}

enum Trust { trusted, unknownIssuer }

class ChainResult {
  ChainResult(this.trust, this.chain);
  final Trust trust;

  /// Desde el certificado del firmante hacia la raíz.
  final List<X509Cert> chain;
  X509Cert? get issuer => chain.length > 1 ? chain[1] : null;
}

/// Construye la cadena verificando cada firma. Sólo es de confianza si llega a
/// uno de los [anchors]; que el documento traiga su propia raíz no basta.
ChainResult buildChain(
  X509Cert leaf, {
  Iterable<X509Cert> pool = const [],
  Iterable<X509Cert> anchors = const [],
  required DateTime at,
}) {
  final chain = [leaf];
  if (anchors.contains(leaf)) return ChainResult(Trust.trusted, chain);
  final candidates = {...anchors, ...pool};
  while (chain.length < 8 && !chain.last.isSelfIssued) {
    X509Cert? next;
    for (final c in candidates) {
      if (c.isCA &&
          !chain.contains(c) &&
          c.isValidAt(at) &&
          chain.last.isIssuedBy(c)) {
        next = c;
        break;
      }
    }
    if (next == null) break;
    chain.add(next);
    if (anchors.contains(next)) return ChainResult(Trust.trusted, chain);
  }
  return ChainResult(Trust.unknownIssuer, chain);
}
