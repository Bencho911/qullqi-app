package co.inti.app.capture

import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class DeliveryTest {
    private var clock = 1_793_040_300_000L

    private class Row(val body: String?, var attempts: Int = 0, var retryAt: Long = 0, var sentAt: Long? = null)

    /** La cola del teléfono, con las mismas reglas que CaptureStore. */
    private inner class Phone(count: Int = 0) {
        val rows = linkedMapOf<String, Row>()
        var resentUpTo: Long? = null

        init {
            repeat(count) { add("n$it") }
        }

        fun add(id: String, body: String? = """{"id":"$id"}""") = rows.set(id, Row(body))

        val pending get() = rows.filterValues { it.sentAt == null }.keys.toList()

        fun queue() = object : Queue {
            private val started = clock

            override fun next(limit: Int) = rows.entries.filter { it.value.sentAt == null && it.value.retryAt <= started }
                .sortedBy { it.value.attempts }.take(limit)
                .map { (id, row) -> Pending(id, row.attempts, row.body, """{"id":"$id","flags":["hidden"]}""") }

            override fun confirm(ids: List<String>, at: Long) = ids.forEach { rows.getValue(it).sentAt = at }

            override fun setAside(id: String) {
                val row = rows.getValue(id)
                row.attempts++
                row.retryAt = clock + waitAfter(row.attempts)
            }

            override val resent get() = resentUpTo

            override fun resend(since: Long) {
                resentUpTo = since
                rows.values.filter { (it.sentAt ?: 0) >= since }.forEach { it.sentAt = null }
            }
        }
    }

    /** El servidor: guarda por id y nombra lo que tiene, también lo repetido. */
    private inner class Server(
        /** El aviso con el que se daña, y cómo contesta. */
        val poison: String? = null,
        val code: Int = 422,
        val extra: String = "",
    ) : (String) -> Reply {
        val saved = mutableListOf<String>()
        val requests = mutableListOf<List<String>>()

        override fun invoke(body: String): Reply {
            val ids = idsIn(body)
            requests += ids
            if (poison in ids) return reply("""{"code":"invalid_input"}""", code)
            saved += ids - saved.toSet()
            return named(ids)
        }

        fun named(ids: List<String>) = reply("""{"received":${Json.write(ids)},"catalogVersion":4,"resendSince":null$extra}""")
    }

    private fun idsIn(body: String) = (Json.readObject(body)!!["notices"] as List<*>).map { (it as Map<*, *>)["id"] as String }

    private fun reply(body: String, status: Int = 200) = Reply(status, body, clock)

    // ── Lo normal ──

    @Test
    fun `entrega todo, de a cincuenta, y una vez cada uno`() {
        val phone = Phone(120)
        val server = Server()
        val done = deliver(phone.queue(), server)
        assertEquals(Outcome.DONE, done.outcome)
        assertEquals(120, done.delivered)
        assertEquals(listOf(50, 50, 20), server.requests.map { it.size })
        assertEquals(phone.rows.keys.toList(), server.saved)
        assertEquals(emptyList<String>(), phone.pending)
        assertEquals(4L, done.answer?.catalogVersion)
        assertEquals("con todo entregado no se molesta al servidor", 0, deliver(phone.queue(), server).delivered)
        assertEquals(3, server.requests.size)
    }

    // ── Solo sale de la cola lo que el servidor nombra ──

    @Test
    fun `lo que el servidor no nombra se queda, y se repite después`() {
        val phone = Phone(3)
        val done = deliver(phone.queue()) { body -> reply("""{"received":${Json.write(idsIn(body) - "n1")}}""") }
        assertEquals(listOf("n1"), phone.pending)
        assertEquals(Outcome.SOON, done.outcome)
        clock += 2 * MINUTE
        assertEquals(1, deliver(phone.queue(), Server()).delivered)
        assertEquals(emptyList<String>(), phone.pending)
    }

    @Test
    fun `lo que nombra sin que se le haya mandado no cuenta`() {
        val phone = Phone(1)
        phone.add("ilegible", body = null)
        deliver(phone.queue()) { reply("""{"received":["n0","ilegible","otro"]}""") }
        assertEquals(listOf("ilegible"), phone.pending)
    }

    @Test
    fun `si la respuesta se pierde, se repite y no queda dos veces`() {
        val phone = Phone(60)
        val server = Server()
        val lost = deliver(phone.queue()) { server(it); throw IOException("se cayó la señal") }
        assertEquals(Outcome.DOWN, lost.outcome)
        assertEquals("nada se dio por entregado", 60, phone.pending.size)
        assertEquals(0, phone.rows.values.sumOf { it.attempts })
        assertEquals(60, deliver(phone.queue(), server).delivered)
        assertEquals(60, server.saved.size)
    }

    @Test
    fun `una respuesta dañada o de otro no confirma nada`() {
        for (body in listOf("", "<html>Bienvenido al wifi</html>", """{"received":["n0","n1"""", """{"received":"n0"}""", "{}", "[]")) {
            val phone = Phone(2)
            var requests = 0
            val done = deliver(phone.queue()) { requests++; reply(body) }
            assertEquals(body, listOf("n0", "n1"), phone.pending)
            assertEquals(body, Outcome.DOWN, done.outcome)
            assertEquals("no se insiste: $body", 1, requests)
        }
    }

    @Test
    fun `sin credencial o sin permiso la cola no se toca`() {
        for (status in listOf(401, 403)) {
            val phone = Phone(80)
            val done = deliver(phone.queue()) { reply("""{"code":"device_unknown"}""", status) }
            assertEquals(Outcome.REJECTED, done.outcome)
            assertEquals(80, phone.pending.size)
            assertEquals(0, phone.rows.values.sumOf { it.attempts })
        }
    }

    @Test
    fun `con el servidor saturado o caído se espera, sin insistir`() {
        for (status in listOf(302, 404, 429, 502, 503, 504)) {
            val phone = Phone(80)
            var requests = 0
            assertEquals(Outcome.DOWN, deliver(phone.queue()) { requests++; reply("", status) }.outcome)
            assertEquals(1, requests)
            assertEquals(80, phone.pending.size)
        }
    }

    // ── Uno dañado no frena a los demás ──

    @Test
    fun `uno que el servidor no traga se aparta y los demás pasan`() {
        for (code in listOf(400, 413, 422, 500)) for (bad in listOf("n0", "n37", "n119")) {
            val phone = Phone(120)
            val server = Server(poison = bad, code = code)
            val done = deliver(phone.queue(), server)
            assertEquals("$code $bad", 119, done.delivered)
            assertEquals("sigue en la cola", listOf(bad), phone.pending)
            assertEquals(Outcome.SOON, done.outcome)
            assertTrue("${server.requests.size} envíos", server.requests.size < 30)
        }
    }

    @Test
    fun `el que se apartó no estorba a los que llegan, y se repite cada vez más espaciado`() {
        val phone = Phone(1)
        val server = Server(poison = "n0")
        val waits = mutableListOf<Long>()
        repeat(6) {
            deliver(phone.queue(), server)
            waits += phone.rows.getValue("n0").retryAt - clock
            phone.add("nuevo$it")
            assertEquals(1, deliver(phone.queue(), server).delivered)
            clock = phone.rows.getValue("n0").retryAt
        }
        assertEquals(listOf(1, 5, 30, 120, 360, 360).map { it * MINUTE }, waits)
        assertEquals("nunca se borra", listOf("n0"), phone.pending)
        assertEquals("ya no hay afán: espera a la revisión", Outcome.DONE, deliver(phone.queue(), server).outcome)
    }

    @Test
    fun `cincuenta que no se dejan abrir no tapan a los demás`() {
        val phone = Phone()
        repeat(70) { phone.add("dañado$it", body = null) }
        phone.add("bueno")
        val server = Server()
        assertEquals(1, deliver(phone.queue(), server).delivered)
        assertEquals(listOf("bueno"), server.saved)
        assertEquals(70, phone.pending.size)
        // Después de insistir varias horas se avisa que llegaron, aunque no se sepa qué decían.
        repeat(4) { clock += 7 * HOUR; deliver(phone.queue(), server) }
        assertEquals(71, server.saved.size + phone.pending.size)
        clock += 7 * HOUR
        deliver(phone.queue(), server)
        assertEquals(71, server.saved.size)
        assertEquals(emptyList<String>(), phone.pending)
    }

    @Test
    fun `si el servidor falla con todos, no se le manda uno por uno`() {
        for (code in listOf(400, 500)) {
            val phone = Phone(500)
            var requests = 0
            assertEquals(Outcome.DOWN, deliver(phone.queue()) { requests++; reply("", code) }.outcome)
            assertTrue("$requests envíos", requests < 12)
            assertEquals(500, phone.pending.size)
        }
        val phone = Phone(500)
        var requests = 0
        deliver(phone.queue()) { requests++; reply("""{"received":[]}""") }
        assertEquals("contesta, pero no guarda ninguno", 3, requests)
        assertEquals(500, phone.pending.size)
    }

    // ── El servidor perdió datos ──

    @Test
    fun `resendSince vuelve a mandar lo de esa hora en adelante, una sola vez`() {
        val phone = Phone(3)
        deliver(phone.queue(), Server())
        clock += DAY
        repeat(4) { phone.add("ayer$it") }
        val since = clock
        deliver(phone.queue(), Server())
        clock += HOUR
        phone.add("hoy")

        // Se restauró una copia de anoche, y el servidor lo pide en cada respuesta.
        val restored = Server(extra = ""","resendSince":$since""")
        assertEquals("el de hoy, y otra vez los cuatro", 5, deliver(phone.queue(), restored).delivered)
        assertEquals(setOf("hoy", "ayer0", "ayer1", "ayer2", "ayer3"), restored.saved.toSet())
        phone.add("otro")
        assertEquals("la misma petición no se atiende dos veces", 1, deliver(phone.queue(), restored).delivered)
        assertEquals(emptyList<String>(), phone.pending)
    }

    // ── El latido ──

    @Test
    fun `el latido lleva lo que pide el contrato, y las fallas sin contenido`() {
        val beat = Beat(
            Status.NO_ACCESS, pending = 2, oldest = 5, heard = null,
            gaps = listOf(Gap(10, 20, "exit:10", recovered = 1)),
            problems = listOf(Problem("posted", "SQLiteFullException@CaptureStore.kt:80", 3, 15)), appVersion = "0.1.0",
        )
        assertEquals(
            """{"status":"no_access","pending":2,"oldest":5,"heard":null,"gaps":[{"from":10,"to":20,"reason":"exit:10","recovered":1}],""" +
                """"problems":[{"where":"posted","what":"SQLiteFullException@CaptureStore.kt:80","times":3,"at":15}],"appVersion":"0.1.0"}""",
            beat.toJson(),
        )
    }
}
