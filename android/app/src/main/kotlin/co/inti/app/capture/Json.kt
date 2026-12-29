package co.inti.app.capture

/**
 * Lo justo de JSON para hablar con el servidor. No se usa `org.json` porque en las pruebas de la JVM solo
 * existe de nombre, y qué se manda y qué se da por entregado hay que poder probarlo sin un teléfono.
 */
object Json {
    fun write(value: Any?): String = buildString { put(value) }

    /** `null` si no es un objeto completo: una respuesta cortada, o de otro, no dice nada. */
    fun readObject(text: String): Map<*, *>? = runCatching { Reader(text).whole() as? Map<*, *> }.getOrNull()

    private fun StringBuilder.put(value: Any?) {
        when (value) {
            null, is Boolean, is Int, is Long -> append(value)
            is Map<*, *> -> list('{', value.entries, '}') { quote(it.key.toString()); append(':'); put(it.value) }
            is Iterable<*> -> list('[', value, ']') { put(it) }
            else -> quote(value.toString())
        }
    }

    private fun <T> StringBuilder.list(open: Char, items: Iterable<T>, close: Char, each: (T) -> Unit) {
        append(open)
        items.forEachIndexed { i, item -> if (i > 0) append(','); each(item) }
        append(close)
    }

    private fun StringBuilder.quote(text: String) {
        append('"')
        for (c in text) {
            when {
                c == '"' || c == '\\' -> append('\\').append(c)
                c < ' ' -> append("\\u").append(c.code.toString(16).padStart(4, '0'))
                else -> append(c)
            }
        }
        append('"')
    }

    private class Reader(private val s: String) {
        private var i = 0

        fun whole(): Any? = value().also { check(peek() == null) }

        private fun value(): Any? = when (peek()) {
            '{' -> mutableMapOf<String, Any?>().also { map ->
                each('}') { val key = string(); expect(':'); map[key] = value() }
            }
            '[' -> mutableListOf<Any?>().also { list -> each(']') { list += value() } }
            '"' -> string()
            't' -> word("true", true)
            'f' -> word("false", false)
            'n' -> word("null", null)
            else -> number()
        }

        /** Lo que sigue, sin contar los espacios; `null` si se acabó. */
        private fun peek(): Char? {
            while (i < s.length && s[i] in " \t\r\n") i++
            return s.getOrNull(i)
        }

        private fun expect(c: Char) {
            check(peek() == c)
            i++
        }

        private fun each(close: Char, item: () -> Unit) {
            i++
            if (peek() == close) { i++; return }
            while (true) {
                item()
                if (peek() == close) { i++; return }
                expect(',')
            }
        }

        private fun string(): String {
            expect('"')
            return buildString {
                while (s[i] != '"') {
                    val c = s[i++]
                    if (c != '\\') { append(c); continue }
                    when (val e = s[i++]) {
                        'n' -> append('\n')
                        't' -> append('\t')
                        'r' -> append('\r')
                        'b' -> append('\b')
                        'f' -> append('\u000c')
                        'u' -> { append(s.substring(i, i + 4).toInt(16).toChar()); i += 4 }
                        else -> append(e)
                    }
                }
                i++
            }
        }

        private fun number(): Number {
            val from = i
            while (i < s.length && s[i] in "+-.eE0123456789") i++
            return s.substring(from, i).let { it.toLongOrNull() ?: it.toDouble() }
        }

        private fun <T> word(text: String, value: T): T {
            check(s.startsWith(text, i))
            i += text.length
            return value
        }
    }
}
