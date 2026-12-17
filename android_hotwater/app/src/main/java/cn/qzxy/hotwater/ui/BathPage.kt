package cn.qzxy.hotwater.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Shower
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.qzxy.hotwater.BathDevice
import cn.qzxy.hotwater.BathRoom
import cn.qzxy.hotwater.BathState
import cn.qzxy.hotwater.floors
import cn.qzxy.hotwater.forFloor
import cn.qzxy.hotwater.designsystem.component.GlassButton
import cn.qzxy.hotwater.designsystem.component.GlassPressable
import cn.qzxy.hotwater.designsystem.theme.GlassMaterial
import cn.qzxy.hotwater.designsystem.theme.LocalGlassTokens
import cn.qzxy.hotwater.designsystem.theme.glassMaterial
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * Bath house status page: choose a building, then see every shower device's free/busy state.
 * Read-only, needs no Bluetooth or location permission, and remembers the last building.
 */
@Composable
internal fun BathPage(
    state: BathState,
    loggedIn: Boolean,
    onBack: () -> Unit,
    onLoad: (Boolean) -> Unit,
    onRefresh: () -> Unit,
    onSelectRoom: (Int) -> Unit,
    onSelectFloor: (Int?) -> Unit = {},
    onLogin: () -> Unit,
    onUseCode: () -> Unit,
    useCodeLabel: String,
) {
    val tokens = LocalGlassTokens.current
    var roomMenuExpanded by remember { mutableStateOf(false) }
    var floorMenuExpanded by remember { mutableStateOf(false) }
    val selectedRoom = state.rooms.firstOrNull { it.bathroomId == state.selectedBathroomId }
    val allFloors = state.rank?.floors().orEmpty()
    val selectedFloor = state.selectedFloor
    val shownRank = state.rank?.forFloor(selectedFloor)

    Column(Modifier.fillMaxSize()) {
        SubpageHeader("澡堂设备", onBack)
        Spacer(Modifier.height(12.dp))
        if (!loggedIn || state.loginRequired) {
            Column(
                Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 24.dp).padding(20.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text("登录后查看澡堂设备状态", color = tokens.textPrimary, fontSize = 17.sp, fontWeight = FontWeight.Bold)
                Text("该功能只使用趣智校园账号，不需要蓝牙、定位或绑定热水器。",
                    color = tokens.textSecondary, fontSize = 13.sp)
                GlassButton("去登录", onLogin, modifier = Modifier.fillMaxWidth())
            }
            return@Column
        }

        LazyColumn(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            // 使用码摘要入口
            item {
                Row(
                    Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 22.dp).padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text("使用码", color = tokens.textSecondary, fontSize = 12.sp)
                        Text(useCodeLabel, color = tokens.textPrimary, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                    }
                    GlassPressable(
                        onClick = onUseCode,
                        material = GlassMaterial.EmbeddedControl,
                        cornerRadius = 16.dp,
                        modifier = Modifier.height(40.dp),
                    ) {
                        Text("管理", color = tokens.softButtonText, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 14.dp))
                    }
                }
            }

            // 选择澡堂（下拉，选中后自动记忆）
            item {
                Box {
                    Column(
                        Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 22.dp).padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text("选择澡堂", color = tokens.textSecondary, fontSize = 12.sp)
                        GlassPressable(
                            onClick = { roomMenuExpanded = true },
                            enabled = !state.loading && state.rooms.isNotEmpty(),
                            material = GlassMaterial.EmbeddedControl,
                            cornerRadius = 16.dp,
                            modifier = Modifier.fillMaxWidth().height(48.dp),
                            contentPadding = PaddingValues(horizontal = 14.dp),
                            contentAlignment = Alignment.CenterStart,
                        ) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(
                                    text = selectedRoom?.let { "${it.areaName}-${it.bathroomName}" }
                                        ?: when {
                                            state.roomsLoading -> "正在加载浴室列表…"
                                            else -> "请选择澡堂"
                                        },
                                    color = if (selectedRoom != null) tokens.textPrimary else tokens.textSecondary,
                                    fontSize = 14.sp,
                                    modifier = Modifier.weight(1f),
                                )
                                Icon(
                                    Icons.Outlined.KeyboardArrowDown,
                                    contentDescription = null,
                                    tint = tokens.textSecondary,
                                    modifier = Modifier.size(20.dp),
                                )
                            }
                        }
                        Row(
                            Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text("热水供应时间", color = tokens.textSecondary, fontSize = 13.sp, modifier = Modifier.weight(1f))
                            Text("全天", color = tokens.textPrimary, fontSize = 13.sp)
                        }
                        Text(
                            "温馨提示：如未搜到对应楼层设备，请切换项目进行搜索。",
                            color = tokens.textTertiary,
                            fontSize = 12.sp,
                        )
                    }
                    FilterMenu(
                        expanded = roomMenuExpanded,
                        onDismiss = { roomMenuExpanded = false },
                        options = state.rooms,
                        label = { "${it.areaName}-${it.bathroomName}".trimStart('-') },
                        onSelected = { room ->
                            roomMenuExpanded = false
                            onSelectRoom(room.bathroomId)
                        },
                    )
                }
            }

            // 楼层选择（下拉，选中后与首页共享）
            item {
                Box {
                    Column(
                        Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 22.dp).padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text("选择楼层", color = tokens.textSecondary, fontSize = 12.sp)
                        GlassPressable(
                            onClick = { floorMenuExpanded = true },
                            enabled = allFloors.isNotEmpty(),
                            material = GlassMaterial.EmbeddedControl,
                            cornerRadius = 16.dp,
                            modifier = Modifier.fillMaxWidth().height(48.dp),
                            contentPadding = PaddingValues(horizontal = 14.dp),
                            contentAlignment = Alignment.CenterStart,
                        ) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(
                                    text = when {
                                        allFloors.isEmpty() -> if (state.rankLoading) "正在加载楼层…" else "请先选择澡堂"
                                        selectedFloor == null -> "全部楼层"
                                        else -> "${selectedFloor}层"
                                    },
                                    color = if (selectedFloor != null) tokens.textPrimary else tokens.textSecondary,
                                    fontSize = 14.sp,
                                    modifier = Modifier.weight(1f),
                                )
                                Icon(
                                    Icons.Outlined.KeyboardArrowDown,
                                    contentDescription = null,
                                    tint = tokens.textSecondary,
                                    modifier = Modifier.size(20.dp),
                                )
                            }
                        }
                    }
                    FilterMenu(
                        expanded = floorMenuExpanded,
                        onDismiss = { floorMenuExpanded = false },
                        options = listOf<Int?>(null) + allFloors.map { it as Int? },
                        label = { floor -> floor?.let { "${it}层" } ?: "全部楼层" },
                        onSelected = { floor ->
                            floorMenuExpanded = false
                            onSelectFloor(floor)
                        },
                    )
                }
            }

            state.roomsError?.let { error ->
                item {
                    Column(
                        Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 22.dp).padding(18.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Text(error, color = tokens.accentError, fontSize = 13.sp)
                        GlassButton("重试", { onLoad(true) }, modifier = Modifier.fillMaxWidth())
                    }
                }
            }

            // 统计条 + 刷新
            item {
                val rank = shownRank
                Row(
                    Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 22.dp).padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        if (rank != null) {
                            Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                                StatChip("空闲 ${rank.spareNumber} 台", tokens.accentSuccess)
                                StatChip("已预约排队 ${rank.bookingNumber}", tokens.accentWarning)
                                StatChip("使用中 ${rank.usingNumber} 台", tokens.textSecondary)
                            }
                            state.updatedAtMillis?.let { millis ->
                                val text = DateTimeFormatter.ofPattern("HH:mm:ss")
                                    .withZone(ZoneId.systemDefault())
                                    .format(Instant.ofEpochMilli(millis))
                                Text("更新于 $text", color = tokens.textTertiary, fontSize = 12.sp)
                            }
                        } else if (state.rankLoading) {
                            Text("正在加载设备状态…", color = tokens.textSecondary, fontSize = 13.sp)
                        } else {
                            Text("选择澡堂后点击刷新查看设备状态", color = tokens.textTertiary, fontSize = 13.sp)
                        }
                    }
                    GlassPressable(
                        onClick = onRefresh,
                        enabled = !state.loading && state.selectedBathroomId != null,
                        material = GlassMaterial.EmbeddedControl,
                        cornerRadius = 16.dp,
                        modifier = Modifier.size(44.dp).semantics { contentDescription = "刷新设备状态" },
                    ) {
                        Icon(Icons.Outlined.Refresh, null, tint = tokens.textPrimary, modifier = Modifier.size(20.dp))
                    }
                }
            }

            state.rankError?.let { error ->
                item {
                    Column(
                        Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 22.dp).padding(18.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Text(error, color = tokens.accentError, fontSize = 13.sp)
                        GlassButton("重试", { onRefresh() }, modifier = Modifier.fillMaxWidth())
                    }
                }
            }

            shownRank?.let { rank ->
                if (rank.devices.isEmpty()) {
                    item {
                        Text("该楼层暂无设备数据", color = tokens.textSecondary, fontSize = 13.sp)
                    }
                } else {
                    item {
                        Column(
                            Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 22.dp).padding(14.dp),
                        ) {
                            DeviceGrid(rank.devices)
                        }
                    }
                }
            }

            item { Spacer(Modifier.height(24.dp)) }
        }
    }
}

