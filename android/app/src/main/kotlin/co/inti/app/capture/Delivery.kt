package co.inti.app.capture

import java.io.IOException

// La entrega, sin red ni base de datos: qué se manda, qué se da por entregado y qué espera.

/** Un aviso de la cola. [body] es `null` si no se pudo abrir; [stub] dice al menos que llegó y cuándo. */
class Pending(val id: String, val attempts: Int, val body: String?, val stub: String)

/** Lo que falta por entregar de una persona. La de verdad es [CaptureStore.queue]. */
interface Queue {
    /** Lo más viejo primero y lo que ya falló al final. Lo apartado no vuelve a salir hasta que le toque. */
    fun next(limit: Int): List<Pending>

    /** El servidor ya lo tiene. [at] es la hora del servidor. */
    fun confirm(ids: List<String>, at: Long)

    /** No pasó: queda para después, y no frena a los demás. */
    fun setAside(id: String)

    /** El último `resendSince` que se atendió. */
    val resent: Long?

    /** Pone otra vez en la cola lo entregado desde esa hora. */
    fun resend(since: Long)
}

/** Lo que respondió el servidor, y su reloj. */
class Reply(val status: Int, val body: String, val at: Long)

class Answer(val received: Set<String>?, val catalogVersion: Long, val resendSince: Long?) {
    companion object {
        fun parse(body: String): Answer? = Json.readObject(body)?.let { map ->
            Answer(
                received = (map["received"] as? List<*>)?.filterIsInstance<String>()?.toSet(),
                catalogVersion = map["catalogVersion"] as? Long ?: 0,
                resendSince = map["resendSince"] as? Long,
            )
        }
    }
}

enum class Outcome {
    DONE,

    /** Algo quedó apartado y vale la pena repetirlo pronto. */
    SOON,

    /** No hay servidor: sin internet, saturado, o contestó otro. */
    DOWN,

    /** La credencial ya no sirve. La cola espera a que la persona abra Inti. */
    REJECTED,
}

class Delivery(val outcome: Outcome, val delivered: Int, val last: Reply?, val answer: Answer?)

private const val BATCH = 50

/** Con tantos intentos ya no es una mala racha: espera a la revisión de cada seis horas. */
private const val POISON = 3

/** Con tantos intentos sin poder abrirlo, se avisa que llegó aunque no se sepa qué decía. */
private const val LOST = 5

/** Lo que el servidor contesta por culpa de lo que se le mandó, o de un aviso que lo hace fallar. */
private val DAMAGED = setOf(400, 413, 422, 500)

/** Cuánto espera un aviso que no pasó, según cuántas veces lo ha intentado. */
fun waitAfter(attempts: Int): Long =
    longArrayOf(1 * MINUTE, 5 * MINUTE, 30 * MINUTE, 2 * HOUR, 6 * HOUR)[(attempts - 1).coerceIn(0, 4)]

/**
 * Entrega lo pendiente. De la cola sale solo lo que el servidor nombra en `received`: una respuesta perdida,
 * cortada o de otro (la página de un wifi con clave) no confirma nada, y se vuelve a mandar.
 *
 * Si un lote no pasa se parte a la mitad hasta dar con el que lo daña. Ese se aparta y los demás siguen.
 */
fun deliver(queue: Queue, post: (String) -> Reply): Delivery {
    var size = BATCH
    var delivered = 0
    var failures = 0
    var soon = false
    var last: Reply? = null
    var answer: Answer? = null
    fun end(outcome: Outcome) = Delivery(outcome, delivered, last, answer)
    fun setAside(notice: Pending) {
        queue.setAside(notice.id)
        if (notice.attempts < POISON) soon = true
    }

    while (true) {
        val due = queue.next(size)
        if (due.isEmpty()) return end(if (soon) Outcome.SOON else Outcome.DONE)
        val (batch, dark) = due.partition { it.body != null || it.attempts >= LOST }
        dark.forEach(::setAside)
        if (batch.isEmpty()) continue

        val reply = try {
            post(batch.joinToString(",", """{"notices":[""", "]}") { it.body ?: it.stub })
        } catch (_: IOException) {
            return end(Outcome.DOWN)
        }
        last = reply
        val said = if (reply.status in 200..299) Answer.parse(reply.body) else null
        val received = said?.received
        when {
            received != null -> {
                answer = said
                // Antes de confirmar: lo de este lote ya lo tiene, y no hace falta repetirlo.
                said.resendSince?.let { if (it != queue.resent) queue.resend(it) }
                val (named, unnamed) = batch.partition { it.id in received }
                if (named.isNotEmpty()) queue.confirm(named.map { it.id }, reply.at)
                unnamed.forEach(::setAside)
                delivered += named.size
                failures = if (named.isEmpty()) failures + 1 else 0
                size = minOf(BATCH, size * 2)
            }
            reply.status == 401 || reply.status == 403 -> return end(Outcome.REJECTED)
            reply.status !in DAMAGED -> return end(Outcome.DOWN)
            batch.size > 1 -> size = batch.size / 2
            else -> {
                setAside(batch.single())
                failures++
            }
        }
        // Tres seguidas sin que pase ninguno: el dañado es el servidor. No se insiste con cada uno.
        if (failures >= 3) return end(Outcome.DOWN)
    }
}

/** El latido: cómo está la lectura, qué falta por entregar y en qué ratos no se pudo leer. */
class Beat(
    val status: Status,
    val pending: Int,
    /** Desde cuándo espera el más viejo. */
    val oldest: Long?,
    /** La última vez que oyó algo, de cualquier app. */
    val heard: Long?,
    val gaps: List<Gap>,
    /** Lo que falló por dentro, sin nada del contenido. */
    val problems: List<Problem>,
    val appVersion: String,
) {
    fun toJson(): String = Json.write(
        mapOf(
            "status" to status.wire,
            "pending" to pending,
            "oldest" to oldest,
            "heard" to heard,
            "gaps" to gaps.map {
                mapOf("from" to it.from, "to" to it.to, "reason" to it.reason, "recovered" to it.recovered)
            },
            "problems" to problems.map {
                mapOf("where" to it.where, "what" to it.what, "times" to it.times, "at" to it.at)
            },
            "appVersion" to appVersion,
        ),
    )
}

data class Problem(val where: String, val what: String, val times: Int, val at: Long)
