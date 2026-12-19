package com.example.eve_capsuleer

import android.Manifest
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private lateinit var syncChannel: MethodChannel

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        QueueSyncJob.detach(syncChannel)
        super.cleanUpFlutterEngine(flutterEngine)
    }
    private var pending: Pair<MethodCall, MethodChannel.Result>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EveCache.attach(applicationContext, flutterEngine)
        syncChannel = QueueSyncJob.attach(applicationContext, flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "eve_capsuleer/fittings")
            .setMethodCallHandler { call, result ->
                if (call.method != "share") return@setMethodCallHandler result.notImplemented()
                val send = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                }
                try {
                    startActivity(Intent.createChooser(send, "Share fitting"))
                    result.success(null)
                } catch (_: android.content.ActivityNotFoundException) {
                    result.error("unavailable", "No sharing apps available.", null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "eve_capsuleer/time")
            .setMethodCallHandler { call, result ->
                val queue = QueueState(this)
                when (call.method) {
                    "get" -> result.success(queue.eveTime)
                    "set" -> {
                        queue.eveTime = call.arguments as Boolean
                        result.success(queue.eveTime)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "eve_capsuleer/queue")
            .setMethodCallHandler { call, result ->
                val queue = QueueState(this)
                val id = call.argument<String>("id").orEmpty()
                when (call.method) {
                    "roster" -> {
                        queue.roster(call.argument<List<String>>("ids").orEmpty(), call.argument<String>("active"))
                        result.success(null)
                    }
                    "sync" -> {
                        queue.sync(id, call.argument<String>("name")!!, call.argument<String>("queue")!!)
                        result.success(null)
                    }
                    "settings" -> result.success(queue.settings(id))
                    "mailSettings" -> result.success(queue.mailSettings(id))
                    "calendarSettings" -> result.success(queue.calendarSettings(id))
                    "calendarSync" -> {
                        queue.syncCalendar(id, call.argument<String>("name")!!, call.argument<String>("schedule")!!)
                        result.success(queue.calendarSettings(id))
                    }
                    "planetSettings" -> result.success(queue.planetSettings(id))
                    "planetSync" -> {
                        queue.syncPlanets(id, call.argument<String>("name")!!, call.argument<String>("schedule")!!)
                        result.success(queue.planetSettings(id))
                    }
                    "configure", "test", "planetConfigure", "mailConfigure", "calendarConfigure" -> {
                        val enable = if (call.method == "mailConfigure") call.argument<Boolean>("enabled") == true
                            else call.method == "test" || call.argument<Boolean>("completion") == true || call.argument<Int>("minutes") != 0
                        if (enable && Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            if (pending != null) return@setMethodCallHandler result.error("busy", null, null)
                            pending = call to result
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 451)
                        } else configure(call, result)
                    }
                    "pin" -> {
                        val widgets = AppWidgetManager.getInstance(this)
                        val requested = Build.VERSION.SDK_INT >= 26 && widgets.isRequestPinAppWidgetSupported &&
                            widgets.requestPinAppWidget(ComponentName(this, QueueWidget::class.java), null, null)
                        result.success(mapOf("message" to if (requested) "Confirm placement on your home screen."
                            else "Long-press your Android home screen and choose Widgets, then EVE Capsuleer."))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun configure(call: MethodCall, result: MethodChannel.Result) {
        val queue = QueueState(this)
        val id = call.argument<String>("id")!!
        if (call.method == "mailConfigure") {
            queue.configureMail(id, call.argument<Boolean>("enabled") == true, call.argument<Number>("latest")!!.toLong())
            result.success(queue.mailSettings(id))
            return
        }
        if (call.method == "calendarConfigure") {
            queue.syncCalendar(id, call.argument<String>("name")!!, call.argument<String>("schedule")!!,
                call.argument<Int>("minutes")!!)
            result.success(queue.calendarSettings(id))
            return
        }
        if (call.method == "planetConfigure") {
            queue.syncPlanets(id, call.argument<String>("name")!!, call.argument<String>("schedule")!!,
                call.argument<Int>("minutes")!!)
            result.success(queue.planetSettings(id))
            return
        }
        if (call.method == "test") {
            result.success(mapOf("message" to queue.testAlert(id)))
            return
        }
        queue.configure(id, call.argument<Int>("minutes")!!, call.argument<Boolean>("completion")!!)
        result.success(queue.settings(id))
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code != 451) return
        val (call, result) = pending ?: return
        pending = null
        if (results.firstOrNull() == PackageManager.PERMISSION_GRANTED) configure(call, result)
        else result.success(mapOf("message" to "Allow notifications in Android settings to receive alerts."))
    }
}
