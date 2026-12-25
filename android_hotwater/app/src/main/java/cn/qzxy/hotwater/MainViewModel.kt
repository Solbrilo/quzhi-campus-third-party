package cn.qzxy.hotwater

import android.app.Application
import android.content.ComponentName
import android.service.quicksettings.TileService
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.launch
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.withPermit

data class FeedbackEvent(
    val type: FeedbackType,
    val message: String,
    val id: Long = System.nanoTime(),
) {
    enum class FeedbackType {
        SUCCESS,
        ERROR,
        WARNING,
    }
}

data class QzxyLoginState(
    val loading: Boolean = false,
    val success: Boolean = false,
    val message: String = "",
)

data class SmsCodeState(
    val loading: Boolean = false,
    val sent: Boolean = false,
    val remainingSeconds: Int = 0,
    val message: String = "",
)

data class NearbyScanState(
    val scanning: Boolean = false,
    val message: String = "",
)

data class NearbyPairState(
    val loading: Boolean = false,
    val success: Boolean = false,
    val message: String = "",
)

data class SnCodeSaveState(
    val loading: Boolean = false,
    val success: Boolean = false,
    val snCode: String = "",
    val message: String = "",
)

class MainViewModel(application: Application) : AndroidViewModel(application) {
    private enum class BusyOwner {
        OPERATION,
        QZXY_LOGIN,
        SN_CODE_SAVE,
        NEARBY_PAIR,
        ACCOUNT,
    }

    private val store = HotWaterConfigStore(application)
    private val repository = HotWaterRepository(HotWaterApi(), store)
    private val qzxyLoginApi: QzxyLoginRemoteDataSource = QzxyLoginApi()
    private val billsController = ServerBillsController(viewModelScope, HotWaterApi()) { showCredentialExpiryPrompt() }
    val serverBills = billsController.state

    private fun clearBathWork() {
        bathController.clear()
        useCodeController.clear()
        accountBalanceJob?.cancel()
        walletConfig = null
        _favorites.value = store.favoriteHeaters
        _bathShortcut.value = store.bathShortcut
    }

    fun billWaterPrice(projectId: Int?): String = projectId?.let(store::billWaterPrice).orEmpty()

    fun saveBillWaterPrice(projectId: Int?, value: String): Boolean =
        projectId != null && store.saveBillWaterPrice(projectId, value)

    fun loadServerBills(query: BillQuery, force: Boolean = false) {
        if (store.requiresReauthentication()) {
            // Bills are a read-only surface. If the user already chose to skip the
            // expiry prompt to replace configuration, keep the bills page stable and
            // let its state explain why no request was made.
            showCredentialExpiryPrompt()
            return
        }
        billsController.load(store.loadConfig(), query, force)
    }

    private val messagePreferences = MessagePreferences(application)
    private val messagesController = ServerMessagesController(viewModelScope, HotWaterApi(), messagePreferences) {
        showCredentialExpiryPrompt()
    }
    val serverMessages = messagesController.state
    private val announcementsController = AnnouncementsController(application, viewModelScope)
    val systemAnnouncements = announcementsController.state
    val announcementResponse = announcementsController.response
    private var announcementPollingJob: Job? = null
    fun respondToAnnouncement(message: ServerMessage, option: String, text: String) = announcementsController.respond(message, option, text)

    fun loadMessages(announce: Boolean = false) {
        announcementsController.load(announce)
        if (store.requiresReauthentication()) return
        messagesController.load(store.loadConfig(), announce)
    }
    fun markMessageRead(message: ServerMessage) {
        if (message.systemNotice != null) announcementsController.markRead(message) else messagesController.markRead(message)
    }
    fun markAllMessagesRead() { messagesController.markAllRead(); announcementsController.markAllRead() }
    fun dismissMessageAnnouncement() { messagesController.dismissAnnouncement(); announcementsController.dismiss() }

    private val rechargeController = RechargeController(
        scope = viewModelScope, remote = HotWaterApi(), currentConfig = store::loadConfig,
        stateGeneration = store::loadStateGeneration, credentialsExpired = store::requiresReauthentication,
        onCredentialsExpired = { showCredentialExpiryPrompt() },
        onBalanceUpdated = { balance ->
            // Account-only query: recharge also works before a heater is bound and while it is busy.
            val snapshot = _snapshot.value ?: buildPlaceholderSnapshot(store.loadConfig())
            _snapshot.value = snapshot.copy(balanceYuan = balance, balanceLabel = "%.2f".format(java.util.Locale.CHINA, balance))
            _snapshot.value?.let { store.saveWidgetSnapshot(it, store.loadStateGeneration()) }
            HotWaterWidgetUi.updateAllWidgets(getApplication())
        },
    )
    val rechargeState = rechargeController.state
    fun openRecharge() = rechargeController.open()
    fun reloadRecharge() = rechargeController.load()
    fun selectRechargePackage(id: Long) = rechargeController.select(id)
    fun submitRecharge() = rechargeController.submit()
    fun claimRechargePayment(id: Long): String? = rechargeController.claimPayment(id)
    fun completeRechargePayment(id: Long, result: AlipayResult) = rechargeController.completePayment(id, result)
    fun closeRecharge() = rechargeController.close()
    fun refreshRechargeBalance() = rechargeController.refreshBalance()

    private val bathController = BathController(
        scope = viewModelScope,
        remote = HotWaterApi(),
        onCredentialExpired = { showCredentialExpiryPrompt() },
        preferredBathroomId = { store.bathroomId },
        onBathroomSelected = { store.bathroomId = it },
        preferredFloor = { store.bathFloor },
        onFloorSelected = { store.bathFloor = it },
    )
    val bathState = bathController.state

    private val useCodeController = UseCodeController(viewModelScope, HotWaterApi(), onCredentialExpired = { showCredentialExpiryPrompt() })
    val useCodeState = useCodeController.state

    /** Bath house status and use code only need a logged-in account, not a bound heater. */
    fun loadBathStatus(force: Boolean = false) {
        if (store.requiresReauthentication()) { showCredentialExpiryPrompt(); return }
        bathController.load(store.loadConfig(), force)
    }

    fun selectBathRoom(bathroomId: Int) {
        if (store.requiresReauthentication()) { showCredentialExpiryPrompt(); return }
        bathController.select(store.loadConfig(), bathroomId)
    }

    /** Local floor filter shared by the bath page and the home card; null means all floors. */
    fun selectBathFloor(floor: Int?) = bathController.selectFloor(floor)

    /** Re-fetches the selected bath house's devices; used by the home card's refresh button. */
    fun refreshSelectedBathRoom() {
        if (store.requiresReauthentication()) { showCredentialExpiryPrompt(); return }
        val config = store.loadConfig()
        val selected = bathController.state.value.selectedBathroomId
        if (selected != null && bathController.state.value.roomsLoaded) {
            bathController.select(config, selected)
        } else {
            bathController.load(config, force = true)
        }
    }

    internal val widgetShortcut = MutableStateFlow<WidgetShortcut?>(null)

    fun loadUseCode(force: Boolean = false) {
        if (store.requiresReauthentication()) { showCredentialExpiryPrompt(); return }
        useCodeController.load(store.loadConfig(), force)
    }

    fun generateUseCode() {
        if (store.requiresReauthentication()) { showCredentialExpiryPrompt(); return }
        useCodeController.generate(store.loadConfig())
    }

    fun claimUseCode() {
        if (store.requiresReauthentication()) { showCredentialExpiryPrompt(); return }
        useCodeController.claim(store.loadConfig())
    }

    fun updateUseCodeStatus(status: Int) {
        if (store.requiresReauthentication()) { showCredentialExpiryPrompt(); return }
        useCodeController.setStatus(store.loadConfig(), status)
    }

    fun discardUseCodeCandidate() = useCodeController.discardCandidate()

    private val _bathShortcut = MutableStateFlow(store.bathShortcut)
    val bathShortcut = _bathShortcut.asStateFlow()
    fun setBathShortcut(visible: Boolean) {
        store.bathShortcut = visible
        _bathShortcut.value = visible
    }

    private val _useCodeMode = MutableStateFlow(store.useCodeMode)
    val useCodeMode = _useCodeMode.asStateFlow()
    fun setUseCodeMode(selected: Boolean) {
        store.useCodeMode = selected
        _useCodeMode.value = selected
    }

    private val _favorites = MutableStateFlow(store.favoriteHeaters)
    val favorites = _favorites.asStateFlow()

