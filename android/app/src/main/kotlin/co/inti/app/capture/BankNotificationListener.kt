package co.inti.app.capture

import android.app.ActivityManager
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.SystemClock
import android.provider.Telephony
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import androidx.annotation.RequiresApi
import androidx.core.app.NotificationManagerCompat
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Lee los avisos de los bancos, también con la app cerrada. Android lo engancha y lo mantiene.
 *
 * NO cambiar el nombre ni el paquete de esta clase: el permiso que dio la persona queda atado a ella. Y
 * nunca deshabilitar el componente para «revivirlo»: desde Android 15 eso le quita el permiso.
 *
 * Todo pasa en el hilo principal, de a uno. Cuando [onNotificationPosted] vuelve, el aviso ya está en el
 * disco. Ninguna excepción puede salir de aquí: si el lector se cae dos veces seguidas, Android no lo
 * vuelve a levantar.
 */
class BankNotificationListener : NotificationListenerService() {
    private val scope = CoroutineScope(
        SupervisorJob() + Dispatchers.Main + CoroutineExceptionHandler { _, t -> Problems.note(this, "reader", t) },
    )
    private val store by lazy { CaptureStore.of(this) }
    private val marks by lazy { Marks(this) }

    /** Los tapados que se están esperando: la marca del aviso, y cuál notificación es. */
    private val covered = mutableMapOf<String, Arrival>()

    private class Arrival(val key: String, val postedAt: Long)

    /** Lo que llegó y no se pudo guardar (el disco lleno, por ejemplo). */
    private val unsaved = mutableListOf<StatusBarNotification>()
    private var saving: Job? = null
    private var reading: Job? = null
    private var rounds: Job? = null

    private var smsApp: String? = null
    private var smsAppAt = 0L

    // ── Lo que llama Android ──

    override fun onListenerConnected() {
        live = this
        guard(this, "connected") { resume() }
        guard(this, "shutdown") { registerReceiver(shutdown, IntentFilter(Intent.ACTION_SHUTDOWN)) }
        rounds?.cancel()
        rounds = scope.launch { rounds() }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?, rankingMap: RankingMap?) {
        if (sbn == null) return
        heardAt = now()
        var proof = sbn.packageName == packageName && SelfTest.heard(sbn)
        val saved = guard(this, "posted") {
            if (take(sbn) > 0) {
                proof = true
                Uploader.kick(this)
            }
        }
        // Si no se pudo guardar se insiste, aunque la persona ya la haya borrado de la barra.
        if (!saved) keepTrying(sbn)
        guard(this, "resume") {
            // Se daba por sordo. Oír a un banco, o la autoprueba, es volver; oír a otra app solo es para probar.
            if (marks.pausedAt != null) {
                if (proof) resume() else Health.start(this)
            }
        }
    }

    // Llega cuando Android decide que un aviso tapado no era una clave. No trae el texto: hay que pedirlo.
    override fun onNotificationRankingUpdate(rankingMap: RankingMap?) {
        if (covered.isEmpty() || reading?.isActive == true) return
        reading = scope.launch {
            delay(200)
            guard(this@BankNotificationListener, "ranking") { readAgain(covered.values.map { it.key }) }
        }
    }

    /** También lo llama `onDestroy`. Aquí solo se permite pedir que lo vuelvan a enganchar. */
    override fun onListenerDisconnected() {
        scope.cancel()
        if (live == null || live === this) {
            live = null
            caughtUp = false
            guard(this, "disconnected") { marks.disconnectedAt = now() }
        }
        runCatching { unregisterReceiver(shutdown) }
        guard(this, "rebind") { requestRebind(component(this)) }
    }

    // ── Leer ──

    /** Guarda lo que haya de un banco. Devuelve cuántos avisos eran nuevos. */
    private fun take(sbn: StatusBarNotification, late: Boolean = false): Int {
        val link = Link.current(this) ?: return 0
        val catalog = Catalogs.current(this)
        // Lo de cualquier otra app se queda sin abrir.
        val source = when {
            sbn.packageName in catalog.packages -> Source.PUSH
            isSmsApp(sbn.packageName) -> Source.SMS
            else -> return 0
        }
        // Si al vincular el reloj del teléfono iba adelantado, no se puede ignorar todo hasta entonces.
        val since = link.since.takeIf { it <= now() } ?: 0
        if (sbn.postTime < since) return 0
        // El resumen de los SMS repite a cada conversación, que llega aparte.
        if (source == Source.SMS && NoticeReader.bare(sbn).summary) return 0

        var shown: Shown? = null
        guard(this, "read") { shown = NoticeReader.read(sbn) }
        val seen = shown
        if (seen == null || seen.isCovered(NoticeReader.coveredPhrases)) {
            cover(sbn, source, seen, link.owner)
            return 0
        }
        val found = seen.notices(source)
            .filter { it.eventAt >= since || source == Source.PUSH }
            .mapNotNull(catalog::keep)
            .map { if (late) it.copy(flags = it.flags + Flag.RECOVERED) else it }
        val fresh = store.add(found, link.owner)
        if (fresh > 0) {
            if (!late) marks.noticeAt = now()
            if (source == Source.SMS) store.remember(conversations(sbn), found.last().sender.orEmpty())
        }
        // Después de guardar el texto, no antes: el que estaba anotado como tapado ya sobra.
        store.release(sbn.key, seen::explains)
        covered.values.removeAll { it.key == sbn.key && seen.explains(it.postedAt) }
        return fresh
    }

