package ch.loyly.sauna

import android.content.Context
import android.util.Log
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseSegment
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import ch.loyly.sauna.model.Phase
import ch.loyly.sauna.model.SessionSummary
import ch.loyly.sauna.model.fmtNum
import ch.loyly.sauna.model.fmtTemp
import ch.loyly.sauna.model.fmtTime
import java.io.File
import java.time.Instant
import java.time.ZoneId

/**
 * Saves a finished visit:
 *  1. always, a local JSON summary in the app's private files
 *     (filesDir/loyly-sessions/), so nothing is lost even without
 *     Health Connect;
 *  2. if Health Connect is available and the user granted write access,
 *     an ExerciseSessionRecord (OTHER_WORKOUT, one segment per
 *     sauna/break — REST for breaks) plus a HeartRateRecord series.
 *     Health Connect has no custom chart fields, so the session summary
 *     (entries, sauna/break time, max temp, HR avg/max, peak after,
 *     5-min drop) goes in the record notes.
 *
 * Untested on a physical watch — see README.
 */
object HealthConnectSaver {

    private const val TAG = "LoylySave"

    val writePermissions: Set<String> = setOf(
        HealthPermission.getWritePermission(ExerciseSessionRecord::class),
        HealthPermission.getWritePermission(HeartRateRecord::class),
    )

    enum class HealthConnectState { AVAILABLE, UNAVAILABLE, UPDATE_REQUIRED }

    fun state(context: Context): HealthConnectState =
        when (HealthConnectClient.getSdkStatus(context)) {
            HealthConnectClient.SDK_AVAILABLE -> HealthConnectState.AVAILABLE
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED ->
                HealthConnectState.UPDATE_REQUIRED
            else -> HealthConnectState.UNAVAILABLE
        }

    suspend fun grantedPermissions(context: Context): Set<String> =
        try {
            HealthConnectClient.getOrCreate(context)
                .permissionController.getGrantedPermissions()
        } catch (e: Exception) {
            Log.w(TAG, "getGrantedPermissions failed", e)
            emptySet()
        }

    data class SaveResult(
        val localFile: File?,
        val healthConnectSaved: Boolean,
        val message: String,
    )

    suspend fun save(context: Context, summary: SessionSummary): SaveResult {
        val localFile = saveLocalJson(context, summary)
        if (state(context) != HealthConnectState.AVAILABLE) {
            return SaveResult(
                localFile,
                healthConnectSaved = false,
                message = "Saved on watch. Health Connect is not available here.",
            )
        }
        if (!grantedPermissions(context).containsAll(writePermissions)) {
            return SaveResult(
                localFile,
                healthConnectSaved = false,
                message = "Saved on watch. Health Connect permission not granted.",
            )
        }
        return try {
            val client = HealthConnectClient.getOrCreate(context)
            client.insertRecords(buildRecords(summary))
            SaveResult(localFile, true, "Saved to Health Connect.")
        } catch (e: Exception) {
            Log.w(TAG, "Health Connect insert failed", e)
            SaveResult(
                localFile,
                healthConnectSaved = false,
                message = "Saved on watch. Health Connect save failed.",
            )
        }
    }

