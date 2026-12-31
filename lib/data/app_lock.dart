import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

import 'password_vault.dart';

/// Bloquea la app hasta que el dueño del teléfono se identifique, y otra vez si
/// pasa más de [grace] en segundo plano. Admite el código del teléfono para no
/// dejar fuera a quien no puede usar la biometría; firmar no lo admite.
///
/// En Linux la comprobación la hace polkit (`linux/runner/identity.cc`) y sólo
/// está disponible con la app instalada; sin instalar, se entra sin bloqueo.
class AppLock extends ChangeNotifier with WidgetsBindingObserver {
  AppLock({
    Future<bool> Function()? authenticate,
    this.now = DateTime.now,
    Duration? grace,
  })  : _authenticate = authenticate ?? _systemPrompt,
        grace = grace ?? Duration(minutes: _isMobile ? 2 : 5);

  static bool get _isMobile =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;

  final Future<bool> Function() _authenticate;
  final DateTime Function() now;
  final Duration grace;

  bool _locked = true, _covered = false, _busy = false;
  DateTime? _leftAt;
  AppLifecycleState _state = AppLifecycleState.resumed;
  String? _message;

  bool get locked => _locked;
  bool get busy => _busy;
  String? get message => _message;

  /// También se oculta al salir, para que el contenido no aparezca en la vista
  /// de apps recientes.
  bool get hidden => _locked || _covered;

  static Future<bool> _systemPrompt() =>
      defaultTargetPlatform == TargetPlatform.linux ? _polkitPrompt() : _localAuthPrompt();

  static Future<bool> _polkitPrompt() async {
    final r = await const MethodChannel('com.eliomartinezb.punoyletra/identity')
        .invokeMethod<String>('authenticate');
    return switch (r) {
      'ok' || 'notInstalled' => true,
      'cancelled' => throw const LocalAuthException(code: LocalAuthExceptionCode.userCanceled),
      'noAgent' => throw const LocalAuthException(code: LocalAuthExceptionCode.uiUnavailable),
      _ => throw const LocalAuthException(code: LocalAuthExceptionCode.unknownError),
    };
  }

  static Future<bool> _localAuthPrompt() => LocalAuthentication().authenticate(
        localizedReason: defaultTargetPlatform == TargetPlatform.macOS
            ? 'entrar a Puño y Letra' // macOS escribe «“Puño y Letra” intenta…» antes.
            : 'Confirme que es el dueño de este dispositivo para entrar.',
        authMessages: const [
          AndroidAuthMessages(signInTitle: 'Entrar a Puño y Letra', signInHint: ''),
        ],
      );

  Future<void> unlock() async {
    if (!_locked || _busy) return;
    _busy = true;
    _message = null;
    notifyListeners();
    try {
      _locked = !await _authenticate();
    } on LocalAuthException catch (e) {
      _message = switch (e.code) {
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled ||
        LocalAuthExceptionCode.timeout =>
          null,
        LocalAuthExceptionCode.noCredentialsSet =>
          'Este dispositivo no tiene bloqueo de pantalla. Active un código, huella o rostro '
              'en sus ajustes para poder usar la app.',
        LocalAuthExceptionCode.noBiometricHardware ||
        LocalAuthExceptionCode.noBiometricsEnrolled
            when defaultTargetPlatform == TargetPlatform.windows =>
          'Active Windows Hello para poder usar la app: en Configuración, Cuentas, Opciones '
              'de inicio de sesión. Basta con crear un PIN.',
        LocalAuthExceptionCode.uiUnavailable when defaultTargetPlatform == TargetPlatform.linux =>
          'El sistema no pudo pedirle su contraseña. Instale o inicie un agente de polkit, como '
              'policykit-1-gnome, e inténtelo de nuevo.',
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout =>
          'Demasiados intentos. Bloquee y desbloquee el dispositivo, e inténtelo de nuevo.',
        _ => 'No se pudo comprobar su identidad. Inténtelo de nuevo.',
      };
    } catch (_) {
      _message = 'No se pudo comprobar su identidad. Inténtelo de nuevo.';
    }
    _busy = false;
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Al volver también se pasa por «oculta»; sólo cuenta al salir.
    final leaving = state.index > _state.index;
    _state = state;
    if (state != AppLifecycleState.resumed) {
      // El aviso de Face ID o huella también deja la app inactiva. En un
      // computador, «inactiva» es sólo que otra ventana está al frente.
      if (_isMobile && !PasswordVault.prompting) _covered = true;
      final left = !_isMobile || state != AppLifecycleState.inactive;
      if (!_busy && leaving && left) _leftAt ??= now();
      notifyListeners();
      return;
    }
    _covered = false;
    final left = _leftAt;
    _leftAt = null;
    if (left != null) {
      final away = now().difference(left);
      // Un tiempo negativo indica que se atrasó el reloj del teléfono.
      if (away.isNegative || away > grace) {
        _locked = true;
        FocusManager.instance.primaryFocus?.unfocus();
      }
    }
    notifyListeners();
    // Sólo al volver de otra app: si se cancela el aviso, no se repite solo.
    if (_locked && left != null) unlock();
  }

  /// Con la app bloqueada, «atrás» no debe cerrar pantallas que no se ven.
  @override
  Future<bool> didPopRoute() async => _locked;
}
