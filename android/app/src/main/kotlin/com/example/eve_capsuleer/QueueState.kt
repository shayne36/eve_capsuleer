package com.example.eve_capsuleer

import android.app.*
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.*
import android.graphics.Paint
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.text.StaticLayout
import android.text.TextPaint
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import java.text.DateFormat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

class QueueAlarm : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            QueueSyncJob.schedule(context)
        }
        QueueState(context).refresh()
    }
}

class QueueWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        QueueState(context).refresh()
    override fun onDisabled(context: Context) = QueueState(context).refresh()
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager,
        id: Int, options: Bundle) = QueueState(context).refresh()
}

// Chronometer ticks inside the launcher. Give it just the remainder of the
// day and update the prefix when a day rolls over or hours disappear.
internal data class WidgetClock(val base: Long, val format: String, val refreshAt: Long)

internal fun widgetClock(deadline: Long, now: Long): WidgetClock {
    val day = 86_400_000L
    val hour = 3_600_000L
    val left = (deadline - now).coerceAtLeast(0L)
    val days = left / day
    val remainder = left % day
    val base = now + remainder
    val format = if (remainder < hour) "${days}d 00:%s" else "${days}d %s"
    val refreshAt = when {
        remainder >= hour -> base - hour + 1
        days > 0 -> base + 1
        else -> deadline
    }
    return WidgetClock(base, format, refreshAt)
}

internal fun queueTimestamp(millis: Long, eveTime: Boolean, seconds: Boolean = false): String {
    val format = if (eveTime) {
        val clock = if (seconds) "HH:mm:ss" else "HH:mm"
        SimpleDateFormat("yyyy-MM-dd $clock 'UTC'", Locale.ROOT).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }
    } else DateFormat.getDateTimeInstance(DateFormat.SHORT, if (seconds) DateFormat.MEDIUM else DateFormat.SHORT)
    return format.format(Date(millis))
}

// The widget and alarms never receive EVE credentials.
class QueueState(private val context: Context) {
    private val prefs = context.getSharedPreferences("training", Context.MODE_PRIVATE)
    private val manager = context.getSystemService(NotificationManager::class.java)
    private val widgets = AppWidgetManager.getInstance(context)
    private val component = ComponentName(context, QueueWidget::class.java)
    private val channel = "training"
    private val ids get() = prefs.getStringSet("pilots", emptySet()).orEmpty()
    private val launch = PendingIntent.getActivity(context, 0,
        Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)

    var eveTime: Boolean
        get() = prefs.getBoolean("eveTime", false)
        set(value) {
            if (value == eveTime) return
            prefs.edit().putBoolean("eveTime", value).apply()
            refresh()
        }

    fun roster(current: List<String>, active: String?) {
        val edit = prefs.edit()
        for (id in ids - current.toSet()) {
            for (field in listOf("name","queue","minutes","completion","since","synced",
                "planetMinutes","planets","planetSent","mailLatest",
                "calendarMinutes","calendar","calendarSent")) edit.remove("$id.$field")
            manager.cancel(id, 1)
            manager.cancel(id, 2)
            manager.cancel(id, 3)
            manager.cancel(id, 4)
            manager.cancel(id, 5)
            manager.cancel(id, 6)
        }
        if (ids != current.toSet()) edit.remove("lastAttempt").remove("updated").remove("total")
        edit.putStringSet("pilots", current.toSet()).putString("active",active).apply()
        QueueSyncJob.schedule(context)
        refresh()
    }

    fun sync(id: String, name: String, queue: String) {
        syncAll(listOf(mapOf("id" to id, "name" to name, "queue" to queue)))
    }

    fun syncAll(rows: List<Map<String, String>>): Int {
        val valid = rows.filter { it["id"] in ids }
        if (valid.isEmpty()) return 0
        refresh()
        val now = System.currentTimeMillis()
        val edit = prefs.edit()
        for (row in valid) {
            val id = row["id"]
            edit.putString("$id.name",row["name"]).putString("$id.queue",row["queue"])
                .putLong("$id.synced",now).putLong("$id.since",now)
        }
        edit.apply()
        refresh()
        return valid.size
    }

