package cn.qzxy.hotwater.ui

import cn.qzxy.hotwater.designsystem.theme.LocalThemePalette
import cn.qzxy.hotwater.designsystem.theme.ThemePalette
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.ui.draw.scale
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.border
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AccountBalanceWallet
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.qzxy.hotwater.DashboardSnapshot
import cn.qzxy.hotwater.designsystem.component.GlassPressable
import cn.qzxy.hotwater.designsystem.motion.rememberMotionEnabled
import cn.qzxy.hotwater.designsystem.theme.GlassMaterial
import cn.qzxy.hotwater.designsystem.theme.LocalGlassTokens
import cn.qzxy.hotwater.designsystem.theme.glassMaterial
import kotlinx.coroutines.delay
import cn.qzxy.hotwater.designsystem.motion.LocalPageActivity
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle

@Composable
fun OperationsPage(
    snapshot: DashboardSnapshot?,
    busy: Boolean,
    onToggle: () -> Unit,
    onRefreshBalance: () -> Unit,
    onOpenRecharge: () -> Unit,
    onOpenNearbyDevices: () -> Unit,
    previewAnimation: Boolean = false,
    bath: cn.qzxy.hotwater.BathState? = null,
    onOpenBath: () -> Unit = {},
    codeMode: Boolean = false,
    onModeChange: (Boolean) -> Unit = {},
    onOpenCode: () -> Unit = {},
    onRefreshBath: () -> Unit = {},
    onReceipt: (cn.qzxy.hotwater.CloseBalance) -> Unit = {},
    onDeadline: () -> Unit = {},
) {
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(18.dp)
    ) {
        // 余额卡片
        item {
            BalanceCard(
                snapshot = snapshot,
                busy = busy,
                onRefreshBalance = onRefreshBalance,
                onOpenRecharge = onOpenRecharge,
                onOpenNearbyDevices = onOpenNearbyDevices,
                onReceipt = onReceipt,
                onDeadline = onDeadline,
                dual = bath != null,
                codeMode = codeMode,
                onModeChange = onModeChange,
                onOpenCode = onOpenCode,
            )
        }

        item {
            ModeContent(codeMode) { code ->
                if (code && bath != null) BathPreview(bath, onRefreshBath, onOpenBath)
                else PowerControl(snapshot, busy, previewAnimation) { if (!codeMode) onToggle() }
            }
        }

        // 底部间距
        item {
            Spacer(modifier = Modifier.height(bottomDockClearance()))
        }
    }
}

@Composable
private fun ModeContent(code: Boolean, content: @Composable (Boolean) -> Unit) {
    if (!rememberMotionEnabled()) {
        content(code)
        return
    }
    AnimatedContent(code, transitionSpec = {
        val direction = if (targetState) -1 else 1
        (slideInHorizontally(tween(300)) { direction * it / 3 } + fadeIn(tween(220, 60))) togetherWith
            (slideOutHorizontally(tween(240)) { -direction * it / 3 } + fadeOut(tween(160)))
    }, label = "切换用水模式") { content(it) }
}

@Composable
internal fun ModeSelector(code: Boolean, enabled: Boolean, select: (Boolean) -> Unit) {
    val t = LocalGlassTokens.current
    val position by animateFloatAsState(if (code) 0f else 1f,
        tween(if (rememberMotionEnabled()) 300 else 0), label = "用水模式滑块")
    val shape = RoundedCornerShape(24.dp)
    Box(Modifier.fillMaxWidth().height(40.dp).background(t.statusSurface, shape).padding(3.dp)) {
        Box(Modifier.fillMaxHeight().fillMaxWidth(.5f).graphicsLayer { translationX = size.width * position }
            .background(t.fallbackSurface, shape).border(1.dp, t.borderHi, shape))
        Row(Modifier.fillMaxSize().selectableGroup(), verticalAlignment = Alignment.CenterVertically) {
            listOf(true, false).forEach { isCode ->
                val selected = isCode == code
                val available = enabled || !isCode
                Box(Modifier.weight(1f).fillMaxHeight().selectable(selected, enabled = available, role = Role.Tab) {
                    if (!selected) select(isCode)
                }, contentAlignment = Alignment.Center) {
                    Text(if (isCode) "使用码" else "热水开关", fontSize = 14.sp,
                        color = if (selected) t.accentPrimary else if (available) t.textSecondary else t.textTertiary,
                        fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal)
                }
            }
        }
    }
}

