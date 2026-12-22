package cn.qzxy.hotwater.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.HelpOutline
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cn.qzxy.hotwater.*
import cn.qzxy.hotwater.designsystem.component.GlassPressable
import cn.qzxy.hotwater.designsystem.theme.*
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

private val BathState.room get() = rooms.firstOrNull { it.bathroomId == selectedBathroomId }

@Composable
internal fun BathPreview(state: BathState, refresh: () -> Unit, open: () -> Unit) {
    val t = LocalGlassTokens.current
    val rank = remember(state.rank, state.selectedFloor) { state.rank?.forFloor(state.selectedFloor) }
    Column(Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 24.dp).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("浴室设备", Modifier.weight(1f), color = t.textSecondary, fontSize = 14.sp)
            GlassPressable(refresh, Modifier.height(40.dp), enabled = !state.loading, cornerRadius = 20.dp,
                material = GlassMaterial.EmbeddedControl, contentPadding = PaddingValues(horizontal = 16.dp)) {
                Text(if (state.loading) "更新中…" else "刷新", color = t.accentPrimary, fontSize = 13.sp)
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(state.room?.bathroomName ?: "浴室状态", Modifier.weight(1f), color = t.textPrimary,
                fontWeight = FontWeight.Bold, fontSize = 20.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
            state.selectedFloor?.let { Text("$it 层", color = t.textSecondary, fontSize = 14.sp) }
        }
        when {
            state.rankError != null || state.roomsError != null ->
                Text("设备状态暂不可用，仍可查看使用码。", color = t.textSecondary, fontSize = 13.sp)
            rank == null || rank.devices.isEmpty() ->
                Text(if (state.loading) "正在查询浴室…" else "暂无设备信息，仍可查看使用码。",
                    color = t.textSecondary, fontSize = 13.sp)
            else -> {
                Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                    Text("空闲 " + rank.spareNumber, color = t.accentSuccess, fontWeight = FontWeight.Bold)
                    Text("使用中 " + rank.usingNumber, color = t.accentWarning, fontWeight = FontWeight.Bold)
                }
                rank.devices.take(8).chunked(4).forEach { row ->
                    Row(Modifier.fillMaxWidth()) {
                        row.forEach { device ->
                            val label = when (device.isUse) { 0 -> "空闲"; 1 -> "使用中"; else -> "未知" }
                            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                val free = device.isUse == 0
                                Box(Modifier.size(44.dp).background(if (free) t.accentPrimary else t.statusSurface,
                                    CircleShape), contentAlignment = Alignment.Center) {
                                    Icon(if (device.isUse in 0..1) Icons.Outlined.Shower else Icons.AutoMirrored.Outlined.HelpOutline,
                                        label, tint = if (free) t.accentButtonText else t.textSecondary)
                                }
                                Text(device.deviceName, color = t.textSecondary, fontSize = 12.sp,
                                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                        }
                        repeat(4 - row.size) { Spacer(Modifier.weight(1f)) }
                    }
                }
            }
        }
        GlassPressable(open, Modifier.fillMaxWidth().height(46.dp), material = GlassMaterial.EmbeddedControl,
            cornerRadius = 23.dp) {
            Text("查看各层设备", color = t.accentPrimary, fontWeight = FontWeight.Bold, fontSize = 14.sp)
        }
    }
}

