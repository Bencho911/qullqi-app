package co.inti.app.capture

import android.app.Activity
import android.app.ActivityManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.UserManager
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Lo que la app le pide al lector (lib/features/bank_notices/data/bank_notice_reader.dart). El lector no la
 * necesita: arranca solo y sigue con la app cerrada.
 */
class CaptureBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val app: Context = activity.applicationContext
    private val scope = MainScope()
    private val channel = MethodChannel(messenger, "co.inti.app/avisos")
    private val tellDelivered: (Int) -> Unit = { count -> scope.launch { channel.invokeMethod("entregado", count) } }

    init {
        Uploader.onDelivered = tellDelivered
        channel.setMethodCallHandler { call, result ->
            scope.launch {
                try {
                    val answer = answer(call)
                    if (answer === MISSING) result.notImplemented() else result.success(answer)
                } catch (t: Throwable) {
                    Problems.note(app, "bridge", t)
                    result.error("lector", t.javaClass.simpleName, null)
                }
            }
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        if (Uploader.onDelivered === tellDelivered) Uploader.onDelivered = null
        scope.cancel()
    }

    private suspend fun answer(call: MethodCall): Any? = when (call.method) {
        "estado" -> state()
        "permiso" -> Permission.open(activity)
        "vincular" -> {
            fun arg(name: String) = requireNotNull(call.argument<String>(name)) { name }
            link(arg("server"), arg("device"), arg("secret"), arg("owner"))
            null
        }
        // Si la persona cierra la app a la mitad, igual se apaga.
        "desvincular" -> withContext(NonCancellable) { stop(erase = call.argument<Boolean>("erase") == true) }
        "probar" -> {
            Health.check(app)
            state()
        }
        "catalogo" -> {
            if (Catalogs.offer(app, call.arguments as String)) BankNotificationListener.sweepSoon(app)
            Catalogs.current(app).version
        }
        else -> MISSING
    }

    /** Empieza a leer para [owner]. Si lo que hay es de otra persona, primero se borra. */
    private fun link(server: String, device: String, secret: String, owner: String) {
        val store = CaptureStore.of(app)
        val marks = Marks(app)
        val returning = Link.lastOwner(app) == owner
        if (!returning) forget()
        // El servidor no reconoció la credencial de antes: pudo perder lo último. Lo repetido no hace daño.
        val lost = marks.rejected != null
        Link.save(app, server, device, secret, owner)
        marks.rejected = null
        if (lost) store.resendAll(owner)
        Health.schedule(app)
        val reader = BankNotificationListener.live
        if (reader != null) reader.resume() else Health.start(app)
        Uploader.kick(app)
    }

    /**
     * Deja de leer. Lo que falta por entregar se intenta una última vez y, si no sale, se queda en el teléfono a
     * nombre de la persona: devuelve cuántos son. Con [erase] no queda nada.
     */
    private suspend fun stop(erase: Boolean): Int {
        Health.cancel(app)
        if (erase) {
            forget()
            return 0
        }
        val link = Link.current(app)
        if (link != null) {
            withTimeoutOrNull(5_000) { Uploader.flushNow(app).join() }
            // En esos segundos pudo entrar otra persona: lo suyo no se apaga.
            if (Link.current(app)?.device == link.device) {
                BankNotificationListener.pause(app, BankNotificationListener.OFF)
                Link.drop(app)
            }
        }
        return Link.lastOwner(app)?.let { CaptureStore.of(app).waiting(it).first } ?: 0
    }

    /** Primero se suelta la credencial: desde ahí no se guarda ni sale nada, aunque borrar falle. */
    private fun forget() {
        Link.forget(app)
        CaptureStore.of(app).wipe()
    }

    private suspend fun state(): Map<String, Any?> {
        val access = BankNotificationListener.hasAccess(app)
        // Recién abierta la app, Android puede no haberlo enganchado todavía.
        val connected = access && BankNotificationListener.connects(3_000)
        val link = Link.current(app)
        if (access && !connected && link != null) Health.start(app)
        return withContext(Dispatchers.IO) {
            val marks = Marks(app)
            val store = CaptureStore.of(app)
            mapOf(
                "support" to support(),
                "status" to when {
                    !access -> Status.NO_ACCESS.wire
                    !connected -> Status.DEAF.wire
                    // Lo acaban de volver a dar y falta probarlo.
                    marks.status == null || marks.status == Status.NO_ACCESS.wire -> Status.UNPROVEN.wire
                    else -> marks.status
                },
                "owner" to link?.owner,
                "rejected" to marks.rejected?.substringAfter(' '),
                "pending" to (link?.let { store.waiting(it.owner).first } ?: 0),
                "gaps" to store.gaps().size,
                "covered" to (marks.coveredUnknown ?: 0),
                "checkedAt" to marks.checkedAt,
                "noticeAt" to marks.noticeAt,
                "catalogVersion" to Catalogs.current(app).version,
            )
        }
    }

    /** Hay teléfonos en los que Android no deja leer avisos, aunque la persona quiera. */
    private fun support(): String = when {
        Build.VERSION.SDK_INT <= 29 && app.getSystemService(ActivityManager::class.java).isLowRamDevice -> "low_memory"
        Build.VERSION.SDK_INT >= 30 && app.getSystemService(UserManager::class.java).isManagedProfile -> "work_profile"
        else -> "yes"
    }

    private companion object {
        val MISSING = Any()
    }
}

/** La página donde la persona le da a Inti el permiso de leer avisos. */
object Permission {
    /** La de Inti y, si el teléfono no la tiene, la lista de todas las apps. */
    private fun pages(c: Context): List<Intent> = listOfNotNull(
        if (Build.VERSION.SDK_INT >= 30) {
            Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS).putExtra(
                Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                BankNotificationListener.component(c).flattenToString(),
            )
        } else {
            null
        },
        Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS),
    )

    fun page(c: Context): Intent? = pages(c).firstOrNull { it.resolveActivity(c.packageManager) != null }

    /** `false` si este teléfono no la deja abrir: entonces hay que decir por dónde se llega. */
    fun open(activity: Activity): Boolean = pages(activity).any {
        try {
            activity.startActivity(it)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }
}
