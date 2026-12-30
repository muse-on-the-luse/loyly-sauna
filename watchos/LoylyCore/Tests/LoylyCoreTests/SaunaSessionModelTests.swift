import XCTest
@testable import LoylyCore

final class SaunaSessionModelTests: XCTestCase {

    // MARK: - Helpers

    private func run(_ model: inout SaunaSessionModel, seconds: Int, heartRate: Int?) {
        for _ in 0..<seconds {
            model.tick(heartRate: heartRate)
        }
    }

    /// Start, brief opening break, one sauna round, exit. Leaves the model
    /// at the start of the post-sauna break with `exitHeartRate` current.
    private func modelAfterFirstSauna(exitHeartRate: Int = 100) -> SaunaSessionModel {
        var model = SaunaSessionModel()
        model.start()
        run(&model, seconds: 60, heartRate: 70)   // opening break
        model.togglePhase()                        // SAUNA 1
        run(&model, seconds: 600, heartRate: exitHeartRate)
        model.togglePhase()                        // BREAK 2, recovery starts
        return model
    }

    // MARK: - Opening state and toggling

    func testVisitOpensWithBreak() {
        var model = SaunaSessionModel()
        XCTAssertFalse(model.isStarted)
        model.start()
        XCTAssertTrue(model.isStarted)
        XCTAssertTrue(model.isRunning)
        XCTAssertEqual(model.phase, .breakPhase)
        XCTAssertEqual(model.breaks, 1)
        XCTAssertEqual(model.entries, 0)
        XCTAssertEqual(model.currentSegmentIndex, 1)
        XCTAssertEqual(model.segments.count, 1)
        XCTAssertEqual(model.segments[0].phase, .breakPhase)
        XCTAssertEqual(model.segments[0].index, 1)
        XCTAssertNil(model.segments[0].endSecond)
    }

    func testToggleCountsEntriesAndBreaks() {
        var model = SaunaSessionModel()
        model.start()
        model.togglePhase()
        XCTAssertEqual(model.phase, .sauna)
        XCTAssertEqual(model.entries, 1)
        XCTAssertEqual(model.currentSegmentIndex, 1)
        model.togglePhase()
        XCTAssertEqual(model.phase, .breakPhase)
        XCTAssertEqual(model.breaks, 2)
        XCTAssertEqual(model.currentSegmentIndex, 2)
        model.togglePhase()
        XCTAssertEqual(model.entries, 2)
        XCTAssertEqual(model.breaks, 2)
    }

    func testToggleIgnoredBeforeStartAndWhilePaused() {
        var model = SaunaSessionModel()
        model.togglePhase()
        XCTAssertEqual(model.entries, 0)
        XCTAssertFalse(model.isStarted)

        model.start()
        model.pause()
        model.togglePhase()
        XCTAssertEqual(model.phase, .breakPhase)
        XCTAssertEqual(model.entries, 0)
        model.resume()
        model.togglePhase()
        XCTAssertEqual(model.phase, .sauna)
        XCTAssertEqual(model.entries, 1)
    }

    func testSegmentsRecordDurations() {
        var model = SaunaSessionModel()
        model.start()
        run(&model, seconds: 120, heartRate: 70)
        model.togglePhase()                        // SAUNA 1 at t=120
        run(&model, seconds: 480, heartRate: 110)
        model.togglePhase()                        // BREAK 2 at t=600
        run(&model, seconds: 60, heartRate: 90)
        model.prepareForSave()

        XCTAssertEqual(model.segments.count, 3)
        XCTAssertEqual(model.segments[0].durationSeconds, 120)
        XCTAssertEqual(model.segments[1].phase, .sauna)
        XCTAssertEqual(model.segments[1].index, 1)
        XCTAssertEqual(model.segments[1].durationSeconds, 480)
        XCTAssertEqual(model.segments[2].phase, .breakPhase)
        XCTAssertEqual(model.segments[2].index, 2)
        XCTAssertEqual(model.segments[2].durationSeconds, 60)
    }

    // MARK: - Times