@Composable
internal fun BathPage(vm: MainViewModel, state: BathState, onBack: () -> Unit) {
    val t = LocalGlassTokens.current
    val code by vm.useCodeState.collectAsStateWithLifecycle()
    var showCode by remember { mutableStateOf(false) }
    var revealed by remember(code.info) { mutableStateOf(false) }
    var rooms by remember { mutableStateOf(false) }
    var floors by remember { mutableStateOf(false) }
    val options = remember(state.rank) { state.rank?.floors().orEmpty() }
    val rank = remember(state.rank, state.selectedFloor) { state.rank?.forFloor(state.selectedFloor) }
    val rows = remember(rank) { rank?.devices.orEmpty().chunked(4) }
    androidx.lifecycle.compose.LifecycleEventEffect(androidx.lifecycle.Lifecycle.Event.ON_PAUSE) {
        revealed = false
        if (!code.busy) showCode = false
    }
    LaunchedEffect(Unit) {
        vm.loadUseCode(true)
        if (!state.loading && System.currentTimeMillis() - (state.updatedAtMillis ?: 0L) > 15_000L)
            vm.refreshSelectedBathRoom()
    }
    if (showCode) UseCodeSheet(code, vm) { showCode = false }
    Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing).padding(horizontal = 20.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp)) {
        SubpageHeader("浴室与使用码", onBack)
        LazyColumn(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            item {
                Column(Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 24.dp).padding(16.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("我的使用码", color = t.textSecondary, fontSize = 14.sp)
                        Spacer(Modifier.width(10.dp))
                        code.info?.let { Text(if (it.enabled) "已开启" else "已关闭",
                            color = if (it.enabled) t.accentSuccess else t.textSecondary, fontSize = 12.sp) }
                    }
                    Spacer(Modifier.height(8.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        val value = code.info?.useCode
                        Text(when {
                            code.loading -> "同步中…"
                            code.info == null -> "查看使用码"
                            value == null -> "暂未领取"
                            revealed -> value.chunked(4).joinToString(" ")
                            else -> "••••  ••••"
                        }, color = t.textPrimary, fontSize = if (value != null) 25.sp else 18.sp,
                            fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                        if (value != null) IconButton({ revealed = !revealed }) {
                            Icon(if (revealed) Icons.Outlined.VisibilityOff else Icons.Outlined.Visibility,
                                if (revealed) "隐藏使用码" else "显示使用码", tint = t.accentPrimary)
                        }
                        GlassPressable({ revealed = false; showCode = true }, cornerRadius = 20.dp,
                            modifier = Modifier.height(42.dp), contentPadding = PaddingValues(horizontal = 16.dp)) {
                            Text("管理", color = t.accentPrimary, fontSize = 14.sp)
                        }
                    }
                }
            }
            item {
                Column(Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 24.dp).padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("浴室设备", Modifier.weight(1f), fontSize = 18.sp, fontWeight = FontWeight.Bold, color = t.textPrimary)
                        if (state.loading) Text("更新中…", color = t.textSecondary, fontSize = 12.sp)
                        else state.updatedAtMillis?.let {
                            val time = Instant.ofEpochMilli(it).atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("HH:mm:ss"))
                            Text("更新于 $time", color = t.textSecondary, fontSize = 12.sp)
                        }
                        IconButton({ vm.refreshSelectedBathRoom() }, enabled = !state.loading) {
                            Icon(Icons.Outlined.Refresh, "刷新设备", tint = t.accentPrimary)
                        }
                    }
                    if (state.rooms.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Box(Modifier.weight(1.2f)) {
                            BathSelector(state.room?.bathroomName ?: "选择浴室", !state.loading) { rooms = true }
                            FilterMenu(rooms, { rooms = false }, state.rooms,
                                { listOf(it.areaName, it.bathroomName).filter(String::isNotBlank).joinToString(" · ") },
                                { vm.selectBathRoom(it.bathroomId) })
                        }
                        if (options.size > 1) Box(Modifier.weight(1f)) {
                            BathSelector(state.selectedFloor?.let { "${it} 层" } ?: "全部楼层", !state.loading) { floors = true }
                            FilterMenu(floors, { floors = false }, listOf<Int?>(null) + options,
                                { floor -> floor?.let { "${it} 层" } ?: "全部楼层" }, vm::selectBathFloor)
                        }
                    }
                    val error = state.roomsError ?: state.rankError
                    if (error != null) Text("状态更新失败，请刷新重试。", color = t.accentWarning, fontSize = 13.sp)
                    if (rank != null) {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                            Text("空闲 ${rank.spareNumber}", color = t.accentSuccess, fontWeight = FontWeight.Bold)
                            Text("使用中 ${rank.usingNumber}", color = t.accentWarning, fontWeight = FontWeight.Bold)
                            Text("共 ${rank.devices.size} 台", color = t.textSecondary)
                        }
                        Text(if (options.size > 1) "楼层按设备编号推测，实际状态以现场为准。" else "仅供查看，实际状态以现场为准。",
                            color = t.textSecondary, fontSize = 12.sp)
                    }
                    if (!state.loading && error == null && rows.isEmpty())
                        Text("当前浴室暂无设备信息，仍可管理使用码。", color = t.textSecondary, fontSize = 14.sp)
                }
            }
            items(rows) { devices ->
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    devices.forEach { device ->
                        val color = when (device.isUse) { 0 -> t.accentSuccess; 1 -> t.accentWarning; else -> t.textSecondary }
                        Column(Modifier.weight(1f).background(color.copy(alpha = .12f), RoundedCornerShape(16.dp))
                            .padding(vertical = 12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                            Text(device.deviceName, fontSize = 14.sp, fontWeight = FontWeight.Bold, color = t.textPrimary,
                                maxLines = 2, overflow = TextOverflow.Ellipsis)
                            Text(when (device.isUse) { 0 -> "空闲"; 1 -> "使用中"; else -> "未知" },
                                color = color, fontSize = 12.sp)
                            if (device.rankCount > 0) Text("排队 ${device.rankCount}", fontSize = 10.sp, color = t.textSecondary)
                        }
                    }
                    repeat(4 - devices.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
    }
}

@Composable
private fun BathSelector(title: String, enabled: Boolean, onClick: () -> Unit) {
    val t = LocalGlassTokens.current
    GlassPressable(onClick, Modifier.fillMaxWidth().heightIn(min = 44.dp), enabled = enabled,
        material = GlassMaterial.EmbeddedControl, cornerRadius = 16.dp, contentPadding = PaddingValues(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f), fontSize = 14.sp, color = t.textPrimary)
            Icon(Icons.Outlined.KeyboardArrowDown, null, tint = t.textSecondary, modifier = Modifier.size(18.dp))
        }
    }
}
