package co.inti.app.capture

// ¿Está leyendo de verdad? ¿Y en qué ratos no pudo? Sin nada de Android: se prueba en la JVM.

/** Los nombres son los del contrato con el servidor (docs/CONTRATO.md, sección 8). */
enum class Status(val wire: String) {
    /** Se probó y oye. */
    OK("ok"),

    /** Está enganchado, pero no se pudo probar. */
    UNPROVEN("unproven"),

    /** Tiene permiso y no oye. */
    DEAF("deaf"),

    /** Le quitaron el permiso. */
    NO_ACCESS("no_access");

    val isReading get() = this == OK || this == UNPROVEN
}

/**
 * Tener el permiso no prueba nada: solo cuenta haber oído. [test] es la autoprueba, `null` si la persona no
 * deja que Inti muestre avisos. [bank] y [heard]: si desde la última revisión oyó a un banco o a otra app.
 */
fun verdict(access: Boolean, connected: Boolean, test: Boolean?, bank: Boolean, heard: Boolean): Status = when {
    !access -> Status.NO_ACCESS
    !connected -> Status.DEAF
    test == true || bank -> Status.OK
    test == false -> Status.DEAF
    heard -> Status.OK
    else -> Status.UNPROVEN
}

/** Un rato en que no se pudo leer. [recovered]: cuántos avisos de ese rato seguían en la barra. */
data class Gap(val from: Long, val to: Long, val reason: String, val recovered: Int = 0)

/** Una muerte del proceso, con el motivo que dio Android. */
class Exit(val at: Long, val reason: Int)

/** Lo que quedó anotado de la última vez que leyó. */
class Past(
    /** Desde cuándo leía. `null`: nunca ha leído para esta persona. */
    val connectedAt: Long?,
    /** La última vez que se supo que seguía leyendo. */
    val aliveAt: Long? = null,
    /** Cuándo lo soltó Android. */
    val disconnectedAt: Long? = null,
    /** Cuándo se apagó el teléfono con el lector andando. */
    val shutdownAt: Long? = null,
    val exits: List<Exit> = emptyList(),
    /** Desde cuándo se sabe que no lee, y por qué: lo apagó la persona, quedó sordo, sin permiso. */
    val pausedAt: Long? = null,
    val pausedWhy: String? = null,
)

/** Cuándo dejó de leer y por qué. */
class Stop(val at: Long, val why: String)

private const val BOOT = "boot"
private const val UNKNOWN = "unknown"

/** Hasta cuándo leyó, según lo que quedó anotado. */
fun lastReading(past: Past): Stop? {
    past.pausedAt?.let { return Stop(it, past.pausedWhy.orEmpty()) }
    val alive = maxOf(past.connectedAt ?: return null, past.aliveAt ?: 0)
    past.shutdownAt?.takeIf { it >= alive }?.let { return Stop(it, BOOT) }
    // La primera muerte después de la última señal: el proceso pudo volver a arrancar, y a morir, sin el lector.
    val ends = past.exits.map { Stop(it.at, "exit:${it.reason}") } +
        listOfNotNull(past.disconnectedAt?.let { Stop(it, "unbound") })
    return ends.filter { it.at >= alive }.minByOrNull { it.at }
        // Sin rastro: se fue la batería de golpe, o el teléfono es anterior a Android 11 y no lo dice.
        ?: Stop(alive, UNKNOWN)
}

/** Cada cuánto deja dicho que sigue leyendo, contando solo el tiempo en que el teléfono está despierto. */
const val ROUND = 5 * MINUTE

/** Lo que se demora Android en volver a engancharlo después de actualizar la app o de cerrarla por memoria. */
private const val BLINK = 2 * MINUTE

/** Lo que alguien se demora en desbloquear el teléfono recién prendido. Antes de eso no hay lector, ni avisos. */
private const val WAKE_UP = 10 * MINUTE

/**
 * El rato en que no pudo leer, si lo hubo, ahora que vuelve. [awake]: cuánto estuvo despierto el teléfono
 * desde la última señal.
 *
 * No se inventan: un teléfono apagado no recibe avisos, y uno dormido no deja señales aunque siga leyendo.
 */
fun gapUntil(now: Long, bootedAt: Long, awake: Long, past: Past): Gap? {
    val stop = lastReading(past) ?: return null
    // Leía cuando se apagó: cuenta desde que se prendió.
    if (bootedAt > stop.at && (stop.why == BOOT || stop.why == UNKNOWN)) {
        return Gap(bootedAt, now, BOOT).takeIf { now - bootedAt > WAKE_UP }
    }
    // Sin saber cuándo murió, pudo ser hace un momento.
    if (stop.why == UNKNOWN && awake <= ROUND + BLINK) return null
    return Gap(stop.at, now, stop.why).takeIf { now - stop.at > BLINK }
}
