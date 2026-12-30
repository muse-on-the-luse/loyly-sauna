package ch.loyly.sauna

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.health.connect.client.PermissionController
import androidx.wear.compose.foundation.rotary.RotaryScrollableDefaults
import androidx.wear.compose.foundation.rotary.rotaryScrollable
import androidx.wear.compose.material.Button
import androidx.wear.compose.material.ButtonDefaults
import androidx.wear.compose.material.Colors
import androidx.wear.compose.material.MaterialTheme
import androidx.wear.compose.material.Text
import ch.loyly.sauna.model.Phase
import ch.loyly.sauna.model.fmtNum
import ch.loyly.sauna.model.fmtTemp
import ch.loyly.sauna.model.fmtTime

/**
 * Löyly for Wear OS: four swipe/crown screens (Live, Chart, Saunas,
 * Breaks) with page dots and one huge cabin-door toggle button pinned
 * at the bottom, exactly as the shared SPEC describes. Touch cannot be
 * disabled like on Garmin, so the toggle is huge, Save/Discard are
 * behind Stop, and the listing should recommend Water Lock.
 */
class MainActivity : ComponentActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        SessionController.initialise(this)
        val showPrivacy = intent?.getBooleanExtra(EXTRA_SHOW_PRIVACY, false) == true
        setContent {
            MaterialTheme(
                colors = Colors(
                    primary = SaunaOrange,
                    secondary = BreakBlue,
                    background = Color.Black,
                    surface = Color(0xFF1A1A22),
                    onPrimary = Color.Black,
                    onSecondary = Color.White,
                    onBackground = Color.White,
                    onSurface = Color.White,
                )
            ) {
                LoylyApp(showPrivacyFirst = showPrivacy)
            }
        }
    }

    companion object {
        const val EXTRA_SHOW_PRIVACY = "show_privacy"
    }
}

private val SaunaOrange = Color(0xFFFF7A00)
private val SaunaDark = Color(0xFFCC5500)
private val BreakBlue = Color(0xFF2266DD)
private val BreakDark = Color(0xFF0044AA)
private val CardBg = Color(0xFF1A1A22)
private val DimText = Color(0xFFB8B8C0)

private const val PREFS = "loyly"
private const val PREF_WARNING_SEEN = "heat_warning_seen"

@Composable
private fun LoylyApp(showPrivacyFirst: Boolean) {
    val context = LocalContext.current
    val state by SessionController.state.collectAsState()

    var warningSeen by remember {
        mutableStateOf(
            !showPrivacyFirst &&
                context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .getBoolean(PREF_WARNING_SEEN, false)
        )
    }
    if (!warningSeen) {
        HeatWarningScreen(onUnderstood = {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putBoolean(PREF_WARNING_SEEN, true).apply()
            warningSeen = true
        })
        return
    }

    // Runtime permissions for starting a visit. The visit starts even if
    // heart rate is denied (rounds/timer still work, HR shows "--").
    val startPermissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) { SessionController.startVisit(context) }

    // Health Connect write permission, asked on Save only.
    val healthConnectLauncher = rememberLauncherForActivityResult(
        PermissionController.createRequestPermissionResultContract()
    ) { SessionController.save(context) { } }

    fun requestStart() {
        val needed = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= 35) {
            needed += "android.permission.health.READ_HEART_RATE"
        } else {
            needed += Manifest.permission.BODY_SENSORS
        }
        if (Build.VERSION.SDK_INT >= 33) needed += Manifest.permission.POST_NOTIFICATIONS
        if (SessionController.hasSkinTempSensor(context)) {
            needed += "android.permission.health.READ_SKIN_TEMPERATURE"
        }
        val missing = needed.filter {
            ContextCompat.checkSelfPermission(context, it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) SessionController.startVisit(context)
        else startPermissionLauncher.launch(missing.toTypedArray())
    }

    fun requestSave() {
        if (HealthConnectSaver.state(context) ==
            HealthConnectSaver.HealthConnectState.AVAILABLE
        ) {
            // Ask (or confirm) Health Connect access, then save either way:
            // declining still saves locally on the watch.
            healthConnectLauncher.launch(HealthConnectSaver.writePermissions)
        } else {
            SessionController.save(context) { }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
    ) {
        if (state.stopped) {
            StopScreen(
                state = state,
                onSave = { requestSave() },
                onResume = { SessionController.resume() },
                onDiscard = { SessionController.discard(context) },
            )
        } else {
            Column(modifier = Modifier.fillMaxSize()) {
                Box(modifier = Modifier.weight(1f)) {
                    Pages(state)
                }
                // One huge toggle / start button, always in the same place.
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 26.dp, vertical = 6.dp)
                ) {
                    when {
                        !state.started -> HugeButton(
                            text = "START VISIT",
                            color = SaunaOrange,
                            contentColor = Color.Black,
                            onClick = { requestStart() },
                        )
                        state.phase == Phase.BREAK -> HugeButton(
                            text = "ENTER SAUNA",
                            color = SaunaOrange,
                            contentColor = Color.Black,
                            onClick = { SessionController.togglePhase(context) },
                        )
                        else -> HugeButton(
                            text = "LEAVE SAUNA",
                            color = BreakBlue,
                            contentColor = Color.White,
                            onClick = { SessionController.togglePhase(context) },
                        )
                    }
                }
                Spacer(Modifier.height(10.dp))
            }
        }

        // Transient message (save result / HR unavailable) over the top.
        state.message?.let { message ->
            LaunchedEffect(message) {
                kotlinx.coroutines.delay(4000)
                SessionController.clearMessage()
            }
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 30.dp, vertical = 34.dp),
                contentAlignment = Alignment.TopCenter,
            ) {
                Text(
                    text = message,
                    fontSize = 13.sp,
                    textAlign = TextAlign.Center,
                    color = Color.White,
                    modifier = Modifier
                        .background(CardBg, RoundedCornerShape(14.dp))
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                )
            }
        }
    }
}

