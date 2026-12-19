package com.example.eve_capsuleer

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

// All callbacks run on Android's main thread. Only one Dart roster may use
// the secure token store at a time, including when the app opens mid-job.
class QueueSyncJob : JobService() {
    companion object {
        private const val ID = 4721
        private const val CHANNEL = "eve_capsuleer/background"
        private var ui: MethodChannel? = null
        private var ready = false
        private var waiting: MethodChannel.Result? = null
        private var running: QueueSyncJob? = null

        private fun prefs(context: Context) =
            context.getSharedPreferences("training", Context.MODE_PRIVATE)

        fun schedule(context: Context, replace: Boolean = false) {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            val data = prefs(context)
            val pending = scheduler.getPendingJob(ID)
            if (data.getStringSet("pilots", null).isNullOrEmpty()) {
                if (pending != null) scheduler.cancel(ID)
                return
            }
            if (pending != null && !replace) return
            // Limit the first run to the end of the interval. The foreground
            // has just loaded these queues when it first registers the job.
            val interval = data.getInt("syncInterval", 60) * 60_000L
            val job = JobInfo.Builder(ID, ComponentName(context, QueueSyncJob::class.java))
                .setPeriodic(interval, maxOf(300_000L, interval / 10))
                .setPersisted(true)
            if (data.getBoolean("wifiOnly", false) && Build.VERSION.SDK_INT >= 28) {
                job.setRequiredNetwork(NetworkRequest.Builder()
                    .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build())
            } else {
                job.setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            }
            scheduler.schedule(job.build())
        }

        private fun settings(context: Context): Map<String, Any> {
            val data = prefs(context)
            return mapOf(
                "minutes" to data.getInt("syncInterval", 60),
                "wifiOnly" to data.getBoolean("wifiOnly", false),
                "pilots" to data.getStringSet("pilots", null).orEmpty().size,
                "scheduled" to (context.getSystemService(JobScheduler::class.java).getPendingJob(ID) != null),
                "running" to (running != null),
                "lastAttempt" to data.getLong("lastAttempt", 0L),
                "mailTotal" to data.getInt("mailTotal", 0),
                "mailUpdated" to data.getInt("mailUpdated", 0),
                "calendarTotal" to data.getInt("calendarTotal", 0),
                "calendarUpdated" to data.getInt("calendarUpdated", 0),
                "planetTotal" to data.getInt("planetTotal", 0),
                "planetUpdated" to data.getInt("planetUpdated", 0),
                "updated" to data.getInt("updated", 0),
                "total" to data.getInt("total", 0)
            )
        }

        fun attach(context: Context, engine: FlutterEngine): MethodChannel {
            val channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            ui = channel
            ready = false
            channel.setMethodCallHandler { call, reply ->
                when (call.method) {
                    "ready" -> {
                        ready = true
                        if (running?.worker != null) waiting = reply else reply.success(null)
                    }
                    "settings" -> reply.success(settings(context))
                    "configure" -> {
                        val minutes = call.argument<Int>("minutes")
                        if (minutes == null || minutes !in listOf(15, 30, 60, 360)) {
                            reply.error("interval", null, null)
                            return@setMethodCallHandler
                        }
                        prefs(context).edit().putInt("syncInterval", minutes)
                            .putBoolean("wifiOnly", call.argument<Boolean>("wifiOnly") == true).apply()
                        schedule(context, replace = true)
                        reply.success(settings(context))
                    }
                    else -> reply.notImplemented()
                }
            }
            return channel
        }

        fun detach(channel: MethodChannel) {
            channel.setMethodCallHandler(null)
            if (ui !== channel) return
            ui = null
            ready = false
            waiting = null
            running?.takeIf { it.worker == null }?.finish(retry = true)
        }
    }

    private var worker: FlutterEngine? = null
    private var params: JobParameters? = null
    private val handler = Handler(Looper.getMainLooper())
    private val timeout = Runnable { finish(retry = true, cancel = true) }

