import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.ActivityRecording;
import Toybox.Application;
import Toybox.Attention;
import Toybox.FitContributor;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Sensor;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

// Sauna tracker for fenix 9 Pro.
// START begins the visit (opens with a BREAK), LAP switches sauna <-> break,
// START again stops and offers Save / Resume / Discard.
// Saved to Garmin Connect as Cardio, with developer FIT fields for watch
// temperature, breathing rate and phase (charted per second), plus session
// summaries. Page 2 charts temperature and heart rate together, live.

const PHASE_BREAK = 0;
const PHASE_SAUNA = 1;
const TEMP_ALARM_C = 44.0;      // fenix operating limit is 45 C; warn before it
const SAMPLE_EVERY_S = 5;       // chart sample period
const MAX_SAMPLES = 2880;       // 4 h at 5 s
const HR_DROP_WINDOW_S = 300;   // measure HR drop over 5 min after leaving

var gModel;

class SaunaModel {
    var session = null;
    var running = false;        // timer running
    var started = false;        // session created
    var phase = PHASE_BREAK;
    var entries = 0;            // sauna entries so far
    var breaks = 0;

    var totalS = 0;
    var segmentS = 0;
    var saunaTotalS = 0;
    var breakTotalS = 0;
    var saunaLongestS = 0;
    var breakLongestS = 0;

    // live readings
    var hr = null;
    var brpm = null;
    var tempC = null;

    // aggregates (sauna)
    var saunaHrSum = 0; var saunaHrCount = 0; var saunaHrMax = 0;
    var saunaBrpmSum = 0; var saunaBrpmCount = 0;
    var tempMax = null;
    // aggregates (break)
    var breakHrMin = null;
    // current segment
    var segTempSum = 0.0; var segTempCount = 0;
    var segHrStart = null; var segHrMax = 0;

    // post-sauna recovery
    var sinceExitS = -1;        // seconds since last sauna exit, -1 = n/a
    var peakAfter = 0;
    var hrAtWindowEnd = null;
    var lastDrop = null;        // peak - HR at 5 min (or break end)
    var dropSum = 0; var dropCount = 0;

    // chart samples
    var sHr = new [MAX_SAMPLES];
    var sTemp = new [MAX_SAMPLES];
    var sPhase = new [MAX_SAMPLES];
    var sCount = 0;

    var tempAlarmArmed = true;
    var tickCount = 0;

    // FIT developer fields
    var fTemp; var fBrpm; var fPhase;
    var fLapPhase; var fLapAvgTemp;
    var fEntries; var fSaunaTime; var fBreakTime; var fMaxTemp;
    var fAvgHrSauna; var fMaxHrSauna; var fAvgBrpmSauna;
    var fPeakAfter; var fHrDrop;

    function startVisit() {
        session = ActivityRecording.createSession({
            :name => "Sauna",
            :sport => Activity.SPORT_TRAINING,
            :subSport => Activity.SUB_SPORT_CARDIO_TRAINING
        });
        createFields();
        Sensor.setEnabledSensors([Sensor.SENSOR_HEARTRATE, Sensor.SENSOR_TEMPERATURE]);
        session.start();
        started = true;
        running = true;
        phase = PHASE_BREAK;
        breaks = 1;
        segmentS = 0;
        segTempSum = 0.0; segTempCount = 0; segHrStart = null; segHrMax = 0;
        vibrate(60, 200);
    }

