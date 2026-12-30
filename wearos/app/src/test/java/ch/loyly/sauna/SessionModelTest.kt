package ch.loyly.sauna

import ch.loyly.sauna.model.Phase
import ch.loyly.sauna.model.SessionModel
import ch.loyly.sauna.model.fmtNum
import ch.loyly.sauna.model.fmtTemp
import ch.loyly.sauna.model.fmtTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * JVM unit tests for the pure session model. A fake clock advances one
 * second per tick, mirroring how SessionController drives the model.
 */
class SessionModelTest {

    private var nowMs = 1_700_000_000_000L
    private fun model() = SessionModel(clockMs = { nowMs })

    /** Tick [seconds] times at a constant HR/temp, advancing the clock. */
    private fun SessionModel.tickSeconds(seconds: Int, hr: Int?, tempC: Float? = null) {
        repeat(seconds) {
            nowMs += 1000
            tick(hr, tempC)
        }
    }

    @Test
    fun opensWithBreak() {
        val m = model()
        m.startVisit()
        assertTrue(m.started)
        assertTrue(m.running)
        assertEquals(Phase.BREAK, m.phase)
        assertEquals(1, m.breaks)
        assertEquals(0, m.entries)
    }

    @Test
    fun toggleCountsEntriesAndBreaks() {
        val m = model()
        m.startVisit()
        m.tickSeconds(60, hr = 70) // break 1
        assertEquals(Phase.SAUNA, m.togglePhase())
        assertEquals(1, m.entries)
        m.tickSeconds(600, hr = 120) // sauna 1
        assertEquals(Phase.BREAK, m.togglePhase())
        assertEquals(2, m.breaks)
        m.tickSeconds(300, hr = 80) // break 2
        assertEquals(Phase.SAUNA, m.togglePhase())
        assertEquals(2, m.entries)
        m.tickSeconds(540, hr = 125) // sauna 2
        assertEquals(Phase.BREAK, m.togglePhase())
        assertEquals(3, m.breaks)

        assertEquals(60 + 600 + 300 + 540, m.totalS)
        assertEquals(600 + 540, m.saunaTotalS)
        assertEquals(60 + 300, m.breakTotalS)
        assertEquals(4, m.segments.size) // 4 closed segments, 5th still open
        assertEquals(Phase.BREAK, m.segments[0].phase)
        assertEquals(Phase.SAUNA, m.segments[1].phase)
    }

    @Test
    fun toggleIgnoredWhenNotRunning() {
        val m = model()
        assertNull(m.togglePhase()) // not started
        m.startVisit()
        m.stopTimer()
        assertNull(m.togglePhase()) // stopped: Save/Resume/Discard instead
        assertEquals(0, m.entries)
        m.resumeTimer()
        assertEquals(Phase.SAUNA, m.togglePhase())
    }

    @Test
    fun peakAfterAndDropAt300Seconds() {
        val m = model()
        m.startVisit()
        m.tickSeconds(30, hr = 70)
        m.togglePhase() // into sauna
        m.tickSeconds(600, hr = 130)
        m.togglePhase() // out: peakAfter starts at exit HR (130)
        assertEquals(130, m.peakAfter)
        // HR keeps climbing for 60 s after exit, then falls.
        m.tickSeconds(60, hr = 140)
        assertEquals(140, m.peakAfter)
        m.tickSeconds(239, hr = 90)
        assertNull(m.lastDrop) // window not finished yet (299 s)
        m.tickSeconds(1, hr = 88) // exactly 300 s after exit
        assertEquals(140 - 88, m.lastDrop)
        assertEquals(52, m.avgDrop)
        assertEquals(1, m.dropCount)
        // Further break time does not re-measure the same exit.
        m.tickSeconds(120, hr = 75)
        assertEquals(52, m.lastDrop)
        assertEquals(1, m.dropCount)
    }

    @Test
    fun dropMeasuredAtEarlyBreakEnd() {
        val m = model()
        m.startVisit()
        m.tickSeconds(30, hr = 70)
        m.togglePhase()
        m.tickSeconds(600, hr = 128)
        m.togglePhase() // out, peakAfter = 128
        m.tickSeconds(120, hr = 95) // only 2 min of break, HR now 95
        assertNull(m.lastDrop)
        m.togglePhase() // back in early: drop settles at break end
        assertEquals(128 - 95, m.lastDrop)
        assertEquals(33, m.avgDrop)
    }

    @Test
    fun dropSettlesOnSaveAndAveragesAcrossBreaks() {
        val m = model()
        m.startVisit()
        m.tickSeconds(30, hr = 70)
        // Round 1: exit at 130, 5-min HR 90 -> drop 40
        m.togglePhase(); m.tickSeconds(600, hr = 130); m.togglePhase()
        m.tickSeconds(300, hr = 90)
        assertEquals(40, m.lastDrop)
        // Round 2: exit at 140, saved after only 60 s at HR 110 -> drop 30
        m.togglePhase(); m.tickSeconds(600, hr = 140); m.togglePhase()
        m.tickSeconds(60, hr = 110)
        val summary = m.finishForSave()
        assertEquals(30, summary.lastDrop)
        assertEquals(35, summary.avgDrop) // (40 + 30) / 2
        assertEquals(140, summary.peakAfter)
        assertEquals(2, summary.entries)
        assertEquals(3, summary.breaks)
        assertEquals(5, summary.segments.size) // final break closed on save
    }

