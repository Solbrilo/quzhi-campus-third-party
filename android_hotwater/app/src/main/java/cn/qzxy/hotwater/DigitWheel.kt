package cn.qzxy.hotwater

/** Position in digit heights, time in seconds. */
internal class DigitWheel(place: Int) {
    private val speed = 12.5f - place.coerceIn(0, 8) * .3f
    private val ramp = .62f
    private var rampElapsed = 0f

    // Integral of smoothstep velocity. Run it backwards for a soft landing.
    private fun rampDistance(seconds: Float, duration: Float): Float {
        val t = (seconds / duration).coerceIn(0f, 1f)
        return speed * duration * t * t * t * (1f - .5f * t)
    }

    fun spin(from: Float, seconds: Float): Float {
        rampElapsed = seconds.coerceIn(0f, ramp)
        val distance = rampDistance(rampElapsed, ramp) + speed * (seconds - rampElapsed)
        return (from + distance) % 10f
    }

    fun stop(from: Float, target: Int) = Stop(from, target, rampElapsed)

    inner class Stop(private val from: Float, target: Int, private val elapsed: Float) {
        // A fast settlement can arrive while the wheel is still accelerating.
        private val remainingRamp = ramp - elapsed
        private val rampEnd = from + (speed * ramp / 2f - rampDistance(elapsed, ramp))
        // Choose the first occurrence with enough space for at least 640 ms of braking.
        private val minimum = rampEnd + speed * .64f / 2f
        private val end = target + 10f * kotlin.math.ceil((minimum - target) / 10f)
        private val travel = (end - rampEnd) / speed
        private val braking = (2f * travel).coerceAtMost(1.04f)
        private val brakeStart = remainingRamp + (travel - braking / 2f)
        val duration = brakeStart + braking

        fun position(seconds: Float): Float = when {
            seconds <= 0f -> from
            seconds < remainingRamp -> from + (rampDistance(elapsed + seconds, ramp) - rampDistance(elapsed, ramp))
            seconds < brakeStart -> rampEnd + speed * (seconds - remainingRamp)
            else -> end - rampDistance(duration - seconds, braking)
        }
    }
}
