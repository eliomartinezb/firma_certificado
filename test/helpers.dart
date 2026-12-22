import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:firma_movil/core/pdf_signer.dart';
import 'package:firma_movil/core/pkcs12.dart';
import 'package:firma_movil/core/x509.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Clave de los certificados de prueba generados por tool/gen_fixtures.sh.
const testPassword = 'prueba123';

Uint8List fixture(String n) => File('test/fixtures/$n').readAsBytesSync();
SigningIdentity identity(String n) => readPkcs12(fixture(n), testPassword);
final root = X509Cert(fixture('raiz.cer'));
final intermediate = X509Cert(fixture('subordinada.cer'));

Future<Uint8List> samplePdf({int pages = 1, PdfPageRotateAngle? rotate}) async {
  final d = PdfDocument();
  if (rotate != null) d.pageSettings.rotate = rotate;
  for (var i = 0; i < pages; i++) {
    d.pages.add().graphics.drawString(
        'Contrato de prueba, página ${i + 1}', PdfStandardFont(PdfFontFamily.helvetica, 18));
  }
  final b = Uint8List.fromList(await d.save());
  d.dispose();
  return b;
}

Future<Uint8List> signWith(Uint8List pdf, String p12,
        {int page = 0, Offset at = const Offset(.1, .5)}) =>
    signPdf(pdf, identity(p12),
        SignRequest(page: page, position: at, reason: 'Aprobación', location: 'Quito'));
