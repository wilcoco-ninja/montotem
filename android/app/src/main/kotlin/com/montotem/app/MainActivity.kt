package com.montotem.app

import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// Activité racine Android.
///
/// Expose le canal `montotem/protection_ecran` : les écrans sensibles
/// (documents KYC, wallet, paiement) posent FLAG_SECURE pour interdire la
/// capture d'écran, l'enregistrement vidéo et l'aperçu dans le multitâche.
class MainActivity : FlutterActivity() {
    private val canal = "montotem/protection_ecran"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, canal)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "activer" -> {
                        window.setFlags(
                            WindowManager.LayoutParams.FLAG_SECURE,
                            WindowManager.LayoutParams.FLAG_SECURE,
                        )
                        result.success(true)
                    }
                    "desactiver" -> {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
