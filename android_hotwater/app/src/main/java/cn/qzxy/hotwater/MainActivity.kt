package cn.qzxy.hotwater

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import com.alipay.sdk.app.PayTask
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import cn.qzxy.hotwater.designsystem.theme.DEFAULT_GLASS_INTENSITY
import cn.qzxy.hotwater.designsystem.theme.GlassIntensityPreferences
import cn.qzxy.hotwater.designsystem.theme.GlassTheme
import cn.qzxy.hotwater.designsystem.theme.ThemePalette
import cn.qzxy.hotwater.designsystem.theme.ThemeMode
import cn.qzxy.hotwater.designsystem.theme.ThemeModePreferences
import cn.qzxy.hotwater.designsystem.theme.ThemePalettePreferences
import cn.qzxy.hotwater.designsystem.theme.StartupTheme
import cn.qzxy.hotwater.designsystem.theme.sanitizeGlassIntensity
import cn.qzxy.hotwater.ui.HotWaterRoot

class MainActivity : ComponentActivity() {
    private val viewModel: MainViewModel by viewModels()
    private lateinit var updateManager: AppUpdateManager
    private lateinit var onboardingPreferences: OnboardingPreferences
    private var onboardingRequired by mutableStateOf(false)
    private var introductionKind by mutableStateOf(InstallationIntroduction.NONE)
    private var themePalette by mutableStateOf(ThemePalette.SKY)
    private var themeMode by mutableStateOf(ThemeMode.SYSTEM)
    private var glassIntensity by mutableFloatStateOf(DEFAULT_GLASS_INTENSITY)
    private var notificationPermissionRequested = false
    private var pendingOpenRequested = false
    private var pendingOpenAction: (() -> Unit)? = null

