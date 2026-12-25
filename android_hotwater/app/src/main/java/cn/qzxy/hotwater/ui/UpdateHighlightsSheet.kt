package cn.qzxy.hotwater.ui

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import androidx.annotation.DrawableRes
import androidx.compose.animation.Crossfade
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ReceiptLong
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Favorite
import androidx.compose.material.icons.outlined.OpenInFull
import androidx.compose.material.icons.outlined.Shower
import androidx.compose.material.icons.outlined.Widgets
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import cn.qzxy.hotwater.BuildConfig
import cn.qzxy.hotwater.HotWaterSwitchWidgetProvider
import cn.qzxy.hotwater.HotWaterWidgetProvider
import cn.qzxy.hotwater.R
import cn.qzxy.hotwater.UseCodeMiniWidgetProvider
import cn.qzxy.hotwater.UseCodeDuoWidgetProvider
import cn.qzxy.hotwater.UseCodeWalletWidgetProvider
import cn.qzxy.hotwater.designsystem.component.GlassButton
import cn.qzxy.hotwater.designsystem.component.GlassPressable
import cn.qzxy.hotwater.designsystem.theme.GlassMaterial
import cn.qzxy.hotwater.designsystem.theme.LocalGlassEnvironment
import cn.qzxy.hotwater.designsystem.theme.LocalGlassTokens
import cn.qzxy.hotwater.designsystem.theme.glassMaterial
import cn.qzxy.hotwater.ui.navigation.IntentAwarePager
import kotlinx.coroutines.launch

private enum class Screenshot(
    @DrawableRes val detail: Int, @DrawableRes val full: Int,
    @DrawableRes val darkDetail: Int, @DrawableRes val darkFull: Int,
    val label: String,
) {
    CODE(R.drawable.whats_new_modes_detail, R.drawable.whats_new_modes,
        R.drawable.whats_new_modes_dark_detail, R.drawable.whats_new_modes_dark, "使用码模式下的浴室空闲情况"),
    SWITCH(R.drawable.whats_new_home_detail, R.drawable.whats_new_home,
        R.drawable.whats_new_home_dark_detail, R.drawable.whats_new_home_dark, "热水开关与已绑定的设备"),
    FAVORITES(R.drawable.whats_new_favorites_detail, R.drawable.whats_new_favorites,
        R.drawable.whats_new_favorites_dark_detail, R.drawable.whats_new_favorites_dark, "常用设备列表和收藏入口"),
    RECEIPT(R.drawable.whats_new_receipt_detail, R.drawable.whats_new_receipt,
        R.drawable.whats_new_receipt_dark_detail, R.drawable.whats_new_receipt_dark, "余额旁的本次扣款金额"),
    CODE_WIDGETS(R.drawable.whats_new_codes_detail, R.drawable.whats_new_codes,
        R.drawable.whats_new_codes_dark_detail, R.drawable.whats_new_codes_dark, "使用码小组件，含 1×1 看码、2×1 查空闲和 2×2 余额"),
    WIDGETS(R.drawable.whats_new_widgets_detail, R.drawable.whats_new_widgets,
        R.drawable.whats_new_widgets_dark_detail, R.drawable.whats_new_widgets_dark, "澄空桌面小组件，含 2×1 热水开关和 2×2 热水与余额"),
}

private enum class Highlight(
    val title: String, val icon: ImageVector, val screenshot: Screenshot, val description: String, val path: String,
) {
    MODES("两种用水方式", Icons.Outlined.Shower, Screenshot.CODE,
        "在热水器上输入使用码即可用水，无需绑定。还能按楼层查看浴室空闲情况。",
        "设置 → 显示与外观 → 首页显示双模式"),
    FAVORITES("收藏常用热水器", Icons.Outlined.Favorite, Screenshot.FAVORITES,
        "收藏当前热水器，给它起个好记的名字。下次换楼层时，点设备名称就能切换。",
        "用水 → 热水开关 → 切换设备"),
    RECEIPT("关水后看扣款", Icons.AutoMirrored.Outlined.ReceiptLong, Screenshot.RECEIPT,
        "关水后，余额会滚动到结算后的金额。轻点旁边的「本次扣款」，还能查看用水时长和学校提供的用水量。",
        "用水 → 关水 → 本次扣款"),
    WIDGETS("全新小组件", Icons.Outlined.Widgets, Screenshot.WIDGETS,
        "选择要添加的组件，长按可调整大小。",
        "长按桌面空白处 → 小组件 → 沐芳"),
}

