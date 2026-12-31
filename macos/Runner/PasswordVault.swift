import CryptoKit
import FlutterMacOS
import LocalAuthentication

/// Contraseñas cifradas con una clave del Secure Enclave de esta Mac, que sólo
/// funciona con las huellas registradas al guardarla: ni la contraseña del
/// usuario de la Mac ni una huella agregada después sirven.
///
/// No usa el Keychain como en iOS porque en macOS eso exige un perfil de
/// aprovisionamiento de Apple para poder pedir la huella.
final class PasswordVault: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.eliomartinezb.punoyletra/password_vault", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(PasswordVault(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "support" { return result(support()) }
    guard let args = call.arguments as? [String: String], let id = args["id"] else {
      return result(Self.failure("failed"))
    }
    switch call.method {
    case "save":
      do {
        try save(id, args["password"] ?? "")
        result(nil)
      } catch { result(Self.failure("failed")) }
    case "read": read(id, reason: args["reason"] ?? "", result)
    case "delete":
      UserDefaults.standard.removeObject(forKey: key(id))
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private static func failure(_ code: String) -> FlutterError {
    FlutterError(code: code, message: nil, details: nil)
  }

  private func key(_ id: String) -> String { "password_vault_\(id)" }

  private func support() -> String {
    guard SecureEnclave.isAvailable else { return "unsupported" }
    var error: NSError?
    if LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
      return "ready"
    }
    switch error.map({ LAError.Code(rawValue: $0.code) }) {
    case .biometryLockout: return "ready"
    case .biometryNotEnrolled: return "notEnrolled"
    default: return "unsupported"
    }
  }

  private func symmetricKey(_ secret: SharedSecret, _ id: String) -> SymmetricKey {
    secret.hkdfDerivedSymmetricKey(
      using: SHA256.self, salt: Data(), sharedInfo: Data(key(id).utf8), outputByteCount: 32)
  }

  private func save(_ id: String, _ password: String) throws {
    guard
      let access = SecAccessControlCreateWithFlags(
        nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
        [.privateKeyUsage, .biometryCurrentSet], nil)
    else { throw CryptoKitError.incorrectParameterSize }
    let enclave = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access)
    let ephemeral = P256.KeyAgreement.PrivateKey()
    let secret = try ephemeral.sharedSecretFromKeyAgreement(with: enclave.publicKey)
    let box = try AES.GCM.seal(Data(password.utf8), using: symmetricKey(secret, id))
    UserDefaults.standard.set(
      [
        "key": enclave.dataRepresentation,
        "peer": ephemeral.publicKey.x963Representation,
        "box": box.combined!,
      ], forKey: key(id))
  }

  private func read(_ id: String, reason: String, _ result: @escaping FlutterResult) {
    guard let saved = UserDefaults.standard.dictionary(forKey: key(id)) as? [String: Data],
      let keyData = saved["key"], let peer = saved["peer"], let box = saved["box"]
    else { return result(Self.failure("missing")) }
    // Se autentica primero para conocer el motivo de un fallo; el Secure Enclave
    // exige ese mismo contexto ya autenticado para usar la clave.
    let context = LAContext()
    context.localizedFallbackTitle = ""
    context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) {
      ok, error in
      var reply: Any?
      if ok {
        do {
          let enclave = try SecureEnclave.P256.KeyAgreement.PrivateKey(
            dataRepresentation: keyData, authenticationContext: context)
          let secret = try enclave.sharedSecretFromKeyAgreement(
            with: P256.KeyAgreement.PublicKey(x963Representation: peer))
          let data = try AES.GCM.open(
            AES.GCM.SealedBox(combined: box), using: self.symmetricKey(secret, id))
          reply = String(data: data, encoding: .utf8)
        } catch {
          // Con la huella ya aceptada, falla si las huellas registradas cambiaron.
          reply = Self.failure("missing")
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