    function createFields() {
        fTemp = session.createField("watch_temperature", 0, FitContributor.DATA_TYPE_FLOAT,
            {:mesgType => FitContributor.MESG_TYPE_RECORD, :units => "C"});
        fBrpm = session.createField("breathing_rate", 1, FitContributor.DATA_TYPE_UINT8,
            {:mesgType => FitContributor.MESG_TYPE_RECORD, :units => "brpm"});
        fPhase = session.createField("phase", 2, FitContributor.DATA_TYPE_UINT8,
            {:mesgType => FitContributor.MESG_TYPE_RECORD});
        fLapPhase = session.createField("lap_phase", 10, FitContributor.DATA_TYPE_UINT8,
            {:mesgType => FitContributor.MESG_TYPE_LAP});
        fLapAvgTemp = session.createField("lap_avg_temperature", 11, FitContributor.DATA_TYPE_FLOAT,
            {:mesgType => FitContributor.MESG_TYPE_LAP, :units => "C"});
        fEntries = session.createField("sauna_entries", 20, FitContributor.DATA_TYPE_UINT8,
            {:mesgType => FitContributor.MESG_TYPE_SESSION});
        fSaunaTime = session.createField("sauna_time", 21, FitContributor.DATA_TYPE_UINT32,
            {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "s"});
        fBreakTime = session.createField("break_time", 22, FitContributor.DATA_TYPE_UINT32,
            {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "s"});
        fMaxTemp = session.createField("max_watch_temperature", 23, FitContributor.DATA_TYPE_FLOAT,
            {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "C"});
        fAvgHrSauna = session.createField("avg_hr_sauna", 24, FitContributor.DATA_TYPE_UINT16,
            {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "bpm"});
        fMaxHrSauna = session.createField("max_hr_sauna", 25, FitContributor.DATA_TYPE_UINT16,
            {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "bpm"});
        fAvgBrpmSauna = session.createField("avg_breathing_sauna", 26, FitContributor.DATA_TYPE_FLOAT,
            {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "brpm"});
        fPeakAfter = session.createField("peak_hr_after_sauna", 27, FitContributor.DATA_TYPE_UINT16,
            {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "bpm"});
        fHrDrop = session.createField("hr_drop_5min", 28, FitContributor.DATA_TYPE_SINT16,
            {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "bpm"});
    }

    function togglePhase() {
        if (!running) { return; }
        closeSegment();
        if (phase == PHASE_BREAK) {
            phase = PHASE_SAUNA;
            entries += 1;
            // a break that ended early still yields a drop measurement
            finishDrop();
            vibrate(100, 350);
        } else {
            phase = PHASE_BREAK;
            breaks += 1;
            sinceExitS = 0;
            peakAfter = (hr != null) ? hr : 0;
            hrAtWindowEnd = null;
            vibrate(80, 250);
        }
        segmentS = 0;
        segTempSum = 0.0; segTempCount = 0; segHrStart = hr; segHrMax = 0;
    }

    function closeSegment() {
        if (phase == PHASE_SAUNA) {
            if (segmentS > saunaLongestS) { saunaLongestS = segmentS; }
        } else {
            if (segmentS > breakLongestS) { breakLongestS = segmentS; }
        }
        if (session != null) {
            fLapPhase.setData(phase);
            if (segTempCount > 0) { fLapAvgTemp.setData(segTempSum / segTempCount); }
            session.addLap();
        }
    }

    function finishDrop() {
        if (sinceExitS >= 0 && peakAfter > 0 && hr != null) {
            var endHr = (hrAtWindowEnd != null) ? hrAtWindowEnd : hr;
            lastDrop = peakAfter - endHr;
            dropSum += lastDrop;
            dropCount += 1;
        }
        sinceExitS = -1;
    }

    function tick() {
        try { tickInner(); } catch (e) { System.println("tick: " + e.getErrorMessage()); }
    }

