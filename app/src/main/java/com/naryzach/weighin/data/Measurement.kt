package com.naryzach.weighin.data

import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.Index
import androidx.room.Insert
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.RoomDatabase
import androidx.room.Update
import kotlinx.coroutines.flow.Flow

const val SOURCE_SCALE = "scale"
const val SOURCE_MANUAL = "manual"
const val SOURCE_IMPORT = "import"

/**
 * One weigh-in. The scale only reports [weightKg] and [impedanceOhm]; the rest is estimated from them and the
 * profile at the time and stored, so a later change of age or height does not silently rewrite history (use
 * "recalculate" for that on purpose).
 *
 * [rev] counts edits and doubles as the Health Connect record version; [hcRev] is the [rev] last written there
 * (0 = never), so "pending" is simply rev != hcRev. A deleted row that was already shared stays as a tombstone
 * until Health Connect has been told.
 */
@Entity(tableName = "measurements", indices = [Index("timeMs")])
data class Measurement(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val timeMs: Long,
    val weightKg: Double,
    val impedanceOhm: Int? = null,
    val fatPercent: Double? = null,
    val leanKg: Double? = null,
    val waterKg: Double? = null,
    val bmrKcal: Double? = null,
    val source: String = SOURCE_SCALE,
    val note: String? = null,
    val rev: Long = 1,
    val hcRev: Long = 0,
    val deleted: Boolean = false,
) {
    val fatMassKg: Double? get() = if (fatPercent != null) weightKg * fatPercent / 100.0 else null
    val waterPercent: Double? get() = waterKg?.let { it / weightKg * 100.0 }
}

@Dao
interface MeasurementDao {
    @Query("SELECT * FROM measurements WHERE deleted = 0 ORDER BY timeMs ASC")
    fun observeAll(): Flow<List<Measurement>>

    @Query("SELECT * FROM measurements WHERE deleted = 0 ORDER BY timeMs ASC")
    suspend fun all(): List<Measurement>

    @Query("SELECT * FROM measurements WHERE id = :id")
    suspend fun get(id: Long): Measurement?

    @Insert
    suspend fun insert(m: Measurement): Long

    @Insert
    suspend fun insertAll(list: List<Measurement>)

    @Update
    suspend fun update(m: Measurement)

    @Update
    suspend fun updateAll(list: List<Measurement>)

    @Query("DELETE FROM measurements WHERE id = :id")
    suspend fun hardDelete(id: Long): Int

    @Query("DELETE FROM measurements")
    suspend fun deleteEverything(): Int

    /** Rows Health Connect has not seen in their current form, tombstones included. */
    @Query("SELECT * FROM measurements WHERE rev != hcRev ORDER BY timeMs ASC")
    suspend fun pendingSync(): List<Measurement>

    @Query("SELECT COUNT(*) FROM measurements WHERE rev != hcRev")
    fun observePendingCount(): Flow<Int>

    @Query("UPDATE measurements SET hcRev = :rev WHERE id = :id AND rev = :rev")
    suspend fun markSynced(id: Long, rev: Long): Int

    /** Makes every row pending again; the rev bump matters because Health Connect ignores a version it already has. */
    @Query("UPDATE measurements SET hcRev = 0, rev = rev + 1 WHERE deleted = 0")
    suspend fun resendAll(): Int

    @Query("SELECT COUNT(*) FROM measurements WHERE timeMs = :timeMs AND ABS(weightKg - :weightKg) < 0.005 AND deleted = 0")
    suspend fun countSame(timeMs: Long, weightKg: Double): Int
}

@Database(entities = [Measurement::class], version = 1, exportSchema = true)
abstract class AppDatabase : RoomDatabase() {
    abstract fun measurements(): MeasurementDao
}
