package co.inti.app.capture

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Un mensaje real de un banco colombiano, con los datos personales cambiados. */
class Sample(val id: String, val isSms: Boolean, val app: String, val sender: String?, val title: String, val text: String, val amount: Double?)

val samples: List<Sample> = Sample::class.java.getResource("/mensajes-bancos.json")!!.readText().let { json ->
    (Json.readObject("""{"all":$json}""")!!["all"] as List<*>).map {
        val m = it as Map<*, *>
        val sms = m["canal"] == "SMS"
        Sample(
            id = m["id"] as String,
            isSms = sms,
            app = m["paquete"] as String? ?: "com.google.android.apps.messaging",
            sender = m["remitente"] as String?,
            title = m["titulo"] as String? ?: "",
            text = m["texto"] as String,
            amount = (m["monto"] as Number?)?.toDouble(),
        )
    }
}

class CatalogTest {
    private val catalog = Catalog.parse(File("src/main/assets/capture_catalog.json").readText())!!

    private fun sms(text: String, sender: String?) =
        Notice("x", Source.SMS, "com.google.android.apps.messaging", sender = sender, text = text, eventAt = 1, postedAt = 1)

    private fun push(text: String, title: String = "", app: String = "com.nequi.MobileApp", lines: List<String> = emptyList()) =
        Notice("x", Source.PUSH, app, title = title, text = text, lines = lines, eventAt = 1, postedAt = 1)

    private fun Sample.notice(from: String?) = if (isSms) sms(text, from) else push(text, title, app)

    // ── Con los mensajes reales ──

    /** Solo claves, y un recordatorio de la billetera del teléfono: no hablan de plata. */
    private val nothing = setOf("lombia-53", "nequi-09", "bogota-04", "googlewallet-03")

    @Test
    fun `de los bancos entra todo, y tal como llegó, menos las claves`() {
        assertTrue(samples.size > 100)
        for (s in samples) {
            val kept = catalog.keep(s.notice(s.sender ?: "85540"))
            if (s.id in nothing) {
                assertNull(s.id, kept)
            } else {
                assertEquals(s.id, s.notice(s.sender ?: "85540"), kept)
            }
        }
    }

    @Test
    fun `un número corto que no está en la lista entra si habla de un movimiento`() {
        for (s in samples.filter { it.isSms && it.amount != null }) {
            assertEquals(s.id, s.text, catalog.keep(s.notice("899321"))?.text)
        }
        // Daviplata a veces no dice cuánto, pero sí que llegó plata.
        assertNotNull(catalog.keep(sms("DaviPlata: Recibiste plata de otra entidad usando Llaves", "899321")))
        assertNull(catalog.keep(sms("Tu cita es el 12/11/2026 a las 10:00. Lleva tu documento.", "899321")))
        assertNull(catalog.keep(sms("Tu factura de $80.000 vence mañana", "899321")))
    }

    @Test
    fun `lo de una persona no se guarda, aunque hable de plata o copie el mensaje del banco`() {
        val people = listOf("Mamá", "310 555 0142", "+57 310 555 0142", "3105550142", "Andrés Bancolombia", "", null)
        for (who in people) {
            for (s in samples.filter { it.isSms }) assertNull("${s.id} de $who", catalog.keep(s.notice(who)))
            assertNull(catalog.keep(sms("te consigné \$50.000", who)))
        }
    }

    @Test
    fun `lo de otra app no se guarda`() {
        for (s in samples) assertNull(s.id, catalog.keep(push(s.text, s.title, app = "com.whatsapp")))
    }

    @Test
    fun `reconoce al banco como lo muestre el teléfono`() {
        val text = "Bancolombia: Tu extracto de octubre ya esta disponible."
        for (known in listOf("85540", "855-40", "\u206885540\u2069", " 85540 ")) assertNotNull(known, catalog.keep(sms(text, known)))
        val paid = "Compraste \$5.000 en EXITO"
        for (name in listOf("Bancolombia", "BANCO DE BOGOTA", "Banco de Bogotá", "Nequi", "Itau")) assertNotNull(name, catalog.keep(sms(paid, name)))
        // Un contacto que se llama como un banco puede ser una persona: tiene que hablar de plata.
        assertNull(catalog.keep(sms("¿Vienes a almorzar?", "Nequi")))
    }

    // ── Las claves ──

    @Test
    fun `una clave sola no se guarda`() {
        for (text in listOf(
            "Bancolombia: Tu clave dinamica es 445566. No la compartas.",
            "998877 es tu código de seguridad",
            "Usa 123 456 como código de verificación",
            "Su token es: 1234",
        )) assertNull(text, catalog.keep(push(text)))
        // El título lo dice y el texto trae el número.
        assertNull(catalog.keep(push("445566", title = "Tu código de seguridad")))
        assertNull(catalog.keep(push("Úsalo para entrar", title = "Tu clave", lines = listOf("445566"))))
    }