@Composable
private fun HugeButton(
    text: String,
    color: Color,
    contentColor: Color,
    onClick: () -> Unit,
) {
    Button(
        onClick = onClick,
        modifier = Modifier
            .fillMaxWidth()
            .height(54.dp),
        colors = ButtonDefaults.buttonColors(
            backgroundColor = color,
            contentColor = contentColor,
        ),
    ) {
        Text(text = text, fontSize = 17.sp, fontWeight = FontWeight.Bold)
    }
}

@Composable
private fun Pages(state: SessionSnapshot) {
    val pagerState = rememberPagerState(pageCount = { 4 })
    val focusRequester = remember { FocusRequester() }
    LaunchedEffect(Unit) { focusRequester.requestFocus() }

    Box(modifier = Modifier.fillMaxSize()) {
        HorizontalPager(
            state = pagerState,
            modifier = Modifier
                .fillMaxSize()
                .rotaryScrollable(
                    RotaryScrollableDefaults.behavior(pagerState),
                    focusRequester,
                )
                .focusRequester(focusRequester)
                .focusable(),
        ) { page ->
            when (page) {
                0 -> LiveScreen(state)
                1 -> ChartScreen(state)
                2 -> SaunasScreen(state)
                else -> BreaksScreen(state)
            }
        }
        // Page dots
        Row(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .padding(bottom = 2.dp),
            horizontalArrangement = Arrangement.spacedBy(7.dp),
        ) {
            repeat(4) { index ->
                Box(
                    modifier = Modifier
                        .size(6.dp)
                        .background(
                            if (index == pagerState.currentPage) Color.White
                            else Color(0xFF555560),
                            CircleShape,
                        )
                )
            }
        }
    }
}

@Composable
private fun LiveScreen(state: SessionSnapshot) {
    val context = LocalContext.current
    val inSauna = state.phase == Phase.SAUNA
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(horizontal = 22.dp, vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        // Phase band
        val bandColor = when {
            !state.started -> SaunaDark
            inSauna -> SaunaOrange
            else -> BreakBlue
        }
        val label = when {
            !state.started -> "LÖYLY"
            inSauna -> "SAUNA ${state.entries}"
            else -> "BREAK ${state.breaks}"
        }
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .background(bandColor, RoundedCornerShape(50))
                .padding(vertical = 3.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = label,
                fontSize = 15.sp,
                fontWeight = FontWeight.Bold,
                color = if (inSauna || !state.started) Color.Black else Color.White,
            )
        }

        if (!state.started) {
            Spacer(Modifier.height(10.dp))
            Text("Opens with a break", fontSize = 13.sp, color = DimText)
            Text("changing · shower · bench", fontSize = 11.sp, color = DimText)
        } else {
            Text(
                text = fmtTime(state.segmentS),
                fontSize = 38.sp,
                fontWeight = FontWeight.Bold,
                color = Color.White,
            )
            Text(
                text = "total ${fmtTime(state.totalS)}  sauna ${fmtTime(state.saunaTotalS)}",
                fontSize = 12.sp,
                color = DimText,
            )
        }

        Spacer(Modifier.height(8.dp))
        // HR | BRPM | TEMP cards. Missing sensor = "--" / "--.-", never 0.
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            SensorCard("HR", fmtNum(state.hr), Color(0xFFFF4444), Modifier.weight(1f))
            SensorCard("BRPM", fmtNum(state.brpm), Color(0xFF44CC66), Modifier.weight(1f))
            SensorCard("TEMP", fmtTemp(state.tempC), SaunaOrange, Modifier.weight(1f))
        }

        if (state.watchHot) {
            Text(
                text = "WATCH HOT",
                fontSize = 15.sp,
                fontWeight = FontWeight.Bold,
                color = Color(0xFFFF4444),
                modifier = Modifier.padding(top = 6.dp),
            )
        } else if (state.started && state.running) {
            Button(
                onClick = { SessionController.stop() },
                modifier = Modifier
                    .padding(top = 6.dp)
                    .height(34.dp),
                colors = ButtonDefaults.buttonColors(
                    backgroundColor = CardBg,
                    contentColor = Color.White,
                ),
            ) {
                Text("■ Stop", fontSize = 13.sp)
            }
        }
        // Keep the context referenced for future per-screen actions.
        @Suppress("UNUSED_EXPRESSION") context
    }
}