    fun mailSettings(id: String): Map<String, Any?> {
        val enabled = prefs.contains("$id.mailLatest")
        val blocked = !manager.areNotificationsEnabled() || (Build.VERSION.SDK_INT >= 26 &&
            manager.getNotificationChannel("mail")?.importance == NotificationManager.IMPORTANCE_NONE)
        return mapOf("enabled" to enabled, "message" to
            if (enabled && blocked) "Enable EVE Mail notifications in Android settings." else null)
    }

    fun configureMail(id: String, enabled: Boolean, latest: Long) {
        if (id !in ids) return
        if (enabled) {
            prefs.edit().putLong("$id.mailLatest", latest).apply()
        } else {
            prefs.edit().remove("$id.mailLatest").apply()
            manager.cancel(id, 5)
        }
    }

    fun syncMail(id: String, latest: Long, incoming: List<Number>) {
        if (id !in ids || !prefs.contains("$id.mailLatest")) return
        val result = checkMail(prefs.getLong("$id.mailLatest", 0L), latest, incoming)
        prefs.edit().putLong("$id.mailLatest", result.latest).apply()
        if (result.newUnread > 0) {
            val pilot = prefs.getString("$id.name", null) ?: "EVE Capsuleer"
            notify(id, 5, "$pilot · EVE Mail", if (result.newUnread == 1) "New unread message"
                else "${result.newUnread} new unread messages")
        }
    }

    fun calendarSettings(id: String): Map<String, Any?> {
        val minutes = prefs.getInt("$id.calendarMinutes", 0)
        val blocked = !manager.areNotificationsEnabled() || (Build.VERSION.SDK_INT >= 26 &&
            manager.getNotificationChannel("calendar")?.importance == NotificationManager.IMPORTANCE_NONE)
        return mapOf("minutes" to minutes, "message" to
            if (blocked && minutes > 0) "Enable calendar notifications in Android settings." else null)
    }

    fun syncCalendar(id: String, name: String, schedule: String, minutes: Int? = null, refreshNow: Boolean = true) {
        if (id !in ids) return
        val lead = minutes ?: prefs.getInt("$id.calendarMinutes", 0)
        if (lead == 0 && minutes == null) return
        val editor = prefs.edit()
        if (lead == 0) {
            editor.remove("$id.calendarMinutes").remove("$id.calendar").remove("$id.calendarSent")
            manager.cancel(id, 6)
        } else {
            editor.putInt("$id.calendarMinutes", lead).putString("$id.name", name)
                .putString("$id.calendar", schedule)
        }
        editor.apply()
        if (refreshNow) refresh()
    }

    fun planetSettings(id: String): Map<String, Any?> {
        val minutes = prefs.getInt("$id.planetMinutes", 0)
        val blocked = !manager.areNotificationsEnabled() || (Build.VERSION.SDK_INT >= 26 &&
            manager.getNotificationChannel("extractors")?.importance == NotificationManager.IMPORTANCE_NONE)
        return mapOf("minutes" to minutes, "message" to
            if (blocked && minutes > 0) "Enable extractor notifications in Android settings." else null)
    }

    fun syncPlanets(id: String, name: String, schedule: String, minutes: Int? = null, refreshNow: Boolean = true) {
        if (id !in ids) return
        val lead = minutes ?: prefs.getInt("$id.planetMinutes", 0)
        if (lead == 0 && minutes == null) return
        val editor = prefs.edit().putInt("$id.planetMinutes", lead)
        if (lead == 0) {
            editor.remove("$id.planets").remove("$id.planetSent")
            manager.cancel(id, 4)
        } else {
            val merged = mergePlanets(prefs.getString("$id.planets", "{}")!!, schedule)
            editor.putString("$id.name", name).putString("$id.planets", merged)
        }
        editor.apply()
        if (refreshNow) refresh()
    }