    function tickInner() {
        readSensors();
        if (!running) { return; }
        tickCount += 1;
        totalS += 1;
        segmentS += 1;
        if (phase == PHASE_SAUNA) { saunaTotalS += 1; } else { breakTotalS += 1; }

        if (hr != null) {
            if (segHrStart == null) { segHrStart = hr; }
            if (hr > segHrMax) { segHrMax = hr; }
            if (phase == PHASE_SAUNA) {
                saunaHrSum += hr; saunaHrCount += 1;
                if (hr > saunaHrMax) { saunaHrMax = hr; }
            } else {
                if (breakHrMin == null || hr < breakHrMin) { breakHrMin = hr; }
            }
            if (sinceExitS >= 0) {
                sinceExitS += 1;
                if (hr > peakAfter) { peakAfter = hr; }
                if (sinceExitS >= HR_DROP_WINDOW_S && hrAtWindowEnd == null) {
                    hrAtWindowEnd = hr;
                    finishDrop();
                }
            }
        }
        if (phase == PHASE_SAUNA && brpm != null) {
            saunaBrpmSum += brpm; saunaBrpmCount += 1;
        }
        if (tempC != null) {
            segTempSum += tempC; segTempCount += 1;
            if (tempMax == null || tempC > tempMax) { tempMax = tempC; }
            if (tempAlarmArmed && tempC >= TEMP_ALARM_C) {
                tempAlarmArmed = false;
                if (Attention has :vibrate) {
                    Attention.vibrate([
                        new Attention.VibeProfile(100, 400),
                        new Attention.VibeProfile(0, 150),
                        new Attention.VibeProfile(100, 400),
                        new Attention.VibeProfile(0, 150),
                        new Attention.VibeProfile(100, 400)
                    ]);
                }
            } else if (!tempAlarmArmed && tempC < TEMP_ALARM_C - 1.5) {
                tempAlarmArmed = true;
            }
        }

        // FIT record fields, every second
        if (tempC != null) { fTemp.setData(tempC); }
        if (brpm != null) { fBrpm.setData(brpm); }
        fPhase.setData(phase);

        if (tickCount % SAMPLE_EVERY_S == 0 && sCount < MAX_SAMPLES) {
            sHr[sCount] = hr;
            sTemp[sCount] = tempC;
            sPhase[sCount] = phase;
            sCount += 1;
        }
    }

    function readSensors() {
        try { readSensorsInner(); } catch (e) { System.println("readSensors: " + e.getErrorMessage()); }
    }

    function readSensorsInner() {
        var info = Activity.getActivityInfo();
        if (info != null && info.currentHeartRate != null) {
            hr = info.currentHeartRate;
        } else {
            var s = Sensor.getInfo();
            hr = (s != null) ? s.heartRate : null;
        }
        var s2 = Sensor.getInfo();
        tempC = (s2 != null && (s2 has :temperature)) ? s2.temperature : null;
        var am = ActivityMonitor.getInfo();
        var rr = (am != null && (am has :respirationRate)) ? am.respirationRate : null;
        if (rr != null && rr > 0) { brpm = rr; }   // hold last good; 0/null = no reading
    }

    function stopTimer() {
        if (session != null && running) { session.stop(); }
        running = false;
    }

    function resumeTimer() {
        if (session != null && !running) { session.start(); }
        running = true;
    }

    function save() {
        finishDrop();
        if (phase == PHASE_SAUNA) {
            if (segmentS > saunaLongestS) { saunaLongestS = segmentS; }
        } else if (segmentS > breakLongestS) {
            breakLongestS = segmentS;
        }
        fEntries.setData(entries);
        fSaunaTime.setData(saunaTotalS);
        fBreakTime.setData(breakTotalS);
        if (tempMax != null) { fMaxTemp.setData(tempMax); }
        if (saunaHrCount > 0) { fAvgHrSauna.setData(saunaHrSum / saunaHrCount); }
        if (saunaHrMax > 0) { fMaxHrSauna.setData(saunaHrMax); }
        if (saunaBrpmCount > 0) {
            fAvgBrpmSauna.setData(saunaBrpmSum.toFloat() / saunaBrpmCount);
        }
        if (peakAfter > 0) { fPeakAfter.setData(peakAfter); }
        if (lastDrop != null) { fHrDrop.setData(lastDrop); }
        session.save();
        session = null;
        started = false;
        Sensor.setEnabledSensors([]);
    }

    function discard() {
        if (session != null) { session.discard(); }
        session = null;
        started = false;
        Sensor.setEnabledSensors([]);
    }

    function vibrate(duty, ms) {
        if (Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(duty, ms)]);
        }
    }
}