    @Test
    fun averagesAndLongest() {
        val m = model()
        m.startVisit()
        m.tickSeconds(120, hr = 65) // break 1: 2:00
        m.togglePhase()
        m.tickSeconds(600, hr = 120) // sauna 1: 10:00
        m.togglePhase()
        m.tickSeconds(240, hr = 80) // break 2: 4:00
        m.togglePhase()
        m.tickSeconds(900, hr = 135) // sauna 2: 15:00
        m.togglePhase()
        m.tickSeconds(60, hr = 85) // break 3: 1:00 (still open)

        assertEquals(750, m.saunaAvgS) // (600+900)/2
        assertEquals(900, m.saunaLongestS)
        assertEquals(140, m.breakAvgS) // (120+240+60)/3
        assertEquals(240, m.breakLongestS)
        // Sauna HR avg over ticks: (600*120 + 900*135) / 1500 = 129
        assertEquals(129, m.saunaHrAvg)
        assertEquals(135, m.saunaHrMax)
        assertEquals(65, m.breakHrMin)
    }

    @Test
    fun missingSensorsStayNullNeverZero() {
        val m = model()
        m.startVisit()
        m.tickSeconds(120, hr = null, tempC = null)
        m.togglePhase()
        m.tickSeconds(600, hr = null, tempC = null)
        assertNull(m.hr)
        assertNull(m.brpm)
        assertNull(m.tempC)
        assertNull(m.tempMaxC)
        assertNull(m.saunaHrAvg)
        assertNull(m.breakHrMin)
        assertEquals("--", fmtNum(m.hr))
        assertEquals("--.-", fmtTemp(m.tempC))
        // Chart samples record the gaps as nulls, not zeros.
        assertTrue(m.chartSamples.isNotEmpty())
        assertTrue(m.chartSamples.all { it.hr == null && it.tempC == null })
        // No HR -> no recovery measurement is invented on exit/save.
        m.togglePhase()
        val summary = m.finishForSave()
        assertNull(summary.lastDrop)
        assertNull(summary.peakAfter)
        assertTrue(summary.hrSamples.isEmpty())
    }

    @Test
    fun chartSamplesEvery5SecondsAndCapped() {
        val m = model()
        m.startVisit()
        m.tickSeconds(60, hr = 70)
        assertEquals(12, m.chartSamples.size) // 60 s / 5 s
        assertEquals(Phase.BREAK, m.chartSamples.last().phase)
        m.togglePhase()
        m.tickSeconds(10, hr = 120)
        assertEquals(14, m.chartSamples.size)
        assertEquals(Phase.SAUNA, m.chartSamples.last().phase)
        assertEquals(120, m.chartSamples.last().hr)
    }

    @Test
    fun temperatureAlarmFiresOnceAndRearms() {
        val m = model()
        m.startVisit()
        nowMs += 1000
        assertFalse(m.tick(hr = 70, tempC = 43.9f))
        nowMs += 1000
        assertTrue(m.tick(hr = 70, tempC = 44.0f)) // alarm fires
        assertTrue(m.watchHot)
        nowMs += 1000
        assertFalse(m.tick(hr = 70, tempC = 44.5f)) // not repeatedly
        nowMs += 1000
        assertFalse(m.tick(hr = 70, tempC = 43.0f)) // still above re-arm
        nowMs += 1000
        assertFalse(m.tick(hr = 70, tempC = 42.4f)) // re-arms below 42.5
        nowMs += 1000
        assertTrue(m.tick(hr = 70, tempC = 44.2f)) // fires again
        assertEquals(44.5f, m.tempMaxC!!, 0.001f)
    }

    @Test
    fun stopFreezesTimersAndResumeContinues() {
        val m = model()
        m.startVisit()
        m.tickSeconds(90, hr = 70)
        m.stopTimer()
        m.tickSeconds(60, hr = 70) // readings update, timers do not
        assertEquals(90, m.totalS)
        assertEquals(90, m.segmentS)
        m.resumeTimer()
        m.tickSeconds(30, hr = 70)
        assertEquals(120, m.totalS)
    }

    @Test
    fun resetReturnsToFreshState() {
        val m = model()
        m.startVisit()
        m.tickSeconds(60, hr = 70)
        m.togglePhase()
        m.tickSeconds(60, hr = 120)
        m.finishForSave()
        m.reset()
        assertFalse(m.started)
        assertFalse(m.running)
        assertEquals(0, m.entries)
        assertEquals(0, m.totalS)
        assertTrue(m.chartSamples.isEmpty())
        assertTrue(m.segments.isEmpty())
        // And a new visit can start cleanly.
        m.startVisit()
        assertEquals(Phase.BREAK, m.phase)
        assertEquals(1, m.breaks)
    }

    @Test
    fun formatting() {
        assertEquals("0:00", fmtTime(0))
        assertEquals("9:05", fmtTime(545))
        assertEquals("1:02:03", fmtTime(3723))
        assertEquals("72", fmtNum(72))
        assertEquals("36.5", fmtTemp(36.5f))
    }
}
