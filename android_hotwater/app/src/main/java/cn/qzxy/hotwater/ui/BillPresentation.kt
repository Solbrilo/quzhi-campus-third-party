package cn.qzxy.hotwater.ui

import cn.qzxy.hotwater.ServerBill
import java.math.BigDecimal
import java.math.RoundingMode

internal val DEFAULT_WATER_PRICE = BigDecimal("0.027")
private val pricePattern = Regex("""(?:[0-9]{1,6}(?:[.][0-9]{1,6})?|[.][0-9]{1,6})""")

internal fun parseWaterPrice(input: String): BigDecimal? {
    val value = input.trim()
    if (!pricePattern.matches(value)) return null
    return value.toBigDecimalOrNull()?.takeIf { it.signum() > 0 }?.stripTrailingZeros()
}

internal enum class BillScope {
    YEAR,
    MONTH,
}

internal enum class BillGrouping {
    YEAR,
    MONTH,
}

internal data class BillEntry(
    val bill: ServerBill,
    val endedAtMillis: Long,
    val year: Int,
    val month: Int,
)

internal data class BillSummary(
    val recordCount: Int,
    val settledCount: Int,
    val pendingCount: Int,
    val totalMilliYuan: Long,
    val totalWaterMilliLiters: Long,
    val waterRecordCount: Int,
    val estimatedWaterRecordCount: Int,
)

internal data class BillWaterVolume(
    val milliLiters: Long,
    val estimated: Boolean,
)

internal data class BillGroup(
    val key: String,
    val label: String,
    val entries: List<BillEntry>,
    val summary: BillSummary,
)

internal fun buildBillEntries(bills: List<ServerBill>): List<BillEntry> = bills
    .distinctBy { it.id }
    .map { BillEntry(it, it.timestamp ?: 0L, it.period.year, it.period.monthValue) }
    .sortedWith(compareByDescending<BillEntry> { it.year }.thenByDescending { it.month }.thenByDescending { it.endedAtMillis })

internal fun filterBillEntries(
    entries: List<BillEntry>,
    scope: BillScope,
    year: Int?,
    month: Int,
): List<BillEntry> {
    val selectedYear = year ?: return emptyList()
    return entries.filter { entry ->
        entry.year == selectedYear &&
            (scope != BillScope.MONTH || entry.month == month)
    }
}

internal fun groupBillEntries(
    entries: List<BillEntry>,
    grouping: BillGrouping,
    price: BigDecimal = DEFAULT_WATER_PRICE,
): List<BillGroup> {
    val groups = linkedMapOf<String, MutableList<BillEntry>>()
    entries.forEach { entry ->
        val key = when (grouping) {
            BillGrouping.YEAR -> "year:${entry.year}"
            BillGrouping.MONTH -> "month:${entry.year}-${entry.month.toString().padStart(2, '0')}"
        }
        groups.getOrPut(key) { mutableListOf() }.add(entry)
    }
    return groups.map { (key, groupEntries) ->
        val first = groupEntries.first()
        BillGroup(
            key = key,
            label = when (grouping) {
                BillGrouping.YEAR -> "${first.year}年"
                BillGrouping.MONTH -> "${first.year}年${first.month}月"
            },
            entries = groupEntries,
            summary = summarizeBillEntries(groupEntries, price),
        )
    }
}

internal fun summarizeBillEntries(entries: List<BillEntry>, price: BigDecimal = DEFAULT_WATER_PRICE): BillSummary {
    var settledCount = 0
    var pendingCount = 0
    var totalMilliYuan = 0L
    var totalWaterMilliLiters = 0L
    var waterRecordCount = 0
    var estimatedWaterRecordCount = 0
    var estimatedAmount = 0L

    entries.forEach { entry ->
        val milliYuan = entry.bill.amountMilliYuan
            ?.takeIf { it >= 0L }
        if (milliYuan == null) {
            pendingCount += 1
        } else {
            settledCount += 1
            totalMilliYuan = saturatingAdd(totalMilliYuan, milliYuan)
        }
        val measured = entry.bill.waterMilliLiters?.takeIf { it >= 0L }
        if (measured != null) {
            waterRecordCount++
            totalWaterMilliLiters = saturatingAdd(totalWaterMilliLiters, measured)
        } else if (milliYuan != null) {
            estimatedAmount = saturatingAdd(estimatedAmount, milliYuan)
            estimatedWaterRecordCount++
        }
    }
    // Round only once per summary, even when the price yields fractional milliliters.
    estimateWaterMilliLiters(estimatedAmount, price)?.let {
        totalWaterMilliLiters = saturatingAdd(totalWaterMilliLiters, it)
        waterRecordCount += estimatedWaterRecordCount
    } ?: run { estimatedWaterRecordCount = 0 }

    return BillSummary(
        recordCount = entries.size,
        settledCount = settledCount,
        pendingCount = pendingCount,
        totalMilliYuan = totalMilliYuan,
        totalWaterMilliLiters = totalWaterMilliLiters,
        waterRecordCount = waterRecordCount,
        estimatedWaterRecordCount = estimatedWaterRecordCount,
    )
}

/** milli-yuan / (yuan per liter) gives milliliters. */
internal fun estimateWaterMilliLiters(amountMilliYuan: Long, price: BigDecimal = DEFAULT_WATER_PRICE): Long? {
    if (amountMilliYuan < 0L || price.signum() <= 0) return null
    return runCatching {
        BigDecimal.valueOf(amountMilliYuan)
            .divide(price, 0, RoundingMode.HALF_UP)
            .longValueExact()
    }.getOrNull()
}

internal fun billWaterVolume(bill: ServerBill, price: BigDecimal = DEFAULT_WATER_PRICE): BillWaterVolume? =
    bill.waterMilliLiters?.takeIf { it >= 0L }?.let { BillWaterVolume(it, estimated = false) }
        ?: bill.amountMilliYuan?.let { estimateWaterMilliLiters(it, price) }?.let {
            BillWaterVolume(it, estimated = true)
        }

internal fun formatWaterVolume(milliLiters: Long): String =
    BigDecimal.valueOf(milliLiters, 3).stripTrailingZeros().toPlainString() + " L"

internal fun formatBillAmount(totalMilliYuan: Long): String {
    return if (totalMilliYuan in 1L..9L) {
        "< ¥0.01"
    } else {
        val yuan = BigDecimal.valueOf(totalMilliYuan)
            .movePointLeft(3)
            .setScale(2, RoundingMode.HALF_UP)
        "¥$yuan"
    }
}

private fun saturatingAdd(left: Long, right: Long): Long {
    return if (right > 0L && left > Long.MAX_VALUE - right) Long.MAX_VALUE else left + right
}

/** Keep a year change from selecting a future month with no possible records. */
internal fun clampBillPeriod(period: java.time.YearMonth, today: java.time.YearMonth): java.time.YearMonth =
    period.coerceIn(java.time.YearMonth.of(2010, 1), today)
