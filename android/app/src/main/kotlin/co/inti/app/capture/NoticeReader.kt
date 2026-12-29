package co.inti.app.capture

import android.app.Notification
import android.content.res.Resources
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationCompat

/** Pasa una notificación de Android a datos sueltos. Lo que se decide con ellos está en Notice.kt. */
object NoticeReader {
    fun read(sbn: StatusBarNotification): Shown {
        val n = sbn.notification
        fun text(key: String) = clean(n.extras.getCharSequence(key))
        val texts = listOf(text(Notification.EXTRA_BIG_TEXT), text(Notification.EXTRA_TEXT))
        return bare(sbn).copy(
            happenedAt = n.`when`,
            titles = listOf(text(Notification.EXTRA_TITLE), text(Notification.EXTRA_TITLE_BIG)),
            subtitle = text(Notification.EXTRA_SUB_TEXT),
            // Con un diseño propio no hay texto, pero casi siempre queda el que se lee en voz alta.
            texts = if (texts.all { it.isBlank() }) listOf(clean(n.tickerText)) else texts,
            lines = n.extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES).orEmpty().take(50).map(::clean),
            // Sin `person` lo escribió quien usa el teléfono.
            messages = NotificationCompat.MessagingStyle.extractMessagingStyleFromNotification(n)?.messages.orEmpty()
                .filter { it.person != null && !it.text.isNullOrBlank() }
                .map { Message(sender(it), clean(it.text), it.timestamp) },
        )
    }

    /** Lo que se sabe de una notificación sin abrirla. */
    fun bare(sbn: StatusBarNotification) = Shown(
        app = sbn.packageName,
        profile = sbn.user.hashCode(),
        slot = "${sbn.id}|${sbn.tag}",
        postedAt = sbn.postTime,
        summary = sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY != 0,
    )

    /** El número, si lo dice: la persona pudo guardar el del banco con otro nombre. */
    private fun sender(m: NotificationCompat.MessagingStyle.Message): String? =
        m.person?.uri?.takeIf { it.startsWith("tel:") }?.removePrefix("tel:") ?: m.person?.name?.toString()

    /** Las frases con que Android tapa un aviso: la del idioma del teléfono y las que se conocen. */
    val coveredPhrases: Set<String> by lazy {
        val system = Resources.getSystem()
        val id = system.getIdentifier("redacted_notification_message", "string", "android")
        setOfNotNull(
            if (id != 0) runCatching { fold(system.getString(id)) }.getOrNull() else null,
            fold("Contenido sensible de la notificación oculto"),
            fold("Se ocultó contenido sensible de la notificación"),
            fold("Sensitive notification content hidden"),
        )
    }
}
