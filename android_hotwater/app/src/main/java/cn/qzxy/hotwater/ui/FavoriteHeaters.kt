package cn.qzxy.hotwater.ui

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cn.qzxy.hotwater.MainViewModel
import cn.qzxy.hotwater.designsystem.component.GlassPressable
import cn.qzxy.hotwater.designsystem.theme.*

@Composable
internal fun FavoriteHeaters(vm: MainViewModel, current: String, enabled: Boolean, dismiss: () -> Unit) {
    val t = LocalGlassTokens.current
    val favorites by vm.favorites.collectAsStateWithLifecycle()
    val snapshot by vm.snapshot.collectAsStateWithLifecycle()
    val save by vm.snCodeSaveState.collectAsStateWithLifecycle()
    var editing by remember { mutableStateOf<String?>(null) }
    var switching by remember { mutableStateOf<String?>(null) }
    if (current.isBlank() && favorites.isEmpty()) return
    LaunchedEffect(save, switching) {
        if (switching != null && save.snCode == switching && save.success) {
            vm.clearSnCodeSaveState()
            dismiss()
        }
    }
    FavoriteHeaterCard(current, favorites, enabled,
        error = save.message.takeIf { switching != null && !save.success },
        onEdit = { editing = it },
        onSwitch = { sn ->
            vm.clearSnCodeSaveState()
            switching = sn
            vm.saveSnCode(sn)
        },
    )
    editing?.let { sn ->
        var name by remember(sn) { mutableStateOf((favorites[sn] ?: snapshot?.deviceName.orEmpty()).take(24)) }
        AlertDialog(onDismissRequest = { editing = null }, containerColor = t.fallbackSurface,
            title = { Text(if (sn in favorites) "编辑常用设备" else "收藏当前设备") },
            text = {
                Column {
                    OutlinedTextField(name, { if (it.length <= 24) name = it }, singleLine = true,
                        label = { Text("设备别名") })
                    Text("设备尾号 " + sn.takeLast(4), color = t.textSecondary, fontSize = 13.sp)
                    if (sn in favorites) TextButton({ vm.editFavorite(sn, null); editing = null }, enabled = enabled) {
                        Text("取消收藏", color = t.accentError)
                    }
                }
            },
            confirmButton = { TextButton({ vm.editFavorite(sn, name); editing = null }, enabled = enabled && name.isNotBlank()) { Text("保存") } },
            dismissButton = { TextButton({ editing = null }) { Text("取消") } })
    }
}

@Composable
internal fun FavoriteHeaterCard(
    current: String, favorites: Map<String, String>, enabled: Boolean,
    error: String?, onEdit: (String) -> Unit, onSwitch: (String) -> Unit,
) {
    val t = LocalGlassTokens.current
    Column(Modifier.fillMaxWidth().glassMaterial(GlassMaterial.Panel, 24.dp).padding(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("常用设备", Modifier.weight(1f), color = t.textPrimary, fontSize = 16.sp, fontWeight = FontWeight.Medium)
            if (current.isNotBlank() && current !in favorites) TextButton({ onEdit(current) }, enabled = enabled) {
                Text("收藏当前设备", color = t.accentPrimary)
            }
        }
        favorites.forEach { (sn, label) ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                GlassPressable({ onSwitch(sn) }, Modifier.weight(1f).heightIn(min = 56.dp), material = null, enabled = enabled && sn != current,
                    contentAlignment = Alignment.CenterStart) {
                    Column {
                        Text(label, color = t.textPrimary, fontSize = 15.sp)
                        Text((if (sn == current) "当前设备" else "切换到此设备") + " · " + sn.takeLast(4),
                            color = t.textSecondary, fontSize = 12.sp)
                    }
                }
                IconButton({ onEdit(sn) }, enabled = enabled) {
                    Icon(Icons.Outlined.Edit, "编辑$label", tint = t.accentPrimary)
                }
            }
        }
        if (!error.isNullOrBlank())
            Text(error, color = t.accentError, fontSize = 13.sp)
    }
    Spacer(Modifier.height(12.dp))
}
