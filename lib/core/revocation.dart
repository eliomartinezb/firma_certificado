import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'der.dart';
import 'x509.dart';

enum Revocation { good, revoked, unknown }

class RevocationResult {
  const RevocationResult(this.status, {this.revokedAt, this.source});
  final Revocation status;
  final DateTime? revokedAt;
  final String? source;
  static const unknown = RevocationResult(Revocation.unknown);
}

/// Consulta OCSP y, si no responde, la lista de revocación (CRL). Sólo acepta
/// respuestas vigentes y firmadas por el emisor.
class RevocationChecker {
  RevocationChecker([http.Client? client]) : _client = client ?? http.Client();
  final http.Client _client;
  static const _timeout = Duration(seconds: 12);
  static const _maxBytes = 30 * 1024 * 1024;

  /// [anchors] permite reconocer respuestas firmadas con la clave renovada de
  /// la misma entidad; ver [renewalsOf].
  Future<RevocationResult> check(X509Cert cert, X509Cert? issuer,
      {Iterable<X509Cert> anchors = const []}) async {
    if (issuer == null) return RevocationResult.unknown;
    final renewed = renewalsOf(issuer, anchors);
    for (final (urls, isOcsp) in [(cert.ocspUrls, true), (cert.crlUrls, false)]) {
      for (final url in urls) {
        try {
          final request = http.Request(isOcsp ? 'POST' : 'GET', url);
          if (isOcsp) {
            request.headers['Content-Type'] = 'application/ocsp-request';
            request.bodyBytes = ocspRequest(cert, issuer);
          }
          final body = await _fetch(request).timeout(_timeout);
          final r = isOcsp
              ? parseOcsp(body, cert, issuer, renewed: renewed)
              : parseCrl(body, cert, issuer, renewed: renewed);
          if (r.status != Revocation.unknown) return r;
        } on FormatException {
          continue;
        } on UnsupportedAlgorithm {
          continue;
        } on TimeoutException {
          continue;
        } on http.ClientException {
          continue;
        } on IOException {
          continue;
        }
      }
    }
    return RevocationResult.unknown;
  }

  Future<Uint8List> _fetch(http.Request request) async {
    final r = await _client.send(request);
    if (r.statusCode != 200) throw http.ClientException('HTTP ${r.statusCode}');
    final b = BytesBuilder(copy: false);
    await for (final chunk in r.stream) {
      b.add(chunk);
      if (b.length > _maxBytes) throw http.ClientException('Respuesta muy grande');
    }
    return b.takeBytes();
  }
}

/// Otros certificados de confianza de la misma entidad que [issuer]: mismo
/// nombre y mismo emisor. Al renovar su clave, una entidad (el Banco Central,
/// en 2019) firma con la nueva el estado de los certificados anteriores.
List<X509Cert> renewalsOf(X509Cert issuer, Iterable<X509Cert> anchors) => [
      if (anchors.contains(issuer))
        for (final a in anchors)
          if (a != issuer &&
              a.isCA &&
              bytesEqual(a.subject.raw, issuer.subject.raw) &&
              bytesEqual(a.issuer.raw, issuer.issuer.raw))
            a,
    ];

Uint8List _certId(X509Cert cert, X509Cert issuer) => derEncode(0x30, [
      ...derEncode(0x30, [
        ...[0x06, 0x05, 0x2b, 0x0e, 0x03, 0x02, 0x1a], // SHA-1
        ...[0x05, 0x00],
      ]),
      ...derEncode(0x04, digest('SHA-1', [issuer.subject.raw])),
      ...derEncode(0x04, digest('SHA-1', [issuer.spki[1].bitString])),
      ...derEncode(0x02, _serialBytes(cert)),
    ]);

List<int> _serialBytes(X509Cert c) {
  final tbs = Der.parse(c.raw)[0];
  return tbs[tbs[0].tag == 0xa0 ? 1 : 0].content;
}

Uint8List ocspRequest(X509Cert cert, X509Cert issuer) => derEncode(
    0x30, derEncode(0x30, derEncode(0x30, derEncode(0x30, _certId(cert, issuer)))));

bool _fresh(DateTime from, DateTime? until, DateTime now) {
  const skew = Duration(minutes: 5);
  return !from.isAfter(now.add(skew)) &&
      !(until ?? from.add(const Duration(days: 7))).isBefore(now.subtract(skew));
}

RevocationResult parseOcsp(Uint8List body, X509Cert cert, X509Cert issuer,
    {DateTime? now, List<X509Cert> renewed = const []}) {
  final at = (now ?? DateTime.now()).toUtc();
  final r = Der.parse(body);
  if (r[0].integer != BigInt.zero) return RevocationResult.unknown;
  final basic = Der.parse(r[1][0][1].octets);
  final tbs = basic[0];

  // Firma el propio emisor, o un certificado suyo autorizado para OCSP.
  final authorities = [issuer, ...renewed.where((c) => c.isValidAt(at))];
  final signers = [...authorities];
  for (final c in basic.child(0xa0)?[0].children ?? const <Der>[]) {
    final d = X509Cert(c.raw);
    if (d.isOcspResponder && d.isValidAt(at) && authorities.any(d.isIssuedBy)) signers.add(d);
  }
  final ok = signers.any((s) => verifySignature(
      algorithm: basic[1], spki: s.spki, data: tbs.raw, signature: basic[2].bitString));
  if (!ok) return RevocationResult.unknown;

  final id = Der.parse(_certId(cert, issuer));
  for (final s in tbs.children.lastWhere((c) => c.tag == 0x30).children) {
    final sid = s[0];
    if (sid[0][0].oid != id[0][0].oid ||
        !bytesEqual(sid[1].content, id[1].content) ||
        !bytesEqual(sid[2].content, id[2].content) ||
        sid[3].integer != cert.serial) {
      continue;
    }
    if (!_fresh(s[2].time, s.child(0xa0)?[0].time, at)) continue;
    if (s[1].tag == 0x80) return const RevocationResult(Revocation.good, source: 'OCSP');
    if (s[1].tag == 0xa1) {
      return RevocationResult(Revocation.revoked, revokedAt: s[1][0].time, source: 'OCSP');
    }
  }
  return RevocationResult.unknown;
}

RevocationResult parseCrl(Uint8List body, X509Cert cert, X509Cert issuer,
    {DateTime? now, List<X509Cert> renewed = const []}) {
  final at = (now ?? DateTime.now()).toUtc();
  final crl = Der.parse(body);
  final tbs = crl[0];
  var i = tbs[0].tag == 0x02 ? 2 : 1;
  if (!bytesEqual(tbs[i++].raw, issuer.subject.raw)) return RevocationResult.unknown;
  final signers = [issuer, ...renewed.where((c) => c.isValidAt(at))];
  if (!signers.any((s) => verifySignature(
      algorithm: crl[1], spki: s.spki, data: tbs.raw, signature: crl[2].bitString))) {
    return RevocationResult.unknown;
  }
  bool isTime(int n) =>
      n < tbs.children.length && (tbs[n].tag == 0x17 || tbs[n].tag == 0x18);
  final from = tbs[i++].time;
  final until = isTime(i) ? tbs[i++].time : null;
  if (!_fresh(from, until, at)) return RevocationResult.unknown;
  if (i < tbs.children.length && tbs[i].tag == 0x30) {
    for (final e in tbs[i].children) {
      if (e[0].integer == cert.serial) {
        return RevocationResult(Revocation.revoked, revokedAt: e[1].time, source: 'CRL');
      }
    }
  }
  return const RevocationResult(Revocation.good, source: 'CRL');
}
