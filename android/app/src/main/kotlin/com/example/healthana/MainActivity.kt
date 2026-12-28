package com.example.healthana

import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.example.healthana/pantalla_alarma"
    private var estaEnPrimerPlano = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (estaTelefonoBloqueado()) {
            activarModoAlarma()
        } else {
            limpiarBanderasAlarma()
        }
    }

    override fun onResume() {
        super.onResume()
        estaEnPrimerPlano = true
    }

    override fun onPause() {
        estaEnPrimerPlano = false
        super.onPause()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (estaTelefonoBloqueado()) {
            activarModoAlarma()
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "activarModoAlarma" -> {
                        runOnUiThread { activarModoAlarma() }
                        result.success(true)
                    }
                    "desactivarModoAlarma" -> {
                        runOnUiThread { desactivarModoAlarma() }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun estaTelefonoBloqueado(): Boolean {
        val keyguardManager =
            getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        return keyguardManager?.isKeyguardLocked == true
    }

    private fun encenderPantalla() {
        try {
            val powerManager =
                getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            if (!powerManager.isInteractive) {
                @Suppress("DEPRECATION")
                val wakeLock = powerManager.newWakeLock(
                    PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                        PowerManager.ACQUIRE_CAUSES_WAKEUP,
                    "healthana:AlarmaWakeLock"
                )
                wakeLock.acquire(5000L)
            }
        } catch (_: Exception) {}
    }

    private fun activarModoAlarma() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        encenderPantalla()

        if (!estaEnPrimerPlano) {
            val intent = Intent(this, MainActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
                )
            }
            startActivity(intent)
        }
    }

    private fun limpiarBanderasAlarma() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(false)
            setTurnScreenOn(false)
        } else {
            @Suppress("DEPRECATION")
            window.clearFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    private fun desactivarModoAlarma() {
        limpiarBanderasAlarma()
        if (estaTelefonoBloqueado()) {
            moveTaskToBack(true)
        }
    }
}