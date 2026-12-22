import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/pdf_signer.dart';
import '../core/pdf_verifier.dart';
import '../core/pkcs12.dart';
import '../core/revocation.dart';
import '../core/x509.dart';
import 'password_vault.dart';

/// Certificados raíz y subordinados empaquetados en `assets/cas/`.
class TrustStore {
  static Future<List<X509Cert>>? _cache;
  static Future<List<X509Cert>> load() => _cache ??= _load();

  static Future<List<X509Cert>> _load() async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final out = <X509Cert>[];
    for (final path in manifest.listAssets()) {
      if (!path.startsWith('assets/cas/') || !path.endsWith('.cer')) continue;
      final b = Uint8List.sublistView(await rootBundle.load(path));
      out.add(X509Cert(b));
    }
    return out;
  }
}

/// Datos públicos de un certificado guardado, para listarlo sin contraseña.
class SavedCertificate {
  SavedCertificate(this.id, this.name, this.idNumber, this.issuer, this.notAfter,
      {this.hasPassword = false});
  SavedCertificate.fromJson(Map<String, dynamic> j)
      : this(j['id'] as String, j['name'] as String, j['idNumber'] as String?,
            j['issuer'] as String, DateTime.parse(j['notAfter'] as String),
            hasPassword: j['hasPassword'] == true);
  final String id, name, issuer;
  final String? idNumber;
  final DateTime notAfter;

  /// Su contraseña está en [PasswordVault].
  final bool hasPassword;
  bool get isExpired => DateTime.now().isAfter(notAfter);
  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'idNumber': idNumber, 'issuer': issuer,
        'notAfter': notAfter.toIso8601String(), 'hasPassword': hasPassword,
      };
}

/// Guarda los .p12 en Keychain/Keystore, sólo en este dispositivo. La
/// contraseña se guarda aparte, en [PasswordVault], y sólo si el usuario quiere.
class CertificateStore {
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device),
    // El otro llavero exige un perfil de aprovisionamiento de Apple.
    mOptions: MacOsOptions(
        accessibility: KeychainAccessibility.unlocked_this_device,
        usesDataProtectionKeychain: false),
  );
  static const _index = 'cert_index';
  final _vault = PasswordVault();

  Future<List<SavedCertificate>> list() async {
    final s = await _storage.read(key: _index);
    if (s == null) return [];
    return [
      for (final j in jsonDecode(s) as List)
        SavedCertificate.fromJson(j as Map<String, dynamic>),
    ];
  }

  Future<SavedCertificate> save(Uint8List p12, X509Cert c) async {
    final id = '${c.serial.toRadixString(16)}_${c.issuer.raw.fold<int>(0, (h, b) => (h * 31 + b) & 0x7fffffff)}';
    final all = await list()
      ..removeWhere((e) => e.id == id)
      ..add(SavedCertificate(id, c.commonName, c.idNumber, c.issuerName, c.notAfter));
    await _vault.delete(id);
    await _storage.write(key: 'p12_$id', value: base64Encode(p12));
    await _write(all);
    return all.last;
  }

  Future<void> savePassword(SavedCertificate c, String password) async {
    await _vault.save(c.id, password);
    await _markPassword(c, true);
  }

  /// Pide la biometría y devuelve la contraseña guardada.
  Future<String> readPassword(SavedCertificate c, String reason) async {
    try {
      return await _vault.read(c.id, reason);
    } on VaultException catch (e) {
      if (e.error == VaultError.missing) await _markPassword(c, false);
      rethrow;
    }
  }

  Future<void> forgetPassword(SavedCertificate c) async {
    await _vault.delete(c.id);
    await _markPassword(c, false);
  }

  Future<void> _markPassword(SavedCertificate c, bool saved) async => _write([
        for (final e in await list())
          e.id == c.id
              ? SavedCertificate(e.id, e.name, e.idNumber, e.issuer, e.notAfter, hasPassword: saved)
              : e,
      ]);

  Future<Uint8List> read(SavedCertificate c) async {
    final s = await _storage.read(key: 'p12_${c.id}');
    if (s == null) {
      throw InvalidCertificateFile('El certificado ya no está en el dispositivo. Agréguelo otra vez.');
    }
    return base64Decode(s);
  }

  Future<void> delete(SavedCertificate c) async {
    await _vault.delete(c.id);
    await _write(await list()..removeWhere((e) => e.id == c.id));
    await _storage.delete(key: 'p12_${c.id}');
  }

  Future<void> _write(List<SavedCertificate> l) =>
      _storage.write(key: _index, value: jsonEncode([for (final c in l) c.toJson()]));
}