@Composable
internal fun UpdateHighlightsSheet(onDismiss: () -> Unit) {
    val tokens = LocalGlassTokens.current
    val motion = LocalGlassEnvironment.current.motionEnabled
    val pages = Highlight.entries
    val pager = rememberPagerState { pages.size }
    val scope = rememberCoroutineScope()
    var enlarged by remember { mutableStateOf<Screenshot?>(null) }
    HalfPageSheet("${BuildConfig.VERSION_NAME} 新功能", onDismiss) { close ->
        IntentAwarePager(pager, modifier = Modifier.weight(1f).fillMaxWidth(), pageSpacing = 18.dp) { index ->
            HighlightCard(pages[index]) { enlarged = it }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
            repeat(pages.size) { index ->
                Box(Modifier.padding(horizontal = 4.dp).size(if (pager.currentPage == index) 8.dp else 5.dp)
                    .background(if (pager.currentPage == index) tokens.accentPrimary else tokens.textTertiary.copy(alpha = .35f), CircleShape))
            }
            Spacer(Modifier.width(10.dp))
            Text("${pager.currentPage + 1} / ${pages.size}", color = tokens.textTertiary, fontSize = 12.sp, lineHeight = 16.sp)
        }
        GlassButton(if (pager.currentPage == pages.lastIndex) "太棒啦！" else "下一项", {
            val next = pager.currentPage + 1
            if (next == pages.size) close {} else scope.launch {
                if (motion) pager.animateScrollToPage(next) else pager.scrollToPage(next)
            }
        }, modifier = Modifier.fillMaxWidth())
        Spacer(Modifier.height(4.dp))
    }
    enlarged?.let { screenshot ->
        ScreenshotDialog(screenshot) { enlarged = null }
    }
}

@Composable
internal fun DesktopWidgetsSheet(onDismiss: () -> Unit) {
    var enlarged by remember { mutableStateOf<Screenshot?>(null) }
    HalfPageSheet("桌面小组件", onDismiss) {
        Box(Modifier.weight(1f).fillMaxWidth().padding(bottom = 14.dp)) {
            HighlightCard(Highlight.WIDGETS, title = "添加到桌面") { enlarged = it }
        }
    }
    enlarged?.let { screenshot -> ScreenshotDialog(screenshot) { enlarged = null } }
}

@Composable
private fun HighlightCard(page: Highlight, title: String = page.title, enlarge: (Screenshot) -> Unit) {
    val tokens = LocalGlassTokens.current
    val motion = LocalGlassEnvironment.current.motionEnabled
    // Only swap the local screenshots. This selector never changes the user's water mode.
    var code by rememberSaveable(page) { mutableStateOf(page == Highlight.MODES) }
    val selectable = page == Highlight.MODES || page == Highlight.WIDGETS
    val screenshot = when {
        page == Highlight.MODES && !code -> Screenshot.SWITCH
        page == Highlight.WIDGETS && code -> Screenshot.CODE_WIDGETS
        else -> page.screenshot
    }
    Column(Modifier.fillMaxSize().glassMaterial(GlassMaterial.Panel, 26.dp)
        .verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.size(34.dp).background(tokens.softButtonSurface, CircleShape),
                contentAlignment = Alignment.Center) {
                Icon(page.icon, null, Modifier.size(19.dp), tint = tokens.accentPrimary)
            }
            Text(title, Modifier.weight(1f), color = tokens.textPrimary, fontSize = 18.sp,
                fontWeight = FontWeight.SemiBold, lineHeight = 24.sp)
            Row(Modifier.clip(CircleShape).clickable(role = Role.Button) { enlarge(screenshot) }
                .padding(vertical = 10.dp, horizontal = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Outlined.OpenInFull, null, Modifier.size(14.dp), tint = tokens.accentPrimary)
                Text("示例全图", color = tokens.accentPrimary, fontSize = 12.sp, lineHeight = 16.sp)
            }
        }
        if (selectable) ModeSelector(code, enabled = true) { code = it }
        val shape = RoundedCornerShape(16.dp)
        val frame = Modifier.fillMaxWidth().clip(shape).border(1.dp, tokens.borderHi, shape)
            .clickable(onClickLabel = "查看示例全图", role = Role.Button) { enlarge(screenshot) }
        if (motion && selectable) {
            Crossfade(screenshot, frame.animateContentSize(), label = "用水模式截图") { DetailImage(it) }
        } else {
            Box(frame) { DetailImage(screenshot) }
        }
        val description = if (screenshot == Screenshot.SWITCH)
            "绑定热水器后，在首页轻点开关即可用水。绑定设备和开关热水都需要联网。"
        else page.description
        if (page == Highlight.WIDGETS) {
            WidgetPinActions(code)
        } else {
            Text(description, color = tokens.textSecondary, fontSize = 14.sp, lineHeight = 21.sp)
            Text(page.path, color = tokens.accentPrimary, fontSize = 12.sp, lineHeight = 18.sp)
        }
    }
}

