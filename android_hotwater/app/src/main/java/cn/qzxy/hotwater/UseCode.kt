package cn.qzxy.hotwater

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.io.IOException

/** Account-level use code endpoints. */
interface UseCodeRemoteDataSource {
    suspend fun useCode(config: HotWaterConfig): JSONObject
    suspend fun generateUseCode(config: HotWaterConfig): JSONObject
    suspend fun setUseCode(config: HotWaterConfig, useCode: String): JSONObject
    suspend fun updateUseCodeStatus(config: HotWaterConfig, status: Int): JSONObject
}

data class UseCodeInfo(
    val useCode: String?,
    val status: Int,
    val random: String?,
    val startTime: String?,
    val expiringTime: String?,
    val resetAvailability: Int?,
    val resetHint: String?,
    val autoCloseDescription: String?,
) {
    val enabled: Boolean get() = status == 1
}

data class UseCodeCandidate(
    val useCode: String,
    val remainTimes: Int?,
    val deadlineAtMillis: Long,
)

data class UseCodeState(
    val loading: Boolean = false,
    val loaded: Boolean = false,
    val info: UseCodeInfo? = null,
    val candidate: UseCodeCandidate? = null,
    val remaining: Int? = null,
    val quotaDate: java.time.LocalDate? = null,
    val busy: Boolean = false,
    val error: String? = null,
    val notice: String? = null,
    val loginRequired: Boolean = false,
)

class UseCodeException(message: String) : IOException(message)

internal object UseCodeParser {
    const val CANDIDATE_TTL_MILLIS = 3 * 60 * 1000L
    const val EXHAUSTED_MESSAGE = "今日换码次数已用完，请明天再来"

    fun requireOk(payload: JSONObject) {
        val errorCode = if (payload.isNull("errorCode")) 0 else payload.optInt("errorCode", -1)
        val success = payload.optBoolean("success")
        if (!success || errorCode != 0) {
            if (errorCode == 79) throw UseCodeException(EXHAUSTED_MESSAGE)
            val message = listOf("errorMessage", "message", "msg")
                .map { payload.optString(it).trim() }
                .firstOrNull { it.isNotEmpty() }
            throw UseCodeException(message ?: "操作失败，请稍后重试")
        }
    }

    fun parseInfo(payload: JSONObject): UseCodeInfo {
        requireOk(payload)
        if (!payload.has("data")) throw IOException("使用码响应缺少数据")
        val data = payload.optJSONObject("data") ?: throw IOException("无法识别使用码响应")
        return UseCodeInfo(
            useCode = data.textOrNull("useCode")?.also {
                if (!it.matches(Regex("[0-9]{8}"))) throw IOException("使用码格式异常，请刷新")
            },
            status = data.intOrNull("useCodeStatus") ?: 0,
            random = data.textOrNull("useCodeRandom"),
            startTime = data.textOrNull("useCodeStartTime"),
            expiringTime = data.textOrNull("useCodeExpiringTime"),
            resetAvailability = data.intOrNull("resetAvailability"),
            resetHint = data.textOrNull("resetAvailabilityWarMark"),
            autoCloseDescription = data.textOrNull("useCodeAutoCloseConfigDescription"),
        )
    }

    fun parseCandidate(payload: JSONObject, nowMillis: Long): UseCodeCandidate {
        requireOk(payload)
        val data = payload.optJSONObject("data") ?: throw IOException("无法识别候选使用码响应")
        val code = data.textOrNull("useCode")?.takeIf { it.matches(Regex("[0-9]{8}")) }
            ?: throw IOException("候选使用码格式异常，请刷新")
        return UseCodeCandidate(
            useCode = code,
            remainTimes = data.intOrNull("remainTimes"),
            deadlineAtMillis = nowMillis + CANDIDATE_TTL_MILLIS,
        )
    }
}

private fun JSONObject.textOrNull(key: String): String? {
    if (!has(key) || isNull(key)) return null
    return optString(key).trim().takeIf { it.isNotEmpty() }
}

private fun JSONObject.intOrNull(key: String): Int? {
    if (!has(key) || isNull(key)) return null
    return when (val raw = opt(key)) {
        is Number -> raw.toInt()
        is String -> raw.trim().toIntOrNull()
        else -> null
    }
}