    func testSegmentTotalSaunaAndBreakTimes() {
        var model = SaunaSessionModel()
        model.start()
        run(&model, seconds: 90, heartRate: 70)
        XCTAssertEqual(model.totalSeconds, 90)
        XCTAssertEqual(model.segmentSeconds, 90)
        XCTAssertEqual(model.breakTotalSeconds, 90)
        XCTAssertEqual(model.saunaTotalSeconds, 0)

        model.togglePhase()
        XCTAssertEqual(model.segmentSeconds, 0)
        run(&model, seconds: 300, heartRate: 115)
        XCTAssertEqual(model.totalSeconds, 390)
        XCTAssertEqual(model.segmentSeconds, 300)
        XCTAssertEqual(model.saunaTotalSeconds, 300)
        XCTAssertEqual(model.breakTotalSeconds, 90)

        model.togglePhase()
        run(&model, seconds: 30, heartRate: 95)
        XCTAssertEqual(model.totalSeconds, 420)
        XCTAssertEqual(model.segmentSeconds, 30)
        XCTAssertEqual(model.breakTotalSeconds, 120)
    }

    func testPauseFreezesClockAndAggregates() {
        var model = SaunaSessionModel()
        model.start()
        run(&model, seconds: 60, heartRate: 70)
        model.pause()
        run(&model, seconds: 600, heartRate: 200)
        XCTAssertEqual(model.totalSeconds, 60)
        XCTAssertEqual(model.segmentSeconds, 60)
        XCTAssertEqual(model.breakTotalSeconds, 60)
        // Displayed heart rate still refreshes while paused (Garmin parity),
        // but the paused 200 bpm never reaches any aggregate.
        XCTAssertEqual(model.currentHeartRate, 200)
        XCTAssertEqual(model.breakHeartRateMinimum, 70)
        model.resume()
        run(&model, seconds: 10, heartRate: 72)
        XCTAssertEqual(model.totalSeconds, 70)
    }

    func testTickBeforeStartOnlyUpdatesDisplayedHeartRate() {
        var model = SaunaSessionModel()
        run(&model, seconds: 30, heartRate: 65)
        XCTAssertEqual(model.currentHeartRate, 65)
        XCTAssertEqual(model.totalSeconds, 0)
        XCTAssertTrue(model.samples.isEmpty)
    }

    func testLongestAndAverage() {
        var model = SaunaSessionModel()
        model.start()
        run(&model, seconds: 120, heartRate: 70)   // break 1: 120
        model.togglePhase()
        run(&model, seconds: 480, heartRate: 110)  // sauna 1: 480
        // Longest includes the segment still in progress.
        XCTAssertEqual(model.saunaLongestSeconds, 480)
        model.togglePhase()
        run(&model, seconds: 240, heartRate: 90)   // break 2: 240 so far
        XCTAssertEqual(model.breakLongestSeconds, 240)
        model.togglePhase()
        run(&model, seconds: 360, heartRate: 115)  // sauna 2: 360

        XCTAssertEqual(model.saunaTotalSeconds, 840)
        XCTAssertEqual(model.saunaAverageSeconds, 420)
        XCTAssertEqual(model.saunaLongestSeconds, 480)
        XCTAssertEqual(model.breakTotalSeconds, 360)
        XCTAssertEqual(model.breakAverageSeconds, 180)
        XCTAssertEqual(model.breakLongestSeconds, 240)
    }

    func testAveragesAreZeroBeforeAnySegment() {
        var model = SaunaSessionModel()
        XCTAssertEqual(model.saunaAverageSeconds, 0)
        XCTAssertEqual(model.breakAverageSeconds, 0)
        model.start()
        XCTAssertEqual(model.saunaAverageSeconds, 0)
        XCTAssertEqual(model.breakAverageSeconds, 0)
    }

    // MARK: - Heart-rate aggregates and missing sensors

    func testSaunaHeartRateAverageAndMaximum() {
        var model = SaunaSessionModel()
        model.start()
        run(&model, seconds: 10, heartRate: 60)    // break: must not count
        model.togglePhase()
        run(&model, seconds: 10, heartRate: 100)
        run(&model, seconds: 10, heartRate: 120)
        run(&model, seconds: 10, heartRate: nil)   // dropout: ignored
        XCTAssertEqual(model.saunaHeartRateAverage, 110)
        XCTAssertEqual(model.saunaHeartRateMaximum, 120)
    }

