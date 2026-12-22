package cn.qzxy.hotwater.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Favorite
import androidx.compose.material.icons.outlined.ReceiptLong
import androidx.compose.material.icons.outlined.Shower
import androidx.compose.material.icons.outlined.VerifiedUser
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.qzxy.hotwater.BuildConfig
import cn.qzxy.hotwater.designsystem.component.GlassButton
import cn.qzxy.hotwater.designsystem.theme.GlassMaterial
import cn.qzxy.hotwater.designsystem.theme.LocalGlassEnvironment
import cn.qzxy.hotwater.designsystem.theme.LocalGlassTokens
import cn.qzxy.hotwater.designsystem.theme.glassMaterial
import cn.qzxy.hotwater.ui.navigation.IntentAwarePager
import kotlinx.coroutines.launch

private enum class Highlight(val title: String, val icon: ImageVector, val description: String, val path: String) {
    MODES("两种用水方式", Icons.Outlined.Shower,
        "在首页切换使用码和热水开关。在热水器上输入使用码即可用水，无需绑定设备。还可以按楼层查看浴室空闲情况。",
        "设置 → 显示与外观 → 首页显示双模式"),
    FAVORITES("收藏常用热水器", Icons.Outlined.Favorite,
        "给绑定的热水器起个好记的名字。下次换宿舍或换楼层，直接从常用设备切换。绑定和开关热水都需要联网。",
        "用水 → 热水开关 → 切换设备"),
    RECEIPT("关水后看扣款", Icons.Outlined.ReceiptLong,
        "关水后，余额数字会滚动到结算后的金额。轻点余额旁的扣款提示，查看用水时长和学校提供的用水量。",
        "用水 → 关水 → 本次扣款"),
    FEEDBACK("反馈时附带最近日志", Icons.Outlined.VerifiedUser,
        "遇到问题时，可为这一次反馈附带操作记录，方便排查。默认关闭。日志含系统 API 级别、操作和相对时间，不含账号、设备码或请求内容。",
        "设置 → 问题反馈 → 附带最近日志"),
}

@Composable
internal fun UpdateHighlightsSheet(onDismiss: () -> Unit) {
    val tokens = LocalGlassTokens.current
    val motion = LocalGlassEnvironment.current.motionEnabled
    val pages = Highlight.entries
    val pager = rememberPagerState { pages.size }
    val scope = rememberCoroutineScope()
    HalfPageSheet("这一版，更顺手", onDismiss) { close ->
        Text("沐芳 · ${BuildConfig.VERSION_NAME}", color = tokens.textSecondary, fontSize = 13.sp)
        IntentAwarePager(pager, modifier = Modifier.weight(1f).fillMaxWidth(), pageSpacing = 18.dp) { index ->
            val page = pages[index]
            Column(Modifier.fillMaxSize().glassMaterial(GlassMaterial.Panel, 26.dp)
                .verticalScroll(rememberScrollState()).padding(18.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Box(Modifier.size(38.dp).background(tokens.softButtonSurface, CircleShape),
                        contentAlignment = Alignment.Center) {
                        Icon(page.icon, null, Modifier.size(21.dp), tint = tokens.accentPrimary)
                    }
                    Text(page.title, color = tokens.textPrimary, fontSize = 20.sp,
                        fontWeight = FontWeight.SemiBold, lineHeight = 27.sp)
                }
                HighlightPreview(page)
                Text(page.description, color = tokens.textSecondary, fontSize = 14.sp, lineHeight = 22.sp)
                Text(page.path, color = tokens.accentPrimary, fontSize = 12.sp, lineHeight = 18.sp)
            }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
            repeat(pages.size) { index ->
                Box(Modifier.padding(horizontal = 4.dp).size(if (pager.currentPage == index) 8.dp else 5.dp)
                    .background(if (pager.currentPage == index) tokens.accentPrimary else tokens.textTertiary.copy(alpha = .35f), CircleShape))
            }
            Spacer(Modifier.width(10.dp))
            AnimatedContent(pager.currentPage, label = "update_feature_count") { page ->
                Text("${page + 1} / ${pages.size}", color = tokens.textTertiary, fontSize = 12.sp)
            }
        }
        GlassButton(if (pager.currentPage == pages.lastIndex) "太棒啦！" else "下一项", {
            val next = pager.currentPage + 1
            if (next == pages.size) close {} else scope.launch {
                if (motion) pager.animateScrollToPage(next) else pager.scrollToPage(next)
            }
        }, modifier = Modifier.fillMaxWidth())
        Spacer(Modifier.height(10.dp))
    }
}

@Composable
private fun HighlightPreview(page: Highlight) {
    val tokens = LocalGlassTokens.current
    // The switch is local to the preview. Never load account data or send commands from this sheet.
    if (page == Highlight.MODES) {
        var code by remember { mutableStateOf(true) }
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            ModeSelector(code, enabled = true) { code = it }
            Text(if (code) "示例 · 4 楼浴室    空闲 6 台    使用中 2 台" else "示例 · 宿舍热水器    已绑定",
                color = tokens.accentPrimary, fontSize = 13.sp, lineHeight = 18.sp)
        }
        return
    }
    Row(Modifier.fillMaxWidth().background(tokens.statusSurface, RoundedCornerShape(18.dp)).padding(14.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        when (page) {
            Highlight.FAVORITES -> {
                PreviewValue("常用设备 · 示例", "宿舍热水器")
                Text("当前设备", color = tokens.accentSuccess, fontSize = 13.sp)
            }
            Highlight.RECEIPT -> {
                PreviewValue("可用余额 · 示例", "¥ 26.80")
                Column(Modifier.background(tokens.softButtonSurface, RoundedCornerShape(10.dp))
                    .padding(horizontal = 10.dp, vertical = 4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("本次扣款", color = tokens.textSecondary, fontSize = 10.sp, lineHeight = 12.sp)
                    Text("¥ 1.20", color = tokens.accentPrimary, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                }
            }
            Highlight.FEEDBACK -> {
                PreviewValue("本次运行", "最近 15 分钟")
                Text("最多 40 条", color = tokens.accentPrimary, fontSize = 13.sp, fontWeight = FontWeight.Medium)
            }
            Highlight.MODES -> Unit
        }
    }
}

@Composable
private fun RowScope.PreviewValue(label: String, value: String) {
    val tokens = LocalGlassTokens.current
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Text(label, color = tokens.textSecondary, fontSize = 12.sp)
        Text(value, color = tokens.textPrimary, fontSize = 19.sp, fontWeight = FontWeight.Bold)
    }
}