    /**
     * Android tapó el texto, o no se dejó abrir. Se pide otra vez durante dos minutos; si nada, y es de un
     * banco, se entrega que llegó y a qué hora. De una conversación desconocida no se guarda nada: puede ser
     * personal.
     */
    private fun cover(sbn: StatusBarNotification, source: Source, seen: Shown?, owner: String) {
        val sender = if (source == Source.SMS) store.senderOf(conversations(sbn).last()) else null
        val notice = NoticeReader.bare(sbn).covered(source, sender)
        if (notice.id in covered) return
        val fromBank = source == Source.PUSH || sender != null
        if (fromBank) store.hold(notice, owner, sbn.key)
        covered[notice.id] = Arrival(sbn.key, sbn.postTime)
        scope.launch {
            for (wait in longArrayOf(1_000, 5_000, 30_000, 120_000)) {
                delay(wait)
                guard(this@BankNotificationListener, "uncover") { readAgain(listOf(sbn.key)) }
                if (notice.id !in covered) return@launch
            }
            covered.remove(notice.id)
            if (!fromBank) marks.coveredUnknown = (marks.coveredUnknown ?: 0) + 1
            guard(this@BankNotificationListener, "give up") {
                if (store.giveUp(covered.keys) > 0) Uploader.kick(this@BankNotificationListener)
            }
        }
    }

    private fun readAgain(keys: List<String>) {
        if (getActiveNotifications(keys.toTypedArray()).orEmpty().sumOf { take(it) } > 0) Uploader.kick(this)
    }

    /** Lo que sigue en la barra, o pospuesto. Lo que ya se guardó tiene la misma marca y no se repite. */
    fun sweep(): Int {
        val snoozed = if (Build.VERSION.SDK_INT >= 26) snoozedNotifications.orEmpty().toList() else emptyList()
        var fresh = 0
        for (sbn in (activeNotifications.orEmpty().toList() + snoozed).sortedBy { it.postTime }) {
            if (!guard(this, "sweep") { fresh += take(sbn, late = true) }) keepTrying(sbn)
        }
        if (store.giveUp(covered.keys) + fresh > 0) Uploader.kick(this)
        return fresh
    }

    private fun keepTrying(sbn: StatusBarNotification) {
        if (unsaved.size < 100 && unsaved.none { it.key == sbn.key && it.postTime == sbn.postTime }) unsaved += sbn
        if (saving?.isActive == true) return
        saving = scope.launch {
            var wait = 5_000L
            while (unsaved.isNotEmpty()) {
                delay(wait)
                wait = minOf(wait * 4, 10 * MINUTE)
                unsaved.removeAll { guard(this@BankNotificationListener, "retry") { take(it) } }
                Uploader.kick(this@BankNotificationListener)
            }
        }
    }

    // La conversación, por su clave y por su atajo. Se recuerdan las dos y se busca por el atajo, si lo tiene:
    // hay apps que usan la misma clave para varias.
    private fun conversations(sbn: StatusBarNotification): List<String> {
        val shortcut = if (Build.VERSION.SDK_INT >= 26) sbn.notification.shortcutId else null
        return listOfNotNull(sbn.key, shortcut?.let { "${sbn.packageName}|$it" })
    }

    private fun isSmsApp(pkg: String): Boolean {
        if (now() - smsAppAt !in 0..MINUTE) {
            smsAppAt = now()
            smsApp = runCatching { Telephony.Sms.getDefaultSmsPackage(this) }.getOrNull()
        }
        return pkg == smsApp || pkg in SMS_APPS
    }

    // ── Saber si de verdad está leyendo ──

