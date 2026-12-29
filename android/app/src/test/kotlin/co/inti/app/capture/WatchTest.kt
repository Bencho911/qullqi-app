package co.inti.app.capture

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class WatchTest {
    // ── ¿Está leyendo? ──

    @Test
    fun `tener el permiso no basta, hay que haber oído`() {
        fun on(test: Boolean?, bank: Boolean = false, heard: Boolean = false) =
            verdict(access = true, connected = true, test = test, bank = bank, heard = heard)
        assertEquals(Status.NO_ACCESS, verdict(access = false, connected = true, test = true, bank = true, heard = true))
        assertEquals("tiene permiso y Android no lo engancha", Status.DEAF, verdict(true, connected = false, test = null, bank = true, heard = true))
        assertEquals(Status.OK, on(test = true))
        assertEquals("enganchado y sordo", Status.DEAF, on(test = false))
        assertEquals("oye a otras apps, pero no la prueba: a los bancos tampoco", Status.DEAF, on(test = false, heard = true))
        assertEquals("oyó a un banco: no hay mejor prueba", Status.OK, on(test = false, bank = true))
        assertEquals("no deja que Inti muestre avisos, pero oye a otra app", Status.OK, on(test = null, heard = true))
        assertEquals("sin probar no es lo mismo que bien", Status.UNPROVEN, on(test = null))
    }

    @Test
    fun `los nombres son los del contrato`() {
        assertEquals(listOf("ok", "unproven", "deaf", "no_access"), Status.entries.map { it.wire })
    }

    // ── Los huecos ──

    /** Horas del 28 de diciembre; las de más de 24 son del día siguiente. */
    private fun at(hour: Int, minute: Int = 0) = (hour * 60L + minute) * MINUTE + 20_000 * DAY

    /** El teléfono lleva días prendido. */
    private val longAgo = at(-72)

    /** Y ha estado despierto un buen rato desde la última señal. */
    private var awake = 2 * HOUR

    private fun reading(aliveAt: Long, vararg exits: Exit, disconnectedAt: Long? = null, shutdownAt: Long? = null) =
        Past(connectedAt = at(6), aliveAt = aliveAt, disconnectedAt = disconnectedAt, shutdownAt = shutdownAt, exits = exits.toList())

    @Test
    fun `la primera vez no hay hueco`() {
        assertNull(gapUntil(at(10), longAgo, awake, Past(connectedAt = null)))
        // El proceso de Inti murió ayer, antes de que la persona activara la lectura.
        assertNull(gapUntil(at(10), longAgo, awake, Past(connectedAt = null, exits = listOf(Exit(at(-5), 10)))))
    }

    @Test
    fun `el hueco va desde que murió hasta que vuelve, con su motivo`() {
        val past = reading(at(14, 8), Exit(at(14, 10), 10))
        assertEquals(Gap(at(14, 10), at(16, 35), "exit:10"), gapUntil(at(16, 35), longAgo, awake, past))
        assertEquals(
            Gap(at(14, 10), at(16, 35), "unbound"),
            gapUntil(at(16, 35), longAgo, awake, reading(at(14, 8), disconnectedAt = at(14, 10))),
        )
    }

    @Test
    fun `cuenta desde la primera muerte, aunque el proceso haya vuelto a arrancar sin el lector`() {
        val past = reading(at(12), Exit(at(16), 3), Exit(at(12, 3), 10), Exit(at(5), 4), disconnectedAt = at(12, 4))
        assertEquals(Gap(at(12, 3), at(18), "exit:10"), gapUntil(at(18), longAgo, awake, past))
    }

    @Test
    fun `actualizar la app o que Android la reinicie no es un hueco`() {
        assertNull(gapUntil(at(12, 1), longAgo, awake, reading(at(11, 58), Exit(at(12), 16))))
    }

    @Test
    fun `un teléfono dormido no es un hueco`() {
        // De noche casi no despierta, y la última señal es de hace horas. Android 10 no dice cuándo murió el
        // proceso: si despierto solo pasaron cinco minutos, pudo ser hace un momento.
        val past = reading(at(23))
        awake = 5 * MINUTE
        assertNull(gapUntil(at(29), longAgo, awake, past))
        awake = 40 * MINUTE
        assertEquals(Gap(at(23), at(29), "unknown"), gapUntil(at(29), longAgo, awake, past))
        // Si Android sí lo dice, se le cree.
        awake = 5 * MINUTE
        assertEquals(Gap(at(24), at(29), "exit:10"), gapUntil(at(29), longAgo, awake, reading(at(23), Exit(at(24), 10))))
    }

    @Test
    fun `un teléfono apagado de noche cuenta desde que se prendió`() {
        val past = reading(at(22, 57), shutdownAt = at(23))
        val on = at(31) // siete de la mañana
        assertNull("prender y desbloquear no es un hueco", gapUntil(on + 3 * MINUTE, on, awake, past))
        assertEquals(Gap(on, at(33), "boot"), gapUntil(at(33), on, awake, past))
        // Al apagarse, Android también cuenta la muerte del proceso.
        assertNull(gapUntil(on + 3 * MINUTE, on, awake, reading(at(22, 57), Exit(at(23, 1), 2), shutdownAt = at(23))))
        // Se fue la batería de golpe: no alcanzó a quedar nada.
        assertNull(gapUntil(on + 3 * MINUTE, on, awake, reading(at(22, 57))))
    }

    @Test
    fun `si ya no leía cuando se apagó, el hueco viene de antes`() {
        // Lo cerraron a las ocho, y el teléfono se apagó a las once.
        val past = reading(at(19, 58), Exit(at(20), 10))
        assertEquals(Gap(at(20), at(31, 5), "exit:10"), gapUntil(at(31, 5), at(31), awake, past))
    }

    @Test
    fun `apagado, sordo o sin permiso cuenta desde que se supo, aunque se haya reiniciado`() {
        for (why in listOf("off", "deaf", "no_access")) {
            val past = Past(connectedAt = at(6), aliveAt = at(9), pausedAt = at(8), pausedWhy = why, exits = listOf(Exit(at(10), 10)))
            assertEquals(Gap(at(8), at(20), why), gapUntil(at(20), at(19), awake, past))
        }
    }

    @Test
    fun `si cambiaron la hora del teléfono no se inventa un hueco al revés`() {
        assertNull(gapUntil(at(8), longAgo, awake, reading(at(12))))
        assertNull(gapUntil(at(8), at(20), awake, reading(at(7, 59))))
    }

    @Test
    fun `hasta cuándo leyó`() {
        assertEquals(at(14), lastReading(reading(at(14)))?.at)
        assertEquals("nunca ha leído", null, lastReading(Past(connectedAt = null)))
        assertEquals("recién enganchado", at(6), lastReading(Past(connectedAt = at(6)))?.at)
    }
}
