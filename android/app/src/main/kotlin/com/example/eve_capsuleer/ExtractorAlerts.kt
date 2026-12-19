package com.example.eve_capsuleer

import org.json.JSONObject

internal data class Program(val pin: String, val label: String, val end: Long) {
    val key get() = "$pin/$end"
}

internal data class ExtractorAlerts(val next: Long, val due: List<Program>, val sent: Set<String>)

// Retain a previous layout only when the planet still exists and its request failed.
internal fun mergePlanets(previous: String, incoming: String): String {
    val old = JSONObject(previous)
    val fresh = JSONObject(incoming)
    for (planet in fresh.keys().asSequence().toList()) {
        if (fresh.isNull(planet)) fresh.put(planet, old.optJSONArray(planet))
    }
    return fresh.toString()
}

internal fun programs(schedule: String): List<Program> {
    val planets = JSONObject(schedule)
    return buildList {
        for (planet in planets.keys()) {
            val rows = planets.optJSONArray(planet) ?: continue
            for (i in 0 until rows.length()) {
                val row = rows.getJSONObject(i)
                add(Program(row.getString("pin"), row.getString("label"), row.getLong("end")))
            }
        }
    }
}

internal fun extractorAlerts(programs: List<Program>, minutes: Int, now: Long, sent: Set<String>): ExtractorAlerts {
    var next = Long.MAX_VALUE
    val due = mutableListOf<Program>()
    val keep = mutableSetOf<String>()
    if (minutes > 0) for (program in programs) {
        if (program.end <= now) continue
        val warning = program.end - minutes * 60_000L
        if (program.key in sent) keep.add(program.key)
        else if (warning > now) next = minOf(next, warning)
        else if (keep.add(program.key)) due.add(program)
    }
    return ExtractorAlerts(next, due.sortedBy { it.end }, keep)
}
