package co.inti.app.capture

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import co.inti.app.R
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * Cada seis horas: ¿tiene permiso?, ¿está enganchado?, ¿de verdad oye? El resultado va en el latido. Si el
 * latido no llega, quien le escribe a la persona es el servidor: un teléfono apagado no puede avisar de sí
 * mismo.
 */
object Health {
    private const val WORK = "capture-health"
    private val lock = Mutex()

    /** La hace el lector mientras esté despierto; esto es para cuando el lector no está. */
    fun schedule(c: Context) {
        val request = PeriodicWorkRequestBuilder<HealthWorker>(6, TimeUnit.HOURS).build()
        WorkManager.getInstance(c).enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.UPDATE, request)
    }

    fun cancel(c: Context) {
        WorkManager.getInstance(c).cancelUniqueWork(WORK)
        c.getSystemService(NotificationManager::class.java).cancel(WORK, ID)
    }

    fun isDue(c: Context, every: Long = 6 * HOUR): Boolean =
        Link.current(c) != null && now() - (Marks(c).checkedAt ?: 0) !in 0 until every

    /**
     * Cuando conviene mirar ya. No más de una vez por hora, o un lector sordo se la pasaría soltándose y
     * volviéndose a enganchar. [again]: le acaban de volver a dar el permiso, y eso sí se mira de una vez.
     *
     * Corre aparte del lector: para soltarlo no puede ir adentro.
     */
    fun start(c: Context, again: Boolean = false) {
        val app = c.applicationContext
        if (lock.isLocked || !again && !isDue(app, every = HOUR)) return
        Uploader.scope.launch { guard(app, "check") { check(app) } }
    }

    suspend fun check(c: Context): Status = lock.withLock {
        val marks = Marks(c)
        val before = marks.checkedAt ?: 0
        val access = BankNotificationListener.hasAccess(c)
        var connected = access && BankNotificationListener.revive(c)
        var test = if (connected) SelfTest.run(c) else null
        // Si oye a otras apps no está desconectado: soltarlo no arregla nada.
        if (test == false && BankNotificationListener.heardAt <= before) {
            connected = BankNotificationListener.revive(c, deaf = true)
            test = if (connected) SelfTest.run(c) else null
        }
        val status = verdict(
            access, connected, test,
            bank = (marks.noticeAt ?: 0) > before, heard = BankNotificationListener.heardAt > before,
        )
        if (Link.current(c) == null) return status

        if (status.isReading) {
            withContext(Dispatchers.Main) { BankNotificationListener.live?.let { guard(c, "sweep") { it.sweep() } } }
        } else {
            BankNotificationListener.pause(c, status.wire)
            // Ya nadie va a destapar los que se esperaban: que se sepa que llegaron.
            guard(c, "give up") { CaptureStore.of(c).giveUp(emptySet()) }
        }
        guard(c, "tell") { tell(c, marks, status) }
        guard(c, "clean") { CaptureStore.of(c).clean() }
        marks.status = status.wire
        marks.checkedAt = now()
        marks.beatDue = now()
        Uploader.kick(c)
        status
    }

    /** Si dejó de leer se le dice a la persona, una sola vez; cuando vuelve, el aviso se quita solo. */
    private fun tell(c: Context, marks: Marks, status: Status) {
        val manager = c.getSystemService(NotificationManager::class.java)
        if (status.isReading) {
            manager.cancel(WORK, ID)
            marks.told = null
            return
        }
        // Si nunca ha leído, la persona apenas lo está activando.
        if (marks.told == status.wire || marks.connectedAt == null) return
        val open = Permission.page(c) ?: c.packageManager.getLaunchIntentForPackage(c.packageName) ?: return
        val (title, text) = when (status) {
            Status.NO_ACCESS -> "Inti dejó de leer los avisos de tus bancos" to
                "Actívalo para que tus movimientos sigan entrando."
            else -> "Tu teléfono no le está pasando los avisos a Inti" to
                "Apaga y prende el permiso para que tus movimientos sigan entrando."
        }
        if (Build.VERSION.SDK_INT >= 26 && manager.getNotificationChannel(CHANNEL) == null) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Avisos de Inti", NotificationManager.IMPORTANCE_HIGH),
            )
        }
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val tap = PendingIntent.getActivity(c, 0, open, flags)
        manager.notify(
            WORK, ID,
            NotificationCompat.Builder(c, CHANNEL).setSmallIcon(R.drawable.ic_stat_inti)
                .setContentTitle(title).setContentText(text).setStyle(NotificationCompat.BigTextStyle().bigText(text))
                // La revisión corre a cualquier hora: no despierta a nadie.
                .setSilent(true).setAutoCancel(true).setContentIntent(tap).build(),
        )
        marks.told = status.wire
    }

    /** El mismo canal de los recordatorios de la app (local_notifier.dart): se callan juntos. */
    private const val CHANNEL = "avisos"
    private const val ID = 7402
}

/** WorkManager guarda este nombre: no cambiarlo. */
class HealthWorker(c: Context, params: WorkerParameters) : CoroutineWorker(c, params) {
    override suspend fun doWork(): Result {
        guard(applicationContext, "check") {
            if (Health.isDue(applicationContext, every = HOUR)) Health.check(applicationContext)
        }
        return Result.success()
    }
}
