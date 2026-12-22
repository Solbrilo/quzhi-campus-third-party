package cn.qzxy.hotwater

import okhttp3.Dns
import org.junit.Assert.*
import org.junit.Test
import java.io.IOException
import java.net.InetAddress
import java.net.UnknownHostException

class CampusDnsTest {
    private val host = "v3-api.china-qzxy.cn"
    private val addresses = listOf(InetAddress.getLoopbackAddress())
    private val unavailable = object : Dns {
        override fun lookup(hostname: String): List<InetAddress> = throw UnknownHostException(hostname)
    }

    @Test fun freshLookupRecoversOnlyTheCampusHost() {
        var retries = 0
        val dns = CampusDns(unavailable) { retries++; assertEquals(host, it); addresses }
        assertEquals(addresses, dns.lookup(host))
        assertTrue(runCatching { dns.lookup("other.invalid") }.exceptionOrNull() is UnknownHostException)
        assertEquals(1, retries)
    }

    @Test fun normalResolutionDoesNotRetry() {
        val dns = CampusDns(object : Dns {
            override fun lookup(hostname: String) = addresses
        }) { error("unexpected retry") }
        assertEquals(addresses, dns.lookup(host))
    }

    @Test fun emptyRecoveryKeepsFailureAndExplainsItWithoutLeakingNetworkDetails() {
        var retries = 0
        val dns = CampusDns(unavailable) { retries++; emptyList() }
        val error = runCatching { dns.lookup(host) }.exceptionOrNull()
        assertTrue(error is UnknownHostException)
        assertEquals(1, retries)
        val message = HotWaterUiText.summarizeError(IOException("close failed", error))
        assertTrue(message.contains("切换"))
        assertFalse(message.contains(host))
        assertFalse(HotWaterUiText.isDnsFailure(IOException("device not found")))
    }
}
