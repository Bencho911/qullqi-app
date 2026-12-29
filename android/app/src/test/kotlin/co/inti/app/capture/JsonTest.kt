package co.inti.app.capture

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class JsonTest {
    @Test
    fun `lo que se escribe se vuelve a leer igual`() {
        val value = mapOf(
            "texto" to "Compraste \$45.900,00 en \"ÉXITO\" \\ con\ntu tarjeta\t💜 \u0001",
            "vacío" to "",
            "nada" to null,
            "lista" to listOf("a", 1L, false, listOf<Any>(), mapOf("x" to -5L)),
            "hora" to 1793040300123L,
        )
        assertEquals(value, Json.readObject(Json.write(value)))
    }

    @Test
    fun `lee lo que escribe otro`() {
        val json = """ { "a" : "\u00e9\/\"\\\n\uD83D\uDC9C" , "b":[ ] , "c":{ }, "d":1.5e2, "e":[true,null] } """
        assertEquals(
            mapOf("a" to "é/\"\\\n💜", "b" to listOf<Any>(), "c" to mapOf<String, Any>(), "d" to 150.0, "e" to listOf(true, null)),
            Json.readObject(json),
        )
    }

    @Test
    fun `una respuesta cortada, dañada o de otro no es un objeto`() {
        val whole = """{"received":["a","b"],"catalogVersion":3}"""
        assertEquals(2, Json.readObject(whole)?.size)
        for (cut in 0 until whole.length) assertNull("cortado en $cut", Json.readObject(whole.take(cut)))
        for (other in listOf("", "null", "[]", "\"a\"", "$whole x", "{'a':1}", "{\"a\":}", "<html><body>Bienvenido al wifi</body></html>")) {
            assertNull(other, Json.readObject(other))
        }
        assertNull("muy hondo", Json.readObject("{\"a\":" + "[".repeat(200_000)))
    }
}
