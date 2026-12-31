import Flutter
import LocalAuthentication
import Security

/// Contraseñas en el Keychain, legibles sólo con la biometría registrada al
/// guardarlas (`biometryCurrentSet`): ni el código del teléfono ni una cara o
/// huella agregada después sirven. No se copian a otros dispositivos.
final class PasswordVault: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.eliomartinezb.punoyletra/password_vault", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(PasswordVault(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "support" { return result(support()) }
    guard let args = call.arguments as? [String: String], let id = args["id"] else {
      return result(Self.failure("failed"))
    }
    switch call.method {
    case "save": result(save(id, args["password"] ?? ""))
    case "read": read(id, reason: args["reason"] ?? "", result)
    case "delete":
      let status = SecItemDelete(query(id) as CFDictionary)
      result(status == errSecSuccess || status == errSecItemNotFound ? nil : Self.failure("failed"))
    default: result(FlutterMethodNotImplemented)
    }
  }

  private static func failure(_ code: String) -> FlutterError {
    FlutterError(code: code, message: nil, details: nil)
  }

  private func support() -> String {
    var error: NSError?
    if LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
      return "ready"
    }
    switch error.map({ LAError.Code(rawValue: $0.code) }) {
    case .biometryNotAvailable: return "unsupported"
    case .biometryLockout: return "ready"
    default: return "notEnrolled"
    }
  }

  private func query(_ id: String) -> [CFString: Any] {
    [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: "com.eliomartinezb.punoyletra.password_vault",
      kSecAttrAccount: id,
    ]
  }

  private func save(_ id: String, _ password: String) -> FlutterError? {
    guard
      let access = SecAccessControlCreateWithFlags(
        nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil)
    else { return Self.failure("failed") }
    var item = query(id)
    SecItemDelete(item as CFDictionary)
    item[kSecAttrAccessControl] = access
    item[kSecValueData] = Data(password.utf8)
    return SecItemAdd(item as CFDictionary, nil) == errSecSuccess ? nil : Self.failure("failed")
  }

  private func read(_ id: String, reason: String, _ result: @escaping FlutterResult) {
    // Se autentica primero para conocer el motivo de un fallo; el Keychain exige
    // ese mismo contexto ya autenticado, así que no basta con saltarse este paso.
    let context = LAContext()
    context.localizedFallbackTitle = ""
    context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) {
      ok, error in
      var reply: Any?
      if ok {
        var q = self.query(id)
        q[kSecReturnData] = true
        q[kSecUseAuthenticationContext] = context
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data {
          reply = String(data: data, encoding: .utf8)
        } else {
          reply = Self.failure(status == errSecItemNotFound ? "missing" : "failed")
        }
      } else {
        switch (error as? LAError)?.code {
        case .userCancel, .appCancel, .systemCancel: reply = Self.failure("cancelled")
        case .biometryLockout: reply = Self.failure("lockout")
        case .biometryNotEnrolled, .passcodeNotSet: reply = Self.failure("missing")
        default: reply = Self.failure("failed")
        }
      }
      DispatchQueue.main.async { result(reply) }
    }
  }
}
