package cn.qzxy.hotwater

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException

/** Account-level bath house endpoints. They need no Bluetooth, location or bound heater. */
interface BathRemoteDataSource {
    suspend fun bathRooms(config: HotWaterConfig): JSONObject
    suspend fun bathRank(config: HotWaterConfig, bathroomId: Int): JSONObject
}

data class BathRoom(
    val bathroomId: Int,
    val bathroomName: String,
    val areaId: Int?,
    val areaName: String,
    val maxReservationNum: Int?,
)

data class BathDevice(
    val deviceId: Int,
    val deviceName: String,
    val isUse: Int,
    val rankCount: Int,
) {
    val inUse: Boolean get() = isUse == 1
}

data class BathRank(
    val devices: List<BathDevice>,
    val usingNumber: Int,
    val spareNumber: Int,
    val rankNo: Int,
    val bookingNumber: Int,
    val maxBookingNum: Int,
    val remainBookingNum: Int,
)

data class BathFloorGroup(
    val floor: Int?,
    val label: String,
    val devices: List<BathDevice>,
)

internal object BathParser {
    fun parseRooms(payload: JSONObject): List<BathRoom> {
        QzxyLoginProtocol.requireSuccessfulResponse(payload)
        if (!payload.has("data")) throw IOException("浴室列表响应缺少数据")
        if (payload.isNull("data")) return emptyList()
        val rows = payload.optJSONArray("data") ?: throw IOException("无法识别浴室列表")
        return (0 until rows.length()).mapNotNull { index ->
            val row = rows.optJSONObject(index) ?: return@mapNotNull null
            val id = row.optionalInt("bathroomId") ?: return@mapNotNull null
            if (id <= 0) return@mapNotNull null
            BathRoom(
                bathroomId = id,
                bathroomName = row.optString("bathroomName").trim().ifBlank { "浴室 $id" },
                areaId = row.optionalInt("areaId"),
                areaName = row.optString("areaName").trim(),
                maxReservationNum = row.optionalInt("maxReservationNum"),
            )
        }.distinctBy { it.bathroomId }
    }

    fun parseRank(payload: JSONObject): BathRank {
        QzxyLoginProtocol.requireSuccessfulResponse(payload)
        if (!payload.has("data")) throw IOException("设备状态响应缺少数据")
        val data = payload.optJSONObject("data") ?: throw IOException("无法识别设备状态")
        val array = data.optJSONArray("deviceList") ?: JSONArray()
        val devices = (0 until array.length()).mapNotNull { index ->
            val row = array.optJSONObject(index) ?: return@mapNotNull null
            val name = row.optString("deviceName").trim()
            val id = row.optionalInt("deviceId") ?: -1
            if (id < 0 && name.isBlank()) return@mapNotNull null
            BathDevice(
                deviceId = id,
                deviceName = name.ifBlank { id.toString() },
                isUse = row.optionalInt("isUse") ?: -1,
                rankCount = row.optionalInt("rankCount") ?: 0,
            )
        }
        val using = devices.count { it.inUse }
        return BathRank(
            devices = devices.sortedWith(
                compareBy<BathDevice>({ bathDeviceNumber(it.deviceName) ?: Int.MAX_VALUE }, { it.deviceName }),
            ),
            usingNumber = data.optionalInt("usingNumber") ?: using,
            spareNumber = data.optionalInt("spareNumber") ?: devices.count { it.isUse == 0 },
            rankNo = data.optionalInt("rankNo") ?: 0,
            bookingNumber = data.optionalInt("bookingNumber") ?: 0,
            maxBookingNum = data.optionalInt("maxBookingNum") ?: 0,
            remainBookingNum = data.optionalInt("remainBookingNum") ?: 0,
        )
    }
}

private fun JSONObject.optionalInt(key: String): Int? {
    if (!has(key) || isNull(key)) return null
    return when (val raw = opt(key)) {
        is Number -> raw.toInt()
        is String -> raw.trim().toIntOrNull()
        else -> null
    }
}

/** Extracts the numeric part of a bath device name such as "503号". */
fun bathDeviceNumber(deviceName: String): Int? =
    Regex("\\d+").find(deviceName)?.value?.toIntOrNull()

/**
 * The server has no floor field. For this school's bath houses the leading digit of the
 * device number is the floor (1-99 = 1层, 2xx = 2层, 401号 = 4层, 101号 = 1层).
 * Stray numbers such as 897号, 912号, 931号, 969号, 761号 are NOT real floors;
 * floors() below filters them out by checking the canonical room numbering.
 */
