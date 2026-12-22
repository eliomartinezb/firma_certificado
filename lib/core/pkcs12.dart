import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'der.dart';
import 'x509.dart';

class WrongPassword implements Exception {
  @override
  String toString() => 'La contraseña del certificado no es correcta.';
}

class InvalidCertificateFile implements Exception {
  InvalidCertificateFile(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Certificado, clave privada y cadena extraídos de un archivo .p12/.pfx.
class SigningIdentity {
  SigningIdentity(this.certificate, this.key, this.chain);
  final X509Cert certificate;
  final RSAPrivateKey key;

  /// Certificado del firmante seguido de sus emisores.
  final List<X509Cert> chain;

  Uint8List sign(Uint8List data) {
    final s = Signer('SHA-256/RSA')
      ..init(true, PrivateKeyParameter<RSAPrivateKey>(key));
    return (s.generateSignature(data) as RSASignature).bytes;
  }
}

/// Lee PKCS#12 con cifrado antiguo (3DES/RC2) y moderno (PBES2 con AES).
SigningIdentity readPkcs12(Uint8List bytes, String password) {
  try {
    return _Reader(password).read(Der.parse(bytes));
  } on FormatException {
    throw InvalidCertificateFile(
        'El archivo no es un certificado .p12 o .pfx válido.');
  } on UnsupportedAlgorithm catch (e) {
    throw InvalidCertificateFile('El certificado usa un cifrado no soportado (${e.oid}).');
  }
}

class _Reader {
  _Reader(this.password);
  final String password;
  final certs = <X509Cert>[];
  final keys = <RSAPrivateKey>[];

  late final Uint8List _bmp = Uint8List.fromList([
    for (final c in password.codeUnits) ...[c >> 8, c & 0xff],
    0, 0,
  ]);

  SigningIdentity read(Der pfx) {
    if (pfx[1][0].oid != '1.2.840.113549.1.7.1') {
      throw const FormatException('PFX no soportado');
    }
    final authSafe = pfx[1][1][0].octets;
    if (pfx.children.length > 2) _checkMac(pfx[2], authSafe);

    for (final ci in Der.parse(authSafe).children) {
      switch (ci[0].oid) {
        case '1.2.840.113549.1.7.1':
          _bags(Der.parse(ci[1][0].octets));
        case '1.2.840.113549.1.7.6':
          final enc = ci[1][0][1];
          _bags(_parseDecrypted(_decrypt(enc[1], enc[2].octets)));
      }
    }
    if (keys.isEmpty) {
      throw InvalidCertificateFile('El archivo no contiene una clave privada RSA.');
    }
    for (final k in keys) {
      for (final c in certs) {
        if (rsaPublicKey(c.spki)?.modulus == k.modulus) {
          final chain = buildChain(c, pool: certs, at: DateTime.now().toUtc());
          return SigningIdentity(c, k, chain.chain);
        }
      }
    }
    throw InvalidCertificateFile('El archivo no contiene el certificado de su clave.');
  }

  void _checkMac(Der mac, Uint8List data) {
    final String name;
    try {
      name = digestName(mac[0][0][0].oid);
    } on UnsupportedAlgorithm {
      return; // MAC desconocido: el descifrado detecta la contraseña errónea.
    }
    final iterations = mac.children.length > 2 ? _count(mac[2]) : 1;
    final gen = PKCS12ParametersGenerator(Digest(name))
      ..init(_bmp, mac[1].octets, iterations);
    final h = HMac.withDigest(Digest(name))
      ..init(gen.generateDerivedMacParameters(Digest(name).digestSize));
    if (!bytesEqual(h.process(data), mac[0][1].octets)) throw WrongPassword();
  }

  /// Limita las iteraciones para que un archivo malicioso no bloquee la app.
  int _count(Der n) {
    final v = n.integer;
    if (v < BigInt.one || v > BigInt.from(10000000)) {
      throw const FormatException('Iteraciones inválidas');
    }
    return v.toInt();
  }

  void _bags(Der safe) {
    for (final bag in safe.children) {
      final v = bag[1][0];
      switch (bag[0].oid) {
        case '1.2.840.113549.1.12.10.1.1':
          _key(v);
        case '1.2.840.113549.1.12.10.1.2':
          _key(_parseDecrypted(_decrypt(v[0], v[1].octets)));
        case '1.2.840.113549.1.12.10.1.3':
          if (v[0].oid == '1.2.840.113549.1.9.22.1') {
            certs.add(X509Cert(v[1][0].octets));
          }
        case '1.2.840.113549.1.12.10.1.6':
          _bags(v);
      }
    }
  }

  void _key(Der pkcs8) {
    if (pkcs8[1][0].oid != '1.2.840.113549.1.1.1') return;
    final k = Der.parse(pkcs8[2].octets);
    keys.add(RSAPrivateKey(k[1].integer, k[3].integer, k[4].integer, k[5].integer));
  }

  Der _parseDecrypted(Uint8List b) {
    try {
      return Der.parse(b);
    } on FormatException {
      throw WrongPassword();
    }
  }

  Uint8List _decrypt(Der alg, Uint8List data) {
    final oid = alg[0].oid;
    final BlockCipher engine;
    final Uint8List key, iv;
    if (oid == '1.2.840.113549.1.5.13') {
      final kdf = alg[1][0], enc = alg[1][1];
      if (kdf[0].oid != '1.2.840.113549.1.5.12') throw UnsupportedAlgorithm(kdf[0].oid);
      final keyLen = switch (enc[0].oid) {
        '2.16.840.1.101.3.4.1.2' => 16,
        '2.16.840.1.101.3.4.1.22' => 24,
        '2.16.840.1.101.3.4.1.42' => 32,
        '1.2.840.113549.3.7' => 24,
        final o => throw UnsupportedAlgorithm(o),
      };
      engine = enc[0].oid == '1.2.840.113549.3.7' ? DESedeEngine() : AESEngine();
      final prf = switch (kdf[1].child(0x30)?[0].oid) {
        null || '1.2.840.113549.2.7' => 'SHA-1',
        '1.2.840.113549.2.9' => 'SHA-256',
        '1.2.840.113549.2.10' => 'SHA-384',
        '1.2.840.113549.2.11' => 'SHA-512',
        final o => throw UnsupportedAlgorithm(o),
      };
      key = (PBKDF2KeyDerivator(HMac.withDigest(Digest(prf)))
            ..init(Pbkdf2Parameters(kdf[1][0].octets, _count(kdf[1][1]), keyLen)))
          .process(Uint8List.fromList(utf8.encode(password)));
      iv = enc[1].octets;
    } else {
      final (keyLen, isRc2) = switch (oid) {
        '1.2.840.113549.1.12.1.3' => (24, false),
        '1.2.840.113549.1.12.1.4' => (16, false),
        '1.2.840.113549.1.12.1.5' => (16, true),
        '1.2.840.113549.1.12.1.6' => (5, true),
        _ => throw UnsupportedAlgorithm(oid),
      };
      final gen = PKCS12ParametersGenerator(SHA1Digest())
        ..init(_bmp, alg[1][0].octets, _count(alg[1][1]));
      final p = gen.generateDerivedParametersWithIV(keyLen, 8);
      var k = (p.parameters! as KeyParameter).key;
      if (keyLen == 16 && !isRc2) k = Uint8List.fromList([...k, ...k.take(8)]);
      key = k;
      iv = p.iv;
      engine = isRc2 ? RC2Engine() : DESedeEngine();
    }

    final size = engine.blockSize;
    if (data.isEmpty || data.length % size != 0 || iv.length != size) {
      throw const FormatException('Datos cifrados inválidos');
    }
    final cbc = CBCBlockCipher(engine)
      ..init(false, ParametersWithIV(KeyParameter(key), iv));
    final out = Uint8List(data.length);
    for (var i = 0; i < data.length; i += size) {
      cbc.processBlock(data, i, out, i);
    }
    final pad = out.last;
    if (pad == 0 || pad > size || out.skip(out.length - pad).any((b) => b != pad)) {
      throw WrongPassword();
    }
    return Uint8List.sublistView(out, 0, out.length - pad);
  }
}
