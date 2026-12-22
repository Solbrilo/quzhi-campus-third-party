package cn.qzxy.hotwater

/** Position in digit heights. Integrating a smoothstep gives a gentle start at zero speed. */
internal class DigitWheel(place: Int) {
    private val speed = 10f - place.coerceIn(0, 8) * .45f
    private val ramp = .36f
    private var velocity = 0f

    fun spin(from: Float, seconds: Float): Float {
        val t = (seconds / ramp).coerceIn(0f, 1f)
        velocity = speed * t * t * (3f - 2f * t)
        val distance = if (seconds < ramp) ramp * t * t * t * (1f - t / 2f) else seconds - ramp / 2f
        return (from + distance * speed) % 10f
    }

    fun stop(from: Float, target: Int): Stop {
        var distance = (target - from + 10f) % 10f
        if (distance < .01f && velocity > .1f) distance += 10f
        val duration = (.32f + distance * .052f).coerceAtMost(.86f)
        return Stop(from, distance, velocity, duration)
    }

    /** A cubic Hermite curve joins the running wheel to a stationary target without overshoot. */
    class Stop(private val from: Float, private val distance: Float, speed: Float, val duration: Float) {
        private val slope = (speed * duration).coerceAtMost(3f * distance)
        fun position(seconds: Float): Float {
            val t = (seconds / duration).coerceIn(0f, 1f)
            return from + t * (slope * (1f - t) * (1f - t) + distance * t * (3f - 2f * t))
        }
    }
}
