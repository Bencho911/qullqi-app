package co.inti.app.capture

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationCompat
import co.inti.app.R
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.withTimeoutOrNull

/** Inti se manda un aviso sin sonido y mira si el lector lo oye: prueba el camino completo, no solo el permiso. */
object SelfTest {
    private const val CHANNEL = "revision_lector"
    private const val ID = 7401

    private class Trial(val tag: String) {
        val heard = CompletableDeferred<Unit>()
    }

    @Volatile private var trial: Trial? = null

    /** `null` si no se puede saber: la persona no deja que Inti muestre avisos. */
    suspend fun run(c: Context): Boolean? {
        var result: Boolean? = null
        guard(c, "self test") { result = tryOut(c) }
        return result
    }

    private suspend fun tryOut(c: Context): Boolean? {
        val manager = c.getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return null
        if (Build.VERSION.SDK_INT >= 26) {
            // Importancia normal: los avisos silenciosos la persona los puede apagar aparte para el lector, y
            // los de los bancos no son de esos.
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Revisión de la lectura", NotificationManager.IMPORTANCE_DEFAULT).apply {
                    description = "Un aviso sin sonido que Inti se manda, y quita enseguida, para ver si sí le llegan."
                    setSound(null, null)
                    enableVibration(false)
                    setShowBadge(false)
                },
            )
            if (manager.getNotificationChannel(CHANNEL).importance == NotificationManager.IMPORTANCE_NONE) return null
        }
        // Un teléfono dormido o muy ocupado puede demorarse: una sola falla no prueba que esté sordo.
        return once(c, manager) || once(c, manager)
    }

    private suspend fun once(c: Context, manager: NotificationManager): Boolean {
        val mine = Trial("revision-${System.nanoTime()}")
        trial = mine
        try {
            manager.notify(mine.tag, ID, notification(c))
            return withTimeoutOrNull(10_000) { mine.heard.await() } != null
        } finally {
            trial = null
            manager.cancel(mine.tag, ID)
        }
    }

    private fun notification(c: Context): Notification = NotificationCompat.Builder(c, CHANNEL)
        .setSmallIcon(R.drawable.ic_stat_inti)
        .setContentTitle("Revisando la lectura de avisos")
        .setContentText("Dura un instante.")
        .setVisibility(NotificationCompat.VISIBILITY_SECRET)
        .setLocalOnly(true)
        .setTimeoutAfter(30_000)
        .build()

    /** Si era la prueba. */
    fun heard(sbn: StatusBarNotification): Boolean = trial?.takeIf { it.tag == sbn.tag }?.heard?.complete(Unit) == true
}
