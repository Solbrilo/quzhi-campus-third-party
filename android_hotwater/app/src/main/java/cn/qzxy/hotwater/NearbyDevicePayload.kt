package cn.qzxy.hotwater

import org.json.JSONObject
import java.io.IOException

internal object NearbyDevicePayload {
    // Some meters advertise a static random address derived from their registered MAC.
    // Try the actual radio address first. A candidate is only a lookup key, never a control code.
    suspend fun lookup(address: String, query: suspend (String) -> JSONObject): NearbyDeviceBinding {
        val mac = QrCodeParser.normalizeSnCode(address) ?: throw IOException("设备地址无效，请重新扫描")
        val candidates = linkedSetOf(address, mac)
        val first = mac.take(2).toInt(16)
        if (first and 0xc0 == 0xc0) {
            candidates += ((first and 0x3f).toString(16).padStart(2, '0') + mac.drop(2)).lowercase()
        }
        for (candidate in candidates) {
            val response = query(candidate)
            val message = listOf("errorMessage", "message", "msg").firstNotNullOfOrNull {
                text(response, it).takeIf(String::isNotEmpty)
            }.orEmpty()
            val noData = response.isNull("data") || response.optJSONObject("data")?.length() == 0
            if (noData && listOf("未查询到当前热水器", "未查询到当前设备", "未找到该设备")
                    .any(message::startsWith)) continue
            if (response.has("data") && noData) {
                QzxyLoginProtocol.requireSuccessfulResponse(response)
                continue
            }
            val binding = parseBinding(response)
            if (candidate != address) RecentDiagnostics.record(DiagnosticEvent.PAIR_ALTERNATE)
            return binding
        }
        RecentDiagnostics.record(DiagnosticEvent.PAIR_MISSING)
        throw IOException("未查到这台热水器，请核对所属校区或使用扫码配对")
    }

    fun parseBinding(payload: JSONObject): NearbyDeviceBinding {
        QzxyLoginProtocol.requireSuccessfulResponse(payload)
        val data = payload.optJSONObject("data") ?: throw IOException("未找到这台热水器，请重新扫描")
        if (data.optBoolean("isBle") || data.optInt("isBle", 0) == 1) {
            RecentDiagnostics.record(DiagnosticEvent.PAIR_BLE_ONLY)
            throw IOException("此水表需要蓝牙直连开关阀，请使用趣智校园操作")
        }
        // Never infer a control code from a radio address after an unsuccessful or incomplete lookup.
        val code = listOf("snCode", "deviceSnCode").firstNotNullOfOrNull { key ->
            if (data.isNull(key)) null else QrCodeParser.normalizeSnCode(data.optString(key))
        } ?: run {
            RecentDiagnostics.record(DiagnosticEvent.PAIR_INVALID)
            throw IOException("这台设备未返回兼容的热水器设备码，请使用扫码配对")
        }
        val name = text(data, "deviceName").ifBlank { "校园热水器" }
        val location = listOf("areaName", "buildingName", "roomName").map { text(data, it) }
            .filter(String::isNotBlank).joinToString(" ").ifBlank { text(data, "deviceLocation") }
        return NearbyDeviceBinding(code, name, location)
    }
    private fun text(data: JSONObject, key: String): String =
        if (data.isNull(key)) "" else data.optString(key).trim()
}

internal object DeviceSwitchPolicy {
    fun blockingMessage(current: HotWaterConfig, targetSnCode: String, orderNo: String?,
        session: UsageSession?, pending: List<PendingSettlement>): String? {
        if (current.snCode == targetSnCode || current.snCode.isBlank()) return null
        return when {
            !orderNo.isNullOrBlank() || session != null -> "当前热水器仍在使用，请先关水再切换设备"
            pending.any { !it.closeConfirmed } -> "当前设备正在确认关水，请刷新状态后再切换"
            else -> null
        }
    }
}