    func testBreakHeartRateMinimum() {
        var model = SaunaSessionModel()
        model.start()
        run(&model, seconds: 10, heartRate: 80)
        run(&model, seconds: 10, heartRate: 65)
        model.togglePhase()
        run(&model, seconds: 10, heartRate: 50)    // sauna: must not count
        XCTAssertEqual(model.breakHeartRateMinimum, 65)
        model.togglePhase()
        run(&model, seconds: 10, heartRate: 90)
        XCTAssertEqual(model.breakHeartRateMinimum, 65)
    }

    func testMissingSensorIsNilNeverZero() {
        var model = SaunaSessionModel()
        model.start()
        run(&model, seconds: 120, heartRate: nil)
        model.togglePhase()
        run(&model, seconds: 120, heartRate: nil)
        XCTAssertNil(model.currentHeartRate)
        XCTAssertNil(model.saunaHeartRateAverage)
        XCTAssertNil(model.saunaHeartRateMaximum)
        XCTAssertNil(model.breakHeartRateMinimum)
        XCTAssertNil(model.peakHeartRateAfterSauna)
        // Times still accumulate without any sensor.
        XCTAssertEqual(model.totalSeconds, 240)
        XCTAssertEqual(model.saunaTotalSeconds, 120)
    }

    func testNonPositiveHeartRateTreatedAsMissing() {
        var model = SaunaSessionModel()
        model.start()
        model.tick(heartRate: 0)
        XCTAssertNil(model.currentHeartRate)
        model.tick(heartRate: -5)
        XCTAssertNil(model.currentHeartRate)
        XCTAssertNil(model.breakHeartRateMinimum)
        model.tick(heartRate: 70)
        XCTAssertEqual(model.currentHeartRate, 70)
        XCTAssertEqual(model.breakHeartRateMinimum, 70)
    }

    // MARK: - Post-sauna peak and 5-minute drop

    func testPeakAfterExitAndDropAtFiveMinutes() {
        var model = modelAfterFirstSauna(exitHeartRate: 100)
        XCTAssertEqual(model.peakHeartRateAfterSauna, 100)

        run(&model, seconds: 1, heartRate: 125)    // peak rises after exit
        XCTAssertEqual(model.peakHeartRateAfterSauna, 125)
        run(&model, seconds: 298, heartRate: 90)
        XCTAssertNil(model.lastHeartRateDrop)      // window not complete yet
        run(&model, seconds: 1, heartRate: 85)     // 300th second after exit
        XCTAssertEqual(model.lastHeartRateDrop, 40) // 125 - 85
        XCTAssertEqual(model.averageHeartRateDrop, 40)
        XCTAssertEqual(model.heartRateDropMeasurementCount, 1)
        // Peak stays displayed after the measurement completes.
        XCTAssertEqual(model.peakHeartRateAfterSauna, 125)
    }

    func testDropTakenAtEarlyBreakEnd() {
        var model = modelAfterFirstSauna(exitHeartRate: 110)
        run(&model, seconds: 60, heartRate: 95)
        model.togglePhase()                        // back in after 1 minute
        XCTAssertEqual(model.lastHeartRateDrop, 15) // 110 - 95
        XCTAssertEqual(model.averageHeartRateDrop, 15)
    }

    func testDropTakenAtSaveDuringBreak() {
        var model = modelAfterFirstSauna(exitHeartRate: 120)
        run(&model, seconds: 120, heartRate: 88)
        model.prepareForSave()
        XCTAssertEqual(model.lastHeartRateDrop, 32)
        XCTAssertTrue(model.isFinished)
        XCTAssertFalse(model.isRunning)
    }

    func testPrepareForSaveIsIdempotent() {
        var model = modelAfterFirstSauna(exitHeartRate: 120)
        run(&model, seconds: 120, heartRate: 88)
        model.prepareForSave()
        model.prepareForSave()
        XCTAssertEqual(model.heartRateDropMeasurementCount, 1)
        XCTAssertEqual(model.averageHeartRateDrop, 32)
        // A finished visit cannot be resumed or toggled.
        model.resume()
        XCTAssertFalse(model.isRunning)
        model.togglePhase()
        XCTAssertEqual(model.entries, 1)
    }

