package cn.qzxy.hotwater

/** Transient dashboard state. The rolling digits are never used as a wallet value. */
data class CloseBalance(
    val previousLabel: String,
    val historyId: Long? = null,
    val charge: String? = null,
    val confirmedAt: Long? = null,
    val orderNo: String? = null,
    val duration: String? = null,
    val startedAt: Long? = null,
) {
    fun reconcile(
        snapshot: DashboardSnapshot,
        pending: List<PendingSettlement>,
        history: () -> List<OperationHistory>,
    ): CloseBalance? {
        if (snapshot.hasCachedOrder || historyId == null) return null
        if (charge != null) return takeIf {
            confirmedAt != null && System.nanoTime() - confirmedAt < RECEIPT_DURATION_MS * 1_000_000L
        }
        if (snapshot.balanceYuan == null || pending.any { it.historyId == historyId }) return this
        val bill = history().firstOrNull {
            it.id == historyId && it.type == OperationHistory.OperationType.CLOSE && it.success
        }
        // The settlement is no longer pending. If local history was cleared, keep the real
        // wallet value without inventing a charge or leaving the animation running forever.
        val amount = bill?.getConsumptionAmountLabel() ?: return null
        return copy(charge = amount, confirmedAt = System.nanoTime(),
            duration = bill.getUsageDurationLabel(), startedAt = bill.usageStartedAtMillis)
    }

    companion object {
        const val RECEIPT_DURATION_MS = 4_500L
    }
}
