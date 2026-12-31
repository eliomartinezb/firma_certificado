import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';

/// Lo que se usa de Crashlytics, para poder probar sin Firebase.
abstract interface class CrashBackend {
  bool get enabled;
  Future<void> setEnabled(bool value);
  Future<void> deletePending();
  Future<void> record(String type, StackTrace? stack, {required bool fatal});
}

class _Crashlytics implements CrashBackend {
  final _c = FirebaseCrashlytics.instance;
  @override
  bool get enabled => _c.isCrashlyticsCollectionEnabled;
  @override
  Future<void> setEnabled(bool value) => _c.setCrashlyticsCollectionEnabled(value);
  @override
  Future<void> deletePending() => _c.deleteUnsentReports();
  @override
  Future<void> record(String type, StackTrace? stack, {required bool fatal}) =>
      _c.recordError(type, stack, fatal: fatal, printDetails: false);
}

/// Informes de fallos para Firebase Crashlytics, sólo en iPhone y Android y sólo
/// si el usuario los activa. El valor dice si están activos.
///
/// De los errores de Dart se envía el tipo y el lugar del código, nunca el
/// mensaje: puede contener nombres de archivos o datos del certificado.
class CrashReports extends ValueNotifier<bool> {
  CrashReports() : super(false);

  CrashBackend? _backend;

  /// Falso en computadores, o si Firebase no pudo iniciar.
  bool get available => _backend != null;

  Future<void> start() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.iOS &&
            defaultTargetPlatform != TargetPlatform.android)) {
      return;
    }
    try {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      attach(_Crashlytics());
    } catch (_) {
      return; // La app funciona igual sin informes.
    }
    final show = FlutterError.onError;
    FlutterError.onError = (d) {
      show?.call(d);
      record(d.exception, d.stack, fatal: true);
    };
    PlatformDispatcher.instance.onError = (e, s) {
      record(e, s, fatal: true);
      return false; // Se sigue mostrando en la consola.
    };
  }

  @visibleForTesting
  void attach(CrashBackend backend) {
    _backend = backend;
    value = backend.enabled;
  }

  Future<void> choose(bool enabled) async {
    final b = _backend;
    if (b == null || enabled == value) return;
    // Lo ocurrido sin permiso no se envía después, ni al activar ni al desactivar.
    if (!enabled) await b.setEnabled(false);
    await b.deletePending();
    if (enabled) await b.setEnabled(true);
    value = enabled;
  }

  void record(Object e, StackTrace? stack, {bool fatal = false}) {
    if (!value) return;
    _backend?.record('${e.runtimeType}', stack, fatal: fatal).ignore();
  }
}

final crashReports = CrashReports();
