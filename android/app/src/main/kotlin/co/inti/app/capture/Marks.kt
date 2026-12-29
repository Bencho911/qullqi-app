package co.inti.app.capture

import android.annotation.SuppressLint
import android.content.Context
import android.content.SharedPreferences
import android.util.Base64
import androidx.core.content.edit
import kotlin.coroutines.cancellation.CancellationException
import kotlin.properties.ReadWriteProperty
import kotlin.reflect.KProperty

// Lo poco que el lector recuerda aparte de los avisos. Va en otro archivo que la cola: si uno se daña, el
// otro sigue.

fun now() = System.currentTimeMillis()

private fun Context.prefs(): SharedPreferences =
    applicationContext.getSharedPreferences("inti.capture", Context.MODE_PRIVATE)

/** Lo que el lector anota de sí mismo. */
class Marks(c: Context) {
    private val prefs = c.prefs()

    var connectedAt by number()

    /** La última señal de que seguía leyendo, y cuánto llevaba despierto el teléfono en ese momento. */
    var aliveAt by number()
    var aliveUptime by number()
    var disconnectedAt by number()
    var shutdownAt by number()
    var pausedAt by number()
    var pausedWhy by text()

    /** La última vez que oyó algo, de cualquier app. */
    var heardAt by number()

    /** La última vez que oyó a un banco. */
    var noticeAt by number()

    /** La última revisión, y cómo salió. */
    var checkedAt by number()
    var status by text()

    /** Lo que se le está diciendo a la persona en una notificación: que quedó sordo, que le quitaron el permiso. */
    var told by text()

    /** Desde cuándo hay algo nuevo que contarle al servidor en el latido. */
    var beatDue by number()

    /** El último `resendSince` que se atendió. */
    var resent by number()

    /** La credencial que el servidor ya no recibe, y el código con que lo dijo: `<id> <código>`. */
    var rejected by text()

    /** Cuántos avisos tapados llegaron en conversaciones que no se sabe si son de un banco. No se guardan. */
    var coveredUnknown by number()

    private fun number() = object : ReadWriteProperty<Marks, Long?> {
        override fun getValue(thisRef: Marks, property: KProperty<*>) =
            prefs.getLong(property.name, 0).takeIf { it > 0 }

        override fun setValue(thisRef: Marks, property: KProperty<*>, value: Long?) =
            prefs.edit { putLong(property.name, value ?: 0) }
    }

    private fun text() = object : ReadWriteProperty<Marks, String?> {
        override fun getValue(thisRef: Marks, property: KProperty<*>) = prefs.getString(property.name, null)

        override fun setValue(thisRef: Marks, property: KProperty<*>, value: String?) =
            prefs.edit { putString(property.name, value) }
    }
}

/**
 * De quién es lo que se lee y con qué se entrega. Van juntos: así lo de una persona nunca sale con la
 * credencial de otra. No es la sesión: no ve nada, y se anula aparte.
 */
class Link(
    val server: String,
    val device: String,
    val owner: String,
    /** Desde cuándo lee para esta persona. Lo que ya estaba en la barra pudo ser de quien usaba antes el teléfono. */
    val since: Long,
    private val kept: String,
    private val sealed: Boolean,
) {
    private var opened: String? = null

    /** `null` si el teléfono ya no puede abrirlo: se sigue leyendo, y para entregar hay que volver a vincular. */
    fun secret(): String? = opened
        ?: (if (sealed) Vault.open(Base64.decode(kept, 0))?.decodeToString() else kept).also { opened = it }

    companion object {
        private var loaded = false
        private var link: Link? = null

        /** `null` si la lectura está apagada: no se guarda nada. */
        @Synchronized
        fun current(c: Context): Link? {
            if (!loaded) {
                val p = c.prefs()
                link = if (p.getBoolean("on", false)) {
                    Link(
                        p.getString("server", null).orEmpty(), p.getString("device", null).orEmpty(),
                        p.getString("owner", null).orEmpty(), p.getLong("since", 0),
                        p.getString("secret", null).orEmpty(), p.getBoolean("sealed", false),
                    )
                } else {
                    null
                }
                loaded = true
            }
            return link
        }

        /** De quién es lo que hay en este teléfono, aunque la lectura esté apagada. */
        fun lastOwner(c: Context): String? = c.prefs().getString("owner", null)

        fun save(c: Context, server: String, device: String, secret: String, owner: String) {
            val safe = Vault.seal(secret.toByteArray())
            val since = if (owner == lastOwner(c)) c.prefs().getLong("since", 0) else 0
            write(c) {
                putBoolean("on", true)
                putString("server", server.trimEnd('/').removeSuffix("/v1"))
                putString("device", device)
                putString("secret", safe?.let { Base64.encodeToString(it, Base64.NO_WRAP) } ?: secret)
                putBoolean("sealed", safe != null)
                putString("owner", owner)
                putLong("since", if (since > 0) since else now())
            }
        }

        /** Deja de leer y suelta la credencial. Lo que falta por entregar sigue siendo de la misma persona. */
        fun drop(c: Context) = write(c) { putBoolean("on", false).remove("secret").remove("device") }

        /** Olvida a la persona: de quién era, desde cuándo y todo lo anotado. */
        fun forget(c: Context) = write(c) { clear() }

        // Si no quedó en el disco falla: al volver a arrancar se leería para quien ya se fue, o para nadie.
        @SuppressLint("ApplySharedPref")
        @Synchronized
        private fun write(c: Context, change: SharedPreferences.Editor.() -> Unit) {
            loaded = false
            check(c.prefs().edit().apply(change).commit()) { "No se pudo guardar" }
        }
    }
}

/** Lo que falló por dentro. Se anota dónde y qué clase de falla, nunca el contenido, y viaja en el latido. */
object Problems {
    private const val PREFIX = "problem/"

    fun note(c: Context, where: String, t: Throwable) {
        val ours = t.stackTrace.firstOrNull { it.className.startsWith("co.inti.") }
        note(c, where, t.javaClass.simpleName + ours?.let { "@${it.fileName}:${it.lineNumber}" }.orEmpty())
    }

    @Synchronized
    fun note(c: Context, where: String, what: String) {
        // Anotar una falla no puede causar otra.
        runCatching {
            val key = "$PREFIX$where/$what"
            val times = c.prefs().getString(key, null)?.substringBefore('|')?.toIntOrNull() ?: 0
            c.prefs().edit { putString(key, "${times + 1}|${now()}") }
        }
    }

    fun all(c: Context): List<Problem> = c.prefs().all.mapNotNull { (key, value) ->
        if (!key.startsWith(PREFIX)) return@mapNotNull null
        val (times, at) = (value as String).split('|')
        Problem(key.removePrefix(PREFIX).substringBefore('/'), key.substringAfterLast('/'), times.toInt(), at.toLong())
    }

    /** Ya se le contaron al servidor. Lo que volvió a pasar entre tanto se queda. */
    @Synchronized
    fun forget(c: Context, told: List<Problem>) {
        val today = all(c)
        c.prefs().edit { for (p in told) if (p in today) remove("$PREFIX${p.where}/${p.what}") }
    }
}

/** Nada de lo que falle adentro puede tumbar al lector, pero tampoco se calla. `true` si salió bien. */
inline fun guard(c: Context, where: String, block: () -> Unit): Boolean = try {
    block()
    true
} catch (t: Throwable) {
    if (t !is CancellationException) Problems.note(c, where, t)
    false
}
