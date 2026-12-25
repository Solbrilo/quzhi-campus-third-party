package cn.qzxy.hotwater

import java.io.IOException
import java.net.ConnectException
import java.net.SocketTimeoutException
import javax.net.ssl.SSLException

/** Only fixed event codes, relative times and bounded durations enter this in-memory buffer. */
internal enum class DiagnosticEvent {
    START, SCAN, SCAN_EMPTY, SCAN_FOUND, SCAN_ERROR, PAIR, PAIR_ALTERNATE, PAIR_MISSING,
    PAIR_INVALID, PAIR_OK, PAIR_ERROR, AUTH_EXPIRED, OPEN, CLOSE, REFRESH, SUCCESS,
    PENDING, WARNING, ERROR, NETWORK_ERROR, HTTP_ERROR, SETTLED, BILLS_ERROR,
    BT_OFF, BT_UNAVAILABLE, BT_PERMISSION, LOCATION_OFF, PAIR_OFFLINE, PAIR_BLE_ONLY,
    OPEN_OFFLINE, CLOSE_OFFLINE, REFRESH_OFFLINE,
}

internal enum class DiagnosticStage {
    LOGIN, SMS_LOGIN, WALLET, DEVICE, STATUS, OPEN_SEND, OPEN_CHECK, CLOSE_SEND, CLOSE_CHECK,
    CONSUME, BILLS, BATH_LIST, BATH_RANK, USE_CODE, CODE_CHANGE;

    companion object {
        // Only match known paths. Never retain the URL, headers, query, form or response.
        fun forPath(path: String): DiagnosticStage? = when (path) {
            "/account/wallet/money" -> WALLET
            "/device/info/mac" -> DEVICE
            "/order/tcpDevice/query/rateOrder/using" -> STATUS
            "/order/ali/tcpDevice/downRate/rateOrder" -> OPEN_SEND
            "/order/tcpDevice/query/downRateResult" -> OPEN_CHECK
            "/order/tcpDevice/closeOrder" -> CLOSE_SEND
            "/order/tcpDevice/closeOrder/result/query" -> CLOSE_CHECK
            "/order/consumeOrder/result/query" -> CONSUME
            "/order/query/account/bill/list" -> BILLS
            "/device/bath/list/area" -> BATH_LIST
            "/device/reservation/bath/rank" -> BATH_RANK
            "/account/useCode/new" -> USE_CODE
            "/account/useCode/new/generate", "/account/useCode/new/set",
            "/account/useCode/new/status/update" -> CODE_CHANGE
            else -> null
        }
    }
}

internal enum class DiagnosticResult {
    OK, REJECTED, EMPTY, INVALID_JSON, AUTH_EXPIRED, DNS, TIMEOUT, CONNECT, TLS, IO, ERROR,
    HTTP_4XX, HTTP_5XX, HTTP_429, HTTP_OTHER;

    companion object {
        fun failure(error: Throwable): DiagnosticResult = when {
            error is CredentialExpiredException -> AUTH_EXPIRED
            HotWaterUiText.isDnsFailure(error) -> DNS
            error is SocketTimeoutException -> TIMEOUT
            error is ConnectException -> CONNECT
            error is SSLException -> TLS
            error is org.json.JSONException || error.cause is org.json.JSONException -> INVALID_JSON
            error is IOException -> IO
            else -> ERROR
        }

        fun http(code: Int): DiagnosticResult = when (code) {
            429 -> HTTP_429
            in 400..499 -> HTTP_4XX
            in 500..599 -> HTTP_5XX
            else -> HTTP_OTHER
        }
    }
}

internal object RecentDiagnostics {
    private val entries = ArrayDeque<Pair<Long, String>>()
    private const val WINDOW_SECONDS = 900L
    private const val MAX_LENGTH = 1200
    private var generation = 0L

    @Synchronized
    fun record(event: DiagnosticEvent) = append(System.nanoTime(), event.name)

    @Synchronized
    fun begin(stage: DiagnosticStage) = Timer(stage, System.nanoTime(), generation)

    class Timer(private val stage: DiagnosticStage, private val start: Long, private val owner: Long) {
        fun finish(result: DiagnosticResult) = synchronized(RecentDiagnostics) {
            // A response from before logout or clear-all must not repopulate the buffer.
            if (owner != generation) return@synchronized
            // A bill refresh or nearby scan can issue dozens of parallel lookups.
            if (result == DiagnosticResult.OK && (stage == DiagnosticStage.BILLS || stage == DiagnosticStage.DEVICE)) {
                return@synchronized
            }
            val now = System.nanoTime()
            val ms = ((now - start) / 1_000_000L).coerceIn(0L, 99999L)
            append(now, "${stage.name} ${result.name} ${ms}ms")
        }
    }

    private fun append(now: Long, detail: String) {
        if (entries.size == 40) entries.removeFirst()
        entries.addLast(now to detail)
    }

    @Synchronized
    fun snapshot(api: Int): String {
        val now = System.nanoTime()
        val header = "API $api"
        val lines = ArrayDeque<String>()
        var length = header.length
        // Keep the most recent complete lines within the server's ASCII limit.
        for ((timestamp, detail) in entries.asReversed()) {
            val age = (now - timestamp) / 1_000_000_000L
            if (age !in 0..WINDOW_SECONDS) continue
            val line = "\n-${age}s $detail"
            length += line.length
            if (length > MAX_LENGTH) break
            lines.addFirst(line)
        }
        return lines.joinToString("", prefix = header)
    }

    @Synchronized
    fun clear() {
        generation++
        entries.clear()
    }
}
