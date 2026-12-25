package cn.qzxy.hotwater

import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FeedbackClientTest {
    @Test fun requestDiagnosticsContainOnlyStageResultAndDuration() {
        RecentDiagnostics.clear()
        val stage = DiagnosticStage.forPath("/order/tcpDevice/closeOrder/result/query")!!
        assertNull(DiagnosticStage.forPath("/private/value"))
        val timer = RecentDiagnostics.begin(stage)
        timer.finish(DiagnosticResult.failure(java.net.UnknownHostException("private.example")))
        RecentDiagnostics.begin(DiagnosticStage.WALLET).finish(DiagnosticResult.http(429))
        val lines = RecentDiagnostics.snapshot(36).lines()
        assertTrue(lines[1].matches(Regex("-[0-9]+s CLOSE_CHECK DNS [0-9]{1,5}ms")))
        assertTrue(lines[2].matches(Regex("-[0-9]+s WALLET HTTP_429 [0-9]{1,5}ms")))
        assertEquals(DiagnosticResult.TIMEOUT, DiagnosticResult.failure(java.net.SocketTimeoutException()))
        assertEquals(DiagnosticResult.CONNECT, DiagnosticResult.failure(java.net.ConnectException()))
        val delayed = RecentDiagnostics.begin(DiagnosticStage.CONSUME)
        RecentDiagnostics.clear()
        delayed.finish(DiagnosticResult.OK)
        assertEquals("API 36", RecentDiagnostics.snapshot(36))
    }

    @Test fun detailedLogKeepsNewestCompleteEntriesWithinServerLimit() {
        RecentDiagnostics.clear()
        repeat(40) { RecentDiagnostics.begin(DiagnosticStage.CLOSE_CHECK).finish(DiagnosticResult.AUTH_EXPIRED) }
        RecentDiagnostics.record(DiagnosticEvent.SETTLED)
        val log = RecentDiagnostics.snapshot(36)
        assertTrue(log.length <= 1200)
        assertTrue(log.lines().size in 2..41)
        assertTrue(log.endsWith(" SETTLED"))
        assertTrue(log.lines().drop(1).dropLast(1).all {
            it.matches(Regex("-[0-9]+s CLOSE_CHECK AUTH_EXPIRED [0-9]{1,5}ms"))
        })
        RecentDiagnostics.clear()
    }

    @Test fun diagnosticsAreBoundedAndCleared() {
        RecentDiagnostics.clear()
        RecentDiagnostics.record(DiagnosticEvent.SCAN)
        repeat(40) { RecentDiagnostics.record(DiagnosticEvent.PAIR_MISSING) }
        val log = RecentDiagnostics.snapshot(30)
        assertEquals(41, log.lines().size)
        assertTrue(log.lines().drop(1).all { it.endsWith(" PAIR_MISSING") })
        val payload = FeedbackClient.buildPayload("4.0", FeedbackCategory.Bug, "test@example.invalid", "扫描失败", log)
        assertEquals(log, JSONObject(payload).getString("diagnostics"))
        RecentDiagnostics.clear()
        assertEquals("API 30", RecentDiagnostics.snapshot(30))
    }

    @Test
    fun payloadContainsOnlyContractFields() {
        val payload = JSONObject(
            FeedbackClient.buildPayload(
                "1.4.1",
                FeedbackCategory.Bug,
                "feedback@example.com",
                "余额没有刷新",
            ),
        )

        val keys = mutableSetOf<String>()
        val keyIterator = payload.keys()
        while (keyIterator.hasNext()) {
            keys += keyIterator.next()
        }
        assertEquals(
            setOf("schemaVersion", "platform", "appVersion", "category", "email", "message"),
            keys,
        )
        assertEquals(1, payload.getInt("schemaVersion"))
        assertEquals("android", payload.getString("platform"))
        assertEquals("1.4.1", payload.getString("appVersion"))
        assertEquals("bug", payload.getString("category"))
        assertEquals("feedback@example.com", payload.getString("email"))
    }

    @Test
    fun validationCountsUnicodeCodePoints() {
        assertEquals("请至少填写 2 个字。", FeedbackClient.validationError("😀"))
        assertNull(FeedbackClient.validationError("😀好"))
        assertEquals(2, FeedbackClient.countUnicodeCharacters("😀好"))
    }

    @Test
    fun emailMustBePresentAndWellFormed() {
        assertEquals("请填写联系邮箱。", FeedbackClient.emailValidationError("   "))
        assertEquals("请输入有效的邮箱地址。", FeedbackClient.emailValidationError("not-an-email"))
        assertNull(FeedbackClient.emailValidationError(" feedback+test@example.com "))
    }

    @Test
    fun successfulResponseReturnsFeedbackId() {
        val result = FeedbackClient.mapResponse(
            statusCode = 201,
            responseBody = "{\"ok\":true,\"feedbackId\":\"fb_test_123\"}",
            retryAfter = null,
        )

        assertTrue(result is FeedbackSubmitResult.Success)
        assertEquals("fb_test_123", (result as FeedbackSubmitResult.Success).feedbackId)
    }

    @Test
    fun rateLimitUsesRetryAfterSecondsAndHttpDate() {
        val now = 1_800_000_000_000L
        assertEquals(75L, FeedbackClient.parseRetryAfter("75", now))
        val date = ZonedDateTime.parse(
            "Fri, 15 Jan 2027 08:01:00 GMT",
            DateTimeFormatter.RFC_1123_DATE_TIME,
        )
        val retry = FeedbackClient.parseRetryAfter(
            date.format(DateTimeFormatter.RFC_1123_DATE_TIME),
            date.toInstant().toEpochMilli() - 30_000,
        )
        assertEquals(30L, retry)
    }
}
