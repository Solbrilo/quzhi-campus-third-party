package cn.qzxy.hotwater

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.DnsResolver
import android.os.Build
import android.os.CancellationSignal
import androidx.annotation.RequiresApi
import okhttp3.Dns
import java.net.InetAddress
import java.net.UnknownHostException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

// A campus network may reach the service even when Android cannot validate public internet.
internal fun Context.isOffline(): Boolean {
    val manager = getSystemService(ConnectivityManager::class.java) ?: return false
    return try {
        val network = manager.activeNetwork ?: return true
        manager.getNetworkCapabilities(network)?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == false
    } catch (_: SecurityException) {
        false
    }
}

/** Retry name resolution only, before OkHttp has connected or sent any order data. */
internal class CampusDns(
    private val primary: Dns = Dns.SYSTEM,
    private val recover: (String) -> List<InetAddress> = ::freshSystemLookup,
) : Dns {
    override fun lookup(hostname: String): List<InetAddress> {
        return try {
            primary.lookup(hostname)
        } catch (failure: UnknownHostException) {
            if (hostname != "v3-api.china-qzxy.cn") throw failure
            try {
                recover(hostname).ifEmpty { throw failure }
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
                throw failure
            } catch (_: RuntimeException) {
                throw failure
            }
        }
    }
}

private fun freshSystemLookup(host: String): List<InetAddress> {
    if (Build.VERSION.SDK_INT >= 29) return queryDefaultNetwork(host)
    // Older Android releases have no public uncached resolver. Allow a network handoff to finish.
    Thread.sleep(350)
    return Dns.SYSTEM.lookup(host)
}

@RequiresApi(29)
private fun queryDefaultNetwork(host: String): List<InetAddress> {
    val completed = CountDownLatch(1)
    val signal = CancellationSignal()
    var addresses = emptyList<InetAddress>()
    try {
        // null follows Android's default network, including VPN and private DNS settings.
        DnsResolver.getInstance().query(null, host, DnsResolver.FLAG_NO_CACHE_LOOKUP,
            { it.run() }, signal, object : DnsResolver.Callback<List<InetAddress>> {
                override fun onAnswer(answer: List<InetAddress>, rcode: Int) {
                    if (rcode == 0) addresses = answer
                    completed.countDown()
                }
                override fun onError(error: DnsResolver.DnsException) = completed.countDown()
            })
        return if (completed.await(2500, TimeUnit.MILLISECONDS)) addresses else emptyList()
    } finally {
        signal.cancel()
    }
}
