package cn.qzxy.hotwater

import org.junit.Assert.*
import org.junit.Test

class DigitWheelTest {
    @Test fun wheelStartsGentlyAndLandsOnEveryTargetWithoutReversing() {
        for (place in 0..7) {
            val wheel = DigitWheel(place)
            assertEquals(4f, wheel.spin(4f, 0f), 0f)
            assertTrue(wheel.spin(4f, .05f) - 4f < .03f)
            for (elapsed in listOf(.03f, .22f, 1.13f, 17.3f)) {
                val from = wheel.spin(4f, elapsed)
                for (target in 0..9) {
                    val stop = wheel.stop(from, target)
                    var prior = from
                    for (step in 1..100) {
                        val now = stop.position(stop.duration * step / 100f)
                        assertTrue(now >= prior - .00001f)
                        prior = now
                    }
                    assertEquals(target.toFloat(), kotlin.math.round(prior) % 10f, 0f)
                    assertEquals(prior, stop.position(stop.duration * .99f), .004f)
                }
            }
        }
    }
}
