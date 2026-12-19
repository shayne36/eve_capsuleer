package com.example.eve_capsuleer

// The unfiltered page is newest first. A stale or empty response must never
// lower the saved ID, even if EVE has removed a message.
internal data class MailCheck(val latest: Long, val newUnread: Int)

internal fun checkMail(previous: Long, latest: Long, incoming: List<Number>): MailCheck {
    val count = incoming.map { it.toLong() }.distinct().count { it > previous && it <= latest }
    return MailCheck(maxOf(previous, latest), count)
}
