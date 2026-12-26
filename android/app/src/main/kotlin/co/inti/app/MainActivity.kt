package co.inti.app

import android.os.Build
import android.os.Bundle
import android.view.WindowManager.LayoutParams.FLAG_SECURE
import io.flutter.embedding.android.FlutterFragmentActivity

// FragmentActivity: la necesita local_auth para mostrar el diálogo de huella.
//
// Los saldos no se ven en la lista de apps recientes. Las capturas de pantalla
// siguen funcionando con la app abierta: sirven para mandar un comprobante.
class MainActivity : FlutterFragmentActivity() {
    private val hidesRecents = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU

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
}