@Composable
private fun SensorCard(label: String, value: String, color: Color, modifier: Modifier) {
    Column(
        modifier = modifier
            .background(CardBg, RoundedCornerShape(14.dp))
            .padding(vertical = 6.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(text = value, fontSize = 19.sp, fontWeight = FontWeight.Bold, color = color)
        Text(text = label, fontSize = 10.sp, color = DimText)
    }
}

@Composable
private fun ChartScreen(state: SessionSnapshot) {
    val samples = state.chartSamples
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(horizontal = 24.dp, vertical = 10.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            text = if (state.tempSensorAvailable) "TEMP + HR" else "HR",
            fontSize = 13.sp,
            fontWeight = FontWeight.Bold,
            color = Color.White,
        )
        if (samples.size < 2) {
            Spacer(Modifier.height(26.dp))
            Text(
                text = if (state.started) "collecting…" else "START to begin",
                fontSize = 14.sp,
                color = DimText,
            )
            return@Column
        }
        // Scales, as on Garmin: HR 40..140+ , temp 25..45 adjusted to data.
        var hrHi = 140f
        var tLo = 25f
        var tHi = 45f
        for (s in samples) {
            s.hr?.let { if (it > hrHi - 10) hrHi = it + 10f }
            s.tempC?.let {
                if (it > tHi - 2) tHi = it + 2f
                if (it < tLo + 2) tLo = it - 2f
            }
        }
        val hrLo = 40f
        Canvas(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f)
                .padding(vertical = 6.dp)
        ) {
            val n = samples.size
            val step = maxOf(1, (n + size.width.toInt() - 1) / size.width.toInt().coerceAtLeast(1))
            // Phase shading: orange sauna, blue break.
            var i = 0
            while (i < n) {
                val x = size.width * i / n
                val w = size.width * step / n + 1f
                drawRect(
                    color = if (samples[i].phase == Phase.SAUNA)
                        Color(0xFF331A00) else Color(0xFF001133),
                    topLeft = Offset(x, 0f),
                    size = Size(w, size.height),
                )
                i += step
            }
            fun series(values: List<Float?>, lo: Float, hi: Float, color: Color) {
                val path = Path()
                var pen = false
                var j = 0
                while (j < n) {
                    val v = values[j]
                    if (v == null) {
                        pen = false
                    } else {
                        val x = size.width * j / n
                        val frac = ((v - lo) / (hi - lo)).coerceIn(0f, 1f)
                        val y = size.height - frac * size.height
                        if (!pen) {
                            path.moveTo(x, y)
                            pen = true
                        } else {
                            path.lineTo(x, y)
                        }
                    }
                    j += step
                }
                drawPath(path, color, style = Stroke(width = 3f))
            }
            if (state.tempSensorAvailable) {
                series(samples.map { it.tempC }, tLo, tHi, SaunaOrange)
            }
            series(samples.map { it.hr?.toFloat() }, hrLo, hrHi, Color(0xFFFF4444))
        }
        if (state.tempSensorAvailable) {
            Text(
                text = "temp ${fmtTemp(state.tempC)}°C  (${tLo.toInt()}–${tHi.toInt()})",
                fontSize = 11.sp,
                color = SaunaOrange,
            )
        }
        Text(
            text = "HR ${fmtNum(state.hr)}  (${hrLo.toInt()}–${hrHi.toInt()})",
            fontSize = 11.sp,
            color = Color(0xFFFF6666),
        )
    }
}

