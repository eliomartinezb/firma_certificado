import 'dart:typed_data';

import 'package:firma_movil/core/revocation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'helpers.dart';

void main() {
  final ana = identity('ana_moderno.p12').certificate;
  final revocado = identity('revocado.p12').certificate;

  test('OCSP: vigente y revocado', () {
    expect(parseOcsp(fixture('ocsp_ana.der'), ana, intermediate).status, Revocation.good);
    final r = parseOcsp(fixture('ocsp_revocado.der'), revocado, intermediate);
    expect(r.status, Revocation.revoked);
    expect(r.revokedAt, isNotNull);
  });
  test('OCSP: no acepta la respuesta de otro certificado, alterada o vencida', () {
    expect(parseOcsp(fixture('ocsp_ana.der'), revocado, intermediate).status, Revocation.unknown);
    final bad = Uint8List.fromList(fixture('ocsp_ana.der'));
    bad[bad.length ~/ 12] ^= 1;
    Revocation s;
    try {
      s = parseOcsp(bad, ana, intermediate).status;
    } on FormatException {
      s = Revocation.unknown;
    }
    expect(s, Revocation.unknown);
    expect(parseOcsp(fixture('ocsp_ana.der'), ana, intermediate, now: DateTime(2060)).status,
        Revocation.unknown);
  });
  test('CRL: vigente, revocado y emisor equivocado', () {
    expect(parseCrl(fixture('ca.crl'), ana, intermediate).status, Revocation.good);
    expect(parseCrl(fixture('ca.crl'), revocado, intermediate).status, Revocation.revoked);
    expect(parseCrl(fixture('ca.crl'), ana, root).status, Revocation.unknown);
  });
  test('usa la CRL si OCSP falla, y no inventa un resultado sin red', () async {
    final c = RevocationChecker(MockClient((r) async => r.url.host == 'crl.test'
        ? http.Response.bytes(fixture('ca.crl'), 200)
        : http.Response('', 503)));
    final r = await c.check(revocado, intermediate);
    expect((r.status, r.source), (Revocation.revoked, 'CRL'));
    final off = RevocationChecker(MockClient((_) => throw http.ClientException('sin red')));
    expect((await off.check(ana, intermediate)).status, Revocation.unknown);
  });
}
