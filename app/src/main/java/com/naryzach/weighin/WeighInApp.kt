package com.naryzach.weighin

import android.app.Application
import androidx.room.Room
import com.naryzach.weighin.ble.ScaleManager
import com.naryzach.weighin.core.Analysis
import com.naryzach.weighin.data.AppDatabase
import com.naryzach.weighin.data.Measurement
import com.naryzach.weighin.data.MeasurementRepository
import com.naryzach.weighin.data.Settings
import com.naryzach.weighin.data.SettingsStore
import com.naryzach.weighin.health.HealthSync
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

class WeighInApp : Application() {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        container = AppContainer(this)
    }
}

data class SyncInfo(val atMs: Long, val outcome: HealthSync.Outcome)

/** Hand-wired dependencies; one instance for the life of the process. */
class AppContainer(app: Application) {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    val settings = SettingsStore(app)
    private val db = Room.databaseBuilder(app, AppDatabase::class.java, "weighin.db").build()
    val health = HealthSync(app, db.measurements())
    val repo = MeasurementRepository(db.measurements(), settings) { requestSync() }
    val scale = ScaleManager(app)

    /** Null until the settings file has been read, so the first frame never shows setup to someone already set up. */
    val settingsState: StateFlow<Settings?> = settings.flow.map<Settings, Settings?> { it }.stateIn(scope, SharingStarted.Eagerly, null)

    val analysis: StateFlow<Analysis> =
        repo.all.map { Analysis(it) }.flowOn(Dispatchers.Default).stateIn(scope, SharingStarted.Eagerly, Analysis.EMPTY)

    private val _saved = MutableSharedFlow<Measurement>(extraBufferCapacity = 4)
    /** A weigh-in that the scale just delivered and that is now in the history (the UI offers "undo"). */
    val saved: SharedFlow<Measurement> = _saved.asSharedFlow()

    val lastSync = MutableStateFlow<SyncInfo?>(null)

    private var syncJob: Job? = null

    init {
        scope.launch {
            scale.results.collect { r -> _saved.emit(repo.saveFromScale(r)) }
        }
        scope.launch {
            settings.flow.collect { s -> scale.units = s.units }
        }
    }

    /** Sync soon: a short delay lets a quick "undo" cancel out before anything leaves the phone. */
    fun requestSync() {
        syncJob?.cancel()
        syncJob = scope.launch { delay(3_000); syncNow() }
    }

    suspend fun syncNow(resendAll: Boolean = false): HealthSync.Outcome {
        val s = settings.flow.first()
        if (!s.healthConnect) return HealthSync.Outcome()
        val outcome = if (resendAll) health.resendAll(s.healthExtras) else health.sync(s.healthExtras)
        lastSync.value = SyncInfo(System.currentTimeMillis(), outcome)
        return outcome
    }
}
