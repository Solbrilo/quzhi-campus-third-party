package cn.qzxy.hotwater.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.geometry.Offset
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.withFrameNanos
import cn.qzxy.hotwater.DigitWheel
import cn.qzxy.hotwater.designsystem.motion.LocalPageActivity
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.qzxy.hotwater.CloseBalance
import cn.qzxy.hotwater.DashboardSnapshot
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import cn.qzxy.hotwater.designsystem.motion.rememberMotionEnabled
import cn.qzxy.hotwater.designsystem.theme.LocalGlassTokens
import kotlinx.coroutines.delay

@Composable
internal fun BalanceAmount(snapshot: DashboardSnapshot?, onReceipt: (CloseBalance) -> Unit) {
    val tokens = LocalGlassTokens.current
    val close = snapshot?.closeBalance
    val waiting = close != null && close.charge == null
    val lifecycle by LocalLifecycleOwner.current.lifecycle.currentStateAsState()
    val motion = rememberMotionEnabled() && LocalPageActivity.current.value && lifecycle.isAtLeast(Lifecycle.State.STARTED)
    val balance = snapshot?.balanceLabel ?: "--"
    val label = if (waiting) close?.previousLabel?.takeUnless { it == "--" } ?: "0.00" else balance
    val style = TextStyle(color = tokens.textPrimary, fontSize = 34.sp, fontWeight = FontWeight.Bold,
        fontFeatureSettings = "tnum")
    var showCharge by remember(close?.confirmedAt) { mutableStateOf(false) }
    LaunchedEffect(close?.confirmedAt) {
        val confirmed = close?.confirmedAt ?: return@LaunchedEffect
        val remaining = CloseBalance.RECEIPT_DURATION_MS - (System.nanoTime() - confirmed) / 1_000_000L
        if (remaining > 0) {
            showCharge = true
            delay(remaining)
            showCharge = false
        }
    }
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val measurer = rememberTextMeasurer()
        val charge = close?.charge.orEmpty()
        val amountWidth = with(LocalDensity.current) {
            measurer.measure("¥ $label", style, maxLines = 1).size.width.toDp()
        }
        val receiptStyle = TextStyle(color = tokens.accentPrimary, fontSize = 12.sp,
            fontWeight = FontWeight.Bold, lineHeight = 14.sp)
        val receiptWidth = with(LocalDensity.current) {
            measurer.measure(charge, receiptStyle, maxLines = 1).size.width.toDp().coerceAtLeast(42.sp.toDp()) + 20.dp
        }
        // On narrow screens move the receipt to the existing caption line. Never add a row.
        val inCaption = amountWidth + receiptWidth > maxWidth
        Column {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("可用余额", color = tokens.textSecondary, fontSize = 11.sp, lineHeight = 15.sp)
                if (inCaption) ReceiptBadge(showCharge, motion, close, receiptStyle, compact = true, onReceipt)
            }
            Spacer(Modifier.height(2.dp))
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(Modifier.clearAndSetSemantics {
                    contentDescription = if (waiting) "账单同步中" else "余额 $balance 元"
                }) {
                    if (!motion || close == null) {
                        Text(if (waiting) "结算中" else "¥ $balance", style = style, maxLines = 1)
                    } else {
                        Text("¥ ", style = style)
                        label.forEachIndexed { index, character ->
                            val digit = character.digitToIntOrNull()
                            if (digit == null) Text(character.toString(), style = style)
                            else {
                                val place = label.lastIndex - index
                                key(place) { RollingDigit(digit, place, waiting, style) }
                            }
                        }
                    }
                }
                if (!inCaption) ReceiptBadge(showCharge, motion, close, receiptStyle, compact = false, onReceipt)
            }
        }
    }
}

@Composable
private fun ReceiptBadge(visible: Boolean, motion: Boolean, close: CloseBalance?, style: TextStyle,
                         compact: Boolean, onReceipt: (CloseBalance) -> Unit) {
    AnimatedVisibility(
        visible = visible,
        enter = if (motion) fadeIn() + slideInHorizontally { -it / 3 } else fadeIn(tween(0)),
        exit = fadeOut(tween(if (motion) 160 else 0)),
    ) {
        val tokens = LocalGlassTokens.current
        val charge = close?.charge.orEmpty()
        Column(Modifier.background(tokens.statusSurface, RoundedCornerShape(8.dp))
            .clickable(onClickLabel = "查看结算详情") { close?.let(onReceipt) }
            .padding(horizontal = 6.dp, vertical = if (compact) 0.dp else 2.dp)
            .semantics(mergeDescendants = true) {
                liveRegion = LiveRegionMode.Polite
                contentDescription = "本次扣款 $charge"
            }, horizontalAlignment = Alignment.CenterHorizontally) {
            if (!compact) Text("本次扣款", color = tokens.textSecondary, fontSize = 10.sp,
                lineHeight = 12.sp, maxLines = 1)
            Text(if (compact) "扣 $charge" else charge, style = style, maxLines = 1)
        }
    }
}

@Composable
private fun RollingDigit(target: Int, place: Int, waiting: Boolean, style: TextStyle) {
    var phase by remember { mutableFloatStateOf(target.toFloat()) }
    var lastSpinFrame by remember { mutableLongStateOf(0L) }
    val wheel = remember(place) { DigitWheel(place) }
    LaunchedEffect(waiting, target) {
        val from = phase
        if (waiting) {
            val start = withFrameNanos { it }
            lastSpinFrame = start
            wheel.spin(from, 0f)
            while (true) {
                lastSpinFrame = withFrameNanos { it }
                phase = wheel.spin(from, (lastSpinFrame - start) / 1_000_000_000f)
            }
        } else if (lastSpinFrame != 0L) {
            // Continue from the last rendered frame, even when it happened to show the target.
            val start = lastSpinFrame
            val stop = wheel.stop(from, target)
            do {
                val seconds = (withFrameNanos { it } - start) / 1_000_000_000f
                phase = stop.position(seconds)
            } while (seconds < stop.duration)
            lastSpinFrame = 0L
            phase = target.toFloat()
        } else {
            phase = target.toFloat()
        }
    }
    // Sample both glyphs and their offset in the same frame, including the 9 → 0 seam.
    val measurer = rememberTextMeasurer(cacheSize = 10)
    Text("0", style = style, maxLines = 1, modifier = Modifier.clipToBounds().drawWithCache {
        val digits = List(10) { measurer.measure(it.toString(), style) }
        onDrawWithContent {
            val position = phase
            val first = position.toInt()
            repeat(2) { row ->
                val top = (row - (position - first)) * size.height
                drawText(digits[(first + row) % 10], topLeft = Offset(0f, top))
            }
        }
    })
}