    fun editFavorite(code: String, name: String?) {
        val config = store.loadConfig()
        if (!config.hasAccount() || store.requiresReauthentication() || _busy.value) return
        val existing = store.favoriteHeaters
        if (code != config.snCode && code !in existing) return
        if (QrCodeParser.normalizeSnCode(code) != code) return
        val next = if (name == null) existing - code else {
            val label = name.trim().take(24).ifBlank { return }
            existing + (code to label)
        }
        store.favoriteHeaters = next
        _favorites.value = next
        if (code == config.snCode) HotWaterWidgetUi.updateAllWidgets(getApplication())
    }

    private var accountBalanceJob: Job? = null
    private var walletConfig: HotWaterConfig? = null
    private fun refreshUnboundBalance(config: HotWaterConfig, announce: Boolean) {
        if (accountBalanceJob?.isActive == true && walletConfig == config) return
        accountBalanceJob?.cancel()
        walletConfig = config
        accountBalanceJob = viewModelScope.launch {
            try {
                val response = HotWaterApi().balance(config)
                if (config != store.loadConfig() || store.requiresReauthentication()) return@launch
                publishWallet(config, RechargeProtocol.balance(response))
            } catch (cancelled: CancellationException) { throw cancelled }
            catch (error: Exception) {
                if (config != store.loadConfig()) return@launch
                if (error is CredentialExpiredException) showCredentialExpiryPrompt()
                else if (announce) reportFeedback(FeedbackEvent.FeedbackType.WARNING, "余额刷新失败，请稍后重试")
            }
        }
    }

    private fun publishWallet(config: HotWaterConfig, value: Double) {
        if (!store.isConfigCurrent(config) || store.requiresReauthentication()) return
        val current = _snapshot.value ?: buildPlaceholderSnapshot(config)
        if (current.hasCachedOrder || current.closeBalance?.let { it.charge == null } == true ||
            store.loadPendingSettlements().isNotEmpty()) return
        val updated = current.copy(balanceYuan = value, balanceLabel = "%.2f".format(java.util.Locale.CHINA, value))
        _snapshot.value = updated
        // Code-only accounts have no heater operation to publish their wallet snapshot.
        if (!config.isComplete() && store.saveWidgetSnapshot(updated, store.loadStateGeneration())) {
            HotWaterWidgetUi.updateAllWidgets(getApplication())
        }
    }

    private val _accountProfile = MutableStateFlow(AccountProfile())
    val accountProfile = _accountProfile.asStateFlow()
    private val _accountAction = MutableStateFlow(AccountActionState())
    val accountAction = _accountAction.asStateFlow()
    private var accountJob: Job? = null
    private var profileJob: Job? = null
    private var accountGeneration = 0L
    private var accountCodeDeadline = 0L
    private var accountCodeJob: Job? = null