    /** Vuelve a leer: rescata lo que quedó en la barra y anota el rato en que no pudo, si lo hubo. */
    fun resume() {
        if (Link.current(this) == null) return
        val gap = if (caughtUp && marks.pausedAt == null) {
            null
        } else {
            val awake = SystemClock.uptimeMillis() - (marks.aliveUptime ?: 0)
            gapUntil(now(), bootedAt = now() - SystemClock.elapsedRealtime(), awake, past(this))
        }
        val recovered = sweep()
        if (gap != null) {
            store.addGap(gap.copy(recovered = recovered))
            marks.beatDue = now()
        }
        marks.pausedAt = null
        marks.connectedAt = now()
        stillReading()
        caughtUp = true
        // Lo que haya quedado sin salir la vez pasada, y el hueco.
        Uploader.kick(this)
        if (gap != null || marks.status != Status.OK.wire) {
            Health.start(this, again = marks.status == Status.NO_ACCESS.wire)
        }
    }

    private fun stillReading() {
        marks.aliveAt = now()
        marks.aliveUptime = SystemClock.uptimeMillis()
    }

    /** De vez en cuando deja dicho que sigue leyendo. Cada seis horas se prueba. */
    private suspend fun rounds() {
        while (true) {
            guard(this, "round") {
                if (!caughtUp) resume() else if (marks.pausedAt == null) stillReading()
                if (heardAt > 0) marks.heardAt = heardAt
                if (Health.isDue(this)) Health.start(this)
            }
            delay(ROUND)
        }
    }

    private val shutdown = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            guard(c, "shutdown") { Marks(c).shutdownAt = now() }
        }
    }

    companion object {
        private val SMS_APPS = setOf("com.google.android.apps.messaging", "com.samsung.android.messaging")

        /** El que está enganchado ahora, si lo hay. */
        @Volatile
        var live: BankNotificationListener? = null
            private set

        /** La última vez que oyó algo, de cualquier app. */
        @Volatile
        var heardAt = 0L
            private set

        /** Ya se puso al día desde que Android lo enganchó. */
        private var caughtUp = false

        fun component(c: Context) = ComponentName(c, BankNotificationListener::class.java)

        fun hasAccess(c: Context): Boolean = if (Build.VERSION.SDK_INT >= 27) {
            c.getSystemService(NotificationManager::class.java).isNotificationListenerAccessGranted(component(c))
        } else {
            c.packageName in NotificationManagerCompat.getEnabledListenerPackages(c)
        }

        /** Lo apagó la persona. */
        const val OFF = "off"

        /** Deja anotado desde cuándo no lee, para decirlo cuando vuelva. */
        fun pause(c: Context, why: String) {
            val marks = Marks(c)
            if (marks.pausedAt != null) return
            marks.pausedAt = when {
                live == null -> lastReading(past(c))?.at
                why == OFF -> now()
                // Enganchado y sordo: desde la última vez que oyó algo.
                else -> maxOf(heardAt, marks.heardAt ?: 0, marks.connectedAt ?: 0)
            }
            marks.pausedWhy = why
        }

        /** Cuando cambia el catálogo: lo de un banco nuevo puede estar en la barra. */
        fun sweepSoon(c: Context) {
            live?.run { scope.launch { guard(c, "sweep") { sweep() } } }
        }

        fun past(c: Context): Past = Marks(c).run {
            Past(
                connectedAt, aliveAt, disconnectedAt, shutdownAt,
                if (Build.VERSION.SDK_INT >= 30) exits(c) else emptyList(), pausedAt, pausedWhy,
            )
        }

        @RequiresApi(30)
        private fun exits(c: Context): List<Exit> = c.getSystemService(ActivityManager::class.java)
            .getHistoricalProcessExitReasons(c.packageName, 0, 0).map { Exit(it.timestamp, it.reason) }

        /**
         * Lo vuelve a enganchar si se soltó. `false`: ya solo queda pedirle a la persona que apague y prenda el
         * permiso. [deaf]: está enganchado pero no oye, así que primero se suelta.
         */
        suspend fun revive(c: Context, deaf: Boolean = false): Boolean {
            guard(c, "revive") {
                if (deaf) {
                    val old = live
                    live = null
                    old?.requestUnbind()
                } else if (connects()) {
                    return true
                }
                requestRebind(component(c))
                // Android no hace caso si antes no lo soltaron.
                if (!connects() && Build.VERSION.SDK_INT >= 34) {
                    requestUnbind(component(c))
                    requestRebind(component(c))
                    connects()
                }
            }
            return live != null
        }

        /** Espera a que Android lo enganche. */
        suspend fun connects(within: Long = 10_000): Boolean =
            withTimeoutOrNull(within) { while (live == null) delay(200) } != null
    }
}