@Composable
private fun PowerControl(snapshot: DashboardSnapshot?, busy: Boolean, previewAnimation: Boolean, onToggle: () -> Unit) {
    val tokens = LocalGlassTokens.current
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(312.dp),
        contentAlignment = Alignment.Center
    ) {
        val buttonColor = if (snapshot?.hasCachedOrder == true) tokens.accentError else tokens.accentPrimary

        val powerShape = RoundedCornerShape(cn.qzxy.hotwater.designsystem.theme.LocalThemeGeometry.current.powerCorner * 1.3f)
        Box(Modifier.size(296.dp).background(tokens.powerOuterSurface, powerShape))
        Box(Modifier.size(266.dp).background(tokens.powerInnerSurface, powerShape))
        Canvas(Modifier.size(296.dp)) {
            val glow = if (snapshot?.hasCachedOrder == true) tokens.accentError else tokens.accentPrimary
            drawCircle(Brush.radialGradient(
                0f to Color.Transparent,
                0.69f to Color.Transparent,
                0.76f to glow.copy(alpha = 0.16f),
                0.86f to glow.copy(alpha = 0.04f),
                1f to Color.Transparent,
                radius = size.minDimension / 2f,
            ))
        }
        // 加载环（仅在 busy 时显示）
        if (busy || previewAnimation) {
            LoadingRing(color = buttonColor)
        }

        // 主按钮
        ToggleButton(
            isCloseMode = snapshot?.hasCachedOrder == true,
            busy = busy,
            enabled = !busy,
            onToggle = onToggle,
        )
    }
}

@Composable
private fun BalanceCard(
    dual: Boolean,
    codeMode: Boolean,
    onModeChange: (Boolean) -> Unit,
    onOpenCode: () -> Unit,
    snapshot: DashboardSnapshot?,
    busy: Boolean,
    onRefreshBalance: () -> Unit,
    onOpenRecharge: () -> Unit,
    onOpenNearbyDevices: () -> Unit,
    onReceipt: (cn.qzxy.hotwater.CloseBalance) -> Unit,
    onDeadline: () -> Unit,
) {
    val tokens = LocalGlassTokens.current

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .glassMaterial(
                material = GlassMaterial.Panel,
                cornerRadius = 24.dp,
            )
            .padding(14.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.Top,
        ) {
            Column(modifier = Modifier.weight(1f)) {
                BalanceAmount(snapshot, onReceipt)
                UsageTimer(snapshot?.usageStartedAtMillis, snapshot?.autoStopAtMillis, onDeadline)
            }
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                RechargeButton(onClick = onOpenRecharge)
                RefreshButton(
                    onClick = onRefreshBalance,
                    enabled = !busy,
                )
            }
        }

        Spacer(modifier = Modifier.height(6.dp))
        if (dual) {
            ModeSelector(codeMode, snapshot?.hasCachedOrder != true, onModeChange)
            Spacer(Modifier.height(6.dp))
        }
        ModeContent(codeMode) { code ->
            if (code) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("无需蓝牙、定位或绑定热水器", Modifier.weight(1f), color = tokens.textSecondary, fontSize = 12.sp)
                    GlassPressable(onOpenCode, modifier = Modifier.height(42.dp), cornerRadius = 21.dp,
                        material = GlassMaterial.EmbeddedControl) {
                        Text("我的使用码", Modifier.padding(horizontal = 12.dp), color = tokens.accentPrimary,
                            fontWeight = FontWeight.Bold, fontSize = 13.sp)
                    }
                }
            } else DeviceSummary(snapshot, busy, onOpenNearbyDevices)
        }
    }
}

@Composable
private fun DeviceSummary(snapshot: DashboardSnapshot?, busy: Boolean, onOpenNearbyDevices: () -> Unit) {
    val tokens = LocalGlassTokens.current
    Column {
        Box(
            modifier = Modifier
                .background(
                    tokens.statusSurface,
                    RoundedCornerShape(10.dp)
                )
                .padding(horizontal = 8.dp, vertical = 3.dp)
        ) {
            Text(
                text = snapshot?.statusLabel ?: "当前配置还不完整。",
                color = tokens.textPrimary,
                fontSize = 10.sp
            )
        }

        Spacer(modifier = Modifier.height(6.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = "设备：${snapshot?.deviceName ?: "热水设备待刷新"}",
                color = tokens.textSecondary,
                fontSize = 11.sp,
                modifier = Modifier.weight(1f),
            )
            GlassPressable(
                onClick = onOpenNearbyDevices,
                enabled = !busy,
                material = GlassMaterial.EmbeddedControl,
                cornerRadius = 18.dp,
                tokens = tokens.copy(embeddedControlSurface = tokens.softButtonSurface),
                modifier = Modifier.height(36.dp),
            ) {
                Text("切换设备", color = tokens.softButtonText, fontSize = 11.sp, modifier = Modifier.padding(horizontal = 10.dp))
            }
        }
        Spacer(modifier = Modifier.height(2.dp))
        Text(
            text = "账号：${snapshot?.userLabel ?: "未填写账号"}",
            color = tokens.textSecondary,
            fontSize = 11.sp
        )
    }
}
@Composable
private fun UsageTimer(startedAtMillis: Long?, deadline: Long?, onDeadline: () -> Unit) {
    if (startedAtMillis == null) {
        return
    }

    val tokens = LocalGlassTokens.current
    val active = LocalPageActivity.current.value
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val elapsedMillis by produceState(
        initialValue = (System.currentTimeMillis() - startedAtMillis).coerceAtLeast(0L),
        key1 = startedAtMillis,
        key2 = active,
        key3 = lifecycle,
    ) {
        if (active) lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                value = (System.currentTimeMillis() - startedAtMillis).coerceAtLeast(0L)
                delay(1_000L)
            }
        }
    }

    Text(
        text = "开启时长 ${formatUsageDuration(elapsedMillis)}",
        color = tokens.accentPrimary,
        fontSize = 12.sp,
        fontWeight = FontWeight.Medium,
    )
    if (deadline != null) {
        val remaining = (deadline - startedAtMillis - elapsedMillis).coerceAtLeast(0L)
        androidx.compose.runtime.LaunchedEffect(deadline, remaining == 0L, active) {
            if (active && remaining == 0L && System.currentTimeMillis() - deadline < 5_000L) onDeadline()
        }
        if (remaining > 0L) Text(
            if (remaining <= 30_000L) "即将自动关停 · " + formatUsageDuration(remaining + 999)
            else "预计自动关停 " + formatUsageDuration(remaining + 999),
            color = if (remaining <= 30_000L) tokens.accentWarning else tokens.textSecondary,
            fontSize = 12.sp,
        )
    }
}

