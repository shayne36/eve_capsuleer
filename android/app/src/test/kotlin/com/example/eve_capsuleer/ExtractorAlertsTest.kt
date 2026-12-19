package com.example.eve_capsuleer

import org.junit.Assert.assertEquals
import org.junit.Test

class ExtractorAlertsTest {
    private val now = 1_900_000_000_000L
    private val minute = 60_000L
    private val first = Deadline("42", "Planet I", now + 10 * minute)
    private val second = Deadline("43", "Planet II", now + 40 * minute)

    @Test fun groupsDueProgramsAndSchedulesNextWarning() {
        val third = first.copy(id = "44", at = now + minute)
        val alerts = upcomingAlerts(listOf(first, second, third), 15, now, emptySet())
        assertEquals(listOf(third, first), alerts.due)
        assertEquals(now + 25 * minute, alerts.next)
        val next = upcomingAlerts(listOf(first, second, third), 15, alerts.next, alerts.sent)
        assertEquals(listOf(second), next.due)
        assertEquals(setOf(second.key), next.sent)
    }

    @Test fun refreshDoesNotRepeatButRestartedProgramCanNotify() {
        val initial = upcomingAlerts(listOf(first), 15, now, emptySet())
        val same = upcomingAlerts(listOf(first), 15, now + 1, initial.sent)
        assertEquals(emptyList<Deadline>(), same.due)
        val restarted = first.copy(at = now + 12 * minute)
        assertEquals(listOf(restarted), upcomingAlerts(listOf(restarted), 15, now, same.sent).due)
    }

    @Test fun disabledAndExpiredStaySilent() {
        val none = UpcomingAlerts(Long.MAX_VALUE, emptyList(), emptySet())
        assertEquals(none, upcomingAlerts(listOf(first), 0, now, setOf(first.key)))
        assertEquals(none, upcomingAlerts(listOf(first), 15, first.at, emptySet()))
        assertEquals(none, upcomingAlerts(emptyList(), 15, now, setOf(first.key)))
    }
}