function fmtTime(s) {
    var h = s / 3600;
    var m = (s % 3600) / 60;
    var sec = s % 60;
    if (h > 0) {
        return h.format("%d") + ":" + m.format("%02d") + ":" + sec.format("%02d");
    }
    return m.format("%d") + ":" + sec.format("%02d");
}

function fmtNum(v) {
    return (v == null) ? "--" : v.format("%d");
}

function fmtTemp(v) {
    return (v == null) ? "--.-" : v.format("%.1f");
}

class SaunaView extends WatchUi.View {
    var page = 0;
    var plotX; var plotW; var plotY; var plotH; var plotStep;   // 0 live, 1 chart, 2 saunas, 3 breaks
    var timer;

    function initialize() {
        View.initialize();
        timer = new Timer.Timer();
    }

    function onShow() {
        timer.start(method(:onTick), 1000, true);
    }

    function onHide() {
        timer.stop();
    }

    function onTick() as Void {
        gModel.tick();
        WatchUi.requestUpdate();
    }

    function onUpdate(dc) {
        try { onUpdateInner(dc); } catch (e) {
            System.println("onUpdate: " + e.getErrorMessage());
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
            dc.clear();
            dc.drawText(dc.getWidth() / 2, dc.getHeight() / 2, Graphics.FONT_SMALL,
                        "error - see log", Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    function onUpdateInner(dc) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        if (page == 0) { drawLive(dc, w, h); }
        else if (page == 1) { drawChart(dc, w, h); }
        else if (page == 2) { drawSaunas(dc, w, h); }
        else { drawBreaks(dc, w, h); }
        drawPageDots(dc, w, h);
    }

    function drawPageDots(dc, w, h) {
        var r = 4;
        var gap = 16;
        var x0 = w / 2 - (3 * gap) / 2;
        var y = h - 14;
        for (var i = 0; i < 4; i++) {
            dc.setColor(i == page ? Graphics.COLOR_WHITE : Graphics.COLOR_DK_GRAY,
                        Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x0 + i * gap, y, r);
        }
    }

    // ---- fun vector icons, drawn with primitives so they stay crisp ----
    function iconFlame(dc, cx, cy, s, color) {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[cx, cy - s], [cx + s * 7 / 10, cy + s / 4],
                        [cx + s / 2, cy + s], [cx - s / 2, cy + s],
                        [cx - s * 7 / 10, cy + s / 4]]);
        dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[cx, cy - s / 4], [cx + s / 3, cy + s / 2],
                        [cx + s / 4, cy + s], [cx - s / 4, cy + s],
                        [cx - s / 3, cy + s / 2]]);
    }

    function iconSnow(dc, cx, cy, s, color) {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(3);
        for (var i = 0; i < 3; i++) {
            var a = i * 1.047;   // 60 degrees
            var dx = (s * Math.cos(a)).toNumber();
            var dy = (s * Math.sin(a)).toNumber();
            dc.drawLine(cx - dx, cy - dy, cx + dx, cy + dy);
        }
        dc.setPenWidth(1);
        dc.fillCircle(cx, cy, 3);
    }

    function iconHeart(dc, cx, cy, s, color) {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx - s / 2, cy - s / 4, s / 2);
        dc.fillCircle(cx + s / 2, cy - s / 4, s / 2);
        dc.fillPolygon([[cx - s, cy - s / 8], [cx + s, cy - s / 8],
                        [cx, cy + s]]);
    }

    function iconWind(dc, cx, cy, s, color) {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(3);
        dc.drawLine(cx - s, cy - s / 2, cx + s / 2, cy - s / 2);
        dc.drawArc(cx + s / 2, cy - s / 4, s / 4, Graphics.ARC_CLOCKWISE, 90, 270);
        dc.drawLine(cx - s, cy + s / 4, cx + s, cy + s / 4);
        dc.drawLine(cx - s, cy + s, cx + s / 3, cy + s);
        dc.drawArc(cx + s / 3, cy + s * 3 / 4, s / 4, Graphics.ARC_COUNTER_CLOCKWISE, 270, 90);
        dc.setPenWidth(1);
    }

    function iconThermo(dc, cx, cy, s, color) {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(cx - s / 4, cy - s, s / 2, s * 3 / 2, s / 4);
        dc.fillCircle(cx, cy + s * 3 / 4, s / 2);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, cy + s * 3 / 4, s / 4);
    }

    function iconDrop(dc, cx, cy, s, color) {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[cx, cy - s], [cx + s * 2 / 3, cy + s / 3],
                        [cx - s * 2 / 3, cy + s / 3]]);
        dc.fillCircle(cx, cy + s / 3, s * 2 / 3);
    }

    function drawLive(dc, w, h) {
        var m = gModel;
        var inSauna = (m.phase == PHASE_SAUNA);
        // phase band, layered for a soft gradient feel
        var bandH = h * 20 / 100;
        dc.setColor(inSauna ? 0xCC5500 : 0x0044AA, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(0, 0, w, bandH);
        dc.setColor(inSauna ? Graphics.COLOR_ORANGE : Graphics.COLOR_BLUE,
                    Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(0, 0, w, bandH * 2 / 3);
        var label = !m.started ? "SAUNA"
            : (inSauna ? "SAUNA " + m.entries.format("%d")
                       : "BREAK " + m.breaks.format("%d"));
        var iconS = h * 3 / 100;
        if (!m.started || inSauna) {
            iconFlame(dc, w * 16 / 100, bandH / 2, iconS, Graphics.COLOR_RED);
            iconFlame(dc, w * 84 / 100, bandH / 2, iconS, Graphics.COLOR_RED);
        } else {
            iconSnow(dc, w * 16 / 100, bandH / 2, iconS, Graphics.COLOR_WHITE);
            iconSnow(dc, w * 84 / 100, bandH / 2, iconS, Graphics.COLOR_WHITE);
        }
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, bandH / 2 - dc.getFontHeight(Graphics.FONT_SMALL) / 2,
                    Graphics.FONT_SMALL, label, Graphics.TEXT_JUSTIFY_CENTER);

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        if (!m.started) {
            dc.drawText(w / 2, h * 32 / 100, Graphics.FONT_SMALL, "START to begin",
                        Graphics.TEXT_JUSTIFY_CENTER);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w / 2, h * 43 / 100, Graphics.FONT_TINY,
                        "opens with a break", Graphics.TEXT_JUSTIFY_CENTER);
            dc.setColor(Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w / 2, h * 43 / 100 + dc.getFontHeight(Graphics.FONT_TINY) + 6,
                        Graphics.FONT_TINY, "LAP = in / out",
                        Graphics.TEXT_JUSTIFY_CENTER);
        } else {
            // segment time, big
            dc.drawText(w / 2, h * 23 / 100, Graphics.FONT_NUMBER_MEDIUM,
                        fmtTime(m.segmentS), Graphics.TEXT_JUSTIFY_CENTER);
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w / 2, h * 23 / 100 + dc.getFontHeight(Graphics.FONT_NUMBER_MEDIUM) + 2,
                        Graphics.FONT_TINY,
                        "total " + fmtTime(m.totalS) + "  sauna " + fmtTime(m.saunaTotalS),
                        Graphics.TEXT_JUSTIFY_CENTER);
        }

        // HR | BRPM | TEMP cards with icons
        var cardY = h * 60 / 100;
        var cardH = h * 27 / 100;
        var cardW = w * 28 / 100;
        var xs = [w * 20 / 100, w / 2, w * 80 / 100];
        var labs = ["HR", "BRPM", "TEMP"];
        var vals = [fmtNum(m.hr), fmtNum(m.brpm), fmtTemp(m.tempC)];
        var cols = [Graphics.COLOR_RED, Graphics.COLOR_GREEN, Graphics.COLOR_ORANGE];
        for (var i = 0; i < 3; i++) {
            dc.setColor(0x1A1A22, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(xs[i] - cardW / 2, cardY, cardW, cardH, 14);
            var iy = cardY + h * 4 / 100;
            var is = h * 25 / 1000;
            if (i == 0) { iconHeart(dc, xs[i], iy, is, cols[i]); }
            else if (i == 1) { iconWind(dc, xs[i], iy, is, cols[i]); }
            else { iconThermo(dc, xs[i], iy, is, cols[i]); }
            dc.setColor(cols[i], Graphics.COLOR_TRANSPARENT);
            var vy = iy + is + 4;
            dc.drawText(xs[i], vy, Graphics.FONT_MEDIUM,
                        vals[i], Graphics.TEXT_JUSTIFY_CENTER);
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(xs[i], vy + dc.getFontHeight(Graphics.FONT_MEDIUM) + 1,
                        Graphics.FONT_XTINY, labs[i], Graphics.TEXT_JUSTIFY_CENTER);
        }
        if (m.tempC != null && m.tempC >= TEMP_ALARM_C) {
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w / 2, h * 88 / 100, Graphics.FONT_SMALL, "WATCH HOT",
                        Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    function drawChart(dc, w, h) {
        var m = gModel;
        iconThermo(dc, w * 28 / 100, h * 8 / 100, h * 3 / 100, Graphics.COLOR_ORANGE);
        iconHeart(dc, w * 72 / 100, h * 8 / 100, h * 3 / 100, Graphics.COLOR_RED);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, h * 5 / 100, Graphics.FONT_TINY, "TEMP + HR",
                    Graphics.TEXT_JUSTIFY_CENTER);
        var x0 = w * 10 / 100;
        var x1 = w * 90 / 100;
        var y0 = h * 20 / 100;   // top
        var y1 = h * 72 / 100;   // bottom
        var pw = x1 - x0;
        var ph = y1 - y0;
        var n = m.sCount;
        if (n < 2) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w / 2, h * 42 / 100, Graphics.FONT_SMALL,
                        m.started ? "collecting..." : "START to begin",
                        Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }
        // scales
        var hrLo = 40.0; var hrHi = 140.0;
        var tLo = 25.0; var tHi = 45.0;
        for (var i = 0; i < n; i++) {
            if (m.sHr[i] != null && m.sHr[i] > hrHi - 10) { hrHi = m.sHr[i] + 10.0; }
            if (m.sTemp[i] != null && m.sTemp[i] > tHi - 2) { tHi = m.sTemp[i] + 2.0; }
            if (m.sTemp[i] != null && m.sTemp[i] < tLo + 2) { tLo = m.sTemp[i] - 2.0; }
        }
        // phase shading
        var step = (n + pw - 1) / pw;
        if (step < 1) { step = 1; }
        for (var i = 0; i < n; i += step) {
            var x = x0 + pw * i / n;
            var xw = pw * step / n + 1;
            dc.setColor(m.sPhase[i] == PHASE_SAUNA ? 0x331A00 : 0x001133,
                        Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(x, y0, xw, ph);
        }
        // lines
        plotX = x0; plotW = pw; plotY = y0; plotH = ph; plotStep = step;
        drawSeries(dc, m.sTemp, n, tLo, tHi, Graphics.COLOR_ORANGE);
        drawSeries(dc, m.sHr, n, hrLo, hrHi, Graphics.COLOR_RED);
        // legend / current values
        var ly = y1 + 4;
        var lh = dc.getFontHeight(Graphics.FONT_XTINY);
        dc.setColor(Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, ly, Graphics.FONT_XTINY,
                    "temp " + fmtTemp(m.tempC) + "C  (" + tLo.format("%.0f") + "-" +
                    tHi.format("%.0f") + ")", Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, ly + lh + 2, Graphics.FONT_XTINY,
                    "HR " + fmtNum(m.hr) + "  (" + hrLo.format("%.0f") + "-" +
                    hrHi.format("%.0f") + ")", Graphics.TEXT_JUSTIFY_CENTER);
    }

    function drawSeries(dc, data, n, lo, hi, color) {
        var x0 = plotX; var pw = plotW; var y0 = plotY; var ph = plotH; var step = plotStep;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(3);
        var prevX = null; var prevY = null;
        for (var i = 0; i < n; i += step) {
            var v = data[i];
            if (v == null) { prevX = null; continue; }
            var x = x0 + pw * i / n;
            var frac = (v.toFloat() - lo) / (hi - lo);
            if (frac < 0.0) { frac = 0.0; }
            if (frac > 1.0) { frac = 1.0; }
            var y = y0 + ph - (frac * ph).toNumber();
            if (prevX != null) { dc.drawLine(prevX, prevY, x, y); }
            prevX = x; prevY = y;
        }
        dc.setPenWidth(1);
    }

    function drawSaunas(dc, w, h) {
        var m = gModel;
        iconFlame(dc, w * 22 / 100, h * 11 / 100, h * 4 / 100, Graphics.COLOR_ORANGE);
        iconDrop(dc, w * 78 / 100, h * 11 / 100, h * 4 / 100, Graphics.COLOR_BLUE);
        dc.setColor(Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, h * 7 / 100, Graphics.FONT_SMALL, "SAUNAS",
                    Graphics.TEXT_JUSTIFY_CENTER);
        var avg = (m.entries > 0) ? m.saunaTotalS / m.entries : 0;
        var avgHr = (m.saunaHrCount > 0) ? m.saunaHrSum / m.saunaHrCount : null;
        var avgBrpm = (m.saunaBrpmCount > 0)
            ? (m.saunaBrpmSum.toFloat() / m.saunaBrpmCount) : null;
        var rows = [
            ["entries", m.entries.format("%d")],
            ["total", fmtTime(m.saunaTotalS)],
            ["average", fmtTime(avg)],
            ["longest", fmtTime(m.saunaLongestS)],
            ["HR avg/max", fmtNum(avgHr) + " / " + fmtNum(m.saunaHrMax > 0 ? m.saunaHrMax : null)],
            ["breathing", (avgBrpm == null) ? "--" : avgBrpm.format("%.1f")],
            ["temp max", fmtTemp(m.tempMax)]
        ];
        drawRows(dc, w, h, rows);
    }

    function drawBreaks(dc, w, h) {
        var m = gModel;
        iconSnow(dc, w * 22 / 100, h * 11 / 100, h * 4 / 100, Graphics.COLOR_BLUE);
        iconHeart(dc, w * 78 / 100, h * 11 / 100, h * 4 / 100, Graphics.COLOR_RED);
        dc.setColor(Graphics.COLOR_BLUE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, h * 7 / 100, Graphics.FONT_SMALL, "BREAKS",
                    Graphics.TEXT_JUSTIFY_CENTER);
        var avg = (m.breaks > 0) ? m.breakTotalS / m.breaks : 0;
        var avgDrop = (m.dropCount > 0) ? m.dropSum / m.dropCount : null;
        var rows = [
            ["breaks", m.breaks.format("%d")],
            ["total", fmtTime(m.breakTotalS)],
            ["average", fmtTime(avg)],
            ["longest", fmtTime(m.breakLongestS)],
            ["HR lowest", fmtNum(m.breakHrMin)],
            ["peak after", fmtNum(m.peakAfter > 0 ? m.peakAfter : null)],
            ["HR drop 5 min", (m.lastDrop == null) ? "--" : "-" + m.lastDrop.format("%d")],
            ["drop avg", (avgDrop == null) ? "--" : "-" + avgDrop.format("%d")]
        ];
        drawRows(dc, w, h, rows);
    }

    function drawRows(dc, w, h, rows) {
        var fh = dc.getFontHeight(Graphics.FONT_TINY);
        var dy = fh + h * 15 / 1000;
        var y = h * 20 / 100;
        for (var i = 0; i < rows.size(); i++) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w * 18 / 100, y, Graphics.FONT_TINY, rows[i][0],
                        Graphics.TEXT_JUSTIFY_LEFT);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w * 82 / 100, y, Graphics.FONT_TINY, rows[i][1],
                        Graphics.TEXT_JUSTIFY_RIGHT);
            y += dy;
        }
    }
}

