package com.example.eve_capsuleer

import org.junit.Assert.assertEquals
import org.junit.Test

class ExtractorAlertsTest {
    private val now = 1_900_000_000_000L
    private val minute = 60_000L
    private val first = Program("42", "Planet I", now + 10 * minute)
    private val second = Program("43", "Planet II", now + 40 * minute)

    @Test fun groupsDueProgramsAndSchedulesNextWarning() {
        val third = first.copy(pin = "44", end = now + minute)
        val alerts = extractorAlerts(listOf(first, second, third), 15, now, emptySet())
        assertEquals(listOf(third, first), alerts.due)
        assertEquals(now + 25 * minute, alerts.next)
        val next = extractorAlerts(listOf(first, second, third), 15, alerts.next, alerts.sent)
        assertEquals(listOf(second), next.due)
        assertEquals(setOf(second.key), next.sent)
    }

    @Test fun refreshDoesNotRepeatButRestartedProgramCanNotify() {
        val initial = extractorAlerts(listOf(first), 15, now, emptySet())
        val same = extractorAlerts(listOf(first), 15, now + 1, initial.sent)
        assertEquals(emptyList<Program>(), same.due)
        val restarted = first.copy(end = now + 12 * minute)
        assertEquals(listOf(restarted), extractorAlerts(listOf(restarted), 15, now, same.sent).due)
    }

    @Test fun disabledAndExpiredStaySilent() {
        val none = ExtractorAlerts(Long.MAX_VALUE, emptyList(), emptySet())
        assertEquals(none, extractorAlerts(listOf(first), 0, now, setOf(first.key)))
        assertEquals(none, extractorAlerts(listOf(first), 15, first.end, emptySet()))
        assertEquals(none, extractorAlerts(emptyList(), 15, now, setOf(first.key)))
    }
}
