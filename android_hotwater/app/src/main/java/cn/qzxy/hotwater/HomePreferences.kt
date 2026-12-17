package cn.qzxy.hotwater

import android.content.Context
import android.content.SharedPreferences

enum class HomeMode(val storageValue: String) {
    USE_CODE("use_code"),
    SWITCH("switch");

    companion object {
        fun fromStorage(value: String?): HomeMode =
            entries.firstOrNull { it.storageValue == value } ?: SWITCH
    }
}

/** UI-only preferences: survive logout and data clearing, like theme and appearance settings. */
object HomeModePreferences {
    private const val PREFS_NAME = "hotwater_ui_preferences"
    private const val KEY_HOME_MODE = "home_mode"
    private const val KEY_BATHROOM_ID = "bathroom_id"
    private const val KEY_BATH_FLOOR = "bath_floor"

    private fun prefs(context: Context): SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun loadHomeMode(context: Context): HomeMode =
        HomeMode.fromStorage(prefs(context).getString(KEY_HOME_MODE, null))

    fun saveHomeMode(context: Context, mode: HomeMode) {
        prefs(context).edit().putString(KEY_HOME_MODE, mode.storageValue).apply()
    }

    fun loadBathroomId(context: Context): Int? =
        prefs(context).getInt(KEY_BATHROOM_ID, -1).takeIf { it > 0 }

    fun saveBathroomId(context: Context, bathroomId: Int) {
        prefs(context).edit().putInt(KEY_BATHROOM_ID, bathroomId).apply()
    }

    /** null means "all floors". */
    fun loadBathFloor(context: Context): Int? =
        prefs(context).getInt(KEY_BATH_FLOOR, -1).takeIf { it >= 0 }

    fun saveBathFloor(context: Context, floor: Int?) {
        val editor = prefs(context).edit()
        if (floor == null) editor.remove(KEY_BATH_FLOOR) else editor.putInt(KEY_BATH_FLOOR, floor)
        editor.apply()
    }
}
