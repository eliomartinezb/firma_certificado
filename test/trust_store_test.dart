import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:firma_movil/core/revocation.dart';
import 'package:firma_movil/core/x509.dart';
import 'package:firma_movil/data/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('la app carga todas las entidades y reconoce lo que emiten', () async {
    final anchors = await TrustStore.load();
    expect(anchors, hasLength(35));
    expect(anchors.every((c) => c.isCA), isTrue);

    // Un certificado emitido por una raíz incluida debe llegar hasta ella.
    var issued = 0;
    for (final c in anchors.where((c) => !c.isSelfIssued)) {
      final others = anchors.where((a) => a != c).toList();
      if (!others.any(c.isIssuedBy)) continue;
      issued++;
      expect(buildChain(c, anchors: others, at: c.notBefore.add(const Duration(days: 1))).trust,
          Trust.trusted, reason: c.commonName);
    }
    expect(issued, 17);
  });

  test('sólo la clave renovada de la misma entidad cuenta como suya', () async {
    final anchors = await TrustStore.load();
    X509Cert ca(String f) => X509Cert(File('assets/cas/$f.cer').readAsBytesSync());
    final old = ca('bce-sub-2011'), renewed = ca('bce-sub-2019');
    expect(renewalsOf(old, anchors), [renewed]);
    expect(renewalsOf(old, anchors.where((a) => a != old)), isEmpty);
    expect(renewalsOf(ca('securitydata-subca1'), anchors), isEmpty);
    expect(renewalsOf(ca('uanataca-ca2-2016'), anchors), isEmpty);
  });

  test('cada archivo coincide con la huella anotada en LEEME.md', () {
    final notes = File('assets/cas/LEEME.md').readAsStringSync();
    for (final f in Directory('assets/cas').listSync().whereType<File>()) {
      if (!f.path.endsWith('.cer')) continue;
      final name = f.uri.pathSegments.last;
      expect(notes, contains('| $name |'));
      expect(notes, contains(sha256.convert(f.readAsBytesSync()).toString()), reason: name);
    }
  });
}