class SaunaDelegate extends WatchUi.BehaviorDelegate {
    var view;

    function initialize(v) {
        BehaviorDelegate.initialize();
        view = v;
    }

    // START button
    function onSelect() {
        try { return onSelectInner(); } catch (e) {
            System.println("onSelect: " + e.getErrorMessage());
            return true;
        }
    }

    function onSelectInner() {
        var m = gModel;
        if (!m.started) {
            m.startVisit();
        } else if (m.running) {
            m.stopTimer();
            showStopMenu();
        }
        WatchUi.requestUpdate();
        return true;
    }

    // LAP / BACK button: switch phase while running, exit otherwise
    function onBack() {
        var m = gModel;
        if (m.started && m.running) {
            m.togglePhase();
            WatchUi.requestUpdate();
            return true;
        }
        return false;
    }

    // wet fingers must not start/stop anything: swallow all touch
    function onTap(evt) { return true; }
    function onSwipe(evt) { return true; }
    function onHold(evt) { return true; }
    function onDrag(evt) { return true; }
    function onFlick(evt) { return true; }

    function onNextPage() {
        view.page = (view.page + 1) % 4;
        WatchUi.requestUpdate();
        return true;
    }

    function onPreviousPage() {
        view.page = (view.page + 3) % 4;
        WatchUi.requestUpdate();
        return true;
    }

