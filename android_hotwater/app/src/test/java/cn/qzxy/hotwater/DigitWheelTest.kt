package cn.qzxy.hotwater

import org.junit.Assert.*
import org.junit.Test

class DigitWheelTest {
    @Test fun wheelBuildsSpeedGraduallyThenSlowsWithoutAJumpAtSettlement() {
        for (place in 0..8) {
            val wheel = DigitWheel(place)
            val step = .01f
            val startSpeeds = (0..6).map {
                val t = it * .1f
                (wheel.spin(0f, t + step) - wheel.spin(0f, t)) / step
            }
            assertTrue(startSpeeds.zipWithNext().all { (a, b) -> b > a })
            val cruise = startSpeeds.last()
            assertTrue(startSpeeds.first() < .01f)
            assertTrue(startSpeeds[3] in .4f * cruise.. .6f * cruise)

            val from = wheel.spin(0f, .8f)
            for (target in 0..9) {
                val stop = wheel.stop(from, target)
                fun speedAt(t: Float) = (stop.position(t + step) - stop.position(t)) / step
                assertEquals(cruise, speedAt(0f), .05f)
                var previous = speedAt(0f)
                for (frame in 1..(stop.duration / step).toInt()) {
                    val speed = speedAt(frame * step)
                    assertTrue(speed <= previous + .001f)
                    previous = speed
                }
                assertTrue(speedAt(stop.duration - .3f) > cruise * .15f)
                assertTrue(speedAt(stop.duration - step) < .01f)
            }
        }
    }

    @Test fun earlySettlementContinuesTheSameAcceleration() {
        val wheel = DigitWheel(0)
        val from = wheel.spin(3f, .12f)
        val stop = wheel.stop(from, 3)
        for (frame in 0..45) {
            val t = frame * .01f
            assertEquals(wheel.spin(3f, .12f + t), stop.position(t), .00001f)
        }
        assertEquals(3f, stop.position(stop.duration) % 10f, 0f)
    }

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