    fun configure(id: String, minutes: Int, each: Boolean) {
        if (id !in ids) return
        prefs.edit().putInt("$id.minutes",minutes).putBoolean("$id.completion",each)
            .putLong("$id.since",System.currentTimeMillis()).apply()
        refresh()
    }

    fun settings(id: String): Map<String, Any?> {
        val minutes = prefs.getInt("$id.minutes",0)
        val each = prefs.getBoolean("$id.completion",false)
        val blocked = !manager.areNotificationsEnabled() || (Build.VERSION.SDK_INT >= 26 &&
            manager.getNotificationChannel(channel)?.importance == NotificationManager.IMPORTANCE_NONE)
        return mapOf("minutes" to minutes, "completion" to each, "message" to when {
            blocked && (minutes > 0 || each) -> "Notifications are disabled in Android settings."
            !prefs.contains("$id.synced") -> "Waiting for a successful queue refresh."
            else -> null
        })
    }

    fun testAlert(id: String): String {
        if (!manager.areNotificationsEnabled() || (Build.VERSION.SDK_INT >= 26 &&
            manager.getNotificationChannel(channel)?.importance == NotificationManager.IMPORTANCE_NONE)) {
            return "Allow training notifications in Android settings."
        }
        notify(id, 3, "EVE Capsuleer · Test notification", "Training alerts can appear here. Your queue and alert settings are unchanged.")
        return "Test notification sent."
    }

