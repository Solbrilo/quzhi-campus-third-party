package cn.qzxy.hotwater

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BathStatusTest {
    private val config = HotWaterConfig(682, 102, 103, "test-session", "test-phone", "")

    private fun roomsPayload() = JSONObject(
        """
        {"success":true,"errorCode":0,"data":[
          {"bathroomId":583,"projectId":682,"bathroomName":"1号楼浴室","areaId":15,"areaName":"1号楼-1层","maxReservationNum":40},
          {"bathroomId":589,"projectId":682,"bathroomName":"7号楼浴室","areaId":621,"areaName":"7号楼-1层","maxReservationNum":40}
        ]}
        """.trimIndent(),
    )

    private fun rankPayload(using: Int = 2, spare: Int = 3) = JSONObject(
        """
        {"success":true,"errorCode":0,"data":{
          "deviceList":[
            {"deviceId":306,"deviceName":"6号","isUse":0,"macAddress":null,"rankCount":0},
            {"deviceId":85,"deviceName":"201号","isUse":1,"macAddress":null,"rankCount":0},
            {"deviceId":99,"deviceName":"503号","isUse":0,"macAddress":null,"rankCount":0},
            {"deviceId":110,"deviceName":"401号","isUse":1,"macAddress":null,"rankCount":0},
            {"deviceId":318,"deviceName":"481号","isUse":0,"macAddress":null,"rankCount":0}
          ],
          "rankNo":0,"spareNumber":$spare,"usingNumber":$using,
          "bookingNumber":0,"maxBookingNum":0,"remainBookingNum":0
        }}
        """.trimIndent(),
    )

    @Test fun parsesRoomsAndSkipsInvalidRows() {
        val rooms = BathParser.parseRooms(roomsPayload())
        assertEquals(listOf(583, 589), rooms.map { it.bathroomId })
        assertEquals("7号楼浴室", rooms[1].bathroomName)
        assertEquals("7号楼-1层", rooms[1].areaName)
    }

    @Test fun strayDeviceNumbersNeverInventHighFloors() {
        val payload = JSONObject(
            """{"success":true,"errorCode":0,"data":{"deviceList":[
                {"deviceId":1,"deviceName":"6号","isUse":0,"rankCount":0},
                {"deviceId":2,"deviceName":"503号","isUse":0,"rankCount":0},
                {"deviceId":3,"deviceName":"897号","isUse":0,"rankCount":0},
                {"deviceId":4,"deviceName":"912号","isUse":0,"rankCount":0}
            ]}}""",
        )
        val rank = BathParser.parseRank(payload)
        assertEquals(listOf(1, 5), rank.floors())
        assertTrue(rank.floors().all { it in 1..6 })
        val grouped = groupBathDevicesByFloor(rank.devices)
        assertEquals(listOf("1层", "5层", "其它编号"), grouped.map { it.label })
    }

    @Test fun parsesRankAndSortsByDeviceNumber() {
        val rank = BathParser.parseRank(rankPayload())
        assertEquals(listOf("6号", "201号", "401号", "481号", "503号"), rank.devices.map { it.deviceName })
        assertEquals(2, rank.devices.count { it.inUse })
        assertEquals(2, rank.usingNumber)
        assertEquals(3, rank.spareNumber)
    }

    @Test fun floorConventionAndGrouping() {
        assertEquals(1, bathFloorOf("6号"))
        assertEquals(1, bathFloorOf("53号"))
        assertEquals(2, bathFloorOf("201号"))
        assertEquals(4, bathFloorOf("481号"))
        assertEquals(5, bathFloorOf("503号"))
        assertEquals(6, bathFloorOf("606号"))
        // 编号前缀本身只表示"编号/100"，真实楼层由 floors() 按标准房号(floor*100+1..9)筛选
        assertEquals(8, bathFloorOf("897号"))
        assertEquals(9, bathFloorOf("912号"))
        assertNull(bathFloorOf("没有数字"))

        val groups = groupBathDevicesByFloor(BathParser.parseRank(rankPayload()).devices)
        assertEquals(listOf(1, 2, 4, 5), groups.map { it.floor })
        assertEquals(listOf("6号"), groups.first().devices.map { it.deviceName })
        assertEquals("1层", groups.first().label)
    }

    @Test fun canonicalFloorsIgnoreStrayDeviceNumbers() {
        // 7号楼实测：897号/912号 不是 8/9 层，不能出现在楼层下拉里
        val rank = BathParser.parseRank(rankPayload())
        assertEquals(listOf(1, 2, 4, 5), rank.floors())

        // 1号楼：761号 不是 7 层；6层有 601..606 标准房号
        val rank1 = BathParser.parseRank(JSONObject("""{"success":true,"data":{"deviceList":[
            {"deviceId":1,"deviceName":"6号","isUse":0},
            {"deviceId":2,"deviceName":"201号","isUse":0},
            {"deviceId":3,"deviceName":"401号","isUse":0},
            {"deviceId":4,"deviceName":"501号","isUse":0},
            {"deviceId":5,"deviceName":"601号","isUse":0},
            {"deviceId":6,"deviceName":"761号","isUse":0}
        ]}}"""))
        assertEquals(listOf(1, 2, 4, 5, 6), rank1.floors())
    }

    @Test fun serviceFailureIsNotAnEmptyRoomList() {
        assertTrue(runCatching {
            BathParser.parseRooms(JSONObject("""{"success":false,"errorCode":1,"errorMessage":"失败","data":[]}"""))
        }.isFailure)
        assertTrue(runCatching {
            BathParser.parseRank(JSONObject("""{"success":true,"data":null}"""))
        }.isFailure)
    }

    @Test fun controllerLoadsRoomsThenRankForFirstRoom() = runBlocking {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        var rankCalls = 0
        val remote = object : BathRemoteDataSource {
            override suspend fun bathRooms(config: HotWaterConfig): JSONObject = roomsPayload()
            override suspend fun bathRank(config: HotWaterConfig, bathroomId: Int): JSONObject {
                rankCalls++
                return rankPayload()
            }
        }
        val controller = BathController(scope, remote, onCredentialExpired = { })
        try {
            controller.load(config)
            withTimeout(1000) { while (controller.state.value.rank == null) yield() }
            val state = controller.state.value
            assertEquals(583, state.selectedBathroomId)
            assertEquals(2, state.rooms.size)
            assertFalse(state.loading)
            assertEquals(1, rankCalls)
        } finally {
            scope.cancel()
        }
    }

    @Test fun selectingAnotherRoomReplacesRank() = runBlocking {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        val requested = mutableListOf<Int>()
        val remote = object : BathRemoteDataSource {
            override suspend fun bathRooms(config: HotWaterConfig): JSONObject = roomsPayload()
            override suspend fun bathRank(config: HotWaterConfig, bathroomId: Int): JSONObject {
                requested += bathroomId
                return rankPayload()
            }
        }
        val controller = BathController(scope, remote, onCredentialExpired = { })
        try {
            controller.load(config)
            withTimeout(1000) { while (controller.state.value.rank == null) yield() }
            controller.select(config, 589)
            withTimeout(1000) { while (controller.state.value.rank == null || controller.state.value.selectedBathroomId != 589) yield() }
            assertEquals(listOf(583, 589), requested)
        } finally {
            scope.cancel()
        }
    }

    @Test fun expiredCredentialNotifiesOnceAndRequiresLogin() = runBlocking {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        var expired = 0
        val remote = object : BathRemoteDataSource {
            override suspend fun bathRooms(config: HotWaterConfig): JSONObject = roomsPayload()
            override suspend fun bathRank(config: HotWaterConfig, bathroomId: Int): JSONObject =
                throw CredentialExpiredException()
        }
        val controller = BathController(scope, remote, onCredentialExpired = { expired++ })
        try {
            controller.load(config)
            withTimeout(1000) { while (!controller.state.value.loginRequired) yield() }
            assertEquals(1, expired)
            assertTrue(controller.state.value.loginRequired)
        } finally {
            scope.cancel()
        }
    }

    @Test fun clearCancelsLateResponse() = runBlocking {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        val gate = kotlinx.coroutines.CompletableDeferred<Unit>()
        val remote = object : BathRemoteDataSource {
            override suspend fun bathRooms(config: HotWaterConfig): JSONObject {
                gate.await()
                return roomsPayload()
            }
            override suspend fun bathRank(config: HotWaterConfig, bathroomId: Int): JSONObject = rankPayload()
        }
        val controller = BathController(scope, remote, onCredentialExpired = { })
        try {
            controller.load(config)
            controller.clear()
            gate.complete(Unit)
            yield()
            assertTrue(controller.state.value.rooms.isEmpty())
            assertNull(controller.state.value.rank)
        } finally {
            gate.complete(Unit)
            scope.cancel()
        }
    }

    @Test fun floorFilterComputesSubsetCounts() {
        val rank = BathParser.parseRank(rankPayload())
        assertEquals(listOf(1, 2, 4, 5), rank.floors())
        val fifth = rank.forFloor(5)
        assertEquals(listOf("503号"), fifth.devices.map { it.deviceName })
        assertEquals(0, fifth.usingNumber)
        assertEquals(1, fifth.spareNumber)
        val all = rank.forFloor(null)
        assertEquals(rank, all)
    }

    @Test fun selectingFloorUpdatesStateAndRemembersChoice() = runBlocking {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        var saved: Int? = null
        var preferred: Int? = 4
        val remote = object : BathRemoteDataSource {
            override suspend fun bathRooms(config: HotWaterConfig): JSONObject = roomsPayload()
            override suspend fun bathRank(config: HotWaterConfig, bathroomId: Int): JSONObject = rankPayload()
        }
        val controller = BathController(scope, remote, onCredentialExpired = { },
            preferredFloor = { preferred }, onFloorSelected = { saved = it })
        try {
            controller.load(config)
            withTimeout(1000) { while (controller.state.value.rank == null) yield() }
            assertEquals(4, controller.state.value.selectedFloor)
            controller.selectFloor(5)
            assertEquals(5, controller.state.value.selectedFloor)
            assertEquals(5, saved)
            controller.selectFloor(null)
            assertNull(controller.state.value.selectedFloor)
            assertNull(saved)
            controller.selectFloor(99)
            assertEquals(null, controller.state.value.selectedFloor)
        } finally {
            scope.cancel()
        }
    }

    @Test fun restartRestoresRoomAndFloorIncludingExplicitAllFloors() = runBlocking {
        var room: Int? = null
        var floor: Int? = null
        val remote = object : BathRemoteDataSource {
            override suspend fun bathRooms(config: HotWaterConfig) = roomsPayload()
            override suspend fun bathRank(config: HotWaterConfig, bathroomId: Int) = rankPayload()
        }
        fun restart() = BathController(
            CoroutineScope(coroutineContext + Dispatchers.Unconfined), remote, onCredentialExpired = {},
            preferredBathroomId = { room }, onBathroomSelected = { room = it },
            preferredFloor = { floor }, onFloorSelected = { floor = it },
        ).also { it.load(config) }

        val first = restart()
        first.select(config, 589)
        first.selectFloor(4)
        val reopened = restart()
        assertEquals(589, reopened.state.value.selectedBathroomId)
        assertEquals(4, reopened.state.value.selectedFloor)
        reopened.selectFloor(null)
        val all = restart()
        assertEquals(589, all.state.value.selectedBathroomId)
        assertNull(all.state.value.selectedFloor)
    }

    @Test fun changingAccountReloadsFloorFromTheNewAccount() = runBlocking {
        var floor: Int? = 4
        val remote = object : BathRemoteDataSource {
            override suspend fun bathRooms(config: HotWaterConfig) = roomsPayload()
            override suspend fun bathRank(config: HotWaterConfig, bathroomId: Int) = rankPayload()
        }
        val controller = BathController(this, remote, onCredentialExpired = {},
            preferredFloor = { floor }, onFloorSelected = { floor = it })
        controller.bind(config)
        assertEquals(4, controller.state.value.selectedFloor)
        floor = null
        controller.bind(config.copy(accountId = 104))
        assertNull(controller.state.value.selectedFloor)
    }

    @Test fun rememberedFloorMissingInNewBuildingFallsBackToAllFloors() = runBlocking {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        var saved: Int? = 9
        val remote = object : BathRemoteDataSource {
            override suspend fun bathRooms(config: HotWaterConfig): JSONObject = roomsPayload()
            override suspend fun bathRank(config: HotWaterConfig, bathroomId: Int): JSONObject = rankPayload()
        }
        val controller = BathController(scope, remote, onCredentialExpired = { },
            preferredFloor = { 9 }, onFloorSelected = { saved = it })
        try {
            controller.load(config)
            withTimeout(1000) { while (controller.state.value.rank == null) yield() }
            assertNull(controller.state.value.selectedFloor)
            assertNull(saved)
        } finally {
            scope.cancel()
        }
    }
}
