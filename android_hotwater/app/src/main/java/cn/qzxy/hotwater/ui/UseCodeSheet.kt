package cn.qzxy.hotwater.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.os.PersistableBundle
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.qzxy.hotwater.MainViewModel
import cn.qzxy.hotwater.UseCodeState
import cn.qzxy.hotwater.designsystem.component.*
import cn.qzxy.hotwater.designsystem.theme.*
import kotlinx.coroutines.delay

@Composable
internal fun UseCodeSheet(state: UseCodeState, vm: MainViewModel, dismiss: () -> Unit) {
    val t = LocalGlassTokens.current
    val context = LocalContext.current
    val candidate = state.candidate
    val info = state.info
    val code = info?.useCode
    var confirm by remember(candidate) { mutableStateOf(false) }
    val remaining by produceState(0L, candidate) {
        if (candidate == null) return@produceState
        do {
            value = (candidate.deadlineAtMillis - System.currentTimeMillis() + 999).coerceAtLeast(0) / 1000
            if (value > 0) delay(500)
        } while (value > 0)
    }
    val enabled = !state.busy && !state.loading
    val quota = state.remaining.takeIf { state.quotaDate == java.time.LocalDate.now() }
    val canClaim = enabled && remaining > 0 && info != null && info.resetAvailability != 0
    HalfPageSheet("管理使用码", dismiss, state.busy) {
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("在热水器键盘上输入 8 位使用码即可用水。请勿向他人透露。", color = t.textSecondary, fontSize = 13.sp)
            Column(Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 24.dp).padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("当前使用码", Modifier.weight(1f), color = t.textSecondary, fontSize = 14.sp)
                    if (info != null) {
                        Text(if (info.enabled) "已开启" else "已关闭", color = t.textSecondary, fontSize = 12.sp)
                        Spacer(Modifier.width(8.dp))
                        Switch(info.enabled, { vm.updateUseCodeStatus(if (it) 1 else 0) }, enabled = enabled,
                            colors = SwitchDefaults.colors(checkedTrackColor = t.accentPrimary, checkedThumbColor = t.accentButtonText))
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(code?.chunked(4)?.joinToString(" ") ?: when {
                        !enabled -> "同步中…"
                        info == null -> "请刷新使用码"
                        else -> "暂未领取"
                    }, Modifier.weight(1f), color = t.textPrimary, fontSize = if (code == null) 17.sp else 29.sp,
                        fontWeight = FontWeight.Bold)
                    if (code != null) GlassPressable({
                        val clip = ClipData.newPlainText("使用码", code)
                        clip.description.extras = PersistableBundle().apply { putBoolean("android.content.extra.IS_SENSITIVE", true) }
                        context.getSystemService(ClipboardManager::class.java)?.setPrimaryClip(clip)
                    }, enabled = enabled, contentPadding = PaddingValues(12.dp)) {
                        Text("复制", color = t.accentPrimary)
                    }
                }
                info?.autoCloseDescription?.let { Text(it, color = t.textSecondary, fontSize = 12.sp) }
            }
            if (candidate != null) Column(Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 24.dp).padding(16.dp)) {
                Text(if (remaining > 0) "候选码尚未生效    %02d:%02d 后失效".format(remaining / 60, remaining % 60)
                    else "候选码已过期，请重新生成", color = t.accentWarning, fontSize = 13.sp)
                Text(candidate.useCode.chunked(4).joinToString(" "), color = t.accentPrimary, fontSize = 29.sp, fontWeight = FontWeight.Bold)
                TextButton(onClick = vm::discardUseCodeCandidate, enabled = enabled) { Text("放弃本次") }
            }
            state.error?.let { Text(it, color = t.accentError, fontSize = 13.sp) }
            state.notice?.let { Text(it, color = t.accentSuccess, fontSize = 13.sp) }
            if (info?.resetAvailability == 0) Text(info.resetHint ?: "今天已领取，明天可重新领取", color = t.accentWarning)
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(quota?.let { "今天还可换 $it 次" } ?: "每天最多换 20 次，领取前原码有效",
                    Modifier.weight(1f), fontSize = 13.sp, color = t.textSecondary)
                TextButton({ vm.loadUseCode(true) }, enabled = enabled) { Text("刷新使用码") }
            }
        }
        Row(Modifier.fillMaxWidth().padding(bottom = 12.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            GlassButton(if (code == null && candidate == null) "预览新码" else "换一个", vm::generateUseCode,
                enabled = enabled && info != null && info.resetAvailability != 0 && quota != 0,
                modifier = Modifier.weight(1f), material = if (candidate == null) GlassMaterial.Control else GlassMaterial.EmbeddedControl)
            if (candidate != null) GlassButton("确定领取", { confirm = true }, enabled = canClaim, modifier = Modifier.weight(1f))
        }
        if (confirm) AlertDialog(onDismissRequest = { confirm = false }, containerColor = t.fallbackSurface,
            title = { Text("确认领取新码？") },
            text = { Text(if (remaining == 0L) "候选码已过期。" else "领取后原码将失效，每天只能领取一次。") },
            confirmButton = { TextButton({ confirm = false; vm.claimUseCode() }, enabled = canClaim) { Text("确认领取") } },
            dismissButton = { TextButton({ confirm = false }) { Text("取消") } })
    }
}
