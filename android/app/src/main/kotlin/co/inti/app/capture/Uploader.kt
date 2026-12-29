package co.inti.app.capture

import android.content.Context
import android.os.Build
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** Lleva la cola al servidor. Lo que decide qué se entregó y qué espera está en Delivery.kt. */
object Uploader {
    private const val WORK = "capture-upload"
    private val lock = Mutex()
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    /** Con Inti abierta, pide lo que cambió: el servidor ya anotó lo que se le entregó. */
    @Volatile var onDelivered: ((Int) -> Unit)? = null

    /** De una vez, que el lector tiene red aun con el teléfono en reposo; y con WorkManager, por si no alcanza. */
    fun kick(c: Context) {
        flushNow(c)
        guard(c, "work") {
            val request = OneTimeWorkRequestBuilder<UploadWorker>()
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setBackoffCriteria(BackoffPolicy.LINEAR, 1, TimeUnit.MINUTES)
                // Antes de Android 12, «expedited» obliga a mostrar una notificación fija.
                .apply {
                    if (Build.VERSION.SDK_INT >= 31) setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
                }
                .build()
            // Con KEEP, lo que llega mientras termina un envío se quedaría esperando al siguiente.
            WorkManager.getInstance(c).enqueueUniqueWork(WORK, ExistingWorkPolicy.APPEND_OR_REPLACE, request)
        }
    }

    fun flushNow(c: Context): Job {
        val app = c.applicationContext
        return scope.launch { flush(app) }
    }

    /** `false` si vale la pena repetirlo pronto. */
    suspend fun flush(c: Context): Boolean = lock.withLock {
        withContext(Dispatchers.IO) {
            var settled = false
            guard(c, "flush") { settled = send(c) }
            settled
        }
    }

    private fun send(c: Context): Boolean {
        val link = Link.current(c) ?: return true
        val marks = Marks(c)
        val secret = link.secret() ?: run {
            marks.rejected = "${link.device} secret_lost"
            return true
        }
        val queue = CaptureStore.of(c).queue(link.owner)
        fun call(path: String, body: String?) = call(link, secret, path, body)

        val first = deliver(queue) { call("notices", it) }
        val reachable = first.outcome == Outcome.DONE || first.outcome == Outcome.SOON
        val beat = if (reachable) beat(c, link) { call("beat", it) } else null
        // El servidor perdió lo último y lo pide otra vez.
        val again = beat?.answer?.resendSince?.takeIf { it != queue.resent }?.let {
            queue.resend(it)
            deliver(CaptureStore.of(c).queue(link.owner)) { body -> call("notices", body) }
        }

        val delivered = first.delivered + (again?.delivered ?: 0)
        if (delivered > 0) onDelivered?.invoke(delivered)
        val last = again ?: beat ?: first
        if (last.outcome == Outcome.REJECTED) {
            // La cola no se toca: la app pide otra credencial cuando la persona la abra.
            val code = last.last?.let { Json.readObject(it.body)?.get("code") as? String ?: "http_${it.status}" }
            if (Link.current(c)?.device == link.device) marks.rejected = "${link.device} $code"
            return true
        }
        val answer = beat?.answer ?: first.answer
        if (answer != null) {
            if (marks.rejected != null) marks.rejected = null
            if (answer.catalogVersion > Catalogs.current(c).version) refreshCatalog(c) { call("catalog", null) }
        }
        return last.outcome == Outcome.DONE && first.outcome == Outcome.DONE
    }

    /** `null` si no hay nada nuevo que contar. */
    private fun beat(c: Context, link: Link, post: (String) -> Reply): Delivery? {
        val store = CaptureStore.of(c)
        val marks = Marks(c)
        val due = marks.beatDue ?: return null
        val (pending, oldest) = store.waiting(link.owner)
        val gaps = store.gaps()
        val problems = Problems.all(c)
        val status = Status.entries.firstOrNull { it.wire == marks.status } ?: Status.UNPROVEN
        val reply = try {
            post(Beat(status, pending, oldest, marks.heardAt, gaps, problems, version(c)).toJson())
        } catch (_: IOException) {
            return Delivery(Outcome.DOWN, 0, null, null)
        }
        val answer = if (reply.status in 200..299) Answer.parse(reply.body) else null
        if (answer != null) {
            store.forgetGaps(gaps)
            Problems.forget(c, problems)
            if (marks.beatDue == due) marks.beatDue = null
        }
        val outcome = when (reply.status) {
            401, 403 -> Outcome.REJECTED
            else -> if (answer != null) Outcome.DONE else Outcome.DOWN
        }
        return Delivery(outcome, 0, reply, answer)
    }

    /** Un banco nuevo no espera a que la gente actualice la app. Lo que ya esté en la barra también entra. */
    private fun refreshCatalog(c: Context, get: () -> Reply) {
        val reply = try { get() } catch (_: IOException) { return }
        if (reply.status in 200..299 && Catalogs.offer(c, reply.body)) BankNotificationListener.sweepSoon(c)
    }

    private fun call(link: Link, secret: String, path: String, body: String?): Reply {
        val http = URL("${link.server}/v1/capture/$path").openConnection() as HttpURLConnection
        try {
            http.connectTimeout = 10_000
            http.readTimeout = 20_000
            // Un wifi con clave manda a su página: no es el servidor, y no puede recibir la credencial.
            http.instanceFollowRedirects = false
            http.useCaches = false
            http.setRequestProperty("Authorization", "Inti-Capture ${link.device}.$secret")
            http.setRequestProperty("Accept", "application/json")
            if (body != null) {
                http.requestMethod = "POST"
                http.doOutput = true
                http.setRequestProperty("Content-Type", "application/json; charset=utf-8")
                http.outputStream.use { it.write(body.toByteArray()) }
            }
            val status = http.responseCode
            val answer = if (status < 400) http.inputStream else http.errorStream
            val text = answer?.bufferedReader()?.use { it.readText() }.orEmpty()
            return Reply(status, text, http.date.takeIf { it > 0 } ?: now())
        } finally {
            http.disconnect()
        }
    }

    private fun version(c: Context): String =
        runCatching { c.packageManager.getPackageInfo(c.packageName, 0).versionName }.getOrNull().orEmpty()
}

/** WorkManager guarda este nombre: no cambiarlo. */
class UploadWorker(c: Context, params: WorkerParameters) : CoroutineWorker(c, params) {
    override suspend fun doWork(): Result = if (Uploader.flush(applicationContext)) Result.success() else Result.retry()
}
