import 'dart:convert';
import 'dart:typed_data';

import 'cms.dart';
import 'revocation.dart';
import 'x509.dart';

enum Verdict { valid, indeterminate, invalid }

/// Resultado de una firma del PDF.
class SignatureReport {
  SignatureReport({
    required this.intact,
    required this.coversWholeFile,
    required this.end,
    this.signer,
    this.chain,
    this.time,
    this.timeIsCertified = false,
    this.isDocumentTimestamp = false,
    this.digest,
    this.error,
  });

  /// Los bytes firmados no cambiaron y la firma corresponde al certificado.
  final bool intact;

  /// La firma cubre el archivo completo, sin nada agregado después.
  final bool coversWholeFile;
  final int end;
  final X509Cert? signer;
  final ChainResult? chain;
  final DateTime? time;

  /// La hora viene de un sello de tiempo de una entidad de confianza, no del
  /// reloj del firmante.
  final bool timeIsCertified;
  final bool isDocumentTimestamp;
  final String? digest;
  final String? error;
  RevocationResult revocation = RevocationResult.unknown;

  /// Una firma íntegra y de emisor confiable cubre el archivo entero, incluido
  /// lo agregado después.
  bool laterChangesAreSigned = false;

  bool get inValidityPeriod =>
      signer != null && signer!.isValidAt(time ?? DateTime.now().toUtc());

  Verdict get verdict {
    if (!intact || !inValidityPeriod) return Verdict.invalid;
    if (revocation.status == Revocation.revoked) {
      final before = time != null &&
          revocation.revokedAt != null &&
          time!.isBefore(revocation.revokedAt!);
      if (!before) return Verdict.invalid;
      if (!timeIsCertified) return Verdict.indeterminate;
    }
    if (chain?.trust != Trust.trusted ||
        revocation.status == Revocation.unknown ||
        (!coversWholeFile && !laterChangesAreSigned)) {
      return Verdict.indeterminate;
    }
    return Verdict.valid;
  }

  /// Explicaciones para el usuario, de la más grave a la menos grave.
  List<String> get notes => [
        ?error,
        if (!intact && error == null)
          'El documento fue alterado después de firmarse o la firma está dañada.',
        if (intact && !inValidityPeriod)
          'El certificado no estaba vigente en la fecha de la firma.',
        if (revocation.status == Revocation.revoked)
          'El certificado fue revocado por su emisor.',
        if (intact && chain?.trust != Trust.trusted)
          'El emisor del certificado no está en la lista de entidades de confianza de la app.',
        if (intact && revocation.status == Revocation.unknown)
          'No se pudo consultar si el certificado fue revocado.',
        if (intact && !coversWholeFile)
          laterChangesAreSigned
              ? 'Se agregó contenido después de esta firma (por ejemplo, otra firma), y está cubierto por una firma posterior.'
              : 'Se agregó contenido después de esta firma y ninguna firma de confianza lo cubre.',
        if (intact && time != null && !timeIsCertified)
          'La hora la declaró el dispositivo del firmante; no tiene sello de tiempo de confianza.',
      ];
}

final _byteRange = RegExp(r'/ByteRange\s*\[\s*(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s*\]');

/// Localiza y verifica todas las firmas del PDF (sin consultar la red).
List<SignatureReport> verifyPdf(Uint8List pdf, {List<X509Cert> anchors = const []}) {
  final text = latin1.decode(pdf);
  final reports = <SignatureReport>[];
  for (final m in _byteRange.allMatches(text)) {
    final r = [for (var i = 1; i <= 4; i++) int.tryParse(m[i]!) ?? -1];
    reports.add(_verifyOne(pdf, text, m.start, r, anchors));
  }
  reports.sort((a, b) => a.end.compareTo(b.end));
  final wholeSigned = reports.any((r) =>
      r.intact && r.coversWholeFile && r.chain?.trust == Trust.trusted);
  for (final r in reports) {
    r.laterChangesAreSigned = wholeSigned;
  }
  return reports;
}

SignatureReport _verifyOne(
    Uint8List pdf, String text, int pos, List<int> r, List<X509Cert> anchors) {
  final [a, b, c, d] = r;
  SignatureReport fail(String e) =>
      SignatureReport(intact: false, coversWholeFile: false, end: c + d, error: e);

  // El hueco entre los dos rangos debe contener únicamente la firma: si no,
  // se podría esconder contenido sin firmar.
  if (a != 0 || b <= 0 || c <= b || d < 0 || c + d > pdf.length) {
    return fail('El rango firmado del documento no es válido.');
  }
  final gap = text.substring(b, c);
  if (!RegExp(r'^\s*<[0-9A-Fa-f\s]*>\s*$').hasMatch(gap)) {
    return fail('El rango firmado del documento no es válido.');
  }
  final digits = gap.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
  final der = Uint8List(digits.length ~/ 2);
  for (var i = 0; i < der.length; i++) {
    der[i] = int.parse(digits.substring(2 * i, 2 * i + 2), radix: 16);
  }

  final whole = text.substring(c + d).trim().isEmpty;
  try {
    final cms = CmsSignature(der); // Ignora los ceros de relleno.
    final ok = cms.verify(
        [Uint8List.sublistView(pdf, 0, b), Uint8List.sublistView(pdf, c, c + d)]);

    var certified = false;
    DateTime? time;
    if (cms.isTimestampToken) {
      time = cms.timestampTime;
      certified = ok && _trusted(cms, time, anchors);
    } else {
      final ts = cms.validTimestamp;
      if (ts != null && _trusted(ts, ts.timestampTime, anchors)) {
        time = ts.timestampTime;
        certified = true;
      } else {
        time = cms.signingTime ?? _declaredDate(text, pos, b, c);
      }
    }
    final signer = cms.signer;
    return SignatureReport(
      intact: ok,
      coversWholeFile: whole,
      end: c + d,
      signer: signer,
      chain: signer == null
          ? null
          : buildChain(signer,
              pool: cms.certificates,
              anchors: anchors,
              at: time ?? DateTime.now().toUtc()),
      time: time,
      timeIsCertified: certified,
      isDocumentTimestamp: cms.isTimestampToken,
      digest: digestName(cms.digestOid),
    );
  } on FormatException {
    return fail('La firma está dañada o tiene un formato desconocido.');
  } on UnsupportedAlgorithm catch (e) {
    return fail('La firma usa un algoritmo no soportado (${e.oid}).');
  }
}

bool _trusted(CmsSignature ts, DateTime at, List<X509Cert> anchors) {
  final s = ts.signer;
  return s != null &&
      s.isValidAt(at) &&
      buildChain(s, pool: ts.certificates, anchors: anchors, at: at).trust ==
          Trust.trusted;
}

/// Entrada /M del diccionario de firma que contiene el ByteRange en [pos].
DateTime? _declaredDate(String text, int pos, int b, int c) {
  final start = text.lastIndexOf(RegExp(r'\d\s+obj\b'), pos);
  final end = text.indexOf('endobj', pos > c ? pos : c);
  if (start < 0 || end < 0) return null;
  final dict = start < b
      ? text.substring(start, b) + text.substring(c, end)
      : text.substring(start, end);
  final m = RegExp(
    r"/M\s*\(D:(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})(?:([+-])(\d{2})'?(\d{2})?|Z)?",
  ).firstMatch(dict);
  if (m == null) return null;
  int n(int i) => int.parse(m[i] ?? '0');
  final t = DateTime.utc(n(1), n(2), n(3), n(4), n(5), n(6));
  final off = Duration(hours: n(8), minutes: n(9));
  return m[7] == '-' ? t.add(off) : t.subtract(off);
}
