package com.example.eve_capsuleer

import org.json.JSONObject

internal data class Deadline(val id: String, val label: String, val at: Long) {
    val key get() = "$id/$at"
}

internal data class UpcomingAlerts(val next: Long, val due: List<Deadline>, val sent: Set<String>)

internal fun calendarEvents(schedule: String): List<Deadline> {
    val events = JSONObject(schedule)
    return events.keys().asSequence().map { Deadline(it, "", events.getLong(it)) }.toList()
}

internal fun upcomingAlerts(items: List<Deadline>, minutes: Int, now: Long, sent: Set<String>): UpcomingAlerts {
    var next = Long.MAX_VALUE
    val due = mutableListOf<Deadline>()
    val keep = mutableSetOf<String>()
    if (minutes > 0) for (item in items) {
        if (item.at <= now) continue
        val warning = item.at - minutes * 60_000L
        if (item.key in sent) keep.add(item.key)
        else if (warning > now) next = minOf(next, warning)
        else if (keep.add(item.key)) due.add(item)
    }
    return UpcomingAlerts(next, due.sortedBy { it.at }, keep)
}
