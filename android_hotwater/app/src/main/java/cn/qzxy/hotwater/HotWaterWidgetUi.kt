package cn.qzxy.hotwater

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.text.format.DateFormat
import android.widget.RemoteViews
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.util.TypedValue
import android.os.SystemClock
import android.view.View
import java.util.Date

object HotWaterWidgetUi {
    const val ACTION_OPEN = "cn.qzxy.hotwater.widget.OPEN"
    const val ACTION_CLOSE = "cn.qzxy.hotwater.widget.CLOSE"
    const val ACTION_REFRESH = "cn.qzxy.hotwater.widget.REFRESH"

    @Synchronized
    fun updateAllWidgets(context: Context, forceIds: Set<Int> = emptySet()) {
        val manager = AppWidgetManager.getInstance(context)
        val sliderIds = manager.getAppWidgetIds(ComponentName(context, HotWaterSwitchWidgetProvider::class.java)).toSet()
        val ids = manager.getAppWidgetIds(ComponentName(context, HotWaterWidgetProvider::class.java)).toSet() + sliderIds
        val prefs = context.getSharedPreferences("hotwater_widget_presentation", Context.MODE_PRIVATE)
        val store = HotWaterConfigStore(context)
        UseCodeWidgetProvider.updateWallet(context, manager, store)
        val display = displayState(context, store)
        val dark = context.resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK == android.content.res.Configuration.UI_MODE_NIGHT_YES
        ids.forEach { id ->
            val force = id in forceIds
            val options = manager.getAppWidgetOptions(id)
            val slider = id in sliderIds
            val sizes = widgetHostSizes(options, slider)
            val layouts = sizes.map { widgetLayoutSize(context, it.width.toInt(), it.height.toInt()) }
            val layoutKey = "$slider:$layouts:$sizes:$dark:${context.resources.displayMetrics.density}:v10"
            val state = store.loadWidgetState()
            val generation = store.loadStateGeneration()
            val sameLayout = !force && prefs.getString("layout_$id", null) == layoutKey
            val previousOpened = if (sameLayout && prefs.getLong("generation_$id", -1L) == generation && prefs.contains("opened_$id")) prefs.getBoolean("opened_$id", false) else null
            val widgetDisplay = if (display.busy && previousOpened != null) display.copy(opened = previousOpened) else display
            val visibleKey = listOf(generation, widgetDisplay.copy(
                updated = widgetDisplay.updated.takeIf { sizes.any { it.height >= 174f || it.width >= 238f && it.height >= 140f } &&
                    (!widgetDisplay.opened || widgetDisplay.startedAtMillis == null) }.orEmpty(),
                alias = widgetDisplay.alias.takeIf { sizes.any { it.width >= 238f && it.height >= 120f || it.height >= 240f } }.orEmpty(),
                notice = widgetDisplay.notice.takeIf { sizes.any { it.height >= 240f } }.orEmpty(),
            ), layoutKey).toString()
            val key = java.security.MessageDigest.getInstance("SHA-256").digest(visibleKey.toByteArray())
                .joinToString("") { "%02x".format(it) }
            if (!force && prefs.getString("content_$id", null) == key) return@forEach
            val animation = widgetSwitchAnimation(previousOpened, widgetDisplay.opened, state.tone != "error" && !widgetDisplay.busy,
                android.provider.Settings.Global.getFloat(context.contentResolver, android.provider.Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f)
            val variants = sizes.zip(layouts).associate { (size, layout) ->
                size to if (layout == WidgetLayoutSize.DASHBOARD) switchRemoteViews(context, id, widgetDisplay, size.height >= 110f, animation, size)
                    else actionRemoteViews(context, id, widgetDisplay, layout, size)
            }
            val views = when {
                variants.size == 1 -> variants.values.first()
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> RemoteViews(variants)
                else -> RemoteViews(variants.values.last(), variants.values.first())
            }
            runCatching {
                // A full RemoteViews replaces cached animation actions; the host still
                // reapplies the same native layout. Partial merges would replay an old
                // setDisplayedChild action on every later balance/status refresh.
                if (layouts.all { it != WidgetLayoutSize.DASHBOARD } && sameLayout) manager.partiallyUpdateAppWidget(id, views)
                else manager.updateAppWidget(id, views)
            }.onSuccess {
                prefs.edit().putString("content_$id", key).putString("layout_$id", layoutKey).putBoolean("opened_$id", widgetDisplay.opened).putLong("generation_$id", generation).apply()
            }
        }
    }

    private fun displayState(context: Context, store: HotWaterConfigStore): WidgetDisplayState {
        val state = store.loadWidgetState()
        val opened = !store.loadOrderNo().isNullOrBlank()
        val config = store.loadConfig()
        val ready = config.isComplete() && !store.requiresReauthentication()
        val cm = context.getSystemService(android.net.ConnectivityManager::class.java)
        val connected = cm?.getNetworkCapabilities(cm.activeNetwork)?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
        return WidgetDisplayState(opened, WidgetActionPolicy.isBusy(state), ready, store.loadWidgetBalance(),
            widgetIndicator(ready && connected && store.loadWidgetOnline() && state.tone != "error",
                store.loadWidgetOccupied(), opened),
            startedAtMillis = if (opened) store.loadUsageSession()?.startedAtMillis?.takeIf { it > 0L } else null,
            alias = if (ready) store.favoriteHeaters[config.snCode].orEmpty() else "",
            updated = state.updatedAtMillis.takeIf { it > 0L }?.let { DateFormat.getTimeFormat(context).format(Date(it)) }.orEmpty(),
            notice = if (ready && state.tone in listOf("error", "warning")) state.message.lineSequence().firstOrNull().orEmpty() else "",
        )
    }

    internal fun buildSwitchRemoteViews(context: Context, appWidgetId: Int, animate: Boolean = false): RemoteViews =
        switchRemoteViews(context, appWidgetId, displayState(context, HotWaterConfigStore(context)), false,
            if (animate) !HotWaterConfigStore(context).loadOrderNo().isNullOrBlank() else null)

    internal fun switchRemoteViews(context: Context, id: Int, state: WidgetDisplayState,
        dashboard: Boolean, animation: Boolean?, size: SizeF = SizeF(180f, if (dashboard) 180f else 64f)): RemoteViews {
        return RemoteViews(context.packageName, if (dashboard) R.layout.widget_hotwater_dashboard else R.layout.widget_hotwater_slider).apply {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val trackHeight = if (dashboard) (size.height * .26f).coerceIn(34f, 54f)
                    else minOf(size.width * .39f, size.height - 8f).coerceIn(38f, 60f)
                setViewLayoutHeight(R.id.widget_switch_track, trackHeight, TypedValue.COMPLEX_UNIT_DIP)
                if (!dashboard) setViewLayoutHeight(R.id.widget_slider_shell, trackHeight + 8f, TypedValue.COMPLEX_UNIT_DIP)
            }
            val label = when {
                !state.ready -> "未配置"
                state.busy -> "处理中"
                state.indicator == DeviceIndicator.IDLE -> "空闲"
                state.indicator == DeviceIndicator.USING -> "用水中"
                state.indicator == DeviceIndicator.OCCUPIED -> "占用"
                else -> "离线"
            }
            val actionText = when {
                !state.ready -> "去配置"
                state.busy -> "稍候"
                state.opened -> "关热水"
                else -> "开热水"
            }
            setContentDescription(R.id.widget_root, "${state.status}，${if (dashboard) "余额 ${state.balance} 元，" else ""}热水${if (state.opened) "已开" else "已关"}")
            setInt(R.id.widget_switch_track, "setBackgroundResource",
                if (state.opened) R.drawable.widget_switch_track_close else R.drawable.widget_switch_track_open)
            setViewVisibility(R.id.widget_thumb_off, if (state.opened) View.INVISIBLE else View.VISIBLE)
            setViewVisibility(R.id.widget_thumb_on, if (state.opened) View.VISIBLE else View.INVISIBLE)
            listOf(R.id.widget_led_on_0, R.id.widget_led_on_1, R.id.widget_led_off_0, R.id.widget_led_off_1).forEach {
                setImageViewResource(it, state.led())
                setViewVisibility(it, if (dashboard) View.GONE else View.VISIBLE)
            }
            listOf(R.id.widget_thumb_text_on_0, R.id.widget_thumb_text_on_1,
                R.id.widget_thumb_text_off_0, R.id.widget_thumb_text_off_1).forEach {
                setTextViewText(it, if (dashboard) "主页" else label)
                setTextViewTextSize(it, TypedValue.COMPLEX_UNIT_DIP, if (size.width < 135f) 10f else 13f)
            }
            // Toggle between identical children only on a confirmed position change. The
            // launcher's ViewFlipper runs the translation locally without bitmap refreshes.
            // Prepare only the hidden direction. First inflation/restoration stays static,
            // while the next confirmed change can animate from either side.
            setDisplayedChild(if (state.opened) R.id.widget_thumb_off else R.id.widget_thumb_on, 0)
            if (animation != null) setDisplayedChild(if (state.opened) R.id.widget_thumb_on else R.id.widget_thumb_off, 1)
            setTextViewText(R.id.widget_switch_left, if (state.opened) actionText else "")
            setTextViewText(R.id.widget_switch_right, if (state.opened) "" else actionText)
            if (dashboard) bindCard(context, id, state, size)
            val target = if (state.opened) R.id.widget_switch_left else R.id.widget_switch_right
            val thumb = if (state.opened) R.id.widget_switch_right else R.id.widget_switch_left
            val action = if (state.opened) ACTION_CLOSE else ACTION_OPEN
            setOnClickPendingIntent(R.id.widget_root, openAppPendingIntent(context))
            setOnClickPendingIntent(thumb, openAppPendingIntent(context))
            setContentDescription(thumb, "${state.status}，打开应用")
            setContentDescription(target, if (!state.ready) "登录并绑定设备" else if (state.opened) "关闭热水" else "开启热水")
            setOnClickPendingIntent(target, if (state.ready) actionPendingIntent(context, id, action, widgetRequestCode(id, action)) else openAppPendingIntent(context))
        }
    }

