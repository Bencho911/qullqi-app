package co.inti.app.capture

import java.security.MessageDigest
import java.text.Normalizer

// Qué dice una notificación y qué avisos salen de ella. Sin nada de Android: se prueba en la JVM.

/** Por dónde llegó. Los nombres son los del contrato con el servidor (docs/CONTRATO.md, sección 8). */
enum class Source(val wire: String) { PUSH("push"), SMS("sms_notice") }

enum class Flag {
    /** No entró en vivo: se rescató de la barra. */
    RECOVERED,

    /** Android tapó el contenido. */
    HIDDEN,

    /** Resumen de un grupo: puede repetir a sus hijas. */
    SUMMARY,

    /** Traía una clave; se tapó antes de guardar. */
    MASKED,

    /** La app usa un diseño propio, sin texto que se pueda leer. */
    NO_TEXT,
}

/** Un aviso como se guarda y se entrega. */
data class Notice(
    /** El mismo hecho da siempre la misma marca, entre en vivo o se rescate después. */
    val id: String,
    val source: Source,
    val app: String,
    val sender: String? = null,
    val title: String = "",
    val subtitle: String = "",
    val text: String = "",
    val lines: List<String> = emptyList(),
    val eventAt: Long,
    val postedAt: Long,
    val flags: Set<Flag> = emptySet(),
) {
    fun toJson(): String = Json.write(
        mapOf(
            "id" to id,
            "source" to source.wire,
            "app" to app,
            "sender" to sender,
            "title" to title,
            "subtitle" to subtitle,
            "text" to text,
            "lines" to lines,
            "eventAt" to eventAt,
            "postedAt" to postedAt,
            "flags" to flags.map { it.name.lowercase() },
        ).filterValues { it != null && it != "" && it != emptyList<String>() },
    )
}

/** Un mensaje sin leer de una conversación. */
class Message(val sender: String?, val text: String, val at: Long)