@Composable
private fun StatChip(text: String, color: androidx.compose.ui.graphics.Color) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(8.dp).background(color, CircleShape))
        Spacer(Modifier.width(5.dp))
        Text(text, color = color, fontSize = 12.sp, fontWeight = FontWeight.Medium)
    }
}

/** Small 4-column device grid shared by the bath page and the home card. */
@Composable
internal fun BathDeviceGrid(devices: List<BathDevice>, modifier: Modifier = Modifier) {
    DeviceGrid(devices, modifier)
}

@Composable
private fun DeviceGrid(devices: List<BathDevice>, modifier: Modifier = Modifier) {
    val tokens = LocalGlassTokens.current
    Column(modifier, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        devices.chunked(4).forEach { row ->
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                row.forEach { device ->
                    val inUse = device.inUse
                    // 空闲：实心亮蓝圆 + 白色图标，颜色凸显；使用中：灰色圆 + 灰图标，弱化显示
                    val circle = if (inUse) tokens.textTertiary.copy(alpha = 0.22f) else tokens.accentPrimary
                    val tint = if (inUse) tokens.textTertiary else Color.White
                    Column(
                        modifier = Modifier.weight(1f),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Box(
                            modifier = Modifier.size(52.dp).background(circle, CircleShape),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(
                                Icons.Outlined.Shower,
                                contentDescription = if (inUse) "使用中" else "空闲",
                                tint = tint,
                                modifier = Modifier.size(24.dp),
                            )
                        }
                        Text(device.deviceName, color = tokens.textPrimary, fontSize = 13.sp)
                        Text(
                            text = if (inUse) "使用中" else "空闲",
                            color = if (inUse) tokens.textTertiary else tokens.accentPrimary,
                            fontSize = 10.sp,
                            fontWeight = if (inUse) FontWeight.Normal else FontWeight.Bold,
                        )
                    }
                }
                repeat(4 - row.size) {
                    Spacer(Modifier.weight(1f))
                }
            }
        }
    }
}