fun bathFloorOf(deviceName: String): Int? {
    val number = bathDeviceNumber(deviceName) ?: return null
    if (number < 100) return 1
    return number / 100
}

/**
 * A floor is real only when it contains at least one canonical room numbered
 * `floor*100 + 1..9` (e.g. 401号..409号 for 4层, 101号 for 1层). This removes stray
 * devices with out-of-range prefixes (897号/931号/969号/999号/761号/716号) without
 * hardcoding the building's maximum floor.
 */
private fun isCanonicalFloorDevice(deviceName: String): Boolean {
    val number = bathDeviceNumber(deviceName) ?: return false
    if (number < 100) return true
    return number % 100 in 1..9
}

fun BathRank.floors(): List<Int> {
    val canonical = devices
        .filter { isCanonicalFloorDevice(it.deviceName) }
        .mapNotNull { bathFloorOf(it.deviceName) }
        .distinct().sorted()
    return canonical
}

/** Returns a view of the same rank restricted to one floor; null keeps every device. */
fun BathRank.forFloor(floor: Int?): BathRank {
    if (floor == null) return this
    val subset = devices.filter { bathFloorOf(it.deviceName) == floor }
    val using = subset.count { it.inUse }
    return copy(
        devices = subset,
        usingNumber = using,
        spareNumber = subset.count { it.isUse == 0 },
        bookingNumber = subset.sumOf { it.rankCount },
    )
}

fun groupBathDevicesByFloor(devices: List<BathDevice>): List<BathFloorGroup> {
    val validFloors = devices.filter { isCanonicalFloorDevice(it.deviceName) }
        .mapNotNull { bathFloorOf(it.deviceName) }.toSet()
    return devices.groupBy { device ->
        bathFloorOf(device.deviceName)?.takeIf { it in validFloors }
    }
        .map { (floor, list) ->
            BathFloorGroup(
                floor = floor,
                label = if (floor == null) "其它编号" else "${floor}层",
                devices = list.sortedWith(
                    compareBy({ bathDeviceNumber(it.deviceName) ?: Int.MAX_VALUE }, { it.deviceName }),
                ),
            )
        }
        .sortedWith(compareBy<BathFloorGroup>({ it.floor ?: Int.MAX_VALUE }, { it.label }))
}

data class BathState(
    val rooms: List<BathRoom> = emptyList(),
    val roomsLoading: Boolean = false,
    val roomsLoaded: Boolean = false,
    val roomsError: String? = null,
    val selectedBathroomId: Int? = null,
    val rank: BathRank? = null,
    val rankLoading: Boolean = false,
    val rankError: String? = null,
    val updatedAtMillis: Long? = null,
    val loginRequired: Boolean = false,
    val selectedFloor: Int? = null,
) {
    val loading: Boolean get() = roomsLoading || rankLoading
}

