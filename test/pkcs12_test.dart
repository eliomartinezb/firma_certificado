import 'dart:typed_data';

import 'package:firma_movil/core/pkcs12.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  for (final f in ['ana_antiguo.p12', 'ana_moderno.p12']) {
    test('lee $f con su cadena completa', () {
      final id = identity(f);
      expect(id.certificate.commonName, 'ANA MARÍA PEÑA LÓPEZ');
      expect(id.certificate.idNumber, '1700000001');
      expect(id.chain, [id.certificate, intermediate, root]);
    });
    test('rechaza contraseña incorrecta en $f', () {
      expect(() => readPkcs12(fixture(f), 'otra'), throwsA(isA<WrongPassword>()));
      expect(() => readPkcs12(fixture(f), ''), throwsA(isA<WrongPassword>()));
    });
  }
  test('rechaza archivos que no son p12', () {
    for (final b in [Uint8List(0), Uint8List(50), fixture('raiz.cer')]) {
      expect(() => readPkcs12(b, 'x'), throwsA(isA<InvalidCertificateFile>()));
    }
  });
}
