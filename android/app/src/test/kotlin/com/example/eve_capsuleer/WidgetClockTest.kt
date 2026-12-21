package com.example.eve_capsuleer

import org.junit.Assert.assertEquals
import org.junit.Test

class WidgetClockTest {
    private val now = 1_800_000_000_000L
    private val hour = 3_600_000L
    private val day = 24 * hour

    @Test fun formatsEveTimestampsInUtc() {
        assertEquals("1970-01-01 00:00 UTC", queueTimestamp(0, true))
        assertEquals("1970-01-01 00:00:42 UTC", queueTimestamp(42_000, true, seconds = true))
        assertEquals("1970-01-02 01:05 UTC", queueTimestamp(day + hour + 300_000L, true))
        assertEquals(java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.SHORT,
            java.text.DateFormat.SHORT).format(java.util.Date(now)), queueTimestamp(now, false))
    }

    @Test fun stripsWholeDaysFromLauncherTimer() {
        val clock = widgetClock(now + 49 * hour + 123_000, now)
        assertEquals("2d %s", clock.format)
        assertEquals(now + hour + 123_000, clock.base)
        assertEquals(now + 123_001, clock.refreshAt)
    }

    @Test fun restoresHoursWhenLauncherOnlySuppliesMinutesAndSeconds() {
        val deadline = now + day + hour
        val clock = widgetClock(deadline, now)
        assertEquals("1d %s", clock.format)
        val after = widgetClock(deadline, clock.refreshAt)
        assertEquals("1d 00:%s", after.format)
        assertEquals(now + hour, after.base)
        assertEquals(now + hour + 1, after.refreshAt)
    }

    @Test fun rollsFromOneDayToTwentyThreeHours() {
        val deadline = now + day
        val clock = widgetClock(deadline, now)
        assertEquals("1d 00:%s", clock.format)
        assertEquals(now, clock.base)
        val after = widgetClock(deadline, clock.refreshAt)
        assertEquals("0d %s", after.format)
        assertEquals(deadline, after.base)
    }

    @Test fun finalMinuteRefreshesAtCompletion() {
        val deadline = now + 45_000
        assertEquals(WidgetClock(deadline, "0d 00:%s", deadline), widgetClock(deadline, now))
    }
}
