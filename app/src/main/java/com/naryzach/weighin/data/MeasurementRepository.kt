package com.naryzach.weighin.data

import com.naryzach.weighin.core.BodyComposition
import com.naryzach.weighin.core.WeighInResult
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first

/** Every write goes through here so Health Connect hears about it ([onChanged]). */
class MeasurementRepository(
    private val dao: MeasurementDao,
    private val settings: SettingsStore,
    private val onChanged: () -> Unit,
) {
    val all: Flow<List<Measurement>> = dao.observeAll()
    val pendingCount: Flow<Int> = dao.observePendingCount()

    /** Stores a reading from the scale, with body composition estimated for the current profile. */
    suspend fun saveFromScale(result: WeighInResult, timeMs: Long = System.currentTimeMillis()): Measurement {
        val s = settings.flow.first()
        val comp = BodyComposition.estimate(result.kg, result.impedanceOhm, s.profileAt(timeMs))
        val m = Measurement(
            timeMs = timeMs,
            weightKg = result.kg,
            impedanceOhm = result.impedanceOhm,
            fatPercent = comp?.fatPercent,
            leanKg = comp?.leanMassKg,
            waterKg = comp?.waterKg,
            bmrKcal = comp?.bmrKcal,
            source = SOURCE_SCALE,
        )
        val saved = m.copy(id = dao.insert(m))
        onChanged()
        return saved
    }

    suspend fun addManual(timeMs: Long, weightKg: Double, fatPercent: Double?, note: String?): Measurement {
        val m = Measurement(
            timeMs = timeMs,
            weightKg = weightKg,
            fatPercent = fatPercent,
            leanKg = fatPercent?.let { weightKg * (1 - it / 100.0) },
            source = SOURCE_MANUAL,
            note = note?.takeIf { it.isNotBlank() },
        )
        val saved = m.copy(id = dao.insert(m))
        onChanged()
        return saved
    }

    /** Saves an edit; fat and lean follow a hand-typed fat percentage, otherwise they are re-estimated. */
    suspend fun edit(old: Measurement, timeMs: Long, weightKg: Double, fatPercent: Double?, note: String?) {
        val s = settings.flow.first()
        val comp = if (old.impedanceOhm != null && fatPercent == old.fatPercent)
            BodyComposition.estimate(weightKg, old.impedanceOhm, s.profileAt(timeMs)) else null
        val fat = comp?.fatPercent ?: fatPercent
        dao.update(
            old.copy(
                timeMs = timeMs,
                weightKg = weightKg,
                fatPercent = fat,
                leanKg = comp?.leanMassKg ?: fat?.let { weightKg * (1 - it / 100.0) },
                waterKg = comp?.waterKg ?: old.waterKg.takeIf { weightKg == old.weightKg },
                bmrKcal = comp?.bmrKcal ?: old.bmrKcal.takeIf { weightKg == old.weightKg },
                note = note?.takeIf { it.isNotBlank() },
                rev = old.rev + 1,
            )
        )
        onChanged()
    }

    suspend fun delete(m: Measurement) {
        if (m.hcRev > 0) dao.update(m.copy(deleted = true, rev = m.rev + 1)) // tombstone until Health Connect is told
        else dao.hardDelete(m.id)
        onChanged()
    }

    /** Brings back a row [delete] has just removed (the "undo" on the snackbar). */
    suspend fun restore(m: Measurement) {
        val current = dao.get(m.id)
        if (current == null) dao.insert(m.copy(id = 0, hcRev = 0, rev = 1))
        else dao.update(current.copy(deleted = false, rev = current.rev + 1))
        onChanged()
    }

    /** Re-estimates body composition of every row that has an impedance, with the current profile. */
    suspend fun recalculateAll(): Int {
        val s = settings.flow.first()
        var n = 0
        val updated = dao.all().mapNotNull { m ->
            if (m.impedanceOhm == null) return@mapNotNull null
            val c = BodyComposition.estimate(m.weightKg, m.impedanceOhm, s.profileAt(m.timeMs))
            n++
            m.copy(
                fatPercent = c?.fatPercent, leanKg = c?.leanMassKg, waterKg = c?.waterKg, bmrKcal = c?.bmrKcal,
                rev = m.rev + 1,
            )
        }
        dao.updateAll(updated)
        onChanged()
        return n
    }

    /** Adds [rows] that are not already there (same moment and weight); returns how many were new. */
    suspend fun import(rows: List<Measurement>): Int {
        val fresh = rows.filter { dao.countSame(it.timeMs, it.weightKg) == 0 }
        dao.insertAll(fresh.map { it.copy(id = 0, rev = 1, hcRev = 0, deleted = false) })
        if (fresh.isNotEmpty()) onChanged()
        return fresh.size
    }

    suspend fun snapshot(): List<Measurement> = dao.all()

    suspend fun clearAll() {
        // rows Health Connect has seen become tombstones so the delete reaches it; the rest just go
        val all = dao.all()
        all.filter { it.hcRev > 0 }.forEach { dao.update(it.copy(deleted = true, rev = it.rev + 1)) }
        all.filter { it.hcRev == 0L }.forEach { dao.hardDelete(it.id) }
        onChanged()
    }
}
