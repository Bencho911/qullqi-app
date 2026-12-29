package co.inti.app

import android.app.UiModeManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager.LayoutParams.FLAG_SECURE
import co.inti.app.capture.CaptureBridge
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FragmentActivity: la necesita local_auth para mostrar el diálogo de huella.
//
// Los saldos no se ven en la lista de apps recientes. Las capturas de pantalla
// siguen funcionando con la app abierta: sirven para mandar un comprobante.
class MainActivity : FlutterFragmentActivity() {
    private val hidesRecents = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
    private var capture: CaptureBridge? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (hidesRecents) setRecentsScreenshotEnabled(false)
    }

    // Antes de Android 13 no se puede pedir solo eso: la ventana se marca como
    // privada mientras la app no está al frente, que es cuando se toma la foto.
    override fun onPause() {
        if (!hidesRecents) window.addFlags(FLAG_SECURE)
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        if (!hidesRecents) window.clearFlags(FLAG_SECURE)
    }

    // Lo que la app le pide al teléfono (ver lib/core/phone).
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "co.inti.app/telefono")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "ajustes" -> result.success(openSettings(call.arguments == "avisos"))
                    "tema" -> {
                        rememberTheme(call.arguments as? String)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        capture = CaptureBridge(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        capture?.close()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // Android 12 o posterior: la pantalla de arranque sale de día o de noche
    // según lo que la persona eligió en Inti.
    private fun rememberTheme(mode: String?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        getSystemService(UiModeManager::class.java).setApplicationNightMode(
            when (mode) {
                "dark" -> UiModeManager.MODE_NIGHT_YES
                "light" -> UiModeManager.MODE_NIGHT_NO
                else -> UiModeManager.MODE_NIGHT_AUTO
            },
        )
    }

    private fun openSettings(notifications: Boolean): Boolean {
        val intent = if (notifications && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null),
            )
        }
        return try {
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }
}