    fun loadAccountProfile() {
        profileJob?.cancel()
        _accountProfile.value = AccountProfile()
        val c = store.loadConfig()
        if (!c.hasAccount() || store.requiresReauthentication()) return
        val generation = store.loadStateGeneration()
        profileJob = viewModelScope.launch {
            try {
                val api = HotWaterApi()
                suspend fun optional(block: suspend () -> org.json.JSONObject): org.json.JSONObject = try { block() }
                    catch (e: CancellationException) { throw e }
                    catch (_: Exception) { org.json.JSONObject() }
                val (user, project) = coroutineScope {
                    val user = async { optional { api.accountInfo(c) } }
                    val project = async { optional { api.projectInfo(c) } }
                    user.await() to project.await()
                }
                if (generation == store.loadStateGeneration() && c.accountRequestKey() == store.loadConfig().accountRequestKey())
                    _accountProfile.value = cn.qzxy.hotwater.accountProfile(user, project)
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { /* The card retains a masked phone and an explicit unavailable school. */ }
        }
    }

    fun resetAccountAction() {
        if (!_accountAction.value.busy) _accountAction.value = _accountAction.value.copy(error = null, success = false)
    }

    fun sendAccountCode(phone: String, changingPhone: Boolean) {
        if (_accountAction.value.sending || android.os.SystemClock.elapsedRealtime() < accountCodeDeadline) return
        val c = store.loadConfig(); val generation = accountGeneration
        if (!c.hasAccount() || store.requiresReauthentication()) return
        if (!QzxyLoginProtocol.isValidTelephone(phone)) {
            _accountAction.value = _accountAction.value.copy(error = "请输入有效的 11 位手机号"); return
        }
        _accountAction.value = _accountAction.value.copy(sending = true, error = null)
        accountCodeJob = viewModelScope.launch {
            try {
                QzxyLoginProtocol.requireSuccessfulResponse(HotWaterApi().accountCode(c, phone, if (changingPhone) 5 else 2))
                if (generation != accountGeneration || c.accountRequestKey() != store.loadConfig().accountRequestKey()) return@launch
                accountCodeDeadline = android.os.SystemClock.elapsedRealtime() + 60_000
                while (true) {
                    val seconds = ((accountCodeDeadline - android.os.SystemClock.elapsedRealtime() + 999) / 1000).toInt().coerceAtLeast(0)
                    _accountAction.value = _accountAction.value.copy(sending = false, remaining = seconds)
                    if (seconds == 0) break
                    delay(1000)
                }
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { if (generation == accountGeneration) _accountAction.value = _accountAction.value.copy(sending = false, error = "验证码发送失败，请稍后重试") }
        }
    }

    fun updateAccount(phone: String?, oldPassword: String, password: String, code: String?) {
        if (_busy.value || _accountAction.value.busy || rechargeState.value.busy) return
        val c = store.loadConfig(); val generation = ++accountGeneration
        val storeGeneration = store.loadStateGeneration()
        if (!c.hasAccount() || store.requiresReauthentication()) { showCredentialExpiryPrompt(); return }
        _accountAction.value = _accountAction.value.copy(busy = true, error = null, success = false)
        acquireBusy(BusyOwner.ACCOUNT)
        accountJob = viewModelScope.launch {
            try {
                HotWaterRepository.withDeviceControl {
                    require(store.loadOrderNo().isNullOrBlank() && store.loadUsageSession() == null && store.loadPendingSettlements().isEmpty()) {
                        "请先结束用水，并等待账单同步完成后再修改账户"
                    }
                    if (phone != null) {
                        require(QzxyLoginProtocol.isValidTelephone(phone) && phone != c.telephone) { "请输入不同的有效手机号" }
                        require(code?.matches(Regex("[0-9]{6}")) == true) { "请输入 6 位验证码" }
                    } else {
                        require(password.isNotBlank() && (code != null || oldPassword.isNotBlank())) { "请完整填写密码" }
                        require(code == null || code.matches(Regex("[0-9]{6}"))) { "请输入 6 位验证码" }
                    }
                    val api = HotWaterApi()
                    val result = if (phone != null) api.changePhone(c, phone, code.orEmpty()) else api.changePassword(c, oldPassword, password, code)
                    QzxyLoginProtocol.requireSuccessfulResponse(result)
                    if (generation != accountGeneration || storeGeneration != store.loadStateGeneration() || c.accountRequestKey() != store.loadConfig().accountRequestKey()) return@withDeviceControl
                    if (phone != null) {
                        store.clearActiveUsageState()
                        val next = c.copy(telephone = phone, snCode = "", macAddress = "")
                        store.saveConfig(next); _config.value = next
                    }
                    rechargeController.clear()
                    showCredentialExpiryPrompt(force = true)
                    _accountAction.value = _accountAction.value.copy(busy = false, success = true)
                    reportFeedback(FeedbackEvent.FeedbackType.SUCCESS, "修改成功，请重新登录")
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                if (generation == accountGeneration) _accountAction.value = _accountAction.value.copy(busy = false,
                    error = if (e is IllegalArgumentException) e.message else "修改未确认，请重新登录核对后再试")
            } finally { if (generation == accountGeneration) releaseBusy(BusyOwner.ACCOUNT) }
        }
    }

    private fun clearAccountWork() {
        ++accountGeneration; accountJob?.cancel(); accountCodeJob?.cancel(); profileJob?.cancel()
        _accountAction.value = AccountActionState(); _accountProfile.value = AccountProfile()
        releaseBusy(BusyOwner.ACCOUNT)
    }

    fun logout() {
        if (_busy.value) return
        viewModelScope.launch {
            HotWaterRepository.withDeviceControl {
                if (_busy.value) return@withDeviceControl
                if (!store.loadOrderNo().isNullOrBlank() || store.loadUsageSession() != null ||
                    store.loadPendingSettlements().any { !it.closeConfirmed }) {
                    reportFeedback(FeedbackEvent.FeedbackType.WARNING, "请先关水并确认结束，再退出登录")
                    return@withDeviceControl
                }
                ++operationGeneration
                operationJob?.cancel()
                cancelQzxyLogin()
                cancelNearbyPairing()
                stopNearbyScan()
                ++snCodeSaveGeneration
                snCodeSaveJob?.cancel()
                ++smsCodeGeneration
                smsCodeJob?.cancel()
                settlementSyncJob?.cancel()
                activeStateSyncJob?.cancel()
                HotWaterSettlementSyncScheduler.cancel(getApplication())
                HotWaterWidgetProvider.cancelPendingActions(getApplication())
                if (!store.clearAll()) {
                    reportFeedback(FeedbackEvent.FeedbackType.ERROR, "退出登录失败，请重试")
                    return@withDeviceControl
                }
                clearBathWork()
                billsController.clear()
                clearAccountWork()
                messagesController.clear()
                rechargeController.clear()
                RecentDiagnostics.clear()
                _config.value = HotWaterConfig()
                _snapshot.value = buildPlaceholderSnapshot(_config.value)
                _credentialExpired.value = false
                credentialExpiryPrompted = false
                credentialExpirySkipped = false
                _qzxyLoginState.value = QzxyLoginState()
                _nearbyDevices.value = emptyList()
                _nearbyPairState.value = NearbyPairState()
                _snCodeSaveState.value = SnCodeSaveState()
                syncNotificationState()
                syncWidgetStatus("尚未登录", "请打开应用登录")
                reportFeedback(FeedbackEvent.FeedbackType.SUCCESS, "已退出登录")
            }
        }
    }

    private val _snapshot = MutableStateFlow<DashboardSnapshot?>(null)
    val snapshot: StateFlow<DashboardSnapshot?> = _snapshot.asStateFlow()

    private val _busy = MutableStateFlow(false)
    val busy: StateFlow<Boolean> = _busy.asStateFlow()

    private val _statusMessage = MutableStateFlow("")
    val statusMessage: StateFlow<String> = _statusMessage.asStateFlow()

    private val _config = MutableStateFlow(store.loadConfig())
    val config: StateFlow<HotWaterConfig> = _config.asStateFlow()

    private val _feedbackEvent = MutableStateFlow<FeedbackEvent?>(null)
    val feedbackEvent: StateFlow<FeedbackEvent?> = _feedbackEvent.asStateFlow()

    private val _qzxyLoginState = MutableStateFlow(QzxyLoginState())
    val qzxyLoginState: StateFlow<QzxyLoginState> = _qzxyLoginState.asStateFlow()

    private val _smsCodeState = MutableStateFlow(SmsCodeState())
    val smsCodeState: StateFlow<SmsCodeState> = _smsCodeState.asStateFlow()

    private val _nearbyDevices = MutableStateFlow<List<NearbyDevice>>(emptyList())
    val nearbyDevices: StateFlow<List<NearbyDevice>> = _nearbyDevices.asStateFlow()

    private val _nearbyScanState = MutableStateFlow(NearbyScanState())
    val nearbyScanState: StateFlow<NearbyScanState> = _nearbyScanState.asStateFlow()

    private val _nearbyPairState = MutableStateFlow(NearbyPairState())
    val nearbyPairState: StateFlow<NearbyPairState> = _nearbyPairState.asStateFlow()

    private val _snCodeSaveState = MutableStateFlow(SnCodeSaveState())
    val snCodeSaveState: StateFlow<SnCodeSaveState> = _snCodeSaveState.asStateFlow()

    private val _credentialExpired = MutableStateFlow(store.requiresReauthentication())
    val credentialExpired: StateFlow<Boolean> = _credentialExpired.asStateFlow()

    private var initialized = false
    // Prevents the same stale credential from repeatedly reopening login after a user
    // chooses to skip and replace the saved configuration manually.
    private var credentialExpiryPrompted = false
    private var credentialExpirySkipped = false
    private var qzxyLoginJob: Job? = null
    private var qzxyLoginGeneration: Long = 0L
    private var smsCodeJob: Job? = null
    private var smsCodeGeneration: Long = 0L
    private var nearbyScanner: NearbyDeviceScanner? = null
    private var nearbyScanGeneration = 0L
    private var nearbyScanOwner: Any? = null
    private var nearbyLookupJob: Job? = null
    private var nearbyPairJob: Job? = null
    private var nearbyPairGeneration: Long = 0L
    private val nearbyDeviceApi: HotWaterRemoteDataSource = HotWaterApi()
    private var operationJob: Job? = null
    private var operationGeneration: Long = 0L
    private var snCodeSaveJob: Job? = null
    private var snCodeSaveGeneration: Long = 0L
    private var settlementSyncJob: Job? = null
    private var activeStateSyncJob: Job? = null
    private var appInForeground = false
    private var busyOwner: BusyOwner? = null

    init {
        viewModelScope.launch {
            config.collect {
                rechargeController.synchronizeAccount()
                _favorites.value = store.favoriteHeaters
                _bathShortcut.value = store.bathShortcut
                _useCodeMode.value = store.useCodeMode
                bathController.bind(it)
                useCodeController.bind(it)
            }
        }
    }

    fun initialize() {
        if (initialized) return
        RecentDiagnostics.record(DiagnosticEvent.START)
        initialized = true
        val preparedConfig = persistRuntimeInfoIfNeeded(store.loadConfig())
        _config.value = preparedConfig
        messagesController.bind(preparedConfig)
        loadMessages(announce = true)
        _snapshot.value = buildPlaceholderSnapshot(preparedConfig)
        syncNotificationState()

        if (store.requiresReauthentication()) {
            showCredentialExpiryPrompt(force = true)
        } else if (preparedConfig.hasAccount()) {
            refreshBalance(announce = false)
        } else {
            _statusMessage.value = "请先到配置页填写参数。"
        }
    }

    fun refreshBalance(
        announce: Boolean = true,
        recordHistory: Boolean = announce,
    ) {
        val current = store.loadConfig()
        if (!current.hasAccount() && !announce) return
        if (controlOffline()) {
            if (announce) {
                RecentDiagnostics.record(DiagnosticEvent.REFRESH_OFFLINE)
                reportFeedback(FeedbackEvent.FeedbackType.WARNING, "当前无网络，请联网后刷新余额。")
            }
            return
        }
        if (!current.isComplete() && current.hasAccount() && !store.requiresReauthentication()) {
            refreshUnboundBalance(current, announce)
            return
        }
        runOperation(
            busyMessage = if (announce) "正在刷新余额…" else "正在同步余额…",
            operationType = OperationHistory.OperationType.REFRESH,
            announceSuccess = announce,
            recordHistory = recordHistory,
        ) { config ->
            repository.check(config) { balance ->
                kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Main.immediate) {
                    publishWallet(config, balance)
                }
            }
        }
    }

    private fun controlOffline(): Boolean = getApplication<Application>().isOffline()

    fun rejectOfflineCommand(): Boolean {
        if (!controlOffline()) return false
        val closing = _snapshot.value?.hasCachedOrder == true || !store.loadOrderNo().isNullOrBlank()
        RecentDiagnostics.record(if (closing) DiagnosticEvent.CLOSE_OFFLINE else DiagnosticEvent.OPEN_OFFLINE)
        val message = HotWaterUiText.offlineCommand(closing)
        _statusMessage.value = message
        _snapshot.value = _snapshot.value?.copy(statusLabel = message)
        if (closing) _feedbackEvent.value = null
        else reportFeedback(FeedbackEvent.FeedbackType.WARNING, message)
        return true
    }

    fun toggle() {
        if (rejectOfflineCommand()) return
        val shouldClose = _snapshot.value?.hasCachedOrder == true || !store.loadOrderNo().isNullOrBlank()
        val operationType = if (shouldClose) OperationHistory.OperationType.CLOSE else OperationHistory.OperationType.OPEN
        runOperation(
            busyMessage = if (shouldClose) "正在关闭热水…" else "正在开启热水…",
            operationType = operationType,
            announceSuccess = !shouldClose,
        ) { config ->
            if (shouldClose) repository.close(config) else repository.open(config)
        }
    }

    fun shouldShowLowBalanceOpenWarning(): Boolean {
        if (!store.loadConfig().isComplete() || _snapshot.value?.hasCachedOrder == true || !store.loadOrderNo().isNullOrBlank()) {
            return false
        }
        val snapshot = _snapshot.value ?: return false
        return snapshot.balanceYuan?.let { it < LOW_BALANCE_WARNING_YUAN } == true
    }

    suspend fun receiptBill(receipt: CloseBalance): ServerBill? {
        val order = receipt.orderNo ?: return null
        val config = store.loadConfig()
        val generation = store.loadStateGeneration()
        if (store.requiresReauthentication() || !config.hasAccount()) return null
        val remote = HotWaterApi()
        for (period in billPeriods(receipt.historyId ?: return null, receipt.startedAt)) {
            try {
                val bills = ServerBillParser.parse(remote.billList(config, period.toString()), period)
                if (!store.isConfigCurrent(config) || generation != store.loadStateGeneration()) return null
                bills.firstOrNull { it.orderNo == order }?.let { return it }
            } catch (cancelled: CancellationException) { throw cancelled }
            catch (_: CredentialExpiredException) {
                if (store.isConfigCurrent(config)) showCredentialExpiryPrompt()
                return null
            } catch (_: Exception) { return null }
        }
        return null
    }

    fun clearFeedbackEvent() {
        _feedbackEvent.value = null
    }

    fun saveConfig(rawConfig: HotWaterConfig) {
        val previous = persistRuntimeInfoIfNeeded(store.loadConfig())
        val prepared = persistRuntimeInfoIfNeeded(rawConfig)
        if (previous.snCode != prepared.snCode) {
            val pending = store.loadPendingSettlements()
            val blocked = DeviceSwitchPolicy.blockingMessage(previous, prepared.snCode, store.loadOrderNo(),
                store.loadUsageSession(), pending)
            if (blocked != null || pending.isNotEmpty()) {
                reportFeedback(FeedbackEvent.FeedbackType.WARNING, blocked ?: "账单尚未结算，请稍后再更改设备")
                return
            }
        }
        clearAccountWork()
        cancelNearbyPairing()
        stopNearbyScan()
        invalidateLoginRequest()
        settlementSyncJob?.cancel()
        settlementSyncJob = null
        if (previous.hasDifferentIdentityFrom(prepared)) {
            ++operationGeneration
            operationJob?.cancel()
            if (busyOwner == BusyOwner.OPERATION) releaseBusy(BusyOwner.OPERATION)
            store.clearActiveUsageState()
        }
        store.saveConfig(prepared)
        billsController.bind(prepared)
        if (prepared.hasAccount()) {
            // A complete imported/manual configuration is an explicit replacement for an expired
            // credential. Keep the user in the app and let the next request validate it normally.
            store.clearCredentialsExpired()
            _credentialExpired.value = false
            credentialExpiryPrompted = false
            credentialExpirySkipped = false
        }
        _config.value = prepared
        messagesController.bind(prepared)
        loadMessages(announce = true)
        _snapshot.value = buildPlaceholderSnapshot(prepared)
        store.saveWidgetState(
            title = "配置已就绪",
            message = if (prepared.isComplete()) "可使用小组件和主按钮。" else "账号已保存，绑定设备后可远程开关热水。",
            isBusy = false,
        )
        HotWaterWidgetUi.updateAllWidgets(getApplication())
        _statusMessage.value = "配置已保存，正在同步关键数据…"
        _feedbackEvent.value = FeedbackEvent(
            type = FeedbackEvent.FeedbackType.SUCCESS,
            message = "配置已保存",
        )
        if (prepared.hasAccount()) {
            refreshBalance(announce = false)
        }
    }

    fun onAppForegrounded() {
        appInForeground = true
        loadMessages(announce = true)
        if (announcementPollingJob?.isActive != true) announcementPollingJob = viewModelScope.launch {
            while (true) { delay(60_000); announcementsController.load(announce = true) }
        }
        if (store.requiresReauthentication()) {
            activeStateSyncJob?.cancel()
            activeStateSyncJob = null
            if (!credentialExpirySkipped) showCredentialExpiryPrompt()
            return
        }
        refreshBalance(announce = false)
        ensureActiveStateSyncLoop()
    }

    fun onAppBackgrounded() {
        appInForeground = false
        announcementPollingJob?.cancel(); announcementPollingJob = null
        activeStateSyncJob?.cancel()
        activeStateSyncJob = null
        stopNearbyScan()
    }

    fun sendVerificationCode(telephone: String) {
        val normalized = telephone.trim()
        if (_smsCodeState.value.loading || _smsCodeState.value.remainingSeconds > 0) return
        if (!QzxyLoginProtocol.isValidTelephone(normalized)) {
            _smsCodeState.value = SmsCodeState(message = "请输入 11 位手机号")
            return
        }
        smsCodeJob?.cancel()
        val generation = ++smsCodeGeneration
        _smsCodeState.value = SmsCodeState(loading = true)
        smsCodeJob = viewModelScope.launch {
            try {
                qzxyLoginApi.sendVerificationCode(normalized)
                if (generation != smsCodeGeneration) return@launch
                _smsCodeState.value = SmsCodeState(sent = true, remainingSeconds = SMS_CODE_COOLDOWN_SECONDS)
                for (remaining in (SMS_CODE_COOLDOWN_SECONDS - 1) downTo 0) {
                    delay(1_000L)
                    if (generation != smsCodeGeneration) return@launch
                    _smsCodeState.value = _smsCodeState.value.copy(remainingSeconds = remaining)
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                if (generation == smsCodeGeneration) {
                    _smsCodeState.value = SmsCodeState(message = HotWaterUiText.summarizeError(error))
                }
            } finally {
                if (generation == smsCodeGeneration) smsCodeJob = null
            }
        }
    }

    fun startNearbyScan(owner: Any) {
        stopNearbyScan()
        RecentDiagnostics.record(DiagnosticEvent.SCAN)
        nearbyScanOwner = owner
        val generation = ++nearbyScanGeneration
        val lookupJob = kotlinx.coroutines.SupervisorJob(viewModelScope.coroutineContext[Job])
        nearbyLookupJob = lookupJob
        val lookupScope = kotlinx.coroutines.CoroutineScope(viewModelScope.coroutineContext + lookupJob)
        val lookupPermits = kotlinx.coroutines.sync.Semaphore(3)
        val lookupConfig = store.loadConfig()
        val canIdentify = lookupConfig.hasAccount() && !controlOffline()
        val queriedAddresses = mutableSetOf<String>()
        _nearbyDevices.value = emptyList()
        _nearbyScanState.value = NearbyScanState(scanning = true)
        val scanner = NearbyDeviceScanner(
            context = getApplication(),
            onDeviceFound = { device ->
                if (generation == nearbyScanGeneration) {
                    val previous = _nearbyDevices.value.firstOrNull { it.normalizedMac == device.normalizedMac }
                    _nearbyDevices.value = (_nearbyDevices.value.filterNot { it.normalizedMac == device.normalizedMac } +
                        device.copy(binding = previous?.binding)).sortedByDescending { it.rssi }
                    if (canIdentify && queriedAddresses.size < 40 && queriedAddresses.add(device.normalizedMac)) {
                        lookupScope.launch {
                            val binding = try {
                                lookupPermits.withPermit {
                                    NearbyDevicePayload.lookup(device.macAddress) { nearbyDeviceApi.deviceInfoForMac(lookupConfig, it) }
                                }
                            } catch (cancelled: CancellationException) { throw cancelled }
                            catch (_: Exception) { null }
                            if (generation == nearbyScanGeneration && store.loadConfig().accountRequestKey() == lookupConfig.accountRequestKey()) {
                                _nearbyDevices.value = _nearbyDevices.value.map {
                                    if (it.normalizedMac == device.normalizedMac) it.copy(binding = binding) else it
                                }
                            }
                        }
                    }
                }
            },
            onFinished = {
                if (generation == nearbyScanGeneration) {
                    RecentDiagnostics.record(if (_nearbyDevices.value.isEmpty()) DiagnosticEvent.SCAN_EMPTY else DiagnosticEvent.SCAN_FOUND)
                    _nearbyScanState.value = _nearbyScanState.value.copy(scanning = false)
                }
            },
            onError = { message ->
                if (generation == nearbyScanGeneration) {
                    RecentDiagnostics.record(DiagnosticEvent.SCAN_ERROR)
                    _nearbyScanState.value = NearbyScanState(message = message)
                }
            },
        )
        nearbyScanner = scanner
        scanner.start()
    }

    fun stopNearbyScan(owner: Any? = null) {
        if (owner != null && nearbyScanOwner !== owner) return
        nearbyScanOwner = null
        nearbyScanGeneration++
        nearbyLookupJob?.cancel()
        nearbyLookupJob = null
        nearbyScanner?.stop()
        nearbyScanner = null
        if (_nearbyScanState.value.scanning) {
            _nearbyScanState.value = _nearbyScanState.value.copy(scanning = false)
        }
    }

    fun clearNearbyPairState() {
        if (!_nearbyPairState.value.loading) _nearbyPairState.value = NearbyPairState()
    }

    fun cancelNearbyPairing() {
        nearbyPairGeneration++
        nearbyPairJob?.cancel()
        nearbyPairJob = null
        _nearbyPairState.value = NearbyPairState()
        releaseBusy(BusyOwner.NEARBY_PAIR)
    }

    fun pairNearbyDevice(device: NearbyDevice) {
        val code = device.macAddress
        if (_busy.value || _nearbyPairState.value.loading) return
        if (controlOffline()) {
            RecentDiagnostics.record(DiagnosticEvent.PAIR_OFFLINE)
            _nearbyPairState.value = NearbyPairState(message = "蓝牙已发现设备，请联网后再绑定。")
            return
        }
        val normalized = QrCodeParser.normalizeSnCode(code)
        if (normalized == null) { _nearbyPairState.value = NearbyPairState(message = "设备码格式无效"); return }
        val baseConfig = store.loadConfig()
        if (!baseConfig.hasAccount()) {
            _nearbyPairState.value = NearbyPairState(message = "请先登录趣智校园，或使用扫码配对")
            return
        }
        val stateGeneration = store.loadStateGeneration()
        val generation = ++nearbyPairGeneration
        stopNearbyScan()
        RecentDiagnostics.record(DiagnosticEvent.PAIR)
        acquireBusy(BusyOwner.NEARBY_PAIR)
        _nearbyPairState.value = NearbyPairState(loading = true)
        nearbyPairJob = viewModelScope.launch(start = CoroutineStart.LAZY) {
            try {
                val binding = NearbyDevicePayload.lookup(code) { nearbyDeviceApi.deviceInfoForMac(baseConfig, it) }
                val committed = HotWaterRepository.withDeviceControl {
                    if (generation != nearbyPairGeneration || stateGeneration != store.loadStateGeneration() ||
                        store.loadConfig() != baseConfig) return@withDeviceControl false
                    DeviceSwitchPolicy.blockingMessage(baseConfig, binding.snCode, store.loadOrderNo(),
                        store.loadUsageSession(), store.loadPendingSettlements())?.let { error(it) }
                    if (baseConfig.snCode == binding.snCode) return@withDeviceControl true
                    settlementSyncJob?.cancel()
                    settlementSyncJob = null
                    HotWaterSettlementSyncScheduler.cancel(getApplication())
                    HotWaterWidgetProvider.cancelPendingActions(getApplication())
                    // macAddress is the PHONE's runtime MAC in this project, not the heater's BLE MAC.
                    val prepared = baseConfig.copy(snCode = binding.snCode)
                    if (baseConfig.hasDifferentIdentityFrom(prepared)) store.clearActiveUsageState()
                    store.saveConfig(prepared)
                    ++operationGeneration
                    _config.value = prepared
                    messagesController.bind(prepared)
                    _snapshot.value = buildPlaceholderSnapshot(prepared).copy(deviceName = binding.deviceName,
                        locationLabel = binding.locationLabel.ifBlank { "位置待刷新" })
                    syncNotificationState()
                    syncWidgetStatus("设备已绑定", binding.deviceName)
                    true
                }
                if (generation != nearbyPairGeneration) return@launch
                if (committed) {
                    val message = "已绑定 ${binding.deviceName}"
                    // Login may have left a warning feedback event saying that snCode is still
                    // missing. Replace it at the moment the nearby-device binding is committed,
                    // otherwise that stale warning reappears when the main page is shown.
                    _statusMessage.value = message
                    _feedbackEvent.value = FeedbackEvent(
                        type = FeedbackEvent.FeedbackType.SUCCESS,
                        message = message,
                    )
                    RecentDiagnostics.record(DiagnosticEvent.PAIR_OK)
                    _nearbyPairState.value = NearbyPairState(success = true, message = message)
                } else {
                    _nearbyPairState.value = NearbyPairState(message = "账号或设备配置已更新，请重新选择")
                }
            } catch (cancelled: CancellationException) { throw cancelled }
            catch (_: CredentialExpiredException) {
                if (generation == nearbyPairGeneration) {
                    _nearbyPairState.value = NearbyPairState()
                    showCredentialExpiryPrompt(force = true)
                }
            } catch (error: Exception) {
                if (generation == nearbyPairGeneration) {
                    RecentDiagnostics.record(DiagnosticEvent.PAIR_ERROR)
                    _nearbyPairState.value = NearbyPairState(message = HotWaterUiText.summarizeError(error))
                }
            } finally {
                if (generation == nearbyPairGeneration) { releaseBusy(BusyOwner.NEARBY_PAIR); nearbyPairJob = null }
            }
            if (generation == nearbyPairGeneration && _nearbyPairState.value.success && _config.value.isComplete()) {
                refreshBalance(announce = false)
            }
        }.also { it.start() }
    }

    fun saveSnCode(snCode: String) {
        cancelNearbyPairing()
        val normalized = QrCodeParser.normalizeSnCode(snCode)
        if (normalized == null) {
            _snCodeSaveState.value = SnCodeSaveState(message = "设备码应为 12 位十六进制字符")
            return
        }
        val previousOperation = operationJob
        val previousSave = snCodeSaveJob
        val generation = ++operationGeneration
        val saveGeneration = ++snCodeSaveGeneration
        if (_qzxyLoginState.value.loading) {
            ++qzxyLoginGeneration
            qzxyLoginJob?.cancel()
            qzxyLoginJob = null
            _qzxyLoginState.value = QzxyLoginState()
        }
        previousOperation?.cancel()
        previousSave?.cancel()
        settlementSyncJob?.cancel()
        settlementSyncJob = null
        acquireBusy(BusyOwner.SN_CODE_SAVE)
        _snCodeSaveState.value = SnCodeSaveState(loading = true, snCode = normalized)
        val saveJob = viewModelScope.launch(start = CoroutineStart.LAZY) {
            var shouldRefresh = false
            var persisted = false
            try {
                previousOperation?.join()
                previousSave?.join()
                if (generation != operationGeneration || saveGeneration != snCodeSaveGeneration) {
                    return@launch
                }
                HotWaterRepository.withDeviceControl {
                    if (generation != operationGeneration || saveGeneration != snCodeSaveGeneration) {
                        throw CancellationException("Device binding superseded")
                    }
                    val existing = persistRuntimeInfoIfNeeded(store.loadConfig())
                    DeviceSwitchPolicy.blockingMessage(existing, normalized, store.loadOrderNo(),
                        store.loadUsageSession(), store.loadPendingSettlements())?.let { error(it) }
                    val changed = existing.snCode != normalized
                    if (changed) {
                        HotWaterWidgetProvider.cancelPendingActions(getApplication())
                        HotWaterSettlementSyncScheduler.cancel(getApplication())
                        store.clearActiveUsageState()
                    }
                    val prepared = existing.copy(snCode = normalized)
                    store.saveConfig(prepared)
                    _config.value = prepared
                    messagesController.bind(prepared)
                    _snapshot.value = buildPlaceholderSnapshot(prepared)
                    syncNotificationState()
                    syncWidgetStatus("设备码已绑定", "设备二维码已保存。")
                    shouldRefresh = prepared.isComplete()
                }
                _statusMessage.value = "设备码已绑定"
                _feedbackEvent.value = FeedbackEvent(
                    type = FeedbackEvent.FeedbackType.SUCCESS,
                    message = "设备码已绑定",
                )
                persisted = true
                _snCodeSaveState.value = SnCodeSaveState(
                    success = true,
                    snCode = normalized,
                )
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                if (generation == operationGeneration && saveGeneration == snCodeSaveGeneration) {
                    val message = HotWaterUiText.summarizeError(error)
                    _statusMessage.value = message
                    _feedbackEvent.value = FeedbackEvent(
                        type = FeedbackEvent.FeedbackType.ERROR,
                        message = message,
                    )
                    _snCodeSaveState.value = SnCodeSaveState(
                        snCode = normalized,
                        message = message,
                    )
                }
                return@launch
            } finally {
                if (generation == operationGeneration && saveGeneration == snCodeSaveGeneration) {
                    releaseBusy(BusyOwner.SN_CODE_SAVE)
                    if (operationJob === previousOperation) operationJob = null
                    snCodeSaveJob = null
                }
            }
            if (
                persisted &&
                generation == operationGeneration &&
                saveGeneration == snCodeSaveGeneration &&
                shouldRefresh
            ) {
                refreshBalance(announce = false)
            }
        }
        snCodeSaveJob = saveJob
        saveJob.start()
    }

    fun clearSnCodeSaveState() {
        if (!_snCodeSaveState.value.loading) {
            _snCodeSaveState.value = SnCodeSaveState()
        }
    }

    fun clearQzxyLoginState() {
        _qzxyLoginState.value = if (_credentialExpired.value) {
            QzxyLoginState(message = CREDENTIAL_EXPIRED_MESSAGE)
        } else {
            QzxyLoginState()
        }
    }

    fun invalidateLoginRequest() {
        qzxyLoginGeneration++
        qzxyLoginJob?.cancel()
        qzxyLoginJob = null
        releaseBusy(BusyOwner.QZXY_LOGIN)
        clearQzxyLoginState()
    }

    fun cancelQzxyLogin() {
        widgetShortcut.value = null
        invalidateLoginRequest()
    }

    /**
     * Leaves the expired-credential screen without clearing the persisted marker. This lets the
     * user import a replacement configuration; an operation that still needs the old credential
     * will show the login screen again.
     */
    fun skipCredentialExpiry() {
        qzxyLoginGeneration++
        qzxyLoginJob?.cancel()
        qzxyLoginJob = null
        releaseBusy(BusyOwner.QZXY_LOGIN)
        _credentialExpired.value = false
        credentialExpiryPrompted = false
        credentialExpirySkipped = true
        // Keep the prompt gate closed until login or a complete replacement config succeeds.
        _qzxyLoginState.value = QzxyLoginState()
        _statusMessage.value = "已跳过登录，可在配置页导入配置。"
    }

    /**
     * Clears every user-owned value persisted by the Android app.
     *
     * The caller is responsible for clearing activity-owned preferences such as
     * the theme and onboarding marker. This method handles the view-model's
     * encrypted account store, feedback history, runtime jobs and all observable
     * state so a cancelled request cannot repopulate data after confirmation.
     */
    fun clearAllUserData(): Boolean {
        clearAccountWork()
        announcementsController.clear()
        val appContext = getApplication<Application>()
        rechargeController.clear()

        // Invalidate every in-flight operation before removing its backing state.
        ++operationGeneration
        ++qzxyLoginGeneration
        ++snCodeSaveGeneration
        operationJob?.cancel()
        operationJob = null
        qzxyLoginJob?.cancel()
        qzxyLoginJob = null
        smsCodeGeneration++
        smsCodeJob?.cancel()
        smsCodeJob = null
        nearbyPairGeneration++
        nearbyPairJob?.cancel()
        nearbyPairJob = null
        stopNearbyScan()
        snCodeSaveJob?.cancel()
        snCodeSaveJob = null
        settlementSyncJob?.cancel()
        settlementSyncJob = null
        activeStateSyncJob?.cancel()
        activeStateSyncJob = null
        HotWaterSettlementSyncScheduler.cancel(appContext)
        HotWaterWidgetProvider.cancelPendingActions(appContext)
        busyOwner = null
        _busy.value = false

        RecentDiagnostics.clear()
        val storeCleared = store.clearAll()
        val feedbackStoreCleared = runCatching {
            FeedbackHistoryStore(appContext).clear()
        }.getOrDefault(false)
        val messagesCleared = messagePreferences.clear()
        val allStoresCleared = storeCleared && feedbackStoreCleared && messagesCleared

        clearBathWork()
        billsController.clear()
        messagesController.clear()
        _smsCodeState.value = SmsCodeState()
        _nearbyDevices.value = emptyList()
        _nearbyPairState.value = NearbyPairState()
        _nearbyScanState.value = NearbyScanState()
        val emptyConfig = HotWaterConfig()
        _config.value = emptyConfig
        _snapshot.value = buildPlaceholderSnapshot(emptyConfig)
        _credentialExpired.value = false
        credentialExpiryPrompted = false
        credentialExpirySkipped = false
        _qzxyLoginState.value = QzxyLoginState()
        _snCodeSaveState.value = SnCodeSaveState()
        _feedbackEvent.value = null
        _statusMessage.value = if (allStoresCleared) {
            "已清空所有信息，请重新配置。"
        } else {
            "未能完整清空本机信息，请重试。"
        }

        // Refresh surfaces after the persisted state is gone. The notification
        // service will stop itself because there is no active order anymore.
        HotWaterNotificationService.dismiss(appContext)
        HotWaterWidgetUi.updateAllWidgets(appContext)
        return allStoresCleared
    }

    fun loginToQzxy(telephone: String, password: String) {
        loginToQzxy(QzxyLoginMethod.PASSWORD, telephone, password)
    }

    fun loginToQzxy(method: QzxyLoginMethod, telephone: String, credential: String) {
        if (_qzxyLoginState.value.loading) return
        val normalizedTelephone = telephone.trim()
        val normalizedCredential = if (method == QzxyLoginMethod.SMS) credential.trim() else credential
        val invalidMessage = when {
            normalizedTelephone.isBlank() -> "请输入趣智校园手机号"
            method == QzxyLoginMethod.SMS && !QzxyLoginProtocol.isValidTelephone(normalizedTelephone) -> "请输入有效的 11 位手机号"
            method == QzxyLoginMethod.SMS && !Regex("^[0-9]{6}$").matches(normalizedCredential) -> "请输入 6 位短信验证码"
            method == QzxyLoginMethod.PASSWORD && normalizedCredential.isBlank() -> "请输入趣智校园密码"
            else -> null
        }
        if (invalidMessage != null) {
            _qzxyLoginState.value = QzxyLoginState(message = invalidMessage)
            reportFeedback(FeedbackEvent.FeedbackType.WARNING, invalidMessage)
            return
        }

        cancelNearbyPairing()
        stopNearbyScan()
        clearBathWork()
        billsController.clear()
        HotWaterSettlementSyncScheduler.cancel(getApplication())
        val previousOperation = operationJob
        val previousSave = snCodeSaveJob
        ++operationGeneration
        ++snCodeSaveGeneration
        previousOperation?.cancel()
        previousSave?.cancel()
        settlementSyncJob?.cancel()
        settlementSyncJob = null
        _snCodeSaveState.value = SnCodeSaveState()
        val generation = ++qzxyLoginGeneration
        acquireBusy(BusyOwner.QZXY_LOGIN)
        _qzxyLoginState.value = QzxyLoginState(loading = true)
        _statusMessage.value = "正在登录趣智校园并获取账号配置..."
        val loginJob = viewModelScope.launch(start = CoroutineStart.LAZY) {
            val loginTimer = RecentDiagnostics.begin(
                if (method == QzxyLoginMethod.SMS) DiagnosticStage.SMS_LOGIN else DiagnosticStage.LOGIN
            )
            var shouldRefresh = false
            try {
                previousOperation?.join()
                previousSave?.join()
                if (generation != qzxyLoginGeneration) return@launch
                if (operationJob === previousOperation) operationJob = null
                if (snCodeSaveJob === previousSave) snCodeSaveJob = null
                val result = qzxyLoginApi.login(
                    QzxyLoginCredentials(
                        telephone = normalizedTelephone,
                        password = if (method == QzxyLoginMethod.PASSWORD) normalizedCredential else "",
                        smsCode = if (method == QzxyLoginMethod.SMS) normalizedCredential else "",
                        method = method,
                        phoneSystem = "android",
                        version = if (method == QzxyLoginMethod.SMS) {
                            QZXY_SMS_LOGIN_CLIENT_VERSION
                        } else {
                            QZXY_LOGIN_CLIENT_VERSION
                        },
                    ),
                )
                if (generation != qzxyLoginGeneration) return@launch
                val existing = persistRuntimeInfoIfNeeded(store.loadConfig())
                val prepared = RuntimeDeviceInfoResolver.enrichConfig(getApplication(), result.mergeInto(existing))
                if (existing.hasDifferentIdentityFrom(prepared)) store.clearActiveUsageState()
                HotWaterSettlementSyncScheduler.cancel(getApplication())
                store.saveConfig(prepared)
                store.clearCredentialsExpired()
                _credentialExpired.value = false
                credentialExpiryPrompted = false
                credentialExpirySkipped = false
                _config.value = prepared
                _snapshot.value = buildPlaceholderSnapshot(prepared)
                val message = if (prepared.snCode.isBlank()) "登录成功，可查看使用码或绑定热水器。"
                    else "趣智校园登录成功，已自动填充配置"
                _statusMessage.value = message
                _feedbackEvent.value = FeedbackEvent(FeedbackEvent.FeedbackType.SUCCESS, message)
                _qzxyLoginState.value = QzxyLoginState(success = true, message = message)
                loginTimer.finish(DiagnosticResult.OK)
                shouldRefresh = true
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                if (generation != qzxyLoginGeneration) return@launch
                loginTimer.finish(DiagnosticResult.failure(error))
                val message = HotWaterUiText.summarizeError(error)
                _statusMessage.value = message
                _feedbackEvent.value = FeedbackEvent(FeedbackEvent.FeedbackType.ERROR, message)
                _qzxyLoginState.value = QzxyLoginState(message = message)
            } finally {
                if (generation == qzxyLoginGeneration) {
                    releaseBusy(BusyOwner.QZXY_LOGIN)
                    if (_qzxyLoginState.value.loading) {
                        _qzxyLoginState.value = _qzxyLoginState.value.copy(loading = false)
                    }
                    qzxyLoginJob = null
                }
            }
            if (generation != qzxyLoginGeneration || !shouldRefresh) return@launch
            // Account persistence completes login. Each secondary surface can recover independently.
            val saved = _config.value
            billsController.bind(saved)
            messagesController.bind(saved)
            refreshBalance(announce = false)
            afterLogin { loadMessages(announce = false) }
            afterLogin { syncNotificationState() }
            afterLogin { syncWidgetStatus("登录配置已保存", "正在刷新账户信息…") }
            afterLogin {
                if (store.loadPendingSettlements().isNotEmpty()) HotWaterSettlementSyncScheduler.enqueue(getApplication())
            }
        }
        qzxyLoginJob = loginJob
        loginJob.start()
    }

    private inline fun afterLogin(sync: () -> Unit) {
        try { sync() }
        catch (cancelled: CancellationException) { throw cancelled }
        catch (_: Exception) { RecentDiagnostics.record(DiagnosticEvent.ERROR) }
    }

    fun toggleWhenIdle() {
        // Permission callbacks are requests to open. Never convert one into a close after a refresh.
        val target = store.loadConfig()
        val generation = store.loadStateGeneration()
        viewModelScope.launch {
            while (_busy.value) delay(50L)
            if (store.loadStateGeneration() != generation || !store.isConfigCurrent(target) ||
                _snapshot.value?.hasCachedOrder == true || !store.loadOrderNo().isNullOrBlank()) return@launch
            toggle()
        }
    }

    fun reportFeedback(type: FeedbackEvent.FeedbackType, message: String) {
        _statusMessage.value = message
        _feedbackEvent.value = FeedbackEvent(type = type, message = message)
    }

    fun getConfig(): HotWaterConfig = persistRuntimeInfoIfNeeded(store.loadConfig())

    private fun runOperation(
        busyMessage: String,
        operationType: OperationHistory.OperationType,
        announceSuccess: Boolean,
        recordHistory: Boolean = true,
        block: suspend (HotWaterConfig) -> OperationResult,
    ) {
        if (store.requiresReauthentication()) {
            showCredentialExpiryPrompt(force = true)
            return
        }
        if (_busy.value) return
        val preparedConfig = persistRuntimeInfoIfNeeded(store.loadConfig())
        if (!preparedConfig.isComplete()) {
            _statusMessage.value = "配置还不完整，请先到配置页补全字段。"
            _feedbackEvent.value = FeedbackEvent(
                type = FeedbackEvent.FeedbackType.WARNING,
                message = "配置不完整，请先填写配置"
            )
            return
        }

        settlementSyncJob?.cancel()
        settlementSyncJob = null
        acquireBusy(BusyOwner.OPERATION)
        _statusMessage.value = busyMessage
        val closing = operationType == OperationHistory.OperationType.CLOSE
        RecentDiagnostics.record(when (operationType) {
            OperationHistory.OperationType.OPEN -> DiagnosticEvent.OPEN
            OperationHistory.OperationType.CLOSE -> DiagnosticEvent.CLOSE
            OperationHistory.OperationType.REFRESH -> DiagnosticEvent.REFRESH
        })
        if (closing) {
            _feedbackEvent.value = null
            val current = _snapshot.value ?: buildPlaceholderSnapshot(preparedConfig)
            _snapshot.value = current.copy(closeBalance = CloseBalance(current.balanceLabel))
        }

        val generation = ++operationGeneration
        val job = viewModelScope.launch(start = CoroutineStart.LAZY) {
            try {
                val result = block(preparedConfig)
                if (generation != operationGeneration) return@launch
                RecentDiagnostics.record(when (result.outcome) {
                    OperationOutcome.SUCCESS -> DiagnosticEvent.SUCCESS
                    OperationOutcome.PENDING -> DiagnosticEvent.PENDING
                    OperationOutcome.WARNING -> DiagnosticEvent.WARNING
                })
                val summary = HotWaterUiText.firstMeaningfulLine(result.summary)
                _statusMessage.value = summary
                if (announceSuccess) {
                    val feedbackType = when (result.outcome) {
                        OperationOutcome.SUCCESS -> FeedbackEvent.FeedbackType.SUCCESS
                        OperationOutcome.PENDING, OperationOutcome.WARNING -> FeedbackEvent.FeedbackType.WARNING
                    }
                    _feedbackEvent.value = FeedbackEvent(
                        type = feedbackType,
                        message = summary.ifBlank { "操作已完成" },
                    )
                }

                if (recordHistory || result.automaticClose) {
                    val historyType = if (result.automaticClose) {
                        OperationHistory.OperationType.CLOSE
                    } else {
                        operationType
                    }
                    store.saveOperationResultHistory(historyType, result)
                    NotificationHelper.notifyOperation(getApplication(), historyType, result)
                }
                val next = result.snapshot ?: buildPlaceholderSnapshot(preparedConfig)
                val current = _snapshot.value
                val presentation = when {
                    result.automaticClose && result.historyId != null ->
                        CloseBalance(current?.balanceLabel ?: "--", result.historyId,
                            orderNo = result.closedOrderNo ?: next.autoClosedOrderNo)
                    closing && result.historyId != null -> current?.closeBalance?.copy(historyId = result.historyId, orderNo = result.closedOrderNo)
                    !closing && !next.hasCachedOrder -> current?.closeBalance
                    else -> null
                }
                _snapshot.value = when {
                    closing && result.historyId == null && current != null && next.balanceYuan == null ->
                        next.copy(balanceYuan = current.balanceYuan, balanceLabel = current.balanceLabel)
                    else -> next.withCloseBalance(presentation)
                }
                syncWidgetStatus(result.title, result.summary)
                syncNotificationState()
                if ((operationType == OperationHistory.OperationType.CLOSE || result.automaticClose) && serverBills.value.loaded) {
                    loadServerBills(serverBills.value.query, force = true)
                }
                if (store.loadPendingSettlements().isNotEmpty()) {
                    HotWaterSettlementSyncScheduler.enqueue(getApplication())
                }
                if (
                    (operationType == OperationHistory.OperationType.CLOSE || result.automaticClose) &&
                    result.historyId != null
                ) {
                    schedulePostCloseSync(
                        config = preparedConfig,
                        operationGenerationAtClose = generation,
                        historyId = result.historyId,
                    )
                }
                ensureActiveStateSyncLoop()
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                if (generation != operationGeneration) return@launch
                if (error is CredentialExpiredException) {
                    showCredentialExpiryPrompt(force = true)
                    return@launch
                }
                _snapshot.value?.let { store.saveWidgetSnapshot(it.copy(isDeviceOnline = null), store.loadStateGeneration()) }
                HotWaterWidgetUi.updateAllWidgets(getApplication())
                RecentDiagnostics.record(DiagnosticEvent.ERROR)
                val message = HotWaterUiText.summarizeError(error)
                if (closing) {
                    _snapshot.value = (_snapshot.value ?: buildPlaceholderSnapshot(preparedConfig)).copy(
                        closeBalance = null, statusLabel = when {
                            HotWaterUiText.isDnsFailure(error) -> "关水未确认，服务地址解析失败，请切换网络并刷新状态。"
                            message.startsWith("设备订单已变化") -> message
                            else -> "关水未确认，请刷新设备状态"
                        }, isDeviceOnline = null,
                    )
                } else if (_snapshot.value?.closeBalance?.historyId == null) {
                    val prior = _snapshot.value ?: buildPlaceholderSnapshot(preparedConfig)
                    val status = when {
                        HotWaterUiText.isDnsFailure(error) -> message
                        operationType == OperationHistory.OperationType.REFRESH -> "设备状态暂未更新，请稍后刷新。"
                        else -> "开水未确认，请刷新设备状态。"
                    }
                    _snapshot.value = prior.copy(isDeviceOnline = null, statusLabel = status)
                }
                if (recordHistory) {
                    _statusMessage.value = message
                    syncWidgetStatus("操作失败", message)
                    // 保存失败历史
                    val history = OperationHistory(
                        type = operationType,
                        success = false,
                        message = message,
                    )
                    store.saveHistory(history)
                    if (!closing) _feedbackEvent.value = FeedbackEvent(
                        type = FeedbackEvent.FeedbackType.ERROR,
                        message = message,
                    )
                }
            } finally {
                if (generation == operationGeneration) {
                    releaseBusy(BusyOwner.OPERATION)
                    operationJob = null
                }
            }
        }
        operationJob = job
        job.start()
    }

    private fun DashboardSnapshot.withCloseBalance(previous: CloseBalance?): DashboardSnapshot {
        if (previous == null) return this
        val updated = previous.reconcile(this, store.loadPendingSettlements(), store::loadHistory)
        if (updated?.charge != null && previous.charge == null) RecentDiagnostics.record(DiagnosticEvent.SETTLED)
        return copy(closeBalance = updated)
    }

    private fun schedulePostCloseSync(
        config: HotWaterConfig,
        operationGenerationAtClose: Long,
        historyId: Long,
    ) {
        settlementSyncJob?.cancel()
        settlementSyncJob = viewModelScope.launch {
            for (delayMs in POST_CLOSE_SYNC_DELAYS_MS) {
                delay(delayMs)
                if (operationGenerationAtClose != operationGeneration) return@launch

                val result = try {
                    repository.check(config)
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: CredentialExpiredException) {
                    showCredentialExpiryPrompt(force = true)
                    return@launch
                } catch (_: Exception) {
                    continue
                }
                if (operationGenerationAtClose != operationGeneration) return@launch

                result.snapshot?.let { _snapshot.value = it.withCloseBalance(_snapshot.value?.closeBalance) }
                syncNotificationState()
                if (store.loadPendingSettlements().none { it.historyId == historyId }) {
                    if (serverBills.value.loaded) loadServerBills(serverBills.value.query, force = true)
                    return@launch
                }
            }
        }
    }

    private fun showCredentialExpiryPrompt(force: Boolean = false) {
        // Once the observable expiry state is already published, every controller sees the
        // same event. Do not restart root navigation for each bill/message retry. A forced
        // request is only allowed to override the user's explicit "skip" choice.
        if (_credentialExpired.value && credentialExpiryPrompted) return
        if (credentialExpirySkipped && !force) return
        RecentDiagnostics.record(DiagnosticEvent.AUTH_EXPIRED)
        credentialExpiryPrompted = true
        credentialExpirySkipped = false
        messagesController.clear()
        clearBathWork()
        billsController.clear()
        cancelNearbyPairing()
        stopNearbyScan()
        activeStateSyncJob?.cancel()
        activeStateSyncJob = null
        store.markCredentialsExpired()
        val expiredConfig = persistRuntimeInfoIfNeeded(store.loadConfig())
        _config.value = expiredConfig
        _snapshot.value = buildPlaceholderSnapshot(expiredConfig)
        _credentialExpired.value = true
        HotWaterWidgetUi.updateAllWidgets(getApplication())
        _statusMessage.value = CREDENTIAL_EXPIRED_MESSAGE
        _qzxyLoginState.value = QzxyLoginState(message = CREDENTIAL_EXPIRED_MESSAGE)
        _feedbackEvent.value = FeedbackEvent(
            type = FeedbackEvent.FeedbackType.WARNING,
            message = CREDENTIAL_EXPIRED_MESSAGE,
        )
    }

    private fun acquireBusy(owner: BusyOwner) {
        busyOwner = owner
        _busy.value = true
    }

    private fun releaseBusy(owner: BusyOwner) {
        if (busyOwner == owner) {
            busyOwner = null
            _busy.value = false
        }
    }

    private fun persistRuntimeInfoIfNeeded(config: HotWaterConfig): HotWaterConfig {
        val prepared = RuntimeDeviceInfoResolver.enrichConfig(getApplication(), config)
        if (prepared != config) {
            store.saveConfig(prepared)
        }
        return prepared
    }

    private fun buildPlaceholderSnapshot(config: HotWaterConfig): DashboardSnapshot {
        val cachedOrderNo = store.loadOrderNo()
        return DashboardSnapshot(
            balanceYuan = null,
            balanceLabel = "--",
            userLabel = config.telephone.takeIf { it.isNotBlank() }
                ?.let { HotWaterConfig.maskMiddle(it, 3, 4) }
                ?: "未填写账号",
            deviceName = if (config.snCode.isBlank()) "尚未绑定设备" else "热水设备待刷新",
            locationLabel = if (config.isComplete()) "点刷新余额后自动识别宿舍位置" else "先完成配置后再自动识别",
            statusLabel = when {
                config.hasAccount() && !config.isComplete() -> "可直接使用浴室与使用码，远程开水需先绑定设备。"
                !config.isComplete() -> "请先登录校园账户。"
                !cachedOrderNo.isNullOrBlank() -> "已缓存订单号，主按钮现在会显示为关。"
                else -> "当前没有缓存订单号，主按钮现在会显示为开。"
            },
            orderNo = cachedOrderNo,
            hasCachedOrder = !cachedOrderNo.isNullOrBlank(),
            isDeviceBusyByOther = false,
        )
    }

    private fun syncWidgetStatus(title: String, summary: String) {
        _snapshot.value?.let { store.saveWidgetSnapshot(it, store.loadStateGeneration()) }
        store.saveWidgetState(
            title = title,
            message = HotWaterUiText.firstMeaningfulLine(summary).ifBlank { "请求已执行。" },
            isBusy = false,
            skipIfBusy = true,
        )
        HotWaterWidgetUi.updateAllWidgets(getApplication())
        try {
            TileService.requestListeningState(
                getApplication(), ComponentName(getApplication(), HotWaterTileService::class.java),
            )
        } catch (_: RuntimeException) {
            // Some ROMs reject listening requests when the tile has not been added.
        }
    }

    private fun syncNotificationState() {
        val hasCachedOrder = !store.loadOrderNo().isNullOrBlank()
        if (hasCachedOrder) {
            HotWaterNotificationService.show(getApplication())
        } else {
            HotWaterNotificationService.dismiss(getApplication())
        }
    }

    private fun ensureActiveStateSyncLoop() {
        if (!appInForeground || store.requiresReauthentication()) {
            return
        }
        if (!store.loadConfig().isComplete()) {
            activeStateSyncJob?.cancel()
            activeStateSyncJob = null
            return
        }
        if (activeStateSyncJob?.isActive == true) {
            return
        }
        activeStateSyncJob = viewModelScope.launch {
            try {
                while (appInForeground && store.loadConfig().isComplete()) {
                    delay(ACTIVE_STATE_SYNC_INTERVAL_MS)
                    if (!appInForeground || store.requiresReauthentication() || !store.loadConfig().isComplete()) {
                        break
                    }
                    refreshBalance(announce = false, recordHistory = false)
                }
            } finally {
                if (activeStateSyncJob === currentCoroutineContext()[Job]) {
                    activeStateSyncJob = null
                }
            }
        }
    }

    override fun onCleared() {
        stopNearbyScan()
        super.onCleared()
    }

    companion object {
        private const val LOW_BALANCE_WARNING_YUAN = 5.0
        private const val SMS_CODE_COOLDOWN_SECONDS = 60
        private const val ACTIVE_STATE_SYNC_INTERVAL_MS = 30_000L
        private val POST_CLOSE_SYNC_DELAYS_MS = longArrayOf(
            350L,
            900L,
            1_800L,
            3_200L,
        )
    }
}