/** Owns request cancellation and publication order for the bath house page. */
internal class BathController(
    private val scope: CoroutineScope,
    private val remote: BathRemoteDataSource,
    private val onCredentialExpired: () -> Unit,
    private val preferredBathroomId: () -> Int? = { null },
    private val onBathroomSelected: (Int) -> Unit = {},
    private val preferredFloor: () -> Int? = { null },
    private val onFloorSelected: (Int?) -> Unit = {},
    private val nowMillis: () -> Long = System::currentTimeMillis,
) {
    private val mutableState = MutableStateFlow(BathState(selectedFloor = preferredFloor()))
    val state = mutableState.asStateFlow()
    private var generation = 0L
    private var job: Job? = null
    private var accountKey: String? = null

    fun bind(config: HotWaterConfig) {
        val key = config.accountRequestKey()
        if (accountKey != key) {
            clear()
            accountKey = key
        }
    }

    fun clear() {
        generation++
        job?.cancel()
        job = null
        accountKey = null
        mutableState.value = BathState(selectedFloor = preferredFloor())
    }

    fun load(config: HotWaterConfig, force: Boolean = false) {
        bind(config)
        if (!config.hasAccount()) {
            mutableState.value = BathState(loginRequired = true, selectedFloor = preferredFloor())
            return
        }
        val before = mutableState.value
        if (!force && before.roomsLoaded && before.rank != null) return
        if (before.loading) return
        val requestGeneration = ++generation
        job?.cancel()
        mutableState.value = before.copy(
            roomsLoading = true,
            roomsError = null,
            rankError = null,
            loginRequired = false,
        )
        job = scope.launch {
            try {
                val rooms = BathParser.parseRooms(remote.bathRooms(config))
                if (requestGeneration != generation) return@launch
                val selected = before.selectedBathroomId
                    ?.takeIf { id -> rooms.any { it.bathroomId == id } }
                    ?: preferredBathroomId()?.takeIf { id -> rooms.any { it.bathroomId == id } }
                    ?: rooms.firstOrNull()?.bathroomId
                if (selected != null) onBathroomSelected(selected)
                mutableState.value = mutableState.value.copy(
                    rooms = rooms,
                    roomsLoaded = true,
                    roomsLoading = false,
                    selectedBathroomId = selected,
                    rank = before.rank.takeIf { selected == before.selectedBathroomId },
                    updatedAtMillis = before.updatedAtMillis.takeIf { selected == before.selectedBathroomId },
                )
                if (selected != null) {
                    try {
                        loadRankLocked(config, selected, requestGeneration)
                    } catch (cancelled: CancellationException) {
                        throw cancelled
                    } catch (expired: CredentialExpiredException) {
                        throw expired
                    } catch (error: Exception) {
                        if (requestGeneration == generation) {
                            mutableState.value = mutableState.value.copy(
                                rankLoading = false,
                                rankError = HotWaterUiText.summarizeError(error),
                            )
                        }
                    }
                } else {
                    mutableState.value = mutableState.value.copy(rank = null, rankLoading = false)
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (expired: CredentialExpiredException) {
                expire(requestGeneration)
            } catch (error: Exception) {
                if (requestGeneration == generation) {
                    mutableState.value = mutableState.value.copy(
                        roomsLoading = false,
                        roomsError = HotWaterUiText.summarizeError(error),
                    )
                }
            }
        }
    }

    fun select(config: HotWaterConfig, bathroomId: Int) {
        bind(config)
        if (!config.hasAccount()) {
            mutableState.value = BathState(loginRequired = true, selectedFloor = preferredFloor())
            return
        }
        val before = mutableState.value
        if (before.rooms.none { it.bathroomId == bathroomId }) return
        if (before.loading) return
        val requestGeneration = ++generation
        job?.cancel()
        onBathroomSelected(bathroomId)
        mutableState.value = before.copy(
            selectedBathroomId = bathroomId,
            updatedAtMillis = before.updatedAtMillis.takeIf { before.selectedBathroomId == bathroomId },
            rank = before.rank.takeIf { before.selectedBathroomId == bathroomId },
            rankLoading = true,
            rankError = null,
            loginRequired = false,
        )
        job = scope.launch {
            try {
                loadRankLocked(config, bathroomId, requestGeneration)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (expired: CredentialExpiredException) {
                expire(requestGeneration)
            } catch (error: Exception) {
                if (requestGeneration == generation) {
                    mutableState.value = mutableState.value.copy(
                        rankLoading = false,
                        rankError = HotWaterUiText.summarizeError(error),
                    )
                }
            }
        }
    }

    private suspend fun loadRankLocked(config: HotWaterConfig, bathroomId: Int, requestGeneration: Long) {
        if (requestGeneration != generation) return
        mutableState.value = mutableState.value.copy(rankLoading = true, rankError = null)
        val rank = BathParser.parseRank(remote.bathRank(config, bathroomId))
        if (requestGeneration != generation) return
        // A floor remembered from another building may not exist here; fall back to all floors.
        val floors = rank.floors()
        val floor = mutableState.value.selectedFloor
        val resolvedFloor = floor?.takeIf { it in floors }
        if (resolvedFloor != floor) onFloorSelected(resolvedFloor)
        mutableState.value = mutableState.value.copy(
            rank = rank,
            rankLoading = false,
            rankError = null,
            updatedAtMillis = nowMillis(),
            selectedFloor = resolvedFloor,
        )
    }

    /** Floor selection is local and needs no request; it drives both the bath page and home card. */
    fun selectFloor(floor: Int?) {
        val current = mutableState.value
        if (current.selectedFloor == floor) return
        val floors = current.rank?.floors().orEmpty()
        if (floor != null && floor !in floors) return
        onFloorSelected(floor)
        mutableState.value = current.copy(selectedFloor = floor)
    }

    private fun expire(requestGeneration: Long) {
        if (requestGeneration != generation) return
        mutableState.value = BathState(loginRequired = true, selectedFloor = preferredFloor())
        onCredentialExpired()
    }
}
