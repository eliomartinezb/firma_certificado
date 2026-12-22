// Comprueba en un computador lo que las pruebas automáticas simulan: guardar un
// certificado en el almacén del sistema, firmar, verificar y dibujar la app.
//
//   flutter build windows -t tool/comprobar_escritorio.dart
//
// Al ejecutarlo, COMPROBAR_DIR es una carpeta con ana_moderno.p12 y
// recortado.pdf (de test/fixtures); deja ahí resultado.txt y las capturas.
// Usa sólo el certificado de prueba, y lo borra al terminar.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:firma_movil/core/pdf_signer.dart';
import 'package:firma_movil/data/app_lock.dart';
import 'package:firma_movil/data/services.dart';
import 'package:firma_movil/main.dart';
import 'package:firma_movil/ui/sign_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

final _key = GlobalKey();
final _dir = Platform.environment['COMPROBAR_DIR']!;
final _log = File('$_dir/resultado.txt');
var _ok = true;

void _write(String line) => _log.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);

Future<void> _step(String name, Future<bool> Function() run) async {
  try {
    final ok = await run().timeout(const Duration(seconds: 40));
    _ok &= ok;
    _write('${ok ? 'OK' : 'FALLO'} $name');
  } catch (e) {
    _ok = false;
    _write('FALLO $name: $e');
  }
}

Future<bool> _capture(String name) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final image =
      await (_key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$_dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  return true;
}

Future<void> main() async {
  runApp(RepaintBoundary(
      key: _key, child: FirmaMovilApp(lock: AppLock(authenticate: () async => true))));
  await Future<void>.delayed(const Duration(seconds: 2));

  final store = CertificateStore();
  final p12 = File('$_dir/ana_moderno.p12').readAsBytesSync();
  final pdf = File('$_dir/recortado.pdf').readAsBytesSync();
  late SavedCertificate saved;
  late SignResult signed;

  await _step('certificados raíz', () async => (await TrustStore.load()).length == 35);
  await _step('guardar el certificado', () async {
    saved = await store.save(p12, (await openCertificate(p12, 'prueba123')).certificate);
    return (await store.list()).any((c) => c.id == saved.id);
  });
  await _step('leer el certificado', () async => (await store.read(saved)).length == p12.length);
  await _step('firmar', () async {
    signed = await signDocument(pdf, await store.read(saved), 'prueba123',
        const SignRequest(page: 0, position: Offset(0.5, 0.8)));
    File('$_dir/firmado.pdf').writeAsBytesSync(signed.pdf);
    return true;
  });
  await _step('verificar', () async => (await verifyDocument(signed.pdf)).single.intact);
  await _step('pantalla de inicio', () => _capture('inicio'));
  await _step('pantalla del documento firmado', () {
    late BuildContext context;
    void visit(Element e) => e.widget is SignPage ? context = e : e.visitChildren(visit);
    WidgetsBinding.instance.rootElement!.visitChildren(visit);
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => SignedPage(result: signed, originalName: 'recortado.pdf'))));
    return _capture('firmado');
  });
  await _step('borrar el certificado', () async {
    await store.delete(saved);
    return !(await store.list()).any((c) => c.id == saved.id);
  });
  _write(_ok ? 'TODO BIEN' : 'HAY FALLOS');
  exit(_ok ? 0 : 1);
}
