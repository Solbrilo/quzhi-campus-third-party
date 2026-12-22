package cn.qzxy.hotwater

/** Only fixed event codes can enter this in-memory buffer. Never record request or exception text. */
internal enum class DiagnosticEvent {
    START, SCAN, SCAN_EMPTY, SCAN_FOUND, SCAN_ERROR, PAIR, PAIR_ALTERNATE, PAIR_MISSING,
    PAIR_INVALID, PAIR_OK, PAIR_ERROR, AUTH_EXPIRED, OPEN, CLOSE, REFRESH, SUCCESS,
    PENDING, WARNING, ERROR, NETWORK_ERROR, HTTP_ERROR, SETTLED, BILLS_ERROR,
}

internal object RecentDiagnostics {
    private val entries = ArrayDeque<Pair<Long, DiagnosticEvent>>()
    private const val WINDOW_SECONDS = 900L

    @Synchronized
    fun record(event: DiagnosticEvent) {
        if (entries.size == 40) entries.removeFirst()
        entries.addLast(System.nanoTime() to event)
    }

    @Synchronized
    fun snapshot(api: Int): String {
        val now = System.nanoTime()
        return buildString {
            append("API ").append(api)
            entries.forEach { (timestamp, event) ->
                val age = (now - timestamp) / 1_000_000_000L
                if (age in 0..WINDOW_SECONDS) append("\n-").append(age).append("s ").append(event.name)
            }
        }
    }

    @Synchronized
    fun clear() = entries.clear()
}
