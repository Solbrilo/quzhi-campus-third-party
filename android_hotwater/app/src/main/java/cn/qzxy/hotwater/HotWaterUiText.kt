package cn.qzxy.hotwater

object HotWaterUiText {
    fun offlineCommand(closing: Boolean): String = if (closing)
        "当前无网络，关水指令未发送。请立即联网重试，并确认现场已停水。"
    else "当前无网络，开水指令未发送。蓝牙仅用于查找设备，开水需联网。"

    fun isDnsFailure(error: Throwable): Boolean =
        generateSequence(error) { it.cause }.take(6).any {
            it is java.net.UnknownHostException || it.message.orEmpty().contains("Unable to resolve host", ignoreCase = true)
        }

    fun summarizeError(error: Throwable): String {
        val raw = error.message.orEmpty()
        return when {
            error is CredentialExpiredException -> CREDENTIAL_EXPIRED_MESSAGE
            isDnsFailure(error) -> "无法解析趣智校园服务地址，请切换 Wi-Fi 或移动网络后重试。"
            error is java.net.SocketTimeoutException -> "校园服务响应超时，请刷新后确认状态。"
            error is java.net.ConnectException -> "无法连接校园服务，请检查网络后重试。"

            raw.contains("No active orderNo found", ignoreCase = true) ->
                "没有找到可关闭的订单，先开一次热水再试。"

            raw.contains("Please complete all required config fields first", ignoreCase = true) ->
                "配置还不完整，请先到配置页补全参数。"

            raw.contains("HTTP", ignoreCase = true) ->
                raw.lineSequence().firstOrNull { it.isNotBlank() } ?: "请求失败，请稍后重试。"

            raw.isBlank() ->
                "请求失败，请稍后重试。"

            else ->
                raw.lineSequence().firstOrNull { it.isNotBlank() } ?: "请求失败，请稍后重试。"
        }
    }

    fun summarizeWidgetResult(action: WidgetHotWaterAction, result: OperationResult): String {
        val snapshot = result.snapshot
        return when (action) {
            WidgetHotWaterAction.OPEN -> {
                if (snapshot?.isDeviceOnline == false) {
                    "热水器不在线，请确认寝室供电后重试。"
                } else if (snapshot?.isDeviceBusyByOther == true) {
                    "已有他人正在使用这台设备，请稍后再试。"
                } else if (result.outcome == OperationOutcome.PENDING) {
                    firstMeaningfulLine(result.summary)
                } else if (snapshot?.hasCachedOrder == true) {
                    "热水已开启，可以直接去试水。"
                } else {
                    "开热水请求已发送，等待设备确认。"
                }
            }

            WidgetHotWaterAction.CLOSE -> {
                if (snapshot?.isDeviceBusyByOther == true) {
                    "已有他人正在使用这台设备，请稍后再试。"
                } else if (result.outcome == OperationOutcome.PENDING) {
                    "关热水请求已受理，设备确认和账单正在后台同步。"
                } else if (snapshot?.hasCachedOrder == false) {
                    "热水已关闭。"
                } else {
                    "关热水请求已发送，等待设备确认。"
                }
            }

            WidgetHotWaterAction.REFRESH -> result.summary.replace('\n', ' ')
        }
    }

    fun firstMeaningfulLine(text: String): String {
        return text.lineSequence().firstOrNull { it.isNotBlank() } ?: text
    }
}
