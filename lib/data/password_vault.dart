import 'package:flutter/services.dart';

enum VaultError { cancelled, lockout, missing, failed }

class VaultException implements Exception {
  VaultException(this.error);
  final VaultError error;
  @override
  String toString() => switch (error) {
        VaultError.cancelled => 'Se canceló la comprobación de identidad.',
        VaultError.lockout =>
          'Demasiados intentos. Escriba la contraseña, o bloquee y desbloquee el dispositivo.',
        VaultError.missing =>
          'La contraseña guardada ya no está disponible, quizá porque cambió la biometría '
              'del dispositivo. Escríbala de nuevo.',
        VaultError.failed => 'No se pudo usar la contraseña guardada. Escríbala.',
      };
}

enum VaultSupport { ready, notEnrolled, unsupported }

/// Contraseñas de certificados que el sistema sólo entrega tras comprobar la
/// biometría (nunca el código del teléfono), en cada lectura. Se pierden si se
/// registra otra cara o huella, y no salen del dispositivo. En Windows y Linux
/// no hay un equivalente implementado: [support] lo indica y no se guardan.
class PasswordVault {
  static const _channel = MethodChannel('com.eliomartinezb.punoyletra/password_vault');
  static int _prompts = 0;

  /// Hay un aviso biométrico del sistema en pantalla.
  static bool get prompting => _prompts > 0;

  Future<VaultSupport> support() async {
    try {
      final s = await _channel.invokeMethod<String>('support');
      return VaultSupport.values.asNameMap()[s] ?? VaultSupport.unsupported;
    } on PlatformException {
      return VaultSupport.unsupported;
    } on MissingPluginException {
      return VaultSupport.unsupported;
    }
  }

  Future<void> save(String id, String password) =>
      _call('save', {'id': id, 'password': password, 'reason': 'Guardar la contraseña'});

  /// [reason] se muestra en el aviso del sistema: dice qué se va a autorizar.
  Future<String> read(String id, String reason) async {
    final p = await _call('read', {'id': id, 'reason': reason});
    return p ?? (throw VaultException(VaultError.missing));
  }

  Future<void> delete(String id) async {
    try {
      await _call('delete', {'id': id});
    } on MissingPluginException {
      // Windows y Linux no guardan contraseñas.
    }
  }

  Future<String?> _call(String method, Map<String, String> args) async {
    _prompts++;
    try {
      return await _channel.invokeMethod<String>(method, args);
    } on PlatformException catch (e) {
      throw VaultException(VaultError.values.asNameMap()[e.code] ?? VaultError.failed);
    } finally {
      _prompts--;
    }
  }
}
