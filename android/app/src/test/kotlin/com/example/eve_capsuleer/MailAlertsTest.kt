package com.example.eve_capsuleer

import org.junit.Assert.assertEquals
import org.junit.Test

class MailAlertsTest {
    @Test fun ignoresBaselineAndDuplicates() {
        val first = checkMail(103L, 106L, listOf(106, 105L, 105, 103, 101L))
        assertEquals(MailCheck(106, 2), first)
        assertEquals(MailCheck(106, 0), checkMail(first.latest, 106L, listOf(106, 105)))
    }

    @Test fun staleOrEmptyHeadersDoNotRollBackTheCursor() {
        assertEquals(MailCheck(501, 0), checkMail(501L, 496L, listOf(495)))
        assertEquals(MailCheck(501, 0), checkMail(501L, 0L, emptyList()))
    }

    @Test fun handlesEmptyMailboxAndLargeMailIds() {
        assertEquals(MailCheck(5000000000L, 1), checkMail(0L, 5000000000L, listOf(5000000000L)))
        assertEquals(MailCheck(5000000001L, 0), checkMail(5000000000L, 5000000001L, emptyList()))
    }
}
