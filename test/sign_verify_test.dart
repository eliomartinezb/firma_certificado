import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:firma_movil/core/pdf_signer.dart';
import 'package:firma_movil/core/pdf_verifier.dart';
import 'package:firma_movil/core/revocation.dart';
import 'package:firma_movil/core/x509.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'helpers.dart';

void main() {
  late Uint8List one, two;
  setUpAll(() async {
    one = await signWith(await samplePdf(pages: 2), 'ana_moderno.p12', page: 1);
    two = await signWith(one, 'luis.p12', at: const Offset(.9, .9));
    final out = Directory('build/muestras')..createSync(recursive: true);
    File('${out.path}/una.pdf').writeAsBytesSync(one);
    File('${out.path}/dos.pdf').writeAsBytesSync(two);
  });

  test('firma válida de un emisor confiable', () {
    final r = verifyPdf(one, anchors: [root]).single;
    expect(r.intact && r.coversWholeFile, isTrue);
    expect(r.signer!.commonName, 'ANA MARÍA PEÑA LÓPEZ');
    expect(r.chain!.trust, Trust.trusted);
    expect(r.time!.difference(DateTime.now().toUtc()).inMinutes.abs(), lessThan(2));
    expect(r.timeIsCertified, isFalse);
    expect(r.verdict, Verdict.indeterminate, reason: 'falta consultar revocación');
    r.revocation = const RevocationResult(Revocation.good);
    expect(r.verdict, Verdict.valid);
  });

  test('la segunda firma conserva la primera', () {
    expect(two.sublist(0, one.length), one);
    final r = verifyPdf(two, anchors: [root]);
    expect(r.map((x) => x.signer!.commonName), ['ANA MARÍA PEÑA LÓPEZ', 'LUIS TORRES']);
    expect(r.every((x) => x.intact), isTrue);
    expect(r.map((x) => x.coversWholeFile), [false, true]);
    expect(r.first.laterChangesAreSigned, isTrue);
  });

  test('un emisor desconocido nunca aparece como válido', () {
    final r = verifyPdf(one).single
      ..revocation = const RevocationResult(Revocation.good);
    expect(r.intact, isTrue);
    expect(r.verdict, Verdict.indeterminate);
  });

  test('detecta cambios en cualquier parte firmada', () {
    final gap = latin1.decode(one).lastIndexOf('/Contents <');
    for (final i in [20, 300, gap - 5, one.length - 10]) {
      final t = Uint8List.fromList(one)..[i] ^= 1;
      final r = verifyPdf(t, anchors: [root]);
      expect(r.every((x) => x.verdict == Verdict.invalid), isTrue, reason: 'byte $i');
    }
  });

  test('avisa de contenido agregado sin firmar', () {
    final r = verifyPdf(Uint8List.fromList([...one, ...utf8.encode('\n9 0 obj<<>>endobj')]),
        anchors: [root]).single
      ..revocation = const RevocationResult(Revocation.good);
    expect(r.coversWholeFile, isFalse);
    expect(r.verdict, Verdict.indeterminate);
  });

  test('rechaza un ByteRange que oculta contenido', () {
    final s = latin1.decode(one);
    final m = RegExp(r'/ByteRange\s*\[0 (\d+) (\d+) (\d+)').firstMatch(s)!;
    final b = int.parse(m[1]!);
    final t = s.replaceFirst('[0 $b ', '[0 ${b - 9} ');
    expect(verifyPdf(latin1.encode(t), anchors: [root]).single.verdict, Verdict.invalid);
  });

  test('un certificado revocado invalida la firma', () async {
    final r = verifyPdf(await signWith(await samplePdf(), 'revocado.p12'), anchors: [root]).single;
    r.revocation = parseCrl(fixture('ca.crl'), r.signer!, r.chain!.issuer!);
    expect(r.verdict, Verdict.invalid);
  });

  test('no firma con certificado caducado ni PDF dañado', () async {
    final pdf = await samplePdf();
    expect(() => signWith(pdf, 'vencido.p12'), throwsA(isA<SigningError>()));
    expect(() => signWith(Uint8List.fromList(utf8.encode('hola')), 'luis.p12'),
        throwsA(isA<SigningError>()));
  });

  test('PDF sin firmas', () async => expect(verifyPdf(await samplePdf()), isEmpty));

  test('firma páginas rotadas', () async {
    for (final a in [PdfPageRotateAngle.rotateAngle90, PdfPageRotateAngle.rotateAngle180, PdfPageRotateAngle.rotateAngle270]) {
      final s = await signWith(await samplePdf(rotate: a), 'luis.p12', at: const Offset(.95, .05));
      File('build/muestras/rot_${a.name}.pdf').writeAsBytesSync(s);
      expect(verifyPdf(s, anchors: [root]).single.intact, isTrue);
    }
  });

  test('firma páginas recortadas (CropBox)', () async {
    for (final n in ['recortado', 'recortado_90']) {
      final s = await signWith(fixture('$n.pdf'), 'luis.p12', at: const Offset(.95, .05));
      File('build/muestras/$n.pdf').writeAsBytesSync(s);
      expect(verifyPdf(s, anchors: [root]).single.intact, isTrue);
    }
  });
}