@Composable
private fun WidgetPinActions(code: Boolean) {
    val context = LocalContext.current
    val tokens = LocalGlassTokens.current
    val manager = remember(context) { AppWidgetManager.getInstance(context) }
    var directPin by remember(manager) {
        mutableStateOf(runCatching { manager.isRequestPinAppWidgetSupported }.getOrDefault(false))
    }
    if (!directPin) {
        Text("当前桌面需要手动添加小组件。", color = tokens.textSecondary,
            fontSize = 14.sp, lineHeight = 21.sp)
        Text(Highlight.WIDGETS.path, color = tokens.accentPrimary, fontSize = 12.sp, lineHeight = 18.sp)
        return
    }
    fun request(provider: Class<out AppWidgetProvider>) {
        // True only means the launcher accepted the request. The user can still cancel.
        directPin = runCatching {
            manager.requestPinAppWidget(ComponentName(context, provider), null, null)
        }.getOrDefault(false)
    }
    Text(if (code) "轻点进入应用看码，桌面不显示码值。" else Highlight.WIDGETS.description,
        color = tokens.textSecondary, fontSize = 14.sp, lineHeight = 21.sp)
    val choices = if (code) listOf(
        "1×1 看码" to UseCodeMiniWidgetProvider::class.java,
        "2×1 浴室" to UseCodeDuoWidgetProvider::class.java,
        "2×2 余额" to UseCodeWalletWidgetProvider::class.java,
    ) else listOf(
        "2×1 热水开关" to HotWaterSwitchWidgetProvider::class.java,
        "2×2 热水与余额" to HotWaterWidgetProvider::class.java,
    )
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        choices.forEach { (label, provider) ->
            WidgetPinButton(label, Modifier.weight(1f)) { request(provider) }
        }
    }
}

@Composable
private fun WidgetPinButton(label: String, modifier: Modifier, onClick: () -> Unit) {
    val tokens = LocalGlassTokens.current
    GlassPressable(onClick, modifier.heightIn(min = 46.dp), onClickLabel = "添加到桌面",
        cornerRadius = 23.dp, contentPadding = PaddingValues(2.dp), material = GlassMaterial.EmbeddedControl) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Icon(Icons.Outlined.Add, null, Modifier.size(16.dp), tint = tokens.accentPrimary)
            Text(label, color = tokens.accentPrimary, fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
        }
    }
}

@Composable
private fun DetailImage(screenshot: Screenshot) {
    val image = if (LocalGlassEnvironment.current.darkTheme) screenshot.darkDetail else screenshot.detail
    Image(painterResource(image), "示例：${screenshot.label}",
        modifier = Modifier.fillMaxWidth(), contentScale = ContentScale.FillWidth)
}

@Composable
private fun ScreenshotDialog(screenshot: Screenshot, dismiss: () -> Unit) {
    Dialog(onDismissRequest = dismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = .85f))
            .clickable(onClickLabel = "收起全图", onClick = dismiss).safeDrawingPadding().padding(12.dp),
            contentAlignment = Alignment.Center) {
            val image = if (LocalGlassEnvironment.current.darkTheme) screenshot.darkFull else screenshot.full
            Image(painterResource(image), "示例：${screenshot.label}",
                modifier = Modifier.fillMaxSize().padding(top = 48.dp).wrapContentSize().clip(RoundedCornerShape(20.dp)),
                contentScale = ContentScale.Fit)
            IconButton(onClick = dismiss, modifier = Modifier.align(Alignment.TopEnd)
                .background(Color.Black.copy(alpha = .6f), CircleShape)) {
                Icon(Icons.Outlined.Close, "关闭全图", tint = Color.White)
            }
        }
    }
}