/** Owns use code state and write operations. Late responses can never overwrite another account. */
internal class UseCodeController(
    private val scope: CoroutineScope,
    private val remote: UseCodeRemoteDataSource,
    private val onCredentialExpired: () -> Unit,
    private val nowMillis: () -> Long = System::currentTimeMillis,
) {
    private val mutableState = MutableStateFlow(UseCodeState())
    val state = mutableState.asStateFlow()
    private var generation = 0L
    private var job: Job? = null
    private var accountKey: String? = null

    fun bind(config: HotWaterConfig) {
        val key = config.accountRequestKey()
        if (accountKey != key) {
            clear()
            accountKey = key
        }
    }

    fun clear() {
        generation++
        job?.cancel()
        job = null
        accountKey = null
        mutableState.value = UseCodeState()
    }

    fun load(config: HotWaterConfig, force: Boolean = false) {
        bind(config)
        if (!config.hasAccount()) {
            mutableState.value = UseCodeState(loginRequired = true)
            return
        }
        val before = mutableState.value
        if (before.loading || before.busy) return
        if (!force && before.loaded) return
        val requestGeneration = ++generation
        job?.cancel()
        mutableState.value = before.copy(loading = true, error = null, notice = null, loginRequired = false)
        job = scope.launch {
            try {
                val info = UseCodeParser.parseInfo(remote.useCode(config))
                if (requestGeneration != generation) return@launch
                mutableState.value = mutableState.value.copy(
                    loading = false,
                    loaded = true,
                    info = info,
                )
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (expired: CredentialExpiredException) {
                expire(requestGeneration)
            } catch (error: Exception) {
                if (requestGeneration == generation) {
                    mutableState.value = mutableState.value.copy(
                        loading = false, loaded = false, info = null,
                        error = "暂时无法查询使用码，请刷新重试。",
                    )
                }
            }
        }
    }

    fun generate(config: HotWaterConfig) {
        bind(config)
        val before = mutableState.value
        if (before.info == null || before.info.resetAvailability == 0 ||
            (before.quotaDate == java.time.LocalDate.now() && before.remaining == 0)) return
        runWrite(config) { current, request ->
            val candidate = UseCodeParser.parseCandidate(remote.generateUseCode(current), nowMillis())
            if (request != generation) return@runWrite
            mutableState.value = mutableState.value.copy(
                remaining = candidate.remainTimes?.coerceAtLeast(0),
                quotaDate = java.time.LocalDate.now(),
                candidate = candidate,
                notice = "已生成候选使用码，3 分钟内领取有效",
            )
        }
    }

    fun claim(config: HotWaterConfig) {
        bind(config)
        if (mutableState.value.info == null || mutableState.value.info?.resetAvailability == 0) return
        val candidate = mutableState.value.candidate ?: return
        if (nowMillis() >= candidate.deadlineAtMillis) {
            mutableState.value = mutableState.value.copy(
                candidate = null,
                error = "候选使用码已过期，请重新换一个",
            )
            return
        }
        runWrite(config, refreshAfter = true) { current, request ->
            UseCodeParser.requireOk(remote.setUseCode(current, candidate.useCode))
            if (request != generation) return@runWrite
            mutableState.value = mutableState.value.copy(info = null, candidate = null, notice = "已领取新的使用码")
        }
    }

    fun setStatus(config: HotWaterConfig, status: Int) {
        bind(config)
        if (status !in 0..1 || mutableState.value.info == null) return
        runWrite(config, refreshAfter = true) { current, request ->
            UseCodeParser.requireOk(remote.updateUseCodeStatus(current, status))
            if (request != generation) return@runWrite
            mutableState.value = mutableState.value.copy(
                info = null,
                notice = if (status == 1) "使用码已开启" else "使用码已关闭",
            )
        }
    }

    fun discardCandidate() {
        if (mutableState.value.busy) return
        mutableState.value = mutableState.value.copy(candidate = null, notice = null)
    }

    private fun runWrite(
        config: HotWaterConfig,
        refreshAfter: Boolean = false,
        block: suspend (HotWaterConfig, Long) -> Unit,
    ) {
        bind(config)
        if (!config.hasAccount()) {
            mutableState.value = mutableState.value.copy(loginRequired = true)
            return
        }
        val before = mutableState.value
        if (before.busy || before.loading) return
        val requestGeneration = ++generation
        job?.cancel()
        mutableState.value = before.copy(
            busy = true,
            error = null,
            notice = null,
            loginRequired = false,
        )
        job = scope.launch {
            try {
                block(config, requestGeneration)
                if (requestGeneration != generation) return@launch
                if (refreshAfter) {
                    try {
                        val info = UseCodeParser.parseInfo(remote.useCode(config))
                        if (requestGeneration == generation) {
                            mutableState.value = mutableState.value.copy(info = info, loaded = true)
                        }
                    } catch (cancelled: CancellationException) {
                        throw cancelled
                    } catch (expired: CredentialExpiredException) {
                        throw expired
                    } catch (_: Exception) {
                        if (requestGeneration != generation) return@launch
                        mutableState.value = mutableState.value.copy(busy = false, loaded = false,
                            error = "操作已提交，请刷新核对最新状态。")
                        return@launch
                    }
                }
                if (requestGeneration != generation) return@launch
                mutableState.value = mutableState.value.copy(busy = false, loaded = true)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (expired: CredentialExpiredException) {
                expire(requestGeneration)
            } catch (error: Exception) {
                if (requestGeneration == generation) {
                    mutableState.value = mutableState.value.copy(
                        busy = false,
                        info = before.info.takeIf { error is UseCodeException },
                        loaded = error is UseCodeException,
                        remaining = if (error.message == UseCodeParser.EXHAUSTED_MESSAGE) 0 else before.remaining,
                        quotaDate = if (error.message == UseCodeParser.EXHAUSTED_MESSAGE) java.time.LocalDate.now() else before.quotaDate,
                        error = if (error is UseCodeException) error.message else "操作结果未确认，请先刷新使用码",
                    )
                }
            }
        }
    }

    private fun expire(requestGeneration: Long) {
        if (requestGeneration != generation) return
        mutableState.value = UseCodeState(loginRequired = true)
        onCredentialExpired()
    }
}
