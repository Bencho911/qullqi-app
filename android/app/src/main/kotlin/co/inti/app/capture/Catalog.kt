package co.inti.app.capture

// El filtro. Corre antes de guardar: lo que no es de un banco no llega al disco ni a los registros.

/** Qué apps y qué remitentes son de bancos. Baja del servidor; en el APK va una copia. */
class Catalog(
    val version: Int,
    val packages: Set<String>,
    val senders: Set<String>,
    val senderNames: Set<String>,
) {
    private val names = senderNames.map(::fold).toSet()

    // «Nu» también es el comienzo de muchas palabras: en un texto solo se buscan los nombres más largos.
    private val named = names.filter { it.length > 3 }.takeIf { it.isNotEmpty() }
        ?.joinToString("|", "\\b(?:", ")\\b") { Regex.escape(it) }?.toRegex()

    /** Lo que se puede guardar, con las claves tapadas; `null` si no es de un banco o es solo una clave. */
    fun keep(notice: Notice): Notice? {
        val seen = plain((listOf(notice.title, notice.subtitle, notice.text) + notice.lines).joinToString("\n"))
        val money = MONEY.containsMatchIn(seen)
        val moves = MOVE.containsMatchIn(seen)
        val fromBank = when (notice.source) {
            // Una billetera del teléfono también guarda pasabordos y entradas: de ahí, solo la plata.
            Source.PUSH -> notice.app in packages && (money || notice.app !in WALLETS)
            Source.SMS -> isBank(notice.sender) ||
                couldBeBank(notice.sender) && moves && (money || named?.containsMatchIn(seen) == true)
        }
        if (!fromBank) return null
        val safe = notice.withoutSecrets()
        // Con plata o con un movimiento nunca se bota: la clave va tapada y el servidor decide qué es.
        return safe.takeUnless { Flag.MASKED in it.flags && !money && !moves }
    }

    private fun isBank(sender: String?) = digits(sender) in senders

    /**
     * Un número corto que no está en la lista, o un contacto que se llama como un banco: hace falta que el
     * texto también lo parezca. Un celular o un contacto cualquiera es una persona, y no se guarda.
     */
    private fun couldBeBank(sender: String?) = SHORT_CODE.matches(digits(sender)) || fold(sender.orEmpty()) in names

    private fun digits(sender: String?) = sender.orEmpty().filter { it.isLetterOrDigit() }

    operator fun plus(other: Catalog) = Catalog(
        version, packages + other.packages, senders + other.senders, senderNames + other.senderNames,
    )

    companion object {
        /** `null` si no sirve: uno dañado o vacío dejaría al lector sin saber qué leer. */
        fun parse(json: String): Catalog? {
            val map = Json.readObject(json) ?: return null
            fun set(key: String) = (map[key] as? List<*>)?.filterIsInstance<String>()?.toSet()
            return Catalog(
                version = (map["version"] as? Long)?.toInt() ?: return null,
                packages = set("packages")?.takeIf { it.isNotEmpty() } ?: return null,
                senders = set("senders") ?: return null,
                senderNames = set("senderNames") ?: return null,
            )
        }

        private val WALLETS = setOf("com.google.android.apps.walletnfcrel", "com.samsung.android.spay")
        private val SHORT_CODE = Regex("[0-9]{5,6}")
    }
}

// Todas se aplican sobre `plain(…)`: sin tildes ni mayúsculas.

private const val AMOUNT = """(?:\$|\b(?:cop|usd|eur))\s?\d[\d.,]*|\d[\d.,]*\s?(?:cop|usd|eur|pesos|dolares)\b""" +
    """|(?<![\d.,])\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{1,2})?(?![\d.,]*\d)|(?<![\d.,:/-])\d+[.,]\d{2}(?![\d.,:/-])"""

private val MONEY = Regex(AMOUNT)

private val MOVE = Regex(
    """compra|\bpag(?:o|os|ue|a|aste|aron|amos)\b|retir|transfer|recib|consign|abon|avance|debit|cobr""" +
        """|envi(?:o|a|aste|aron|ado)\b|recarg|deposit|devol|revers|anul|llego|pasaste|paso plata|nomina""",
)

private val SECRET = Regex("""\b(?:claves?|codigos?(?!\s+(?:qr|de barras))|otp|token|contrasenas?|pin)\b""")

private val CODE = Regex("""(?<![\da-z*•])(?:\d{4,8}|\d{3}[ -]\d{3})(?![\da-z])""")

/** Lo que nunca se tapa: la plata, una fecha, una hora y las cifras de una cuenta o tarjeta. */
private val SAFE = Regex(
    AMOUNT +
        """|\b(?:por|valor|monto|saldo|pagaste|recibiste|enviaste|envio|retiraste|recargaste|compraste""" +
        """|transferiste)\s+\d[\d.,]*""" +
        """|\b\d{1,4}([/.-])\d{1,2}\1\d{1,4}\b|\b\d{1,2}:\d{2}(?::\d{2})?\b""" +
        """|\b(?:(?:tarjeta|tarj|cuenta|cta|producto)(?:\s+(?:de\s+)?(?:credito|debito|ahorros|corriente|aho|cte))?""" +
        """(?:\s+(?:no|numero))?|terminad[ao]\s+en|t\.\s?(?:cred|deb))\W{0,3}\d+""",
)

private val IS_YOUR = Regex("""\W+(?:es|sera|como)\s+(?:(?:tu|su|el|la|un|una|nuev[ao])\s+)*""")

/**
 * Tapa los números de 4 a 8 cifras que siguen a «clave», «código»…, o que van justo antes de «es tu clave».
 * El comercio puede quedar en medio, y ser largo.
 */
fun maskSecrets(text: String): String {
    val seen = plain(text)
    val words = SECRET.findAll(seen).map { it.range }.toList()
    if (words.isEmpty()) return text
    val safe = SAFE.findAll(seen).map { it.range }.toList()
    val out = StringBuilder(text)
    for (code in CODE.findAll(seen).map { it.range }) {
        if (safe.any { code.first <= it.last && it.first <= code.last }) continue
        val secret = words.any {
            code.first - it.last in 1..120 ||
                code.last < it.first && IS_YOUR.matches(seen.substring(code.last + 1, it.first))
        }
        if (secret) for (i in code) if (out[i].isDigit()) out[i] = '•'
    }
    return out.toString()
}

/** El título puede decir «tu código» y el texto traer solo el número: se tapa mirándolos juntos. */
private fun Notice.withoutSecrets(): Notice {
    val parts = listOf(title, subtitle, text) + lines
    val whole = parts.joinToString("\n")
    val masked = maskSecrets(whole)
    if (masked == whole) return this
    var at = 0
    val safe = parts.map { part -> masked.substring(at, at + part.length).also { at += part.length + 1 } }
    return copy(title = safe[0], subtitle = safe[1], text = safe[2], lines = safe.drop(3), flags = flags + Flag.MASKED)
}
