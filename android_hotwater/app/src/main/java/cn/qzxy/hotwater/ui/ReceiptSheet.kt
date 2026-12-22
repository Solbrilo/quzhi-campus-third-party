package cn.qzxy.hotwater.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.qzxy.hotwater.CloseBalance
import cn.qzxy.hotwater.MainViewModel
import cn.qzxy.hotwater.ServerBill
import cn.qzxy.hotwater.designsystem.theme.*

@Composable
internal fun ReceiptSheet(receipt: CloseBalance, vm: MainViewModel, dismiss: () -> Unit) {
    val tokens = LocalGlassTokens.current
    var bill by remember(receipt) { mutableStateOf<ServerBill?>(null) }
    var loading by remember { mutableStateOf(true) }
    var attempt by remember { mutableIntStateOf(0) }
    LaunchedEffect(receipt, attempt) {
        loading = true
        bill = vm.receiptBill(receipt)
        loading = false
    }
    HalfPageSheet("本次用水", dismiss) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState())
            .glassMaterial(GlassMaterial.Panel, 24.dp).padding(18.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Text("本次扣款", color = tokens.textSecondary)
            Text(bill?.amountMilliYuan?.takeIf { it > 0 }?.let(::formatBillAmount) ?: receipt.charge.orEmpty(),
                color = tokens.accentPrimary, fontSize = 34.sp, fontWeight = FontWeight.Bold)
            Text("用水时长    " + (receipt.duration ?: "暂无记录"))
            val volume = bill?.waterMilliLiters
            Text("用水量    " + when {
                volume != null -> formatWaterVolume(volume)
                loading -> "正在查询…"
                bill == null -> "账单待同步"
                else -> "学校未提供"
            })
            bill?.consumeDate?.takeIf { it.isNotBlank() }?.let { Text(it, color = tokens.textSecondary) }
            if (!loading && bill == null) TextButton({ attempt++ }) { Text("重新查询账单") }
        }
    }
}
