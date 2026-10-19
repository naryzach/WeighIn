package com.naryzach.weighin.data

import android.content.Context
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.doublePreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.naryzach.weighin.core.BodyProfile
import com.naryzach.weighin.core.Sex
import com.naryzach.weighin.core.UnitSystem
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import java.time.LocalDate
import java.time.Period
import java.time.ZoneId

enum class ThemeMode { SYSTEM, LIGHT, DARK }

data class Settings(
    val profileSet: Boolean = false,
    val sex: Sex = Sex.MALE,
    /** Epoch day of the birthday; null until entered. */
    val birthEpochDay: Long? = null,
    val heightCm: Double = 175.0,
    val goalKg: Double? = null,
    val units: UnitSystem = UnitSystem.forLocale(),
    val scaleAddress: String? = null,
    val scaleName: String? = null,
    /** Write weigh-ins to Health Connect (and so to the Google Health app). */
    val healthConnect: Boolean = false,
    /** Also write lean mass, body water and metabolic rate (Google Health does not read them; other apps may). */
    val healthExtras: Boolean = false,
    val themeMode: ThemeMode = ThemeMode.SYSTEM,
    val trendsMetric: String = "WEIGHT",
    val trendsRange: String = "MONTH",
) {
    fun ageAt(timeMs: Long): Int {
        val birth = birthEpochDay?.let { LocalDate.ofEpochDay(it) } ?: return DEFAULT_AGE
        val day = java.time.Instant.ofEpochMilli(timeMs).atZone(ZoneId.systemDefault()).toLocalDate()
        return Period.between(birth, day).years.coerceAtLeast(0)
    }

    fun profileAt(timeMs: Long) = BodyProfile(sex, ageAt(timeMs), heightCm)

    companion object { const val DEFAULT_AGE = 35 }
}

private val Context.dataStore by preferencesDataStore("weighin_settings")

class SettingsStore(private val context: Context) {
    private object K {
        val profileSet = booleanPreferencesKey("profile_set")
        val sex = stringPreferencesKey("sex")
        val birth = longPreferencesKey("birth_epoch_day")
        val height = doublePreferencesKey("height_cm")
        val goal = doublePreferencesKey("goal_kg")
        val units = stringPreferencesKey("units")
        val scaleAddress = stringPreferencesKey("scale_address")
        val scaleName = stringPreferencesKey("scale_name")
        val healthConnect = booleanPreferencesKey("health_connect")
        val healthExtras = booleanPreferencesKey("health_extras")
        val theme = stringPreferencesKey("theme")
        val trendsMetric = stringPreferencesKey("trends_metric")
        val trendsRange = stringPreferencesKey("trends_range")
    }

    val flow: Flow<Settings> = context.dataStore.data.map { it.toSettings() }

    private fun Preferences.toSettings(): Settings {
        val d = Settings()
        return Settings(
            profileSet = this[K.profileSet] ?: d.profileSet,
            sex = this[K.sex]?.let { runCatching { Sex.valueOf(it) }.getOrNull() } ?: d.sex,
            birthEpochDay = this[K.birth],
            heightCm = this[K.height] ?: d.heightCm,
            goalKg = this[K.goal],
            units = this[K.units]?.let { runCatching { UnitSystem.valueOf(it) }.getOrNull() } ?: d.units,
            scaleAddress = this[K.scaleAddress],
            scaleName = this[K.scaleName],
            healthConnect = this[K.healthConnect] ?: d.healthConnect,
            healthExtras = this[K.healthExtras] ?: d.healthExtras,
            themeMode = this[K.theme]?.let { runCatching { ThemeMode.valueOf(it) }.getOrNull() } ?: d.themeMode,
            trendsMetric = this[K.trendsMetric] ?: d.trendsMetric,
            trendsRange = this[K.trendsRange] ?: d.trendsRange,
        )
    }

    suspend fun update(transform: (Settings) -> Settings) {
        context.dataStore.edit { p ->
            val s = transform(p.toSettings())
            p[K.profileSet] = s.profileSet
            p[K.sex] = s.sex.name
            p.setOrRemove(K.birth, s.birthEpochDay)
            p[K.height] = s.heightCm
            p.setOrRemove(K.goal, s.goalKg)
            p[K.units] = s.units.name
            p.setOrRemove(K.scaleAddress, s.scaleAddress)
            p.setOrRemove(K.scaleName, s.scaleName)
            p[K.healthConnect] = s.healthConnect
            p[K.healthExtras] = s.healthExtras
            p[K.theme] = s.themeMode.name
            p[K.trendsMetric] = s.trendsMetric
            p[K.trendsRange] = s.trendsRange
        }
    }

    private fun <T> androidx.datastore.preferences.core.MutablePreferences.setOrRemove(key: Preferences.Key<T>, value: T?) {
        if (value == null) remove(key) else this[key] = value
    }
}
