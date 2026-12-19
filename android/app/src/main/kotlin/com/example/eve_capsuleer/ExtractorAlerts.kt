package com.example.eve_capsuleer

import org.json.JSONObject

// Retain a previous layout only when the planet still exists and its request failed.
internal fun mergePlanets(previous: String, incoming: String): String {
    val old = JSONObject(previous)
    val fresh = JSONObject(incoming)
    for (planet in fresh.keys().asSequence().toList()) {
        if (fresh.isNull(planet)) fresh.put(planet, old.optJSONArray(planet))
    }
    return fresh.toString()
}

internal fun programs(schedule: String): List<Deadline> {
    val planets = JSONObject(schedule)
    return buildList {
        for (planet in planets.keys()) {
            val rows = planets.optJSONArray(planet) ?: continue
            for (i in 0 until rows.length()) {
                val row = rows.getJSONObject(i)
                add(Deadline(row.getString("pin"), row.getString("label"), row.getLong("end")))
            }
        }
    }
}