class CertificateReport {
  CertificateReport(this.certificate, this.chain, this.revocation);
  final X509Cert certificate;
  final ChainResult chain;
  final RevocationResult revocation;
}

class SignResult {
  SignResult(this.pdf, this.revocationChecked);
  final Uint8List pdf;
  final bool revocationChecked;
}

// El trabajo pesado corre en otro isolate para no congelar la interfaz. Son
// funciones de nivel superior para no capturar widgets en el mensaje.

/// La parte pública de un .p12.
typedef PublicIdentity = ({X509Cert certificate, List<X509Cert> chain});

/// Comprueba la contraseña. La clave privada no sale del isolate, cuya memoria
/// se libera al terminar.
Future<PublicIdentity> openCertificate(Uint8List p12, String password) => Isolate.run(() {
      final id = readPkcs12(p12, password);
      return (certificate: id.certificate, chain: id.chain);
    });

Future<RevocationResult> _checkRevocation(
        X509Cert c, X509Cert? issuer, List<X509Cert> anchors) =>
    Isolate.run(() => RevocationChecker().check(c, issuer, anchors: anchors));

Future<CertificateReport> validateCertificate(PublicIdentity id) async {
  final anchors = await TrustStore.load();
  final chain = buildChain(id.certificate,
      pool: id.chain, anchors: anchors, at: DateTime.now().toUtc());
  return CertificateReport(
      id.certificate, chain, await _checkRevocation(id.certificate, chain.issuer, anchors));
}

Future<List<SignatureReport>> verifyDocument(Uint8List pdf) async {
  final anchors = await TrustStore.load();
  final reports = await Isolate.run(() => verifyPdf(pdf, anchors: anchors));
  await Future.wait([
    for (final r in reports)
      if (r.intact && r.signer != null)
        _checkRevocation(r.signer!, r.chain?.issuer, anchors).then((v) => r.revocation = v),
  ]);
  return reports;
}

Future<SignResult> signDocument(
    Uint8List pdf, Uint8List p12, String password, SignRequest request) async {
  final anchors = await TrustStore.load();
  return Isolate.run(() => _sign(pdf, p12, password, request, anchors));
}

/// Todo en un mismo isolate, para que la clave privada no salga de él.
Future<SignResult> _sign(Uint8List pdf, Uint8List p12, String password, SignRequest request,
    List<X509Cert> anchors) async {
  final id = readPkcs12(p12, password);
  final chain = buildChain(id.certificate,
      pool: id.chain, anchors: anchors, at: DateTime.now().toUtc());
  final revocation =
      await RevocationChecker().check(id.certificate, chain.issuer, anchors: anchors);
  if (revocation.status == Revocation.revoked) {
    throw SigningError('Este certificado fue revocado por su emisor; no se puede firmar con él.');
  }
  final before = verifyPdf(pdf).where((r) => r.intact).length;
  final out = await signPdf(pdf, id, request);
  final after = verifyPdf(out);
  // Nunca se entrega un documento cuya firma no se pueda verificar.
  if (after.where((r) => r.intact).length != before + 1 || !after.last.coversWholeFile) {
    throw SigningError('La firma no superó la comprobación final. No se generó el documento.');
  }
  return SignResult(out, revocation.status == Revocation.good);
}