    private fun buildRecords(summary: SessionSummary): List<androidx.health.connect.client.records.Record> {
        val zone = ZoneId.systemDefault()
        val start = Instant.ofEpochMilli(summary.startEpochMs)
        // Health Connect requires end > start.
        val endMs = maxOf(summary.endEpochMs, summary.startEpochMs + 1000)
        val end = Instant.ofEpochMilli(endMs)
        val metadata = Metadata.activelyRecorded(Device(type = Device.TYPE_WATCH))

        val segments = summary.segments.mapNotNull { segment ->
            val segStart = Instant.ofEpochMilli(
                segment.startEpochMs.coerceIn(summary.startEpochMs, endMs - 1000)
            )
            val segEnd = Instant.ofEpochMilli(
                segment.endEpochMs.coerceIn(segment.startEpochMs + 1000, endMs)
            )
            if (!segEnd.isAfter(segStart)) {
                null
            } else {
                ExerciseSegment(
                    startTime = segStart,
                    endTime = segEnd,
                    segmentType = if (segment.phase == Phase.SAUNA) {
                        ExerciseSegment.EXERCISE_SEGMENT_TYPE_OTHER_WORKOUT
                    } else {
                        ExerciseSegment.EXERCISE_SEGMENT_TYPE_REST
                    },
                )
            }
        }

        val records = mutableListOf<androidx.health.connect.client.records.Record>(
            ExerciseSessionRecord(
                startTime = start,
                startZoneOffset = zone.rules.getOffset(start),
                endTime = end,
                endZoneOffset = zone.rules.getOffset(end),
                metadata = metadata,
                exerciseType = ExerciseSessionRecord.EXERCISE_TYPE_OTHER_WORKOUT,
                title = "Löyly sauna",
                notes = notesText(summary),
                segments = segments,
            )
        )

        if (summary.hrSamples.isNotEmpty()) {
            val samples = summary.hrSamples.map {
                HeartRateRecord.Sample(
                    time = Instant.ofEpochMilli(it.epochMs),
                    beatsPerMinute = it.bpm.toLong(),
                )
            }
            val hrStart = samples.first().time
            var hrEnd = samples.last().time
            if (!hrEnd.isAfter(hrStart)) hrEnd = hrStart.plusSeconds(1)
            records += HeartRateRecord(
                startTime = hrStart,
                startZoneOffset = zone.rules.getOffset(hrStart),
                endTime = hrEnd,
                endZoneOffset = zone.rules.getOffset(hrEnd),
                samples = samples,
                metadata = metadata,
            )
        }
        return records
    }

    private fun notesText(s: SessionSummary): String = buildString {
        append("Löyly sauna visit. ")
        append("Entries ${s.entries}, breaks ${s.breaks}. ")
        append("Sauna ${fmtTime(s.saunaTotalS)} (longest ${fmtTime(s.saunaLongestS)}), ")
        append("breaks ${fmtTime(s.breakTotalS)} (longest ${fmtTime(s.breakLongestS)}). ")
        append("HR in sauna avg ${fmtNum(s.saunaHrAvg)} max ${fmtNum(s.saunaHrMax)} bpm. ")
        append("Peak HR after sauna ${fmtNum(s.peakAfter)} bpm, ")
        append("5-min drop ${fmtNum(s.lastDrop)} bpm (avg ${fmtNum(s.avgDrop)}). ")
        if (s.tempMaxC != null) append("Max watch temperature ${fmtTemp(s.tempMaxC)} C. ")
        append("Born in Höngg, Zürich.")
    }

    private fun saveLocalJson(context: Context, s: SessionSummary): File? {
        return try {
            val dir = File(context.filesDir, "loyly-sessions").apply { mkdirs() }
            val file = File(dir, "loyly-${s.startEpochMs}.json")
            file.writeText(localJson(s))
            file
        } catch (e: Exception) {
            Log.w(TAG, "local save failed", e)
            null
        }
    }

    // Hand-rolled JSON: the summary shape is fixed and flat, and this
    // avoids pulling a JSON library into a watch app for one file.
    private fun localJson(s: SessionSummary): String {
        fun num(v: Number?): String = v?.toString() ?: "null"
        val segments = s.segments.joinToString(",") {
            """{"phase":"${it.phase}","startEpochMs":${it.startEpochMs},"endEpochMs":${it.endEpochMs}}"""
        }
        val hr = s.hrSamples.joinToString(",") {
            """{"epochMs":${it.epochMs},"bpm":${it.bpm}}"""
        }
        return """
        {
          "app": "Loyly",
          "startEpochMs": ${s.startEpochMs},
          "endEpochMs": ${s.endEpochMs},
          "entries": ${s.entries},
          "breaks": ${s.breaks},
          "totalS": ${s.totalS},
          "saunaTotalS": ${s.saunaTotalS},
          "breakTotalS": ${s.breakTotalS},
          "saunaLongestS": ${s.saunaLongestS},
          "breakLongestS": ${s.breakLongestS},
          "saunaHrAvg": ${num(s.saunaHrAvg)},
          "saunaHrMax": ${num(s.saunaHrMax)},
          "saunaBrpmAvg": ${num(s.saunaBrpmAvg)},
          "tempMaxC": ${num(s.tempMaxC)},
          "breakHrMin": ${num(s.breakHrMin)},
          "peakAfter": ${num(s.peakAfter)},
          "lastDrop": ${num(s.lastDrop)},
          "avgDrop": ${num(s.avgDrop)},
          "segments": [$segments],
          "hrSamples": [$hr]
        }
        """.trimIndent()
    }
}