private fun formatUsageDuration(durationMillis: Long): String {
    val totalSeconds = (durationMillis / 1_000L).coerceAtLeast(0L)
    val hours = totalSeconds / 3_600L
    val minutes = (totalSeconds % 3_600L) / 60L
    val seconds = totalSeconds % 60L
    return if (hours > 0L) {
        "%d:%02d:%02d".format(hours, minutes, seconds)
    } else {
        "%02d:%02d".format(minutes, seconds)
    }
}

@Composable
private fun RefreshButton(
    onClick: () -> Unit,
    enabled: Boolean,
) {
    val tokens = LocalGlassTokens.current
    GlassPressable(
        onClick = onClick,
        enabled = enabled,
        role = Role.Button,
        onClickLabel = "刷新余额",
        tokens = tokens.copy(controlSurface = tokens.softButtonSurface),
        material = GlassMaterial.Control,
        cornerRadius = 22.dp,
        modifier = Modifier
            .size(44.dp)
            .semantics {
                contentDescription = "刷新余额"
                stateDescription = if (enabled) "可用" else "正在处理"
            },
    ) {
        Icon(
            imageVector = Icons.Outlined.Refresh,
            contentDescription = null,
            tint = tokens.softButtonText,
            modifier = Modifier.size(18.dp),
        )
    }
}

@Composable
private fun RechargeButton(onClick: () -> Unit) {
    val tokens = LocalGlassTokens.current
    GlassPressable(
        onClick = onClick,
        role = Role.Button,
        onClickLabel = "前往支付宝充值",
        tokens = tokens.copy(controlSurface = tokens.accentPrimary),
        material = GlassMaterial.Control,
        cornerRadius = 22.dp,
        modifier = Modifier
            .size(44.dp)
            .semantics { contentDescription = "充值" },
    ) {
        Icon(
            imageVector = Icons.Outlined.AccountBalanceWallet,
            contentDescription = null,
            tint = tokens.accentButtonText,
            modifier = Modifier.size(20.dp),
        )
    }
}

@Composable
private fun LoadingRing(color: androidx.compose.ui.graphics.Color) {
    val motionEnabled = rememberMotionEnabled()
    val animation = if (LocalThemePalette.current == ThemePalette.CUSTOM)
        cn.qzxy.hotwater.designsystem.theme.WaterAnimation.fromStorageValue(cn.qzxy.hotwater.designsystem.theme.LocalCustomTheme.current.animation)
        else cn.qzxy.hotwater.designsystem.theme.WaterAnimation.fromStorageValue(LocalThemePalette.current.storageValue)
    if (animation != cn.qzxy.hotwater.designsystem.theme.WaterAnimation.FLOW) {
        ThemedActivityRing(animation, color, motionEnabled)
        return
    }

    if (!motionEnabled) {
        LoadingRingCanvas(color = color, rotation = 0f, alpha = 0.24f)
        return
    }

    val infiniteTransition = rememberInfiniteTransition(label = "loading")

    // 忽快忽慢的旋转动画（更快的加速度）
    val rotation by infiniteTransition.animateFloat(
        initialValue = 0f,
        targetValue = 360f,
        animationSpec = infiniteRepeatable(
            animation = tween(
                durationMillis = 1500,
                easing = CubicBezierEasing(0.2f, 0f, 0.0f, 1f) // 更强的加速度变化
            ),
            repeatMode = RepeatMode.Restart
        ),
        label = "rotation"
    )

    val alpha by infiniteTransition.animateFloat(
        initialValue = 0.15f,
        targetValue = 0.35f,
        animationSpec = infiniteRepeatable(
            animation = tween(1500),
            repeatMode = RepeatMode.Reverse
        ),
        label = "alpha"
    )

    LoadingRingCanvas(color = color, rotation = rotation, alpha = alpha)
}