    @Suppress("DEPRECATION")
    private fun notify(id: String, key: Int, title: String, body: String) {
        if (!manager.areNotificationsEnabled()) return
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            val (destination, label) = when (key) {
                6 -> "calendar" to "Calendar reminders"
                5 -> "mail" to "EVE Mail"
                4 -> "extractors" to "Planetary extractors"
                else -> channel to "Training queue"
            }
            manager.createNotificationChannel(NotificationChannel(destination, label, NotificationManager.IMPORTANCE_DEFAULT))
            Notification.Builder(context,destination)
        } else Notification.Builder(context)
        val item = builder.setContentTitle(title).setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setSmallIcon(R.drawable.ic_training).setContentIntent(launch)
            .setVisibility(Notification.VISIBILITY_PRIVATE).setAutoCancel(true).build()
        try { manager.notify(id,key,item) } catch (_: SecurityException) { /* Permission revoked. */ }
    }

    // One inexact alarm covers the next transition across all saved pilots.
    fun refresh() {
        val now = System.currentTimeMillis()
        val active = prefs.getString("active",null)
        val pinned = widgets.getAppWidgetIds(component).isNotEmpty()
        var next = Long.MAX_VALUE
        if (pinned && active == null) render("EVE Capsuleer","Sign in to view training",0,"Open the app to get started")
        val edit = prefs.edit()
        for (id in ids) {
            val name = prefs.getString("$id.name",null) ?: "EVE Capsuleer"
            val eventLead = prefs.getInt("$id.calendarMinutes", 0)
            if (eventLead > 0) {
                val sent = prefs.getStringSet("$id.calendarSent", null).orEmpty()
                val events = calendarEvents(prefs.getString("$id.calendar", "{}")!!)
                val alerts = upcomingAlerts(events, eventLead, now, sent)
                next = minOf(next, alerts.next)
                if (alerts.due.isNotEmpty()) {
                    notify(id, 6, "$name · EVE Calendar", alerts.due.joinToString("\n") {
                        "Event starts at ${queueTimestamp(it.at, eveTime)}"
                    })
                }
                if (alerts.sent != sent) edit.putStringSet("$id.calendarSent", alerts.sent)
            }
            val planetLead = prefs.getInt("$id.planetMinutes", 0)
            if (planetLead > 0) {
                val sent = prefs.getStringSet("$id.planetSent", null).orEmpty()
                val alerts = upcomingAlerts(programs(prefs.getString("$id.planets", "{}")!!), planetLead, now, sent)
                next = minOf(next, alerts.next)
                if (alerts.due.isNotEmpty()) {
                    notify(id, 4, "$name · Extraction ending soon", alerts.due.joinToString("\n") {
                        "${it.label} · ${queueTimestamp(it.at, eveTime)}"
                    })
                }
                if (alerts.sent != sent) edit.putStringSet("$id.planetSent", alerts.sent)
            }
            val rows = JSONArray(prefs.getString("$id.queue","[]"))
            val since = prefs.getLong("$id.since", now)
            val each = prefs.getBoolean("$id.completion",false)
            val lead = prefs.getInt("$id.minutes",0) * 60000L
            var first = -1
            var last = 0L
            val finished = mutableListOf<String>()
            for (i in 0 until rows.length()) {
                val row = rows.getJSONObject(i)
                last = row.optLong("end",0)
                if (first < 0 && (last == 0L || last > now)) first = i
                if (each && last > now) next = minOf(next,last)
                if (each && last > since && last <= now) finished.add(row.getString("title"))
            }
            if (finished.isNotEmpty()) notify(id,1,"$name · Training complete",finished.joinToString(", "))
            val warning = last - lead
            if (lead > 0 && last > now) {
                if (warning > now) next = minOf(next,warning)
                else if (warning > since) notify(id,2,"$name · Queue ending soon",
                    "Last scheduled level finishes at ${queueTimestamp(last, eveTime)}.")
            }
            edit.putLong("$id.since", now)
            if (!pinned || active != id) continue
            val synced = prefs.getLong("$id.synced",0)
            val stamp = if (synced == 0L) "Open to refresh" else
                "Synced ${queueTimestamp(synced, eveTime)}"
            if (first < 0) {
                val text = when {
                    synced == 0L -> "Loading training queue"
                    rows.length() == 0 -> "Queue empty"
                    else -> "Training complete"
                }
                render(name,text,0,stamp)
            } else {
                val row = rows.getJSONObject(first)
                val start = row.optLong("start",0)
                val end = row.optLong("end",0)
                if (end > 0 && start > now) next = minOf(next, start)
                if (end > now) next = minOf(next, widgetClock(end, now).refreshAt)
                val status = when {
                    end == 0L -> "Paused"
                    start > now -> "Starts ${queueTimestamp(start, eveTime)}"
                    else -> "${rows.length()-first} queued"
                }
                val pct = if (start in 1..now && end > now) ((now-start)*100/(end-start)).toInt() else -1
                val finish = if (end > now) "Ends ${queueTimestamp(end, eveTime, seconds = true)}" else null
                render("$name · $status",row.getString("title"),end,stamp,pct,finish)
            }
        }
        edit.apply()
        val alarms = context.getSystemService(AlarmManager::class.java)
        val pending = PendingIntent.getBroadcast(context,0,Intent(context,QueueAlarm::class.java),PendingIntent.FLAG_IMMUTABLE)
        if (next == Long.MAX_VALUE) alarms.cancel(pending)
        else alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,next,pending)
    }

    private fun render(name: String, skill: String, deadline: Long, status: String,
                       progress: Int = -1, finish: String? = null) {
        val now = System.currentTimeMillis()
        val clock = widgetClock(deadline, now)
        val base = SystemClock.elapsedRealtime() + (clock.base - now)
        val metrics = context.resources.displayMetrics
        fun layout(width: Float, height: Float): RemoteViews {
            val view = RemoteViews(context.packageName, R.layout.queue_widget)
            val compact = height < 105
            val expanded = height >= 165 && width >= 220
            val inset = if (compact || width < 160) 7 else 14
            val side = (inset * metrics.density).toInt()
            view.setViewPadding(R.id.queue_panel, side, 0, side, 0)
            val contentWidth = ((width - inset * 2 - 3) * metrics.density).toInt().coerceAtLeast(1)
            var space = ((height - 8) * metrics.density).toInt()

            // Measure the actual labels in pixels before sending them to the launcher.
            fun fit(id: Int, text: String, face: Typeface, maxSp: Int, minDp: Int,
                    lines: Int = 1, budget: Int = space): Int {
                val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { typeface = face }
                val minPx = (minDp * metrics.density).toInt()
                val maxPx = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP,
                    maxSp.toFloat(), metrics).toInt().coerceAtLeast(minPx)
                val step = metrics.density.toInt().coerceAtLeast(1)
                var px = maxPx
                while (true) {
                    paint.textSize = px.toFloat()
                    val measured = StaticLayout.Builder.obtain(text, 0, text.length, paint, contentWidth)
                        .setIncludePad(id != R.id.remaining).build()
                    val fits = measured.lineCount <= lines && measured.height <= budget
                    // Avoid wrapping a short suffix when a small reduction fits one line.
                    val preferSingle = !compact && px > maxPx * 0.80f
                    if (px == minPx || (fits && (measured.lineCount == 1 || !preferSingle))) {
                        view.setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_PX, px.toFloat())
                        return if (fits) measured.height else Int.MAX_VALUE
                    }
                    px = (px - step).coerceAtLeast(minPx)
                }
            }

            if (deadline > now) {
                // Reserve room for two hour digits even when the current hour is shorter.
                val sample = clock.format.substringBefore('d') + "d 23:59:59"
                val timer = fit(R.id.remaining, sample, Typeface.MONOSPACE,
                    if (compact) 18 else if (expanded) 30 else 23, 10, budget = space / 2)
                space -= timer.coerceAtMost(space / 2)
            }
            val title = skill.replace("Level ", "Level\u00a0")
            val lines = if (height < 60) 1 else 2
            view.setTextViewText(R.id.skill, title)
            view.setInt(R.id.skill, "setMaxLines", lines)
            space -= fit(R.id.skill, title, Typeface.DEFAULT_BOLD,
                if (compact) 12 else if (expanded) 18 else 16, 10, lines)
            val finishHeight = finish?.let { fit(R.id.finish_time, it, Typeface.DEFAULT, 13, 10, 2) }
            if (finishHeight != null && finishHeight <= space) {
                view.setTextViewText(R.id.finish_time, finish)
                view.setViewVisibility(R.id.finish_time, View.VISIBLE)
                space -= finishHeight
            } else view.setViewVisibility(R.id.finish_time, View.GONE)
            val pilotHeight = fit(R.id.pilot, name, Typeface.DEFAULT, if (compact) 11 else 13, 10)
            view.setTextViewText(R.id.pilot, name)
            view.setViewVisibility(R.id.pilot, if (pilotHeight <= space) View.VISIBLE else View.GONE)
            if (pilotHeight <= space) space -= pilotHeight
            val barHeight = (14 * metrics.density).toInt()
            val showProgress = progress >= 0 && barHeight <= space
            if (showProgress) space -= barHeight
            view.setViewVisibility(R.id.progress, if (showProgress) View.VISIBLE else View.GONE)
            view.setProgressBar(R.id.progress,100,progress.coerceAtLeast(0),false)
            val statusHeight = fit(R.id.status, status, Typeface.DEFAULT, 12, 10)
            view.setTextViewText(R.id.status, status)
            view.setViewVisibility(R.id.status, if (statusHeight <= space) View.VISIBLE else View.GONE)
            view.setViewVisibility(R.id.remaining, if (deadline > now) View.VISIBLE else View.GONE)
            view.setChronometerCountDown(R.id.remaining,true)
            view.setChronometer(R.id.remaining,base,clock.format,deadline > now)
            view.setOnClickPendingIntent(R.id.queue_panel,launch)
            return view
        }
        for (id in widgets.getAppWidgetIds(component)) {
            val options = widgets.getAppWidgetOptions(id)
            @Suppress("DEPRECATION")
            val sizes = if (Build.VERSION.SDK_INT >= 31)
                options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
            else null
            val view = if (Build.VERSION.SDK_INT >= 31 && !sizes.isNullOrEmpty() && sizes.size <= 16) {
                RemoteViews(sizes.associateWith { layout(it.width, it.height) })
            } else {
                val w = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 180).toFloat()
                val h = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 132).toFloat()
                val wide = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, w.toInt()).toFloat()
                val short = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, h.toInt()).toFloat()
                RemoteViews(layout(wide,short),layout(w,h))
            }
            widgets.updateAppWidget(id,view)
        }
    }
}
