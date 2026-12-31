package com.eliomartinezb.punoyletra

import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Sin capturas, grabación de pantalla ni vista en apps recientes.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        // Otra app no puede dibujar encima para engañar al usuario o ver lo que toca.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) window.setHideOverlayWindows(true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.eliomartinezb.punoyletra/password_vault")
            .setMethodCallHandler(PasswordVault(this))
    }
}