@Composable
private fun SaunasScreen(state: SessionSnapshot) {
    StatsScreen(
        title = "SAUNAS",
        titleColor = SaunaOrange,
        rows = listOf(
            "entries" to state.entries.toString(),
            "total" to fmtTime(state.saunaTotalS),
            "average" to fmtTime(state.saunaAvgS),
            "longest" to fmtTime(state.saunaLongestS),
            "HR avg/max" to "${fmtNum(state.saunaHrAvg)} / ${fmtNum(state.saunaHrMax)}",
            "breathing" to (state.saunaBrpmAvg?.let { "%.1f".format(it) } ?: "--"),
            "temp max" to fmtTemp(state.tempMaxC),
        ),
    )
}

@Composable
private fun BreaksScreen(state: SessionSnapshot) {
    StatsScreen(
        title = "BREAKS",
        titleColor = Color(0xFF6699FF),
        rows = listOf(
            "breaks" to state.breaks.toString(),
            "total" to fmtTime(state.breakTotalS),
            "average" to fmtTime(state.breakAvgS),
            "longest" to fmtTime(state.breakLongestS),
            "HR lowest" to fmtNum(state.breakHrMin),
            "peak after" to fmtNum(state.peakAfter),
            "HR drop 5 min" to (state.lastDrop?.let { "-$it" } ?: "--"),
            "drop avg" to (state.avgDrop?.let { "-$it" } ?: "--"),
        ),
    )
}

@Composable
private fun StatsScreen(title: String, titleColor: Color, rows: List<Pair<String, String>>) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(horizontal = 34.dp, vertical = 12.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            text = title,
            fontSize = 15.sp,
            fontWeight = FontWeight.Bold,
            color = titleColor,
        )
        Spacer(Modifier.height(6.dp))
        for ((label, value) in rows) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 1.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(text = label, fontSize = 13.sp, color = DimText)
                Text(text = value, fontSize = 13.sp, color = Color.White)
            }
        }
    }
}

@Composable
private fun StopScreen(
    state: SessionSnapshot,
    onSave: () -> Unit,
    onResume: () -> Unit,
    onDiscard: () -> Unit,
) {
    var confirmDiscard by remember { mutableStateOf(false) }
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(horizontal = 34.dp, vertical = 22.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(
            text = "Sauna visit",
            fontSize = 16.sp,
            fontWeight = FontWeight.Bold,
            color = Color.White,
        )
        Text(
            text = "${state.entries} entries · ${fmtTime(state.totalS)}",
            fontSize = 12.sp,
            color = DimText,
        )
        if (confirmDiscard) {
            Text("Discard this visit?", fontSize = 14.sp, color = Color.White)
            HugeButton("DISCARD", Color(0xFFCC2222), Color.White, onDiscard)
            HugeButton("KEEP", CardBg, Color.White) { confirmDiscard = false }
        } else {
            HugeButton("SAVE", SaunaOrange, Color.Black, onSave)
            HugeButton("RESUME", BreakBlue, Color.White, onResume)
            HugeButton("DISCARD", CardBg, Color.White) { confirmDiscard = true }
        }
    }
}

@Composable
private fun HeatWarningScreen(onUnderstood: () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(horizontal = 30.dp, vertical = 20.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Column(
            modifier = Modifier
                .weight(1f)
                .verticalScroll(rememberScrollState()),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                text = "Löyly",
                fontSize = 20.sp,
                fontWeight = FontWeight.Bold,
                color = SaunaOrange,
            )
            Spacer(Modifier.height(8.dp))
            Text(
                text = "Sauna air is 80–100 °C. Most Wear OS watches are " +
                    "rated well below that and their makers advise against " +
                    "sauna and steam-room use. Taking your watch in is at " +
                    "your own risk and may damage it or void its warranty — " +
                    "follow your watch maker's guidance.\n\n" +
                    "Löyly tracks rounds, breaks, heart rate and recovery. " +
                    "Temperature and breathing show \"--\" unless your watch " +
                    "exposes a live sensor to apps; nothing is invented.\n\n" +
                    "Free and open source (MIT). No network, no accounts, " +
                    "no tracking. Data stays on your watch except the " +
                    "workout you save to Health Connect. Born in Höngg, Zürich.",
                fontSize = 13.sp,
                color = Color.White,
                textAlign = TextAlign.Center,
            )
        }
        Spacer(Modifier.height(10.dp))
        HugeButton("I UNDERSTAND", SaunaOrange, Color.Black, onUnderstood)
    }
}
