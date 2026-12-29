package co.inti.app.capture

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.DatabaseErrorHandler
import android.database.DefaultDatabaseErrorHandler
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper

/**
 * La cola, en el disco. Un aviso sale de «pendiente» solo cuando el servidor lo nombra; después se guarda una
 * semana más, por si el servidor pierde lo último y lo vuelve a pedir.
 */
class CaptureStore private constructor(private val context: Context) :
    SQLiteOpenHelper(context, "capture.db", null, 1, TellCorruption(context)) {

    // Con el modo rápido (WAL), lo último confirmado se puede perder si se va la batería. Así, cuando se
    // termina de escribir, ya está en el disco: son unos milisegundos, y solo con avisos de bancos.
    override fun onConfigure(db: SQLiteDatabase) {
        db.disableWriteAheadLogging()
        db.execSQL("PRAGMA synchronous=FULL")
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """CREATE TABLE notice(
                 id TEXT PRIMARY KEY, owner TEXT NOT NULL, state INTEGER NOT NULL,
                 source TEXT NOT NULL, app TEXT NOT NULL, slot TEXT,
                 event_at INTEGER NOT NULL, posted_at INTEGER NOT NULL, captured_at INTEGER NOT NULL,
                 body BLOB, sealed INTEGER NOT NULL,
                 attempts INTEGER NOT NULL DEFAULT 0, retry_at INTEGER NOT NULL DEFAULT 0, sent_at INTEGER)""",
        )
        db.execSQL("CREATE INDEX notice_due ON notice(state, attempts, captured_at)")
        // Conversaciones de SMS en las que ya escribió un banco, y con qué número.
        db.execSQL("CREATE TABLE conversation(id TEXT PRIMARY KEY, sender TEXT NOT NULL, seen_at INTEGER NOT NULL)")
        db.execSQL(
            """CREATE TABLE gap(
                 from_at INTEGER PRIMARY KEY, to_at INTEGER NOT NULL,
                 reason TEXT NOT NULL, recovered INTEGER NOT NULL)""",
        )
    }

    override fun onUpgrade(db: SQLiteDatabase, from: Int, to: Int) = Unit

    /** Cuántos eran nuevos. Cuando vuelve, ya están en el disco. */
    fun add(notices: List<Notice>, owner: String): Int = insert(notices, owner, PENDING, null)

    /**
     * Llegó un aviso de un banco con el texto tapado. Se anota de una vez, sin entregarlo todavía: si el texto
     * se deja leer, [release] lo quita; si no, [giveUp] lo pone en la cola. [slot]: en cuál notificación venía.
     */
    fun hold(notice: Notice, owner: String, slot: String) {
        insert(listOf(notice), owner, HELD, slot)
    }

    private fun insert(notices: List<Notice>, owner: String, state: Int, slot: String?): Int {
        // Una conversación repite sus mensajes sin leer cada vez que llega otro: no se cifran de nuevo.
        val rows = notices.filterNot { exists(it.id) }.map { n ->
            val body = n.toJson().toByteArray()
            val sealed = Vault.seal(body)
            if (sealed == null) Problems.note(context, "vault", "sin cifrar")
            ContentValues().apply {
                put("id", n.id)
                put("owner", owner)
                put("state", state)
                put("source", n.source.wire)
                put("app", n.app)
                put("slot", slot)
                put("event_at", n.eventAt)
                put("posted_at", n.postedAt)
                put("body", sealed ?: body)
                put("sealed", sealed != null)
                put("captured_at", now())
            }
        }
        if (rows.isEmpty()) return 0
        return write { db ->
            rows.count { db.insertWithOnConflict("notice", null, it, SQLiteDatabase.CONFLICT_IGNORE) != -1L }
        }
    }

    private fun exists(id: String) = rows("SELECT 1 FROM notice WHERE id=?", id) { true }.isNotEmpty()

    /** Ya se sabe qué decían los que se anotaron tapados en [slot] y [explained] reconoce: sobran. */
    fun release(slot: String, explained: (Long) -> Boolean) {
        val known = rows("SELECT id, posted_at FROM notice WHERE slot=? AND state<>$SENT", slot) {
            it.getString(0).takeIf { _ -> explained(it.getLong(1)) }
        }.filterNotNull()
        if (known.isEmpty()) return
        write { db -> known.forEach { db.execSQL("DELETE FROM notice WHERE id=? AND state<>$SENT", arrayOf(it)) } }
    }

    /** No se dejaron leer: se entrega que llegaron y a qué hora. Menos los que todavía se están esperando. */
    fun giveUp(waiting: Set<String>): Int {
        val lost = rows("SELECT id FROM notice WHERE state=$HELD") { it.getString(0) } - waiting
        if (lost.isEmpty()) return 0
        write { db ->
            lost.forEach { db.execSQL("UPDATE notice SET state=$PENDING WHERE id=? AND state=$HELD", arrayOf(it)) }
        }
        return lost.size
    }

    /** Lo que falta por entregar de [owner], en una vuelta. Lo que se aparta no vuelve a salir en la misma. */
    fun queue(owner: String): Queue = object : Queue {
        private val started = now()
        private val marks = Marks(context)

        override fun next(limit: Int): List<Pending> = rows(
            """SELECT id, attempts, body, sealed, source, app, event_at, posted_at FROM notice
               WHERE state=$PENDING AND owner=? AND (retry_at<=? OR retry_at>?)
               ORDER BY attempts, captured_at, rowid LIMIT $limit""",
            // Nadie espera más de seis horas: si dice más, el reloj del teléfono estaba mal.
            owner, "$started", "${started + 7 * HOUR}",
        ) {
            val id = it.getString(0)
            val body = it.getBlob(2)?.let { bytes -> if (it.getInt(3) == 1) Vault.open(bytes) else bytes }
            if (body == null) Problems.note(context, "vault", "no abre")
            Pending(id, it.getInt(1), body?.decodeToString(), stub(id, it))
        }

        override fun confirm(ids: List<String>, at: Long) = each(ids) {
            "UPDATE notice SET state=$SENT, sent_at=$at WHERE id=? AND owner=? AND state=$PENDING"
        }

        override fun setAside(id: String) {
            val tries = rows("SELECT attempts FROM notice WHERE id=?", id) { it.getInt(0) }.firstOrNull() ?: return
            val at = now() + waitAfter(tries + 1)
            each(listOf(id)) { "UPDATE notice SET attempts=attempts+1, retry_at=$at WHERE id=? AND owner=?" }
        }

        override val resent: Long? get() = marks.resent

        override fun resend(since: Long) {
            writableDatabase.execSQL("$SEND_AGAIN AND owner=? AND sent_at>=?", arrayOf<Any>(owner, since))
            marks.resent = since
        }

        private fun each(ids: List<String>, sql: () -> String) = write { db ->
            val statement = sql()
            ids.forEach { db.execSQL(statement, arrayOf(it, owner)) }
        }
    }

    /** Lo que se sabe de un aviso que ya no se deja abrir. */
    private fun stub(id: String, row: Cursor): String = Json.write(
        mapOf(
            "id" to id, "source" to row.getString(4), "app" to row.getString(5),
            "eventAt" to row.getLong(6), "postedAt" to row.getLong(7), "flags" to listOf("hidden"),
        ),
    )

    /** Vuelve a mandar lo que todavía guarda: el servidor no reconoció este teléfono y pudo perder datos. */
    fun resendAll(owner: String) = writableDatabase.execSQL("$SEND_AGAIN AND owner=?", arrayOf(owner))

    /** Cuántos faltan por entregar, y desde cuándo espera el más viejo. */
    fun waiting(owner: String): Pair<Int, Long?> =
        rows("SELECT count(*), min(captured_at) FROM notice WHERE state=$PENDING AND owner=?", owner) {
            it.getInt(0) to if (it.isNull(1)) null else it.getLong(1)
        }.first()

    /** En esta conversación escribe un banco: así se reconoce un mensaje suyo aunque llegue tapado. */
    fun remember(conversation: List<String>, sender: String) = write { db ->
        conversation.forEach {
            db.execSQL(
                "INSERT OR REPLACE INTO conversation(id, sender, seen_at) VALUES(?,?,?)",
                arrayOf<Any>(it, sender, now()),
            )
        }
    }

    fun senderOf(conversation: String): String? =
        rows("SELECT sender FROM conversation WHERE id=?", conversation) { it.getString(0) }.firstOrNull()

    fun addGap(gap: Gap) = writableDatabase.execSQL(
        "INSERT OR REPLACE INTO gap(from_at, to_at, reason, recovered) VALUES(?,?,?,?)",
        arrayOf<Any>(gap.from, gap.to, gap.reason, gap.recovered),
    )

    /** Los ratos sin leer que el servidor todavía no sabe. */
    fun gaps(): List<Gap> = rows("SELECT from_at, to_at, reason, recovered FROM gap ORDER BY from_at LIMIT 50") {
        Gap(it.getLong(0), it.getLong(1), it.getString(2), it.getInt(3))
    }

    fun forgetGaps(told: List<Gap>) = write { db ->
        told.forEach { db.execSQL("DELETE FROM gap WHERE from_at=? AND to_at=?", arrayOf<Any>(it.from, it.to)) }
    }

    /**
     * Lo entregado se guarda siete días; la marca, treinta, para no mandar dos veces lo que sigue en la barra.
     * Lo que no se ha entregado no se borra nunca.
     */
    fun clean() {
        val now = now()
        val plain = rows("SELECT id, body FROM notice WHERE sealed=0 AND body IS NOT NULL LIMIT 200") {
            it.getString(0) to it.getBlob(1)
        }
        write { db ->
            db.execSQL("UPDATE notice SET body=NULL WHERE state=$SENT AND sent_at<${now - 7 * DAY}")
            db.execSQL("DELETE FROM notice WHERE state=$SENT AND sent_at<${now - 30 * DAY}")
            db.execSQL("DELETE FROM conversation WHERE seen_at<${now - 365 * DAY}")
            // Quedó sin cifrar porque la llave falló ese día: se intenta otra vez.
            for ((id, body) in plain) {
                val sealed = Vault.seal(body) ?: break
                db.execSQL("UPDATE notice SET body=?, sealed=1 WHERE id=? AND sealed=0", arrayOf(sealed, id))
            }
        }
    }

    /** Entró otra persona, o esta eliminó su cuenta. */
    fun wipe() = write { db ->
        for (table in listOf("notice", "conversation", "gap")) db.execSQL("DELETE FROM $table")
    }

    private inline fun <T> write(block: (SQLiteDatabase) -> T): T {
        val db = writableDatabase
        db.beginTransaction()
        try {
            return block(db).also { db.setTransactionSuccessful() }
        } finally {
            db.endTransaction()
        }
    }

    private inline fun <T> rows(sql: String, vararg args: String, read: (Cursor) -> T): List<T> =
        readableDatabase.rawQuery(sql, args).use { c -> buildList { while (c.moveToNext()) add(read(c)) } }

    /** Android borra una base dañada y sigue como si nada. Ya no se puede leer, así que está bien, pero se dice. */
    private class TellCorruption(private val c: Context) : DatabaseErrorHandler {
        override fun onCorruption(db: SQLiteDatabase) {
            Problems.note(c, "store", "dañada")
            DefaultDatabaseErrorHandler().onCorruption(db)
        }
    }

    companion object {
        /** Tapado: se está esperando a que se deje leer. */
        private const val HELD = 0
        private const val PENDING = 1
        private const val SENT = 2

        private const val SEND_AGAIN =
            "UPDATE notice SET state=$PENDING, attempts=0, retry_at=0 WHERE state=$SENT AND body IS NOT NULL"

        @Volatile private var instance: CaptureStore? = null

        fun of(c: Context): CaptureStore =
            instance ?: synchronized(this) { instance ?: CaptureStore(c.applicationContext).also { instance = it } }
    }
}