    function showStopMenu() {
        var menu = new WatchUi.Menu2({:title => "Sauna"});
        menu.addItem(new WatchUi.MenuItem("Save", null, :save, null));
        menu.addItem(new WatchUi.MenuItem("Resume", null, :resume, null));
        menu.addItem(new WatchUi.MenuItem("Discard", null, :discard, null));
        WatchUi.pushView(menu, new StopMenuDelegate(), WatchUi.SLIDE_UP);
    }
}

class StopMenuDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() {
        Menu2InputDelegate.initialize();
    }

    function onSelect(item) {
        var id = item.getId();
        if (id == :save) {
            gModel.save();
            WatchUi.popView(WatchUi.SLIDE_DOWN);
            WatchUi.popView(WatchUi.SLIDE_DOWN);   // exit app after save
        } else if (id == :discard) {
            gModel.discard();
            WatchUi.popView(WatchUi.SLIDE_DOWN);
            WatchUi.popView(WatchUi.SLIDE_DOWN);
        } else {
            gModel.resumeTimer();
            WatchUi.popView(WatchUi.SLIDE_DOWN);
        }
    }

    function onBack() {
        gModel.resumeTimer();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
    }
}

class SaunaApp extends Application.AppBase {
    function initialize() {
        AppBase.initialize();
        gModel = new SaunaModel();
    }

    function onStart(state) {
        System.println("Loyly onStart");
        try {
            Sensor.setEnabledSensors([Sensor.SENSOR_HEARTRATE, Sensor.SENSOR_TEMPERATURE]);
        } catch (e) {
            System.println("setEnabledSensors: " + e.getErrorMessage());
            try { Sensor.setEnabledSensors([Sensor.SENSOR_HEARTRATE]); } catch (e2) {}
        }
        try {
            if (WatchUi has :configureTouchEvents) {
                WatchUi.configureTouchEvents({:enabled => false});
            }
        } catch (e) { System.println("configureTouchEvents: " + e.getErrorMessage()); }
        gModel.readSensors();
        System.println("Loyly onStart done");
    }

    function onStop(state) {
        if (!gModel.started) {
            Sensor.setEnabledSensors([]);
        }
    }

    function getInitialView() {
        var view = new SaunaView();
        return [view, new SaunaDelegate(view)];
    }
}
