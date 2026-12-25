package cn.qzxy.hotwater

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import androidx.annotation.LayoutRes

internal enum class WidgetShortcut {
    CODE, BATH, WALLET;

    fun pendingIntent(context: Context): PendingIntent {
        // Only the destination crosses the launcher boundary. No code or account identifiers.
        val intent = Intent(name).setComponent(component(context))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(context, 0, intent, PendingIntent.FLAG_IMMUTABLE)
    }

    companion object {
        private fun component(context: Context) = ComponentName(context, "cn.qzxy.hotwater.WidgetShortcutActivity")

        fun from(context: Context, intent: Intent): WidgetShortcut? {
            if (intent.component != component(context) ||
                intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
            return entries.firstOrNull { it.name == intent.action }
        }
    }
}

class UseCodeMiniWidgetProvider : UseCodeWidgetProvider(R.layout.widget_code_mini)
class UseCodeDuoWidgetProvider : UseCodeWidgetProvider(R.layout.widget_code_duo)
class UseCodeWalletWidgetProvider : UseCodeWidgetProvider(R.layout.widget_code_wallet)

abstract class UseCodeWidgetProvider(@LayoutRes private val layout: Int) : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        val balance = if (layout == R.layout.widget_code_wallet) walletBalance(HotWaterConfigStore(context)) else null
        manager.updateAppWidget(appWidgetIds, views(context, layout, balance))
    }

    companion object {
        private fun walletBalance(store: HotWaterConfigStore): String? =
            if (store.loadConfig().hasAccount() && !store.requiresReauthentication())
                store.loadWidgetBalance().takeIf { it.toDoubleOrNull()?.isFinite() == true }
            else null

        internal fun updateWallet(context: Context, manager: AppWidgetManager, store: HotWaterConfigStore) {
            val ids = manager.getAppWidgetIds(ComponentName(context, UseCodeWalletWidgetProvider::class.java))
            if (ids.isNotEmpty()) {
                manager.updateAppWidget(ids, views(context, R.layout.widget_code_wallet, walletBalance(store)))
            }
        }

        internal fun views(context: Context, @LayoutRes layout: Int, balance: String?): RemoteViews =
            RemoteViews(context.packageName, layout).apply {
                setOnClickPendingIntent(R.id.widget_view_code, WidgetShortcut.CODE.pendingIntent(context))
                if (layout != R.layout.widget_code_mini) {
                    setOnClickPendingIntent(R.id.widget_view_bath, WidgetShortcut.BATH.pendingIntent(context))
                }
                if (layout == R.layout.widget_code_wallet) {
                    setOnClickPendingIntent(R.id.widget_view_wallet, WidgetShortcut.WALLET.pendingIntent(context))
                    setTextViewText(R.id.widget_code_amount,
                        if (balance == null) context.getString(R.string.widget_code_unknown)
                        else context.getString(R.string.widget_code_amount, balance))
                }
            }
    }
}
