package com.naryzach.weighin.health

import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.BasalMetabolicRateRecord
import androidx.health.connect.client.records.BodyFatRecord
import androidx.health.connect.client.records.BodyWaterMassRecord
import androidx.health.connect.client.records.LeanBodyMassRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.units.Mass
import androidx.health.connect.client.units.Percentage
import androidx.health.connect.client.units.Power
import com.naryzach.weighin.data.Measurement
import com.naryzach.weighin.data.MeasurementDao
import com.naryzach.weighin.data.SOURCE_MANUAL
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.time.Instant
import java.time.ZoneId
import kotlin.reflect.KClass

/**
 * Shares weigh-ins with Health Connect, the Android store that the Google Health app (the former Fitbit app) and
 * other health apps read from. Each measurement becomes up to five records, keyed by a stable client id and the
 * measurement's [Measurement.rev], so an edit replaces what was written and a delete removes it.
 */
class HealthSync(private val context: Context, private val dao: MeasurementDao) {

    enum class Availability { AVAILABLE, UPDATE_REQUIRED, UNAVAILABLE }

    data class Outcome(val written: Int = 0, val removed: Int = 0, val error: String? = null)

    private val mutex = Mutex()

    fun availability(): Availability = when (HealthConnectClient.getSdkStatus(context)) {
        HealthConnectClient.SDK_AVAILABLE -> Availability.AVAILABLE
        HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> Availability.UPDATE_REQUIRED
        else -> Availability.UNAVAILABLE
    }

    private fun client(): HealthConnectClient = HealthConnectClient.getOrCreate(context)

    suspend fun hasPermissions(extras: Boolean): Boolean = runCatching {
        client().permissionController.getGrantedPermissions().containsAll(permissions(extras))
    }.getOrDefault(false)

    /** Writes everything that is pending. Safe to call at any time and from several places at once. */
    suspend fun sync(extras: Boolean): Outcome = mutex.withLock {
        if (availability() != Availability.AVAILABLE) return Outcome(error = "Health Connect is not available on this phone.")
        if (!hasPermissions(extras)) return Outcome(error = "Health Connect access has not been granted.")
        val pending = dao.pendingSync()
        if (pending.isEmpty()) return Outcome()
        val client = client()
        var written = 0
        var removed = 0
        try {
            val (gone, live) = pending.partition { it.deleted }
            for (batch in gone.chunked(100)) {
                for (type in RECORD_TYPES) {
                    // a type we never had permission for was never written, so a refusal here is fine
                    runCatching { client.deleteRecords(type, emptyList(), batch.map { clientId(it.id, type) }) }
                }
                batch.forEach { dao.hardDelete(it.id) }
                removed += batch.size
            }
            for (batch in live.chunked(100)) {
                val records = ArrayList<Record>()
                val stale = HashMap<KClass<out Record>, MutableList<String>>()
                for (m in batch) {
                    val recs = recordsFor(m, extras)
                    records += recs
                    // a field that has disappeared since the last write (fat estimate dropped) must go from Health Connect too
                    if (m.hcRev > 0) {
                        val present = recs.map { it::class }.toSet()
                        RECORD_TYPES.filter { it !in present }.forEach { stale.getOrPut(it) { ArrayList() } += clientId(m.id, it) }
                    }
                }
                stale.forEach { (type, ids) -> runCatching { client.deleteRecords(type, emptyList(), ids) } }
                client.insertRecords(records)
                batch.forEach { dao.markSynced(it.id, it.rev) }
                written += batch.size
            }
            Outcome(written = written, removed = removed)
        } catch (e: SecurityException) {
            Outcome(written, removed, "Health Connect refused the write: ${e.message}")
        } catch (e: Exception) {
            Outcome(written, removed, e.message ?: e.javaClass.simpleName)
        }
    }

    /** Marks every measurement as unsent and sends them again. */
    suspend fun resendAll(extras: Boolean): Outcome {
        dao.resendAll()
        return sync(extras)
    }

    /** Takes lean mass, body water and metabolic rate back out of Health Connect (the "extras" were switched off). */
    suspend fun removeExtras() = mutex.withLock {
        if (availability() != Availability.AVAILABLE) return
        val ids = dao.all().map { it.id }
        for (type in EXTRA_TYPES) for (batch in ids.chunked(200)) {
            runCatching { client().deleteRecords(type, emptyList(), batch.map { clientId(it, type) }) }
        }
    }

    private fun recordsFor(m: Measurement, extras: Boolean): List<Record> {
        val instant = Instant.ofEpochMilli(m.timeMs)
        val offset = ZoneId.systemDefault().rules.getOffset(instant)
        fun meta(type: KClass<out Record>): Metadata =
            if (m.source == SOURCE_MANUAL) Metadata.manualEntry(clientRecordId = clientId(m.id, type), clientRecordVersion = m.rev)
            else Metadata.activelyRecorded(SCALE, clientRecordId = clientId(m.id, type), clientRecordVersion = m.rev)

        val out = ArrayList<Record>()
        out += WeightRecord(instant, offset, Mass.kilograms(m.weightKg), meta(WeightRecord::class))
        m.fatPercent?.let { out += BodyFatRecord(instant, offset, Percentage(it), meta(BodyFatRecord::class)) }
        if (extras) {
            m.leanKg?.let { out += LeanBodyMassRecord(instant, offset, Mass.kilograms(it), meta(LeanBodyMassRecord::class)) }
            m.waterKg?.let { out += BodyWaterMassRecord(instant, offset, Mass.kilograms(it), meta(BodyWaterMassRecord::class)) }
            m.bmrKcal?.let { out += BasalMetabolicRateRecord(instant, offset, Power.kilocaloriesPerDay(it), meta(BasalMetabolicRateRecord::class)) }
        }
        return out
    }

    companion object {
        private val SCALE = Device(type = Device.TYPE_SCALE, manufacturer = "Vitafit", model = "Body Fat scale")

        /** The Google Health app reads exactly these two body measurements from Health Connect. */
        val CORE_TYPES: List<KClass<out Record>> = listOf(WeightRecord::class, BodyFatRecord::class)

        /** Useful to other Health Connect apps; Google Health ignores them. */
        val EXTRA_TYPES: List<KClass<out Record>> = listOf(
            LeanBodyMassRecord::class, BodyWaterMassRecord::class, BasalMetabolicRateRecord::class,
        )

        val RECORD_TYPES: List<KClass<out Record>> = CORE_TYPES + EXTRA_TYPES

        fun permissions(extras: Boolean): Set<String> =
            (if (extras) RECORD_TYPES else CORE_TYPES).map { HealthPermission.getWritePermission(it) }.toSet()

        fun clientId(measurementId: Long, type: KClass<out Record>) = "weighin-$measurementId-${type.simpleName}"
    }
}
