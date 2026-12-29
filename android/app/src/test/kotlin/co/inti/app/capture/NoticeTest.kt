package co.inti.app.capture

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

private const val T = 1_793_040_300_123L

class NoticeTest {
    private val nequi = Shown(
        app = "com.nequi.MobileApp", profile = 0, slot = "7|null", postedAt = T + 300, happenedAt = T,
        titles = listOf("Envío", ""), texts = listOf("", "ANA LOPEZ te envió 1000, ¡lo mejor!"),
    )

    private fun sms(vararg messages: Message, postedAt: Long = T + 300, slot: String = "0|conversación 12") = Shown(
        app = "com.google.android.apps.messaging", profile = 0, slot = slot, postedAt = postedAt,
        titles = listOf("85540"), texts = listOf("", messages.last().text), messages = messages.toList(),
    )

    private fun Shown.push() = notices(Source.PUSH).single()

    // ── La marca ──

    @Test
    fun `el mismo aviso da la misma marca, en vivo o rescatado`() {
        assertEquals(nequi.push().id, nequi.copy().push().id)
        // Android lo vuelve a mandar al agruparlo, o la app lo reescribe con otros espacios y mayúsculas.
        assertEquals(nequi.push().id, nequi.copy(texts = listOf("", "Ana López  te ENVIÓ\u00a01000, ¡lo mejor! ")).push().id)
        assertTrue(nequi.push().id.matches(Regex("[0-9a-f]{64}")))
    }

    @Test
    fun `lo que es otro hecho da otra marca`() {
        val others = listOf(
            nequi.copy(texts = listOf("", "ANA LOPEZ te envió 2000, ¡lo mejor!")), // el banco reemplaza el anterior
            nequi.copy(happenedAt = T + 60_000), // el mismo texto un minuto después: puede ser otra compra
            nequi.copy(profile = 95), // la app duplicada es otra cuenta
            nequi.copy(slot = "8|null"),
            nequi.copy(app = "com.nu.production"),
        )
        assertEquals(others.size + 1, (others + nequi).map { it.push().id }.toSet().size)
    }

    @Test
    fun `la conversación repite los mensajes sin leer y cada uno entra una vez`() {
        val text = "Bancolombia: Compraste \$2.950,00 en METRO MEDELLIN con tu T.Deb *1234, el 27/10/2026 a las 13:19."
        // Dos pasajes en el mismo minuto llegan con el mismo texto: son dos.
        val all = (0 until 26).map { Message("85540", text, T + it * 20_000L) }
        val seen = mutableSetOf<String>()
        for (n in 1..25) seen += sms(*all.take(n).toTypedArray(), postedAt = all[n - 1].at).notices(Source.SMS).map { it.id }
        assertEquals(25, seen.size)
        // Android guarda 25: el primero ya no viene. Y la app de mensajes le cambió el número a la conversación.
        seen += sms(*all.drop(1).toTypedArray(), postedAt = all[25].at, slot = "3|otra").notices(Source.SMS).map { it.id }
        assertEquals(26, seen.size)
    }

    @Test
    fun `el nombre que la persona le puso al número no cambia la marca`() {
        val m = "Bancolombia: Retiraste \$90.000,00"
        assertEquals(
            sms(Message("85540", m, T)).notices(Source.SMS).single().id,
            sms(Message("Bancolombia", m, T)).notices(Source.SMS).single().id,
        )
    }

    // ── Qué se lee ──

    @Test
    fun `gana el texto completo, no el cortado`() {
        val full = "Tu compra en TIENDA D1 SANTA ROSA HELENA fue por \$58.470,00"
        val n = nequi.copy(titles = listOf("Nu", "Nu"), texts = listOf(full, "Tu compra en TIENDA D1 SANTA ROSA H…")).push()
        assertEquals(full, n.text)
        assertEquals(emptyList<String>(), n.lines)
    }

    @Test
    fun `el valor no se pierde aunque solo venga en el texto corto o en el otro título`() {
        val long = "Juan Pérez te mandó plata. Entra a tu app para ver el detalle de lo que recibiste."
        val n = nequi.copy(titles = listOf("Nequi", "Recibiste \$50.000"), texts = listOf(long, "Te llegaron \$50.000")).push()
        assertEquals(long, n.text)
        assertEquals(listOf("Recibiste \$50.000", "Te llegaron \$50.000"), n.lines)
    }

    @Test
    fun `los textos llegan completos y sin lo que traba al servidor`() {
        assertEquals("a b", clean("a\u0000 b"))
        assertEquals("código", clean("co\u0301digo"))
        assertEquals("", clean(null))
        assertEquals(4_000, clean("x".repeat(9_000)).length)
        // Cada letra queda en su sitio: lo que se encuentra en uno se tapa en el otro.
        for (s in listOf("Ñandú ÉXITO ﬁn… ½ İ 💜 \u00a0fin", "co\u0301digo", "")) assertEquals(s, s.length, plain(s).length)
        assertEquals("codigo ano", plain("CÓDIGO\u00a0Año"))
        assertEquals("85540 bancolombia", fold("\u206885540\u2069  Bancolombia "))
    }