    private fun connected(): Boolean {
        val manager = getSystemService(ConnectivityManager::class.java)
        val caps = manager.getNetworkCapabilities(manager.activeNetwork) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) &&
            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            (!prefs(this).getBoolean("wifiOnly", false) ||
                caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI))
    }

    override fun onNetworkChanged(job: JobParameters) {
        if (params != null && !connected()) finish(retry = true, cancel = true)
    }

    override fun onStartJob(job: JobParameters): Boolean {
        if (running != null || !connected() || prefs(this).getStringSet("pilots", null).isNullOrEmpty()) {
            return false
        }
        running = this
        params = job
        handler.postDelayed(timeout, 180_000L)
        handler.post {
            if (params !== job) return@post
            try {
                val channel = ui
                if (channel == null) startWorker(job)
                else if (!ready) finish(retry = true)
                else {
                    channel.invokeMethod("changed", null)
                    channel.invokeMethod("run", null, object : MethodChannel.Result {
                        override fun success(result: Any?) = complete(job, result)
                        override fun error(code: String, message: String?, details: Any?) = complete(job, null)
                        override fun notImplemented() = complete(job, null)
                    })
                }
            } catch (_: Exception) {
                complete(job, null)
            }
        }
        return true
    }

    private fun startWorker(job: JobParameters) {
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        val engine = FlutterEngine(applicationContext)
        EveCache.attach(applicationContext, engine)
        worker = engine
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, reply ->
            if (call.method == "complete") {
                reply.success(null)
                handler.post { complete(job, call.arguments) }
            } else reply.notImplemented()
        }
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "backgroundSync")
        )
    }

    @Suppress("UNCHECKED_CAST")
    private fun complete(job: JobParameters, response: Any?) {
        if (job !== params) return
        val result = response as? Map<*, *>
        if (result?.get("busy") == true) return finish(retry = true)
        val data = prefs(this)
        val total = data.getStringSet("pilots", null).orEmpty().size
        val rows = result?.get("queues") as? List<Map<String, String>>
        val state = QueueState(this)
        val mail = result?.get("mail") as? List<Map<String, Any>>
        for (row in mail.orEmpty()) {
            state.syncMail(row["id"] as String, (row["latest"] as Number).toLong(),
                row["incoming"] as List<Number>)
        }
        val planets = result?.get("planets") as? List<Map<String, String>>
        for (row in planets.orEmpty()) {
            state.syncPlanets(row.getValue("id"), row.getValue("name"), row.getValue("schedule"), refreshNow = false)
        }
        val calendars = result?.get("calendars") as? List<Map<String, String>>
        for (row in calendars.orEmpty()) {
            state.syncCalendar(row.getValue("id"), row.getValue("name"), row.getValue("schedule"), refreshNow = false)
        }
        val updated = state.syncAll(rows.orEmpty())
        if (updated == 0 && (!planets.isNullOrEmpty() || !calendars.isNullOrEmpty())) state.refresh()
        data.edit().putLong("lastAttempt", System.currentTimeMillis())
            .putInt("mailTotal", result?.get("mailTotal") as? Int ?: 0)
            .putInt("mailUpdated", mail.orEmpty().size)
            .putInt("calendarTotal", result?.get("calendarTotal") as? Int ?: 0)
            .putInt("calendarUpdated", calendars.orEmpty().size)
            .putInt("planetTotal", result?.get("planetTotal") as? Int ?: 0)
            .putInt("planetUpdated", result?.get("planetUpdated") as? Int ?: 0)
            .putInt("updated", updated).putInt("total", total).apply()
        finish(retry = rows == null)
    }

    override fun onStopJob(job: JobParameters): Boolean {
        if (params?.jobId == job.jobId) finish(stopped = true, cancel = true)
        return true
    }

    private fun finish(retry: Boolean = false, stopped: Boolean = false, cancel: Boolean = false) {
        val job = params ?: return
        params = null
        handler.removeCallbacks(timeout)
        running = null
        if (cancel && worker == null) ui?.invokeMethod("cancel", null)
        worker?.destroy()
        worker = null
        waiting?.success(null)
        waiting = null
        ui?.invokeMethod("changed", null)
        if (!stopped) jobFinished(job, retry)
    }
}