@Composable
private fun LoadingRingCanvas(
    color: androidx.compose.ui.graphics.Color,
    rotation: Float,
    alpha: Float,
) {

    // 10 个等长弧线，每个 20°，间隔 16°
    val arcCount = 10
    val arcSweep = 20f
    val arcGap = 16f

    Box(
        modifier = Modifier
            .size(284.dp)
            .rotate(rotation),
        contentAlignment = Alignment.Center
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val strokeWidth = 14.dp.toPx()
            val radius = (size.minDimension - strokeWidth) / 2
            val center = Offset(size.width / 2, size.height / 2)

            for (i in 0 until arcCount) {
                val startAngle = i * (arcSweep + arcGap)
                drawArc(
                    color = color.copy(alpha = alpha),
                    startAngle = startAngle,
                    sweepAngle = arcSweep,
                    useCenter = false,
                    topLeft = Offset(center.x - radius, center.y - radius),
                    size = Size(radius * 2, radius * 2),
                    style = Stroke(
                        width = strokeWidth,
                        cap = StrokeCap.Round
                    )
                )
            }
        }
    }
}

@Composable
private fun ToggleButton(
    isCloseMode: Boolean,
    busy: Boolean,
    enabled: Boolean,
    onToggle: () -> Unit,
) {
    val tokens = LocalGlassTokens.current
    val dark = cn.qzxy.hotwater.designsystem.theme.LocalGlassEnvironment.current.darkTheme
    val motionEnabled = cn.qzxy.hotwater.designsystem.theme.LocalGlassEnvironment.current.motionEnabled
    val buttonSurface by animateColorAsState(if (isCloseMode) {
        if (dark) Color(0xFF542B2D) else Color(0xFFFFE2DE)
    } else androidx.compose.ui.graphics.lerp(tokens.meshBase, tokens.accentPrimary, 0.07f),
        tween(if (motionEnabled) 260 else 0), label = "powerSurface")
    val buttonInk by animateColorAsState(if (isCloseMode) {
        if (dark) Color(0xFFFFB4AB) else Color(0xFFB3261E)
    } else tokens.softButtonText, tween(if (motionEnabled) 260 else 0), label = "powerInk")
    val buttonRim = if (isCloseMode) tokens.accentError else tokens.accentPrimary
    val actionLabel = if (isCloseMode) "关闭热水" else "开启热水"
    val palette = LocalThemePalette.current
    val powerShape = RoundedCornerShape(cn.qzxy.hotwater.designsystem.theme.LocalThemeGeometry.current.powerCorner)
    val powerScale by animateFloatAsState(if (isCloseMode) 0.96f else 1f,
        tween(if (motionEnabled) 380 else 0), label = "power_state_scale")

    GlassPressable(
        onClick = onToggle,
        enabled = enabled,
        role = Role.Switch,
        onClickLabel = actionLabel,
        material = null,
        cornerRadius = palette.powerCorner,
        shape = powerShape,
        hapticFeedback = { null },
        modifier = Modifier
            .size(228.dp)
            .scale(powerScale)
            .shadow(18.dp, powerShape, ambientColor = buttonRim.copy(alpha = 0.25f), spotColor = buttonRim.copy(alpha = 0.25f))
            .background(buttonSurface, powerShape)
            .border(2.dp, buttonRim.copy(alpha = if (dark) 0.28f else 0.16f), powerShape)
            .semantics {
                contentDescription = actionLabel
                toggleableState = ToggleableState(isCloseMode)
                stateDescription = when {
                    busy && isCloseMode -> "正在关闭热水"
                    busy -> "正在开启热水"
                    isCloseMode -> "热水已开启"
                    else -> "热水未开启"
                }
            },
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (palette in listOf(ThemePalette.TIDE, ThemePalette.EMBER, ThemePalette.MONO)) {
                ThemedIcon(themeWaterIcon(palette), null, tint = buttonInk, modifier = Modifier.size(28.dp))
            }
            Text(text = if (isCloseMode) "关" else "开", color = buttonInk,
                fontSize = if (palette == ThemePalette.MONO) 52.sp else 60.sp,
                fontWeight = if (palette == ThemePalette.MONO) FontWeight.Light else FontWeight.Bold)
        }
    }
}