    private val notificationPermissionLauncher =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            val action = pendingOpenAction
            val shouldOpen = pendingOpenRequested
            pendingOpenAction = null
            pendingOpenRequested = false
            if (!granted && shouldOpen) {
                Toast.makeText(
                    this,
                    "未授予通知权限，热水可继续开启，但无法显示实况窗。请在系统通知设置中开启后重试。",
                    Toast.LENGTH_LONG,
                ).show()
            } else if (granted && shouldOpen) {
                notifyLiveUpdateFallbackIfNeeded()
            }
            action?.invoke()
            if (action == null && shouldOpen) viewModel.toggleWhenIdle()
        }

    private val exportConfigLauncher = registerForActivityResult(
        ActivityResultContracts.CreateDocument("application/json"),
    ) { uri ->
        uri?.let { exportConfigToUri(it) }
    }

    private val importConfigLauncher = registerForActivityResult(
        ActivityResultContracts.OpenDocument(),
    ) { uri ->
        uri?.let { importConfigFromUri(it) }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        themePalette = ThemePalettePreferences.read(this)
        themeMode = ThemeModePreferences.read(this)
        setTheme(StartupTheme.resource(themePalette, themeMode))
        super.onCreate(savedInstanceState)
        StartupTheme.sync(this, themePalette, themeMode)
        notificationPermissionRequested =
            savedInstanceState?.getBoolean(STATE_PERMISSION_REQUESTED) ?: false
        pendingOpenRequested = savedInstanceState?.getBoolean(STATE_PENDING_OPEN) ?: false
        enableEdgeToEdge()
        updateManager = AppUpdateManager(applicationContext)
        onboardingPreferences = OnboardingPreferences(applicationContext)
        introductionKind = onboardingPreferences.introductionForCurrentVersion()
        onboardingRequired = introductionKind != InstallationIntroduction.NONE
        glassIntensity = if (savedInstanceState?.containsKey(STATE_GLASS_INTENSITY) == true) {
            sanitizeGlassIntensity(savedInstanceState.getFloat(STATE_GLASS_INTENSITY))
        } else {
            GlassIntensityPreferences.read(this)
        }

        setContent {
            GlassTheme(
                palette = themePalette,
                themeMode = themeMode,
                glassIntensity = glassIntensity,
            ) {
                HotWaterRoot(
                    viewModel = viewModel,
                    updateManager = updateManager,
                    onboardingRequired = onboardingRequired,
                    isUpgradeIntroduction = introductionKind == InstallationIntroduction.UPDATE,
                    onOnboardingCompleted = {
                        onboardingPreferences.markCurrentVersionCompleted()
                        onboardingRequired = false
                    },
                    themePalette = themePalette,
                    onThemePaletteChange = { next ->
                        themePalette = next
                        ThemePalettePreferences.write(this, next)
                        StartupTheme.sync(this, next, themeMode)
                    },
                    themeMode = themeMode,
                    onThemeModeChange = { nextMode ->
                        if (themeMode != nextMode) {
                            themeMode = nextMode
                            ThemeModePreferences.write(this, nextMode)
                            StartupTheme.sync(this, themePalette, nextMode)
                        }
                    },
                    glassIntensity = glassIntensity,
                    onGlassIntensityChange = { nextIntensity ->
                        glassIntensity = sanitizeGlassIntensity(nextIntensity)
                    },
                    onGlassIntensityChangeFinished = {
                        GlassIntensityPreferences.write(this, glassIntensity)
                    },
                    onResetGlassIntensity = {
                        glassIntensity = DEFAULT_GLASS_INTENSITY
                        GlassIntensityPreferences.write(this, glassIntensity)
                    },
                    onExportConfig = { exportConfig() },
                    onImportConfig = { importConfig() },
                    onPayWithAlipay = ::payWithAlipay,
                    onRequestNotificationPermission = { action ->
                        requestNotificationPermissionThen(action)
                    },
                    onClearAllUserData = { clearAllUserData() },
                )
            }
        }

        viewModel.initialize()
        if (savedInstanceState == null) handleWidgetShortcut(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleWidgetShortcut(intent)
    }

    private fun handleWidgetShortcut(intent: Intent) {
        WidgetShortcut.from(this, intent)?.let { viewModel.widgetShortcut.value = it }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putBoolean(STATE_PERMISSION_REQUESTED, notificationPermissionRequested)
        outState.putBoolean(STATE_PENDING_OPEN, pendingOpenRequested)
        outState.putFloat(STATE_GLASS_INTENSITY, glassIntensity)
        super.onSaveInstanceState(outState)
    }

    override fun onResume() {
        super.onResume()
        viewModel.onAppForegrounded()
        lifecycleScope.launch(Dispatchers.IO) { AnonymousActivity.recordOpen(applicationContext) }
    }

    override fun onStop() {
        viewModel.onAppBackgrounded()
        super.onStop()
    }

    private fun requestNotificationPermissionThen(action: () -> Unit) {
        if (listOf(FeedbackOption.OPEN_NOTIFICATION, FeedbackOption.CLOSE_NOTIFICATION, FeedbackOption.LIVE_NOTIFICATION)
                .none { FeedbackPreferences.enabled(this, it) }) {
            action()
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
                pendingOpenRequested = false
                pendingOpenAction = null
                notifyLiveUpdateFallbackIfNeeded()
                action()
            } else if (!notificationPermissionRequested) {
                notificationPermissionRequested = true
                pendingOpenRequested = true
                pendingOpenAction = action
                notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
            } else {
                pendingOpenRequested = false
                pendingOpenAction = null
                Toast.makeText(
                    this,
                    "通知权限未开启，热水可继续开启，但无法显示实况窗。请在系统通知设置中开启后重试。",
                    Toast.LENGTH_LONG,
                ).show()
                action()
            }
        } else {
            pendingOpenRequested = false
            pendingOpenAction = null
            notifyLiveUpdateFallbackIfNeeded()
            action()
        }
    }

    private fun notifyLiveUpdateFallbackIfNeeded() {
        if (!FeedbackPreferences.enabled(this, FeedbackOption.LIVE_NOTIFICATION) ||
            !FeedbackPreferences.enabled(this, FeedbackOption.PROMOTED_NOTIFICATION)) return
        val message = when {
            Build.VERSION.SDK_INT < 36 -> "当前 Android 版本不支持实况窗，已使用常驻计时通知。"
            !NotificationHelper.canPostPromotedNotifications(this) ->
                "系统未允许实况通知提升，已使用常驻计时通知。请在系统通知设置中开启实况通知。"
            else -> null
        } ?: return
        Toast.makeText(this, message, Toast.LENGTH_LONG).show()
    }

    private fun payWithAlipay(requestId: Long) {
        val orderInfo = viewModel.claimRechargePayment(requestId) ?: return
        // Activity lifetime, not sheet recomposition or ON_STOP, owns the blocking SDK call.
        lifecycleScope.launch {
            var result = AlipayResult.UNKNOWN
            try {
                result = withContext(Dispatchers.IO) {
                    AlipayResult.fromCode(PayTask(this@MainActivity).payV2(orderInfo, true)?.get("resultStatus"))
                }
            } catch (_: Exception) {
                // A cancelled host or uncertain SDK outcome must never be reported as a failed payment.
            } finally {
                viewModel.completeRechargePayment(requestId, result)
            }
        }
    }

    private fun exportConfig() {
        val config = viewModel.getConfig()
        val validationError = HotWaterConfigManager.validateConfig(config)
        if (validationError != null) {
            viewModel.reportFeedback(
                FeedbackEvent.FeedbackType.WARNING,
                "配置不完整，暂时无法导出",
            )
            return
        }

        val fileName = HotWaterConfigManager.generateExportFileName()
        exportConfigLauncher.launch(fileName)
    }

    private fun exportConfigToUri(uri: android.net.Uri) {
        val config = viewModel.getConfig()
        HotWaterConfigManager.writeConfigToUri(this, uri, config)
            .onSuccess {
                viewModel.reportFeedback(FeedbackEvent.FeedbackType.SUCCESS, "配置已导出")
            }
            .onFailure { error ->
                viewModel.reportFeedback(
                    FeedbackEvent.FeedbackType.ERROR,
                    error.message ?: "导出配置失败",
                )
            }
    }

    private fun importConfig() {
        importConfigLauncher.launch(arrayOf("application/json"))
    }

    private fun importConfigFromUri(uri: android.net.Uri) {
        val result = HotWaterConfigManager.readConfigFromUri(this, uri)
        result.onSuccess { config ->
            val validationError = HotWaterConfigManager.validateConfig(config)
            if (validationError == null) {
                viewModel.saveConfig(config)
            } else {
                viewModel.reportFeedback(FeedbackEvent.FeedbackType.ERROR, validationError)
            }
        }.onFailure { error ->
            viewModel.reportFeedback(
                FeedbackEvent.FeedbackType.ERROR,
                error.message ?: "导入配置失败",
            )
        }
    }

    private fun clearAllUserData() {
        val activityCleared = AnonymousActivity.clear(applicationContext)
        val cleared = viewModel.clearAllUserData() && activityCleared
        onboardingPreferences.clear()
        ThemeModePreferences.clear(this)
        cn.qzxy.hotwater.designsystem.theme.CustomThemePreferences.imageFile(this).delete()
        FeedbackPreferences.clear(this)
        getSharedPreferences("hotwater_update_preferences", MODE_PRIVATE).edit().clear().apply()
        themePalette = ThemePalette.SKY
        themeMode = ThemeMode.SYSTEM
        StartupTheme.sync(this, themePalette, themeMode)
        glassIntensity = DEFAULT_GLASS_INTENSITY
        onboardingRequired = true
        introductionKind = InstallationIntroduction.FIRST_INSTALL
        pendingOpenRequested = false
        pendingOpenAction = null
        Toast.makeText(
            this,
            if (cleared) "已清空所有信息，请重新配置。" else "未能完整清空本机信息，请重试。",
            Toast.LENGTH_SHORT,
        ).show()
    }

    companion object {
        private const val STATE_PENDING_OPEN = "pending_open_after_notification_permission"
        private const val STATE_PERMISSION_REQUESTED = "notification_permission_requested"
        private const val STATE_GLASS_INTENSITY = "glass_intensity"
    }
}
