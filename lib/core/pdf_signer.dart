import 'dart:typed_data';
import 'dart:ui';

import 'package:intl/intl.dart';
import 'package:qr/qr.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'pkcs12.dart';

class SigningError implements Exception {
  SigningError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Tamaño del sello visible, en puntos PDF.
const stampSize = Size(190, 58);

class SignRequest {
  const SignRequest({
    required this.page,
    required this.position,
    this.reason = '',
    this.location = '',
  });

  /// Página, desde 0.
  final int page;

  /// Esquina superior izquierda del sello, como fracción (0–1) del espacio
  /// libre de la página. Así no depende del zoom ni puede salirse de ella.
  final Offset position;
  final String reason, location;
}

class _Signer extends IPdfExternalSigner {
  _Signer(this.identity);
  final SigningIdentity identity;
  @override
  DigestAlgorithm get hashAlgorithm => DigestAlgorithm.sha256;
  @override
  Future<SignerResult?> sign(List<int> message) async => signSync(message);
  @override
  SignerResult? signSync(List<int> message) =>
      SignerResult(identity.sign(Uint8List.fromList(message)));
}

/// Firma [pdf] en formato PAdES básico (ETSI.CAdES.detached, SHA-256) como
/// actualización incremental, de modo que las firmas anteriores se conservan.
Future<Uint8List> signPdf(
    Uint8List pdf, SigningIdentity identity, SignRequest request,
    {DateTime? now}) async {
  final date = now ?? DateTime.now();
  final cert = identity.certificate;
  if (!cert.isValidAt(date.toUtc())) {
    throw SigningError(date.toUtc().isAfter(cert.notAfter)
        ? 'El certificado está caducado; no se puede firmar con él.'
        : 'El certificado todavía no está vigente.');
  }
  final PdfDocument doc;
  try {
    doc = PdfDocument(inputBytes: pdf);
  } catch (_) {
    throw SigningError(
        'No se pudo abrir el PDF. Puede estar dañado o protegido con contraseña.');
  }
  try {
    final page = doc.pages[request.page];
    final turns = switch (page.rotation) {
      PdfPageRotateAngle.rotateAngle0 => 0,
      PdfPageRotateAngle.rotateAngle90 => 1,
      PdfPageRotateAngle.rotateAngle180 => 2,
      PdfPageRotateAngle.rotateAngle270 => 3,
    };
    final bounds = stampBounds(page.size, turns, request.position);
    final signature = PdfSignature(
      signedName: cert.commonName,
      reason: request.reason.isEmpty ? null : request.reason,
      locationInfo: request.location.isEmpty ? null : request.location,
      cryptographicStandard: CryptographicStandard.cades,
      digestAlgorithm: DigestAlgorithm.sha256,
      signedDate: date,
    )..addExternalSigner(
        _Signer(identity), [for (final c in identity.chain) c.raw]);
    final field = PdfSignatureField(
        page, 'Firma_${date.microsecondsSinceEpoch}',
        bounds: bounds, signature: signature);
    doc.form.fields.add(field);
    final g = field.appearance.normal.graphics!;
    // Gira el dibujo en sentido contrario a la página para que se lea derecho.
    switch (turns) {
      case 1:
        g.translateTransform(0, stampSize.width);
        g.rotateTransform(-90);
      case 2:
        g.translateTransform(stampSize.width, stampSize.height);
        g.rotateTransform(180);
      case 3:
        g.translateTransform(stampSize.height, 0);
        g.rotateTransform(90);
    }
    _drawStamp(g, cert.commonName, date, request);
    return Uint8List.fromList(await doc.save());
  } finally {
    doc.dispose();
  }
}

/// Convierte la posición elegida sobre la página tal como se ve (girada) al
/// sistema de coordenadas sin girar que usa el PDF.
Rect stampBounds(Size page, int turns, Offset position) {
  final seen = turns.isOdd ? page.flipped : page;
  final sw = stampSize.width, sh = stampSize.height;
  final x = (seen.width - sw).clamp(0, double.infinity) * position.dx;
  final y = (seen.height - sh).clamp(0, double.infinity) * position.dy;
  return switch (turns) {
    1 => Rect.fromLTWH(y, page.height - x - sw, sh, sw),
    2 => Rect.fromLTWH(page.width - x - sw, page.height - y - sh, sw, sh),
    3 => Rect.fromLTWH(page.width - y - sh, x, sh, sw),
    _ => Rect.fromLTWH(x, y, sw, sh),
  };
}

void _drawStamp(PdfGraphics g, String name, DateTime date, SignRequest r) {
  final when = DateFormat('dd/MM/yyyy HH:mm:ss').format(date);
  final offset = date.timeZoneOffset;
  final zone = 'UTC${offset.isNegative ? '-' : '+'}'
      '${offset.inHours.abs().toString().padLeft(2, '0')}:'
      '${(offset.inMinutes.abs() % 60).toString().padLeft(2, '0')}';
  final qr = QrImage(QrCode(
    payload: QrPayload.fromString('FIRMADO POR: $name\nFECHA: $when $zone'
        '${r.reason.isEmpty ? '' : '\nRAZON: ${r.reason}'}'
        '${r.location.isEmpty ? '' : '\nLUGAR: ${r.location}'}'),
    errorCorrectLevel: QrErrorCorrectLevel.low,
  ));
  final black = PdfSolidBrush(PdfColor(20, 20, 20));
  final h = stampSize.height, cell = h / qr.moduleCount;
  // Une los módulos contiguos para evitar líneas blancas al renderizar.
  for (var y = 0; y < qr.moduleCount; y++) {
    for (var x = 0; x < qr.moduleCount; x++) {
      if (!qr.isDark(y, x)) continue;
      final from = x;
      while (x + 1 < qr.moduleCount && qr.isDark(y, x + 1)) {
        x++;
      }
      g.drawRectangle(
          brush: black,
          bounds: Rect.fromLTWH(from * cell, y * cell, (x - from + 1) * cell, cell));
    }
  }
  final left = h + 6, w = stampSize.width - left;
  final small = PdfStandardFont(PdfFontFamily.helvetica, 6.5);
  g.drawString('Firmado electrónicamente por:', small,
      brush: black, bounds: Rect.fromLTWH(left, 3, w, 10));
  g.drawString(_latin1(name), PdfStandardFont(PdfFontFamily.helvetica, 9.5, style: PdfFontStyle.bold),
      brush: black,
      bounds: Rect.fromLTWH(left, 13, w, 34),
      format: PdfStringFormat(wordWrap: PdfWordWrapType.word));
  g.drawString('$when $zone', small,
      brush: black, bounds: Rect.fromLTWH(left, h - 11, w, 10));
}

/// Las fuentes estándar de PDF sólo cubren Latin-1 (incluye tildes y ñ).
String _latin1(String s) =>
    String.fromCharCodes(s.runes.map((r) => r > 255 ? 0x3f : r));