    @Test
    fun `el resumen de un grupo se marca, y vacío no es un aviso`() {
        assertEquals(setOf(Flag.SUMMARY), nequi.copy(summary = true).push().flags)
        assertEquals(emptyList<Notice>(), nequi.copy(summary = true, texts = listOf("", "")).notices(Source.PUSH))
    }

    @Test
    fun `sin texto legible igual se guarda, para preguntar`() {
        assertEquals(setOf(Flag.NO_TEXT), nequi.copy(texts = listOf("", " ")).push().flags)
        assertEquals(emptySet<Flag>(), nequi.copy(texts = listOf("", ""), lines = listOf("Compraste \$5.000")).push().flags)
    }

    @Test
    fun `una hora inventada por la app no se cree`() {
        for (odd in listOf(0L, -1L, 1_793_040_300L, Long.MAX_VALUE, Long.MIN_VALUE, T + DAY, T - 30 * DAY)) {
            assertEquals("$odd", nequi.postedAt, nequi.copy(happenedAt = odd).push().eventAt)
        }
        assertEquals(T, nequi.push().eventAt)
        // Un aviso de ayer que apenas llega conserva su hora.
        assertEquals(T - DAY, nequi.copy(happenedAt = T - DAY).push().eventAt)
    }

    // ── Lo que Android tapa ──

    private val phrases = setOf(fold("Contenido sensible de la notificación oculto"))

    @Test
    fun `reconoce un aviso tapado, de la app del banco o de un SMS`() {
        val hidden = "Contenido sensible de la notificación oculto"
        assertTrue(nequi.copy(titles = listOf("Nequi"), texts = listOf("", hidden)).isCovered(phrases))
        assertTrue(sms(Message("", hidden, T)).copy(texts = emptyList()).isCovered(phrases))
        assertFalse(nequi.isCovered(phrases))
        assertFalse(nequi.copy(texts = listOf("", "")).isCovered(phrases))
    }

    @Test
    fun `un tapado sobra solo si de verdad se supo qué decía`() {
        val hour = 60 * MINUTE
        assertTrue("la misma notificación, ya destapada", nequi.explains(nequi.postedAt))
        assertFalse("la app del banco la reemplazó por otra", nequi.explains(nequi.postedAt - 20_000))
        // Llegó tapado a las T y poco después otro del mismo número, que sí se lee y trae los dos.
        val both = sms(Message("85540", "Compraste \$5.000", T - 400), Message("85540", "Compraste \$7.000", T + hour), postedAt = T + hour)
        assertTrue(both.explains(T))
        // La persona leyó el primero en su app de mensajes: aquí ya no viene, y no se sabe qué decía.
        assertFalse(sms(Message("85540", "Compraste \$7.000", T + hour), postedAt = T + hour).explains(T))
    }

    @Test
    fun `del que no se dejó leer se dice quién y cuándo, y nada más`() {
        val n = nequi.covered(Source.SMS, "85540")
        assertEquals(
            """{"id":"${n.id}","source":"sms_notice","app":"com.nequi.MobileApp","sender":"85540",""" +
                """"eventAt":${T + 300},"postedAt":${T + 300},"flags":["hidden"]}""",
            n.toJson(),
        )
        // Dos tapados en la misma conversación son dos.
        assertNotEquals(n.id, nequi.copy(postedAt = T + 90_000).covered(Source.SMS, "85540").id)
        assertNotEquals(n.id, nequi.push().id)
    }

    // ── Cómo viaja ──

    @Test
    fun `viaja con los nombres del contrato, y lo vacío no se manda`() {
        val n = nequi.push().copy(flags = linkedSetOf(Flag.RECOVERED, Flag.NO_TEXT))
        assertEquals(
            """{"id":"${n.id}","source":"push","app":"com.nequi.MobileApp","title":"Envío",""" +
                """"text":"ANA LOPEZ te envió 1000, ¡lo mejor!","eventAt":$T,"postedAt":${T + 300},"flags":["recovered","no_text"]}""",
            n.toJson(),
        )
        val sms = sms(Message("85540", "Compraste \$5.000", T)).notices(Source.SMS).single()
        assertEquals("85540", sms.sender)
        assertEquals("el remitente no se repite en el título", "", sms.title)
        assertTrue(sms.toJson().startsWith("""{"id":"${sms.id}","source":"sms_notice","app":"com.google.android.apps.messaging","sender":"85540","text":"""))
        assertEquals("hasta cien letras en el contrato", 64, sms.id.length)
    }
}
