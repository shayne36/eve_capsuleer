package com.example.eve_capsuleer

import org.junit.Assert.assertEquals
import org.junit.Test

class CalendarAlertsTest {
    private val now = 1_900_000_000_000L
    private val event = Deadline("5249999999", "", now + 60_000L)

    @Test fun simultaneousEventsAndReschedules() {
        val other = event.copy(id = "21")
        val alerts = upcomingAlerts(listOf(event, event, other), 15, now, emptySet())
        assertEquals(listOf(event, other), alerts.due)
        val moved = event.copy(at = now + 3600_000L)
        val later = upcomingAlerts(listOf(moved, other), 15, now, alerts.sent)
        assertEquals(emptyList<Deadline>(), later.due)
        assertEquals(setOf(other.key), later.sent)
        assertEquals(moved.at - 900_000L, later.next)
    }

    @Test fun cancelOrStartDropsPendingReminders() {
        val none = UpcomingAlerts(Long.MAX_VALUE, emptyList(), emptySet())
        assertEquals(none, upcomingAlerts(emptyList(), 15, now, setOf(event.key)))
        assertEquals(none, upcomingAlerts(listOf(event), 15, event.at, emptySet()))
    }
}