    private fun WidgetDisplayState.led(): Int = when {
        busy || !ready -> R.drawable.widget_led_busy
        indicator == DeviceIndicator.IDLE -> R.drawable.widget_led_idle
        indicator == DeviceIndicator.OCCUPIED -> R.drawable.widget_led_occupied
        indicator == DeviceIndicator.USING -> R.drawable.widget_led_using
        else -> R.drawable.widget_led_offline
    }

    private fun RemoteViews.bindCard(context: Context, id: Int, state: WidgetDisplayState, size: SizeF,
        wide: Boolean = false) {
        val height = size.height
        val width = size.width
        val showTimer = state.opened && state.ready && state.startedAtMillis != null &&
            state.indicator == DeviceIndicator.USING && !state.busy
        val showMeta = wide || height >= 174f && (height >= 214f || context.resources.configuration.fontScale <= 1.3f)
        val large = width >= 260f && height >= 300f
        val alias = state.alias.takeIf { state.ready && it.isNotBlank() }
        val status = if (width >= 238f && alias != null) "${state.status}  ·  $alias" else state.status
        setTextViewText(R.id.widget_expanded_status, status)
        setImageViewResource(R.id.widget_expanded_status_dot, state.led())
        setOnClickPendingIntent(R.id.widget_refresh_button, if (state.ready)
            actionPendingIntent(context, id, ACTION_REFRESH, widgetRequestCode(id, ACTION_REFRESH))
            else openAppPendingIntent(context))
        setTextViewText(R.id.widget_classic_balance, "¥ ${state.balance}")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            setViewLayoutHeight(R.id.widget_classic_balance, when {
                large -> 54f
                height < 140f -> 24f
                height >= 240f -> 44f
                else -> 32f
            }, TypedValue.COMPLEX_UNIT_DIP)
        }
        setTextViewTextSize(R.id.widget_classic_balance_label, TypedValue.COMPLEX_UNIT_SP, if (large) 14f else 11f)
        setTextViewTextSize(R.id.widget_expanded_status, TypedValue.COMPLEX_UNIT_SP, if (large) 15f else 12f)
        setViewVisibility(R.id.widget_classic_balance_label, if (height >= 145f) View.VISIBLE else View.GONE)
        val meta = when {
            !state.ready -> "登录并绑定设备"
            state.busy -> "请稍候"
            state.indicator == DeviceIndicator.OFFLINE -> "请刷新确认"
            state.updated.isNotEmpty() -> "${state.updated} 更新"
            else -> ""
        }
        setTextViewText(R.id.widget_expanded_title, meta)
        setViewVisibility(R.id.widget_expanded_title, if (showMeta && !showTimer) View.VISIBLE else View.GONE)
        val timing = showTimer && showMeta
        setViewVisibility(R.id.widget_time_label, if ((large || wide && height >= 155f) && timing) View.VISIBLE else View.GONE)
        setTextViewText(R.id.widget_time_label, "本次用水时长")
        if (!wide) setTextViewTextSize(R.id.widget_elapsed, TypedValue.COMPLEX_UNIT_SP, if (large) 28f else 12f)
        setTextViewTextSize(R.id.widget_expanded_title, TypedValue.COMPLEX_UNIT_SP, if (large) 15f else 11f)
        val elapsed = state.startedAtMillis?.let { (System.currentTimeMillis() - it).coerceAtLeast(0L) } ?: 0L
        setChronometer(R.id.widget_elapsed, if (timing) SystemClock.elapsedRealtime() - elapsed else 0L,
            if (!large && !wide && width >= 160f) "已用水 %s" else "%s", timing)
        setViewVisibility(R.id.widget_elapsed, if (timing) View.VISIBLE else View.GONE)
        if (wide) return
        val detail = state.notice.ifBlank { if (width < 238f) alias.orEmpty() else "" }
        setTextViewText(R.id.widget_expanded_detail, detail)
        setViewVisibility(R.id.widget_expanded_detail, if (height >= 240f && detail.isNotBlank()) View.VISIBLE else View.GONE)
    }

    internal fun buildRemoteViews(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        layoutSize: WidgetLayoutSize = widgetLayoutSize(context, appWidgetManager, appWidgetId),
        availableHeightDp: Int = appWidgetManager.getAppWidgetOptions(appWidgetId)
            .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 240),
    ): RemoteViews {
        val state = displayState(context, HotWaterConfigStore(context))
        return if (layoutSize == WidgetLayoutSize.DASHBOARD) switchRemoteViews(context, appWidgetId, state, true, null)
        else actionRemoteViews(context, appWidgetId, state, layoutSize, SizeF(180f, availableHeightDp.toFloat()))
    }

    internal fun actionRemoteViews(context: Context, id: Int, state: WidgetDisplayState,
        layout: WidgetLayoutSize, size: SizeF): RemoteViews {
        val strip = layout == WidgetLayoutSize.COMPACT_WIDE
        val wide = !strip && size.width >= 238f && size.height in 140f..239f
        val layoutId = when {
            strip -> R.layout.widget_hotwater_compact_wide
            wide -> R.layout.widget_hotwater_wide
            else -> R.layout.widget_hotwater_tall
        }
        val app = openAppPendingIntent(context)
        return RemoteViews(context.packageName, layoutId).apply {
            setOnClickPendingIntent(R.id.widget_root, app)
            if (strip) {
                setImageViewResource(R.id.widget_status_dot, state.led())
                setTextViewText(R.id.widget_compact_state, state.status)
                setTextViewText(R.id.widget_classic_balance, "¥ ${state.balance}")
            } else {
                bindCard(context, id, state, size, wide)
            }
            // Never swap hit targets. A confirmed order only changes which action is emphasized.
            fun button(viewId: Int, action: String, primary: Boolean) {
                val title = if (action == ACTION_OPEN) "开启热水" else "关闭热水"
                setTextViewText(viewId, when {
                    !state.ready -> if (action == ACTION_OPEN) "去配置" else "打开应用"
                    state.busy -> "处理中"
                    else -> title
                })
                setInt(viewId, "setBackgroundResource", when {
                    !primary -> R.drawable.widget_action_secondary
                    action == ACTION_OPEN -> R.drawable.widget_switch_track_open
                    else -> R.drawable.widget_switch_track_close
                })
                setTextColor(viewId, context.getColor(if (primary) R.color.widget_action_text else R.color.widget_control_ink))
                setFloat(viewId, "setAlpha", if (state.busy) .65f else 1f)
                setOnClickPendingIntent(viewId, if (state.ready)
                    actionPendingIntent(context, id, action, widgetRequestCode(id, action)) else app)
            }
            button(R.id.widget_open_button, ACTION_OPEN, !state.opened)
            button(R.id.widget_close_button, ACTION_CLOSE, state.opened)
        }
    }

    private fun widgetLayoutSize(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
    ): WidgetLayoutSize {
        val options = appWidgetManager.getAppWidgetOptions(appWidgetId)
        val minWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        val minHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)
        return widgetLayoutSize(context, minWidth, minHeight)
    }

    internal fun widgetLayoutSize(context: Context, minWidth: Int, minHeight: Int): WidgetLayoutSize = when {
            usesTallWidget(minWidth.toFloat(), minHeight.toFloat()) -> WidgetLayoutSize.TALL
            usesWideTwoRowWidget(minWidth.toFloat(), minHeight.toFloat()) -> WidgetLayoutSize.TALL
            usesDashboardWidget(minWidth.toFloat(), minHeight.toFloat(), context.resources.configuration.smallestScreenWidthDp) -> WidgetLayoutSize.DASHBOARD
            minHeight < 120 -> WidgetLayoutSize.COMPACT_WIDE
            else -> WidgetLayoutSize.TALL
        }

    @Suppress("DEPRECATION")
    internal fun widgetHostSizes(options: Bundle, slider: Boolean): List<SizeF> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val exact = options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                ?.filter { it.width.isFinite() && it.height.isFinite() && it.width > 0 && it.height > 0 }
                ?.distinct()?.take(16)
            if (!exact.isNullOrEmpty()) return exact
        }
        val minWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 180).coerceAtLeast(1)
        val minHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, if (slider) 64 else 180).coerceAtLeast(1)
        val maxWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, minWidth).coerceAtLeast(minWidth)
        val maxHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, minHeight).coerceAtLeast(minHeight)
        // Minimum width and minimum height can describe different orientations.
        return listOf(SizeF(minWidth.toFloat(), maxHeight.toFloat()), SizeF(maxWidth.toFloat(), minHeight.toFloat())).distinct()
    }

    private fun openAppPendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            context,
            OPEN_APP_REQUEST_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun actionPendingIntent(
        context: Context,
        appWidgetId: Int,
        action: String,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, HotWaterWidgetProvider::class.java).apply {
            this.action = action
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private const val OPEN_APP_REQUEST_CODE = 9001

    internal enum class WidgetLayoutSize {
        DASHBOARD,
        COMPACT_WIDE,
        TALL,
    }

    private fun widgetRequestCode(appWidgetId: Int, action: String): Int {
        return (appWidgetId.toString() + action).hashCode() and 0x7FFFFFFF
    }
}