/** Lo que muestra una notificación. */
data class Shown(
    val app: String,
    val profile: Int,
    /** El número y la etiqueta que le puso su app. No cambian al reinstalar ni cuando Android agrupa. */
    val slot: String,
    val postedAt: Long,
    /** Cuándo pasó, según la app. */
    val happenedAt: Long = 0,
    val summary: Boolean = false,
    val titles: List<String> = emptyList(),
    val subtitle: String = "",
    /** El texto normal, el ampliado: gana el más largo. */
    val texts: List<String> = emptyList(),
    val lines: List<String> = emptyList(),
    val messages: List<Message> = emptyList(),
) {
    /** Android cambió el texto por una de estas frases fijas porque cree que trae una clave. */
    fun isCovered(phrases: Set<String>): Boolean = (texts + messages.map { it.text }).any { fold(it) in phrases }

    /** Los avisos que trae: uno, o uno por cada mensaje sin leer si es una conversación de SMS. */
    fun notices(source: Source): List<Notice> {
        if (source == Source.SMS && messages.isNotEmpty()) return messages.map(::fromMessage)
        val title = titles.firstOrNull { it.isNotBlank() }.orEmpty()
        val text = texts.maxByOrNull { it.length }.orEmpty()
        val at = eventAt()
        // Lo que se ve y no cabe en el título ni en el texto también va: ahí puede venir el valor.
        val rest = (titles + texts).filter { it.isNotBlank() && !(title + "\n" + text).says(it) }.distinct()
        val blank = text.isBlank() && lines.isEmpty()
        // El resumen vacío no es un aviso: sus hijas llegan aparte.
        if (blank && summary) return emptyList()
        return listOf(
            Notice(
                id = markOf(app, profile, slot, at, fold(title), fold(text), lines.map(::fold)),
                source = source,
                app = app,
                sender = title.takeIf { source == Source.SMS },
                title = title.takeIf { source == Source.PUSH }.orEmpty(),
                subtitle = subtitle,
                text = text,
                lines = lines + rest,
                eventAt = at,
                postedAt = postedAt,
                flags = setOfNotNull(Flag.SUMMARY.takeIf { summary }, Flag.NO_TEXT.takeIf { blank }),
            ),
        )
    }

    /** Lo que se dice de un aviso que no se pudo leer: que llegó, de quién y a qué hora. */
    fun covered(source: Source, sender: String?) = Notice(
        id = markOf(app, profile, slot, postedAt, "tapado"),
        source = source,
        app = app,
        sender = sender,
        eventAt = postedAt,
        postedAt = postedAt,
        flags = setOfNotNull(Flag.HIDDEN, Flag.SUMMARY.takeIf { summary }),
    )

    /**
     * Si aquí ya se lee lo que llegó tapado a esa hora: es la misma notificación, o la conversación trae un
     * mensaje de ese momento. Si no, la persona lo leyó antes en su app y no se sabe qué decía.
     */
    fun explains(coveredAt: Long): Boolean =
        coveredAt == postedAt || messages.any { it.at in coveredAt - MINUTE..coveredAt + 5_000 }

    // La app de mensajes puede cambiar de número y de nombre a la conversación, y mostrar el mismo mensaje
    // cada vez que llega otro. La hora y el texto del SMS no cambian: de ahí sale la marca.
    private fun fromMessage(m: Message): Notice {
        val at = m.at.takeIf { it > 0 } ?: postedAt
        return Notice(
            id = markOf("sms", profile, at, fold(m.text)),
            source = Source.SMS,
            app = app,
            sender = m.sender?.takeIf { it.isNotBlank() } ?: titles.firstOrNull { it.isNotBlank() },
            text = m.text,
            eventAt = at,
            postedAt = postedAt,
        )
    }

    /** Hay apps que ponen cualquier cosa en la hora para salir de primeras. */
    private fun eventAt() = happenedAt.takeIf { it in postedAt - 7 * DAY..postedAt + 5 * MINUTE } ?: postedAt

    /** Si [other] ya está dicho, aunque venga cortado con puntos suspensivos. */
    private fun String.says(other: String) = fold(other).trimEnd('…', '.', ' ') in fold(this)
}

const val MINUTE = 60_000L
const val HOUR = 60 * MINUTE
const val DAY = 24 * HOUR

/**
 * El texto como llegó, salvo lo que podría trabar la cola: nulos y textos sin fin (Android ya los corta en
 * mil letras). La forma de escribir las tildes se unifica para poder comparar.
 */
fun clean(text: CharSequence?): String =
    Normalizer.normalize(text?.take(4_000)?.toString().orEmpty().replace("\u0000", ""), Normalizer.Form.NFC)

/** Sin tildes ni mayúsculas, letra por letra: cada posición es la misma del original. */
fun plain(text: String): String = CharArray(text.length) {
    val c = text[it]
    when {
        c < '\u0080' -> c.lowercaseChar()
        c.isLetter() -> Normalizer.normalize(c.toString(), Normalizer.Form.NFD)[0].lowercaseChar()
        c.isWhitespace() -> ' '
        else -> c
    }
}.concatToString()

/** Para comparar: además, sin marcas invisibles ni espacios de más. */
fun fold(text: String): String =
    plain(Normalizer.normalize(text, Normalizer.Form.NFC)).replace(INVISIBLE, "").replace(SPACES, " ").trim()

private val INVISIBLE = Regex("[\\p{Cf}\\p{Mn}]")
private val SPACES = Regex("\\s+")

/**
 * La marca sale de lo que llegó, antes de tapar claves: si un día cambia la forma de tapar, lo que siga en
 * la barra no entra dos veces.
 */
private fun markOf(vararg parts: Any): String =
    MessageDigest.getInstance("SHA-256").digest(("v1\u001f" + parts.joinToString("\u001f")).toByteArray())
        .joinToString("") { (it.toInt() and 0xff).toString(16).padStart(2, '0') }