    func testDropAverageAcrossBreaks() {
        var model = modelAfterFirstSauna(exitHeartRate: 125)
        run(&model, seconds: 300, heartRate: 85)   // drop 40
        XCTAssertEqual(model.lastHeartRateDrop, 40)

        model.togglePhase()                        // SAUNA 2
        run(&model, seconds: 600, heartRate: 115)
        model.togglePhase()                        // BREAK 3, peak 115
        run(&model, seconds: 300, heartRate: 95)   // drop 20
        XCTAssertEqual(model.lastHeartRateDrop, 20)
        XCTAssertEqual(model.averageHeartRateDrop, 30)
        XCTAssertEqual(model.heartRateDropMeasurementCount, 2)
        XCTAssertEqual(model.peakHeartRateAfterSauna, 115)
    }

    func testDropWindowOnlyAdvancesOnTicksWithHeartRate() {
        var model = modelAfterFirstSauna(exitHeartRate: 120)
        run(&model, seconds: 299, heartRate: 90)
        run(&model, seconds: 600, heartRate: nil)  // long dropout
        XCTAssertNil(model.lastHeartRateDrop)
        run(&model, seconds: 1, heartRate: 80)     // 300th measured second
        XCTAssertEqual(model.lastHeartRateDrop, 40)
    }

    func testDropAbandonedWithoutHeartRate() {
        var model = SaunaSessionModel()
        model.start()
        run(&model, seconds: 60, heartRate: nil)
        model.togglePhase()
        run(&model, seconds: 600, heartRate: nil)
        model.togglePhase()                        // exit with no reading
        run(&model, seconds: 60, heartRate: nil)
        model.togglePhase()                        // early break end, no reading
        XCTAssertNil(model.lastHeartRateDrop)
        XCTAssertNil(model.averageHeartRateDrop)
        XCTAssertEqual(model.heartRateDropMeasurementCount, 0)
    }

    func testNoDropBeforeFirstSaunaExit() {
        var model = SaunaSessionModel()
        model.start()
        run(&model, seconds: 400, heartRate: 70)
        model.togglePhase()                        // entering first sauna
        XCTAssertNil(model.lastHeartRateDrop)
        XCTAssertNil(model.peakHeartRateAfterSauna)
    }

    // MARK: - Chart samples

    func testSamplesEveryFiveSecondsWithPhase() {
        var model = SaunaSessionModel()
        model.start()
        run(&model, seconds: 12, heartRate: 70)
        XCTAssertEqual(model.samples.count, 2)     // t=5, t=10
        XCTAssertEqual(model.samples[0].second, 5)
        XCTAssertEqual(model.samples[0].heartRate, 70)
        XCTAssertEqual(model.samples[0].phase, .breakPhase)
        model.togglePhase()
        run(&model, seconds: 5, heartRate: nil)
        XCTAssertEqual(model.samples.count, 3)     // t=15
        XCTAssertEqual(model.samples[2].phase, .sauna)
        XCTAssertNil(model.samples[2].heartRate)
    }

    func testSamplesCappedAt2880() {
        var model = SaunaSessionModel()
        model.start()
        // 4 hours fills the cap exactly; another hour adds nothing.
        model.advance(seconds: 5 * SaunaSessionModel.maxSamples, heartRate: 70)
        XCTAssertEqual(model.samples.count, SaunaSessionModel.maxSamples)
        model.advance(seconds: 3600, heartRate: 70)
        XCTAssertEqual(model.samples.count, SaunaSessionModel.maxSamples)
        XCTAssertEqual(model.samples.last?.second, 5 * SaunaSessionModel.maxSamples)
        // The visit itself keeps timing past the chart cap.
        XCTAssertEqual(model.totalSeconds, 5 * SaunaSessionModel.maxSamples + 3600)
    }

    func testAdvanceMatchesIndividualTicks() {
        var a = SaunaSessionModel()
        var b = SaunaSessionModel()
        a.start()
        b.start()
        run(&a, seconds: 137, heartRate: 72)
        b.advance(seconds: 137, heartRate: 72)
        XCTAssertEqual(a, b)
        b.advance(seconds: 0, heartRate: 72)
        b.advance(seconds: -10, heartRate: 72)
        XCTAssertEqual(a, b)
    }

    // MARK: - Metadata

