package cn.qzxy.hotwater

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UseCodeTest {
    private val config = HotWaterConfig(682, 102, 103, "test-session", "test-phone", "")

    private fun infoPayload(code: String? = "19524505", status: Int = 1, reset: Int = 1) = JSONObject(
        """
        {"success":true,"errorCode":0,"data":{
          "projectId":682,"accountId":20865,"useCodeStatus":$status,
          "useCode":${if (code == null) "null" else "\"$code\""},
          "useCodeRandom":"505","useCodeStartTime":"2026-09-10 20:39:29",
          "useCodeExpiringTime":null,"isConfigByProject":false,
          "useCodeAutoCloseConfig":1,"useCodeAutoCloseConfigDescription":"开启后不自动关闭",
          "useCodeAutoCloseConfigWarnMark":null,"resetAvailability":$reset,
          "resetAvailabilityWarMark":null
        }}
        """.trimIndent(),
    )

    private fun candidatePayload(code: String = "84663364", remain: Int = 19) = JSONObject(
        """{"success":true,"errorCode":0,"data":{"useCode":"$code","remainTimes":$remain}}""",
    )

    private fun okPayload() = JSONObject("""{"success":true,"errorCode":0,"data":null}""")

    @Test fun parsesUseCodeInfoIncludingNullCode() {
        val info = UseCodeParser.parseInfo(infoPayload())
        assertEquals("19524505", info.useCode)
        assertEquals(1, info.status)
        assertTrue(info.enabled)
        assertEquals("505", info.random)
        assertEquals(1, info.resetAvailability)
        assertNull(UseCodeParser.parseInfo(infoPayload(code = null)).useCode)
        assertEquals(0, UseCodeParser.parseInfo(infoPayload(status = 0)).status)
    }

    @Test fun exhaustedErrorCode79MapsToFriendlyMessage() {
        val error = runCatching {
            UseCodeParser.requireOk(JSONObject("""{"success":false,"errorCode":79,"errorMessage":"quota"}"""))
        }.exceptionOrNull()
        assertTrue(error is UseCodeException)
        assertEquals(UseCodeParser.EXHAUSTED_MESSAGE, error?.message)
    }

    @Test fun malformedOrUnconfirmedCandidateIsNeverAccepted() {
        for (payload in listOf(candidatePayload("12345"), candidatePayload("1234567X"),
            candidatePayload().apply { remove("success") })) {
            assertTrue(runCatching { UseCodeParser.parseCandidate(payload, 0L) }.isFailure)
        }
    }

    @Test fun candidateHasThreeMinuteDeadline() {
        val candidate = UseCodeParser.parseCandidate(candidatePayload(), nowMillis = 1_000L)
        assertEquals("84663364", candidate.useCode)
        assertEquals(19, candidate.remainTimes)
        assertEquals(1_000L + UseCodeParser.CANDIDATE_TTL_MILLIS, candidate.deadlineAtMillis)
    }

    @Test fun generateThenClaimRefreshesCurrentCode() = runBlocking {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        var current = "19524505"
        val remote = object : UseCodeRemoteDataSource {
            override suspend fun useCode(config: HotWaterConfig): JSONObject = infoPayload(current)
            override suspend fun generateUseCode(config: HotWaterConfig): JSONObject = candidatePayload()
            override suspend fun setUseCode(config: HotWaterConfig, useCode: String): JSONObject {
                current = useCode
                return okPayload()
            }
            override suspend fun updateUseCodeStatus(config: HotWaterConfig, status: Int): JSONObject = okPayload()
        }
        val controller = UseCodeController(scope, remote, onCredentialExpired = { }, nowMillis = { 1_000L })
        try {
            controller.load(config)
            withTimeout(1000) { while (!controller.state.value.loaded) yield() }
            assertEquals("19524505", controller.state.value.info?.useCode)

            controller.generate(config)
            withTimeout(1000) { while (controller.state.value.candidate == null) yield() }
            assertEquals("84663364", controller.state.value.candidate?.useCode)

            controller.claim(config)
            withTimeout(1000) { while (controller.state.value.busy || controller.state.value.info?.useCode != "84663364") yield() }
            assertNull(controller.state.value.candidate)
            assertEquals("84663364", controller.state.value.info?.useCode)
        } finally {
            scope.cancel()
        }
    }

    @Test fun expiredCandidateCannotBeClaimed() = runBlocking {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        var claimCalls = 0
        var now = 0L
        val remote = object : UseCodeRemoteDataSource {
            override suspend fun useCode(config: HotWaterConfig): JSONObject = infoPayload()
            override suspend fun generateUseCode(config: HotWaterConfig): JSONObject = candidatePayload()
            override suspend fun setUseCode(config: HotWaterConfig, useCode: String): JSONObject {
                claimCalls++
                return okPayload()
            }
            override suspend fun updateUseCodeStatus(config: HotWaterConfig, status: Int): JSONObject = okPayload()
        }
        val controller = UseCodeController(scope, remote, onCredentialExpired = { }, nowMillis = { now })
        try {
            controller.load(config)
            withTimeout(1000) { while (!controller.state.value.loaded) yield() }
            controller.generate(config)
            withTimeout(1000) { while (controller.state.value.candidate == null) yield() }
            now += UseCodeParser.CANDIDATE_TTL_MILLIS + 1
            controller.claim(config)
            assertEquals(0, claimCalls)
            assertNull(controller.state.value.candidate)
            assertNotNull(controller.state.value.error)
        } finally {
            scope.cancel()
        }
    }

    @Test fun statusUpdateRefreshesInfo() = runBlocking {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        var currentStatus = 1
        val remote = object : UseCodeRemoteDataSource {
            override suspend fun useCode(config: HotWaterConfig): JSONObject = infoPayload(status = currentStatus)
            override suspend fun generateUseCode(config: HotWaterConfig): JSONObject = candidatePayload()
            override suspend fun setUseCode(config: HotWaterConfig, useCode: String): JSONObject = okPayload()
            override suspend fun updateUseCodeStatus(config: HotWaterConfig, status: Int): JSONObject {
                currentStatus = status
                return okPayload()
            }
        }
        val controller = UseCodeController(scope, remote, onCredentialExpired = { })
        try {
            controller.load(config)
            withTimeout(1000) { while (!controller.state.value.loaded) yield() }
            controller.setStatus(config, 0)
            withTimeout(1000) { while (controller.state.value.busy || controller.state.value.info?.status != 0) yield() }
            assertEquals(0, controller.state.value.info?.status)
            assertFalse(controller.state.value.info?.enabled == true)
        } finally {
            scope.cancel()
        }
    }

    @Test fun expiredCredentialDuringWriteRequiresLogin() = runBlocking {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        var expired = 0
        val remote = object : UseCodeRemoteDataSource {
            override suspend fun useCode(config: HotWaterConfig): JSONObject = infoPayload()
            override suspend fun generateUseCode(config: HotWaterConfig): JSONObject = throw CredentialExpiredException()
            override suspend fun setUseCode(config: HotWaterConfig, useCode: String): JSONObject = okPayload()
            override suspend fun updateUseCodeStatus(config: HotWaterConfig, status: Int): JSONObject = okPayload()
        }
        val controller = UseCodeController(scope, remote, onCredentialExpired = { expired++ })
        try {
            controller.load(config)
            withTimeout(1000) { while (!controller.state.value.loaded) yield() }
            controller.generate(config)
            withTimeout(1000) { while (!controller.state.value.loginRequired) yield() }
            assertEquals(1, expired)
        } finally {
            scope.cancel()
        }
    }
}
