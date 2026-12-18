package cn.qzxy.hotwater.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.qzxy.hotwater.UseCodeState
import cn.qzxy.hotwater.designsystem.component.GlassButton
import cn.qzxy.hotwater.designsystem.component.GlassPressable
import cn.qzxy.hotwater.designsystem.theme.GlassMaterial
import cn.qzxy.hotwater.designsystem.theme.LocalGlassTokens
import cn.qzxy.hotwater.designsystem.theme.glassMaterial
import kotlinx.coroutines.delay

/**
 * Account-level use code panel: view the current 8-digit code, switch it on/off,
 * generate a candidate and claim it. Works with only a logged-in account.
 */
@Composable
internal fun UseCodeSheet(
    state: UseCodeState,
    loggedIn: Boolean,
    onDismiss: () -> Unit,
    onRefresh: () -> Unit,
    onGenerate: () -> Unit,
    onClaim: () -> Unit,
    onDiscardCandidate: () -> Unit,
    onSetStatus: (Int) -> Unit,
    onLogin: () -> Unit,
) {
    val tokens = LocalGlassTokens.current
    val context = LocalContext.current
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(state.candidate?.deadlineAtMillis) {
        while (state.candidate != null) {
            now = System.currentTimeMillis()
            if (now >= (state.candidate?.deadlineAtMillis ?: 0L)) break
            delay(500L)
        }
    }
    val candidate = state.candidate
    val remainingMillis = candidate?.let { (it.deadlineAtMillis - now).coerceAtLeast(0L) } ?: 0L
    val remainingText = "%d:%02d".format(remainingMillis / 60_000, (remainingMillis / 1_000) % 60)
    val info = state.info

    HalfPageSheet("使用码", onDismiss, state.busy) { close ->
        if (!loggedIn || state.loginRequired) {
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Text("登录趣智校园账号后即可查看和管理使用码，无需绑定热水器或开启蓝牙。",
                    color = tokens.textSecondary, fontSize = 14.sp)
            }
            GlassButton("去登录", { close { onLogin() } }, modifier = Modifier.fillMaxWidth())
            Spacer(Modifier.height(12.dp))
            return@HalfPageSheet
        }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Text("在设备键盘上输入 8 位使用码即可开启用水。后三位与手机号后三位相同。",
                color = tokens.textSecondary, fontSize = 13.sp)

            Column(
                Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 24.dp).padding(18.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("当前使用码", color = tokens.textSecondary, fontSize = 13.sp, modifier = Modifier.weight(1f))
                    if (info != null) {
                        Text(if (info.enabled) "已开启" else "已关闭",
                            color = if (info.enabled) tokens.accentSuccess else tokens.accentWarning, fontSize = 13.sp)
                    }
                }
                val code = info?.useCode
                when {
                    state.loading && info == null -> Text("正在加载…", color = tokens.textSecondary, fontSize = 15.sp)
                    code.isNullOrBlank() -> Text("还没有领取使用码", color = tokens.textSecondary, fontSize = 15.sp)
                    else -> Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            text = code,
                            color = tokens.textPrimary,
                            fontSize = 34.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier.weight(1f),
                        )
                        GlassPressable(
                            onClick = {
                                val manager = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                                manager?.setPrimaryClip(ClipData.newPlainText("使用码", code))
                            },
                            material = GlassMaterial.EmbeddedControl,
                            cornerRadius = 16.dp,
                            modifier = Modifier.height(40.dp),
                        ) {
                            Text("复制", color = tokens.textPrimary, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 14.dp))
                        }
                    }
                }
                info?.startTime?.let { Text("生效时间：$it", color = tokens.textTertiary, fontSize = 12.sp) }
                info?.autoCloseDescription?.let { Text("自动关闭：$it", color = tokens.textTertiary, fontSize = 12.sp) }
                if (info?.resetAvailability == 0) {
                    Text(info.resetHint?.takeIf { it.isNotBlank() } ?: "今天已领取过使用码，不能再领取",
                        color = tokens.accentWarning, fontSize = 12.sp)
                }
            }

            if (candidate != null) {
                Column(
                    Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 24.dp).padding(18.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text("候选使用码（尚未生效）", color = tokens.textSecondary, fontSize = 13.sp)
                    Text(candidate.useCode, color = tokens.accentPrimary, fontSize = 30.sp, fontWeight = FontWeight.Bold)
                    Text(
                        if (remainingMillis > 0) "请在 $remainingText 内确定领取，超时需重新换一个" else "候选使用码已过期，请重新换一个",
                        color = if (remainingMillis > 0) tokens.textSecondary else tokens.accentError,
                        fontSize = 12.sp,
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        GlassButton(
                            text = "确定领取",
                            onClick = onClaim,
                            enabled = remainingMillis > 0 && !state.busy,
                            modifier = Modifier.weight(1f),
                        )
                        GlassButton(
                            text = "放弃",
                            onClick = onDiscardCandidate,
                            enabled = !state.busy,
                            modifier = Modifier.weight(1f),
                            material = GlassMaterial.EmbeddedControl,
                        )
                    }
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                GlassButton(
                    text = if (state.busy) "处理中…" else "换一个",
                    onClick = onGenerate,
                    enabled = !state.busy && !state.loading && info?.resetAvailability != 0,
                    modifier = Modifier.weight(1f),
                )
                GlassButton(
                    text = if (info?.enabled == true) "关闭使用码" else "开启使用码",
                    onClick = { onSetStatus(if (info?.enabled == true) 0 else 1) },
                    enabled = !state.busy && !state.loading && info != null,
                    modifier = Modifier.weight(1f),
                    material = GlassMaterial.EmbeddedControl,
                )
            }

            state.notice?.let { Text(it, color = tokens.accentSuccess, fontSize = 13.sp) }
            state.error?.let { Text(it, color = tokens.accentError, fontSize = 13.sp) }

            GlassPressable(
                onClick = onRefresh,
                enabled = !state.loading && !state.busy,
                material = GlassMaterial.EmbeddedControl,
                cornerRadius = 18.dp,
                modifier = Modifier.fillMaxWidth().height(44.dp),
            ) {
                Text("刷新使用码", color = tokens.textSecondary, fontSize = 13.sp)
            }
        }
        Spacer(Modifier.height(12.dp))
    }
}