    func testWorkoutMetadataContents() {
        var model = modelAfterFirstSauna(exitHeartRate: 120)
        run(&model, seconds: 300, heartRate: 85)   // drop 35
        model.prepareForSave()
        let metadata = model.workoutMetadata()

        XCTAssertEqual((metadata[SaunaSessionModel.MetadataKey.saunaEntries] as? NSNumber)?.intValue, 1)
        XCTAssertEqual((metadata[SaunaSessionModel.MetadataKey.breaks] as? NSNumber)?.intValue, 2)
        XCTAssertEqual((metadata[SaunaSessionModel.MetadataKey.saunaSeconds] as? NSNumber)?.intValue, 600)
        XCTAssertEqual((metadata[SaunaSessionModel.MetadataKey.breakSeconds] as? NSNumber)?.intValue, 360)
        XCTAssertEqual((metadata[SaunaSessionModel.MetadataKey.saunaHeartRateAverage] as? NSNumber)?.intValue, 120)
        XCTAssertEqual((metadata[SaunaSessionModel.MetadataKey.saunaHeartRateMaximum] as? NSNumber)?.intValue, 120)
        XCTAssertEqual((metadata[SaunaSessionModel.MetadataKey.peakHeartRateAfterSauna] as? NSNumber)?.intValue, 120)
        XCTAssertEqual((metadata[SaunaSessionModel.MetadataKey.heartRateDrop5Min] as? NSNumber)?.intValue, 35)
        XCTAssertEqual((metadata[SaunaSessionModel.MetadataKey.heartRateDropAverage] as? NSNumber)?.intValue, 35)
    }

    func testWorkoutMetadataOmitsMissingSensorsAndTempBreathing() {
        var model = SaunaSessionModel()
        model.start()
        run(&model, seconds: 60, heartRate: nil)
        model.togglePhase()
        run(&model, seconds: 600, heartRate: nil)
        model.prepareForSave()
        let metadata = model.workoutMetadata()

        XCTAssertNotNil(metadata[SaunaSessionModel.MetadataKey.saunaEntries])
        XCTAssertNil(metadata[SaunaSessionModel.MetadataKey.saunaHeartRateAverage])
        XCTAssertNil(metadata[SaunaSessionModel.MetadataKey.saunaHeartRateMaximum])
        XCTAssertNil(metadata[SaunaSessionModel.MetadataKey.peakHeartRateAfterSauna])
        XCTAssertNil(metadata[SaunaSessionModel.MetadataKey.heartRateDrop5Min])
        // No temperature or breathing keys, ever, on this platform.
        for key in metadata.keys {
            XCTAssertFalse(key.lowercased().contains("temp"), key)
            XCTAssertFalse(key.lowercased().contains("breath"), key)
        }
    }

    // MARK: - Reset and formatting

    func testResetReturnsToPreVisitState() {
        var model = modelAfterFirstSauna()
        run(&model, seconds: 60, heartRate: 90)
        model.reset()
        XCTAssertFalse(model.isStarted)
        XCTAssertEqual(model.entries, 0)
        XCTAssertEqual(model.breaks, 0)
        XCTAssertEqual(model.totalSeconds, 0)
        XCTAssertTrue(model.segments.isEmpty)
        XCTAssertTrue(model.samples.isEmpty)
        XCTAssertNil(model.currentHeartRate)
    }

    func testStartAfterPreviousVisitResets() {
        var model = modelAfterFirstSauna()
        model.prepareForSave()
        model.start()
        XCTAssertEqual(model.entries, 0)
        XCTAssertEqual(model.breaks, 1)
        XCTAssertEqual(model.totalSeconds, 0)
        XCTAssertFalse(model.isFinished)
    }

    func testFormatTime() {
        XCTAssertEqual(loylyFormatTime(0), "0:00")
        XCTAssertEqual(loylyFormatTime(9), "0:09")
        XCTAssertEqual(loylyFormatTime(65), "1:05")
        XCTAssertEqual(loylyFormatTime(3599), "59:59")
        XCTAssertEqual(loylyFormatTime(3600), "1:00:00")
        XCTAssertEqual(loylyFormatTime(3725), "1:02:05")
        XCTAssertEqual(loylyFormatTime(-30), "0:00")
    }
}
