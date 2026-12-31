package com.eliomartinezb.punoyletra

import android.content.Context
import android.content.pm.ApplicationInfo
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.GeneralSecurityException
import java.security.KeyStore
import java.security.UnrecoverableKeyException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec

/**
 * Contraseñas cifradas con una clave del Keystore que sólo se puede usar tras
 * comprobar la biometría, una vez por uso. El código del teléfono no sirve, y
 * la clave se invalida si se registra otra cara o huella.
 */
class PasswordVault(private val activity: FragmentActivity) : MethodChannel.MethodCallHandler {
    private val prefs = activity.getSharedPreferences("password_vault", Context.MODE_PRIVATE)
    private val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "support") return result.success(support())
        val id = call.argument<String>("id") ?: return result.error("failed", null, null)
        val reason = call.argument<String>("reason") ?: ""
        try {
            when (call.method) {
                "save" -> save(id, call.argument<String>("password") ?: "", reason, result)
                "read" -> read(id, reason, result)
                "delete" -> { delete(id); result.success(null) }
                else -> result.notImplemented()
            }
        } catch (e: KeyPermanentlyInvalidatedException) {
            delete(id)
            result.error("missing", null, null)
        } catch (e: UnrecoverableKeyException) {
            delete(id)
            result.error("missing", null, null)
        } catch (e: Exception) {
            result.error("failed", null, null)
        }
    }

    private fun support() = when (BiometricManager.from(activity).canAuthenticate(BIOMETRIC_STRONG)) {
        BiometricManager.BIOMETRIC_SUCCESS -> "ready"
        BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> "notEnrolled"
        else -> "unsupported"
    }

    private fun alias(id: String) = "password_vault_$id"

    private fun delete(id: String) {
        prefs.edit().remove(id).commit()
        keyStore.deleteEntry(alias(id))
    }

    private fun save(id: String, password: String, reason: String, result: MethodChannel.Result) {
        delete(id)
        val key = createKey(id)
        if (!isHardwareBacked(key)) {
            delete(id)
            return result.error("failed", null, null)
        }
        val cipher = Cipher.getInstance(TRANSFORMATION).apply { init(Cipher.ENCRYPT_MODE, key) }
        authenticate(cipher, reason, result) {
            val data = it.iv + it.doFinal(password.toByteArray())
            check(prefs.edit().putString(id, Base64.encodeToString(data, Base64.NO_WRAP)).commit())
            null
        }
    }

    private fun read(id: String, reason: String, result: MethodChannel.Result) {
        val data = prefs.getString(id, null)?.let { Base64.decode(it, Base64.NO_WRAP) }
        val key = keyStore.getKey(alias(id), null) as SecretKey?
        if (data == null || key == null) return result.error("missing", null, null)
        val cipher = Cipher.getInstance(TRANSFORMATION)
            .apply { init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, data, 0, IV_SIZE)) }
        authenticate(cipher, reason, result) {
            String(it.doFinal(data, IV_SIZE, data.size - IV_SIZE))
        }
    }

    private fun createKey(id: String): SecretKey {
        fun generate(strongBox: Boolean): SecretKey {
            val spec = KeyGenParameterSpec.Builder(
                alias(id), KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setUserAuthenticationRequired(true)
                .setInvalidatedByBiometricEnrollment(true)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                spec.setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) spec.setIsStrongBoxBacked(strongBox)
            return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
                .apply { init(spec.build()) }.generateKey()
        }
        // No todos los teléfonos tienen un chip de seguridad aparte.
        return try { generate(true) } catch (e: Exception) { generate(false) }
    }

    /** Sin un chip que proteja la clave no se guarda nada. Los emuladores no lo tienen. */
    private fun isHardwareBacked(key: SecretKey): Boolean {
        if (activity.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) return true
        val info = SecretKeyFactory.getInstance(key.algorithm, "AndroidKeyStore")
            .getKeySpec(key, KeyInfo::class.java) as KeyInfo
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            return info.securityLevel == KeyProperties.SECURITY_LEVEL_TRUSTED_ENVIRONMENT ||
                info.securityLevel == KeyProperties.SECURITY_LEVEL_STRONGBOX ||
                info.securityLevel == KeyProperties.SECURITY_LEVEL_UNKNOWN_SECURE
        }
        @Suppress("DEPRECATION")
        return info.isInsideSecureHardware
    }

    private fun authenticate(
        cipher: Cipher, reason: String, result: MethodChannel.Result, use: (Cipher) -> String?
    ) {
        val callback = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult) {
                val value = try {
                    use(r.cryptoObject!!.cipher!!)
                } catch (e: GeneralSecurityException) {
                    return result.error("failed", null, null)
                } catch (e: IllegalStateException) {
                    return result.error("failed", null, null)
                }
                result.success(value)
            }

            override fun onAuthenticationError(code: Int, message: CharSequence) = result.error(
                when (code) {
                    BiometricPrompt.ERROR_USER_CANCELED, BiometricPrompt.ERROR_NEGATIVE_BUTTON,
                    BiometricPrompt.ERROR_CANCELED, BiometricPrompt.ERROR_TIMEOUT -> "cancelled"
                    BiometricPrompt.ERROR_LOCKOUT, BiometricPrompt.ERROR_LOCKOUT_PERMANENT -> "lockout"
                    else -> "failed"
                }, null, null)
        }
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle("Confirme su identidad")
            .setSubtitle(reason)
            .setNegativeButtonText("Cancelar")
            .setAllowedAuthenticators(BIOMETRIC_STRONG)
            .build()
        BiometricPrompt(activity, ContextCompat.getMainExecutor(activity), callback)
            .authenticate(info, BiometricPrompt.CryptoObject(cipher))
    }

    private companion object {
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val IV_SIZE = 12
    }
}
