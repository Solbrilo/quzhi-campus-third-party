package cn.qzxy.hotwater

import org.junit.Assert.*
import org.junit.Test

class CloseBalanceTest {
    private val waiting = CloseBalance("21.80", historyId = 42)
    private val snapshot = DashboardSnapshot(25.56, "25.56", "", "", "", "", null, false)
    private val bill = OperationHistory(id = 42, type = OperationHistory.OperationType.CLOSE,
        success = true, message = "", consumptionYuan = 1.24)

    @Test fun waitForThisBillAndTheSettledWallet() {
        val pending = PendingSettlement(42, "example", 42, null, null, null, null, null, 1.24, false)
        assertSame(waiting, waiting.reconcile(snapshot, listOf(pending)) { listOf(bill) })
        assertSame(waiting, waiting.reconcile(snapshot.copy(balanceYuan = null), emptyList()) { listOf(bill) })
        assertNull(waiting.reconcile(snapshot, emptyList()) { listOf(bill.copy(id = 41)) })
        assertEquals("¥1.24", waiting.reconcile(snapshot, emptyList()) { listOf(bill) }?.charge)
    }

    @Test fun staleReceiptDoesNotFollowANewOrder() {
        assertNull(waiting.reconcile(snapshot.copy(hasCachedOrder = true), emptyList()) { listOf(bill) })
        val settled = waiting.reconcile(snapshot, emptyList()) { listOf(bill.copy(consumptionYuan = 0.0)) }!!
        assertEquals("¥0.00", settled.charge)
        assertNull(settled.copy(confirmedAt = System.nanoTime() - 6_000_000_000L)
            .reconcile(snapshot, emptyList()) { listOf(bill) })
        assertSame(settled, settled.reconcile(snapshot, emptyList()) { error("already settled") })
    }
}
