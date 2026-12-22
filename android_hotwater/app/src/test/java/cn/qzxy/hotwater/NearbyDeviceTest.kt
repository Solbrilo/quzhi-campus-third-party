package cn.qzxy.hotwater

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class NearbyDeviceTest {
    @Test fun emptyLookupTriesCompactAndStaticAddressButBindsOnlyReturnedCode() = kotlinx.coroutines.runBlocking {
        val tried = mutableListOf<String>()
        val result = NearbyDevicePayload.lookup("C0:12:34:56:78:AB") { mac ->
            tried += mac
            when (tried.size) {
                1 -> JSONObject("""{"success":false,"message":"未查询到当前热水器，请重新连接"}""")
                2 -> JSONObject("""{"success":true,"data":null}""")
                else -> JSONObject("""{"success":true,"data":{"snCode":"AABBCCDDEEFF"}}""")
            }
        }
        assertEquals(listOf("C0:12:34:56:78:AB", "C012345678AB", "0012345678ab"), tried)
        assertEquals("AABBCCDDEEFF", result.snCode)
    }

    @Test fun privateAddressesDoNotGenerateUnrelatedHardwareCandidates() = kotlinx.coroutines.runBlocking {
        val tried = mutableListOf<String>()
        val failure = runCatching {
            NearbyDevicePayload.lookup("42:12:34:56:78:AB") {
                tried += it
                JSONObject("""{"success":true,"data":{}}""")
            }
        }
        assertTrue(failure.isFailure)
        assertEquals(listOf("42:12:34:56:78:AB", "4212345678AB"), tried)
    }

    @Test fun lookupStopsOnSuccessOrServiceError() = kotlinx.coroutines.runBlocking {
        for (ok in listOf(true, false)) {
            var calls = 0
            val result = runCatching {
                NearbyDevicePayload.lookup("C0:12:34:56:78:AB") {
                    calls++
                    JSONObject().put("success", ok).put("data", JSONObject().put("snCode", "AABBCCDDEEFF"))
                }
            }
            assertEquals(ok, result.isSuccess)
            assertEquals(1, calls)
        }
    }

    @Test fun explicitBluetoothOnlyDeviceIsNotBoundAsCloudControlled() {
        val data = JSONObject().put("snCode", "123456789ABC").put("smallTypeId", 1)
        val payload = JSONObject().put("success", true).put("data", data)
        assertEquals("123456789ABC", NearbyDevicePayload.parseBinding(payload).snCode)
        data.put("isBle", true)
        assertTrue(runCatching { NearbyDevicePayload.parseBinding(payload) }.isFailure)
    }

    @Test fun bindingUsesValidatedServiceDeviceCodeInsteadOfBleMacFallback() {
        val result = NearbyDevicePayload.parseBinding(JSONObject("""{"success":true,"data":{
            "snCode":"aa:bb:cc:dd:ee:ff","deviceName":"宿舍热水器","roomName":"101"}}"""))
        assertEquals("AABBCCDDEEFF", result.snCode)
        assertEquals("宿舍热水器", result.deviceName)
    }

    @Test fun failedLookupAndMissingControlCodeCannotBePaired() {
        listOf("""{"success":false,"data":{"snCode":"AABBCCDDEEFF"}}""",
            """{"success":true,"data":null}""", """{"success":true,"data":{"deviceName":"test"}}""")
            .forEach { assertTrue(runCatching { NearbyDevicePayload.parseBinding(JSONObject(it)) }.isFailure) }
    }

    @Test fun changingHeaterCannotDiscardRunningOrderOrUnconfirmedClose() {
        val current = HotWaterConfig(snCode = "AABBCCDDEEFF")
        assertNotNull(DeviceSwitchPolicy.blockingMessage(current, "112233445566", "test-order", null, emptyList()))
        assertNotNull(DeviceSwitchPolicy.blockingMessage(current, "112233445566", null, UsageSession(100L, null), emptyList()))
        val pending = PendingSettlement(1, "test-order", 100L, null, null, null, null, null, null, false)
        assertNotNull(DeviceSwitchPolicy.blockingMessage(current, "112233445566", null, null, listOf(pending)))
        assertNull(DeviceSwitchPolicy.blockingMessage(current, "112233445566", null, null, listOf(pending.copy(closeConfirmed = true))))
        assertNull(DeviceSwitchPolicy.blockingMessage(current, current.snCode, "test-order", null, emptyList()))
    }
}