    @Test
    fun `con plata o con un movimiento se guarda, y la clave va tapada`() {
        fun kept(text: String) = catalog.keep(push(text))!!
        val cases = mapOf(
            // El comercio largo queda entre la palabra y la clave.
            "Tu clave para la compra por \$1.250.000 en ALMACENES EXITO COLOMBIA CALLE 80 SUBA PLAZA IMPERIAL es 445566" to
                "Tu clave para la compra por \$1.250.000 en ALMACENES EXITO COLOMBIA CALLE 80 SUBA PLAZA IMPERIAL es ••••••",
            "Compra por \$45.900 tarjeta 1234 codigo de autorizacion 998877" to
                "Compra por \$45.900 tarjeta 1234 codigo de autorizacion ••••••",
            "Pagaste \$45.900. Tu codigo para la tarjeta 1234 es 998877" to
                "Pagaste \$45.900. Tu codigo para la tarjeta 1234 es ••••••",
            "445566 es tu clave para la compra por 50000 pesos el 15/04/2026 a las 10:20 con tu cuenta de ahorros 2222" to
                "•••••• es tu clave para la compra por 50000 pesos el 15/04/2026 a las 10:20 con tu cuenta de ahorros 2222",
            "Tu código para tu compra en Rappi es 123-456" to "Tu código para tu compra en Rappi es •••-•••",
        )
        for ((text, masked) in cases) {
            assertEquals(masked, kept(text).text)
            assertEquals(setOf(Flag.MASKED), kept(text).flags)
        }
        val split = catalog.keep(push("Es 445566. Compra por \$5.000", title = "Tu código", lines = listOf("Es 445566")))!!
        assertEquals(listOf("Tu código", "Es ••••••. Compra por \$5.000", "Es ••••••"), listOf(split.title, split.text) + split.lines)
    }

    @Test
    fun `nombrar la clave no bota un movimiento ni le toca las cifras`() {
        for (text in listOf(
            "Compraste \$45.900,00 en EXITO con tu T.Deb *1234. Nunca compartas tu clave.",
            "Recibiste plata de otra entidad. Si no fuiste tú, cambia tu clave.",
            "LAURA pagaste 92,000.00 por codigo QR desde tu cuenta 2222 a la llave 0091234567 el 15/04/2026 a las 00:20",
            "No compartas tu clave. Pagaste 50000 en RAPPI con tu tarjeta terminada en 1234 el 2026/04/15 10:20. Dudas al 018000912345",
        )) {
            val notice = push(text)
            assertEquals(notice, catalog.keep(notice))
        }
        // El valor puede venir solo en el título.
        val nu = push("Si no fuiste tú, cambia tu clave 445566", title = "Compra aprobada por \$58.470,00", app = "com.nu.production")
        assertEquals("Si no fuiste tú, cambia tu clave ••••••", catalog.keep(nu)?.text)
    }

    @Test
    fun `de la billetera del teléfono solo entra la plata`() {
        val wallet = "com.google.android.apps.walletnfcrel"
        assertNotNull(catalog.keep(push("38.000,00 COP con Visa ••1234", title = "DROGUERIA LAS 24", app = wallet)))
        assertNull(catalog.keep(push("Tu vuelo a Medellín sale a las 10:20", title = "Pasabordo", app = wallet)))
    }

    // ── El catálogo ──

    @Test
    fun `uno dañado o vacío no reemplaza al que hay`() {
        val good = """{"version":3,"packages":["a.b"],"senders":["85540"],"senderNames":["Bancolombia"],"banks":[{"id":"x"}]}"""
        assertEquals(3, Catalog.parse(good)?.version)
        for (bad in listOf(
            "", "{}", "<html>", good.dropLast(1), good.replace("[\"a.b\"]", "[]"), good.replace("[\"a.b\"]", "\"a.b\""),
            good.replace("\"version\":3,", ""), good.replace("\"senders\":[\"85540\"],", ""),
        )) assertNull(bad, Catalog.parse(bad))
    }

    @Test
    fun `la app de adb solo se lee en la versión de depuración`() {
        val shell = "com.android.shell"
        assertFalse(shell in catalog.packages)
        val debug = Catalog.parse(File("src/debug/assets/capture_catalog_debug.json").readText())!!
        assertEquals(setOf(shell), debug.packages)
        assertEquals(catalog.packages + shell, (catalog + debug).packages)
        assertEquals("sumarla no cambia la versión", catalog.version, (catalog + debug).version)
        assertEquals(catalog.senders, (catalog + debug).senders)
    }
}
