# Löyly — Sauna Tracker for Wear OS

Born in Höngg, Zürich, and raised in Swiss saunas from the Limmat to the
Alps — Löyly (Finnish for the steam that rises off the stones) is a
free, open-source (MIT) sauna tracker: every round and every break, with
heart rate charted on the watch and the finished visit saved to Health
Connect. This is the Wear OS port of the Garmin original
(`~/workspace/sauna-fenix/`, also on the Connect IQ Store), built to the
shared spec in `../shared/SPEC.md`.

No network, no accounts, no analytics, no tracking. Nothing leaves the
watch except the workout you save to your own Health Connect.

Package: `ch.loyly.sauna` — this can be changed freely before the first
Play upload, and never afterwards.

## Heat disclaimer

Sauna air is 80–100 °C. Most Wear OS watches are rated for operating
temperatures well below that, and their makers advise against sauna and
steam-room use. Taking your watch into the sauna is at your own risk and
may damage it or void its warranty — follow your watch maker's guidance.
The app shows this warning on first run and asks you to confirm before
it will start a visit.

## What it does

- Start a visit: it opens with a **BREAK** (changing, shower, bench),
  not sauna — exactly like the Garmin app.
- One huge button at the cabin door: **ENTER SAUNA** / **LEAVE SAUNA**.
  Each segment becomes a segment in the saved workout. The watch
  vibrates on every toggle, stronger going in than coming out.
- **Stop** offers Save / Resume / Discard (Discard asks to confirm).
- Four screens, swipe or turn the crown, page dots at the bottom:
  1. **Live** — SAUNA/BREAK band with entry number, big segment time,
     total + sauna time, HR / BRPM / TEMP cards.
  2. **Chart** — HR (red) and temperature (orange, only where a live
     temperature sensor is actually exposed) over the whole visit,
     orange shading for sauna rounds, blue for breaks. Sampled every
     5 s, capped at 2880 samples (4 h).
  3. **Saunas** — entries, total, average, longest, HR avg/max,
     breathing avg, temp max.
  4. **Breaks** — breaks, total, average, longest, HR lowest, peak HR
     after leaving the sauna, HR drop over 5 minutes from that peak (or
     at break end if the break ends sooner), average drop.
- If a live temperature sensor exists: hard vibration at ≥ 44.0 °C,
  re-armed below 42.5 °C, with a **WATCH HOT** warning.
- A foreground service + Ongoing Activity chip keep the visit running
  with the screen off and let you jump back in from the watch face.

Unlike Garmin, Wear OS does not let an app disable touch, so wet
fingers *can* tap things. The toggle is deliberately huge, Save/Discard
sit behind Stop, and turning on **Water Lock** in the sauna is
recommended.

## Sensors — what is real on Wear OS

| Signal | Source | If unavailable |
|---|---|---|
| Live heart rate | Health Services `ExerciseClient`, `HEART_RATE_BPM` (~1 Hz) during a `WORKOUT` exercise session | `--` |
| Live temperature | `SensorManager` probe: vendor skin-temperature sensor if exposed (permission-gated), else `TYPE_AMBIENT_TEMPERATURE` | `--.-`, HR-only chart |
| Live breathing | No public live API in Health Services | always `--` |

Missing sensors are shown as `--` / `--.-`, never as 0, and no value is
ever fabricated. Samsung skin/ambient temperature is only available via
the Samsung Health Sensor SDK, which needs a Samsung partnership to
distribute, so it is not used; on Galaxy Watches temperature will show
`--.-`. This is the same degradation the Garmin build already ships for
Forerunner 165/265 (TEMP `--.-`, HR-only chart): on most Wear OS
watches Löyly is a rounds + breaks + HR + recovery-drop tracker.

## Saving

On Save, the visit is always written as a JSON summary to the app's
private storage on the watch (`files/loyly-sessions/`). If Health
Connect is available and you grant write access (asked only when you
first save), it also writes:

- an `ExerciseSessionRecord` (`OTHER_WORKOUT`, title "Löyly sauna")
  with one segment per sauna round (`OTHER_WORKOUT`) and break
  (`REST`), and the session summary — entries, sauna/break time, HR
  avg/max in sauna, peak HR after sauna, 5-min HR drop, max watch
  temperature where present — in the record notes (Health Connect has
  no custom chart fields), and
- a `HeartRateRecord` with the per-second HR series.

## Permissions

| Permission | When asked | Why |
|---|---|---|
| `android.permission.health.READ_HEART_RATE` (Wear OS 5 / Android 15+) or `BODY_SENSORS` (Wear OS 3/4) | On first Start | Live HR via Health Services |
| `POST_NOTIFICATIONS` | On first Start | Ongoing-visit notification / chip |
| `android.permission.health.READ_SKIN_TEMPERATURE` | On first Start, **only if** the watch exposes a skin-temperature sensor | Optional live temperature |
| Health Connect `WRITE_EXERCISE` + `WRITE_HEART_RATE` | On first Save | Saving the workout |
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_HEALTH`, `VIBRATE`, `WAKE_LOCK` | install-time | Keeping the visit alive, toggle/alarm vibration |

Denying heart rate does not block the app: rounds, breaks and timers
still work and HR shows `--`.

## Building

Requirements: JDK 17 or 21, Android SDK platform 35 + build-tools 35.
Single-module Gradle project (Kotlin + Compose for Wear OS,
`minSdk 30`, `targetSdk 35`).

```bash
cd wearos
./gradlew testDebugUnitTest assembleDebug
# APK: app/build/outputs/apk/debug/app-debug.apk
```

Release bundle for Play (sign with your own upload key first — no
signing config or keystore is in the repo):

```bash
./gradlew bundleRelease
# AAB: app/build/outputs/bundle/release/app-release.aab
```

### Building in this sandbox (no Java network)

The Muse sandbox blocks TCP connections from Java processes, so Gradle
cannot reach Maven or even its own daemon here. The build that produced
the verification APK in this workspace therefore used a manual harness
in `.toolchain/manual/` (gitignored): dependencies resolved from POMs
with Python (`resolve.py`), resources compiled/linked with `aapt2`,
Kotlin compiled with the standalone Kotlin 2.0.21 compiler + Compose
compiler plugin, dexed with `d8`, packaged with `zipalign`/`apksigner`.
That harness is a sandbox workaround only — the Gradle project above is
the real, supported build. See `.toolchain/manual/build_manual.sh`.

## Installing on a watch

1. On the watch: Settings → About → tap Build number 7 times, then
   Settings → Developer options → enable **ADB debugging** and
   **Debug over Wi-Fi** (or connect USB if your watch has a data cable).
2. Pair/connect from your computer:
   ```bash
   adb pair <watch-ip>:<pairing-port>   # Wi-Fi pairing, code shown on watch
   adb connect <watch-ip>:5555
   adb devices
   ```
3. Install:
   ```bash
   adb install -r app/build/outputs/apk/debug/app-debug.apk
   ```
4. "Löyly" appears in the watch app list. First launch shows the heat
   warning; first Start asks for heart-rate/notification permission;
   first Save asks for Health Connect write access.

## Tests

JVM unit tests for the pure-Kotlin session model
(`app/src/test/java/ch/loyly/sauna/SessionModelTest.kt`) cover: opening
with a break, toggle counts, post-sauna peak + drop at exactly 300 s,
drop at early break end, drop settling on save and averaging across
breaks, averages/longest, missing sensors staying null (never 0),
chart sampling, the 44 °C alarm/re-arm, stop/resume, and reset.

```bash
./gradlew testDebugUnitTest
```

## What is untested

No physical Wear OS watch was available while this was built. Verified
here: the session-model unit tests, Kotlin/Compose compilation of the
full app, resource linking, dexing and APK packaging (see the build
notes above). **Not** verified on hardware: Health Services HR delivery
and pause/resume behaviour, the foreground service / Ongoing Activity
chip, Health Connect writes and its permission flow, temperature-sensor
probing on any specific watch, haptics strength, round-screen layout,
and battery use over a real sauna visit. Treat the first on-watch run
as a beta test: check HR appears after Start, ENTER/LEAVE vibrates,
Stop → Save lands in Health Connect with segments, and the visit
survives the screen turning off.

Known v1 trade-off: the session lives in memory (kept alive by the
foreground service). If the system kills the process mid-visit, that
visit is lost.

## Play submission notes (for when shipping is authorised)

- Upload an **AAB** (`bundleRelease`), signed with an upload key you
  generate and keep outside the repo; enrol in Play App Signing.
- `targetSdk 35` already meets the Wear OS Play minimum. The app is
  declared standalone (`com.google.android.wearable.standalone`) and
  watch-only (`android.hardware.type.watch`), so it will be listed for
  Wear OS devices only.
- A **privacy policy URL** is required (health data), plus the Play
  Console **health declarations** (heart rate read, Health Connect
  write) and the foreground-service declaration (health type). The
  policy can honestly say: no network, no accounts, no analytics, data
  stays on the watch except the workout the user saves to Health
  Connect.
- Store listing needs Wear OS screenshots (round), a short/full
  description including the heat disclaimer and the Water Lock tip,
  and the data-safety form (health data processed on-device, not
  shared).
- New **personal** developer accounts: $25 one-time registration fee,
  and Google requires a closed test with at least **12 testers opted in
  for 14 continuous days** before production access. Organisation
  accounts are exempt from the testing requirement.
- The applicationId `ch.loyly.sauna` can still be changed before the
  first upload; after that it is permanent.

## Layout

```
app/src/main/java/ch/loyly/sauna/
  model/SessionModel.kt     pure-Kotlin session model (Garmin port, tested)
  MainActivity.kt           Compose for Wear OS UI: 4 screens + toggle
  SessionController.kt      tick loop, sensors, service, save/discard
  SessionService.kt         foreground service + Ongoing Activity
  HealthServicesManager.kt  live HR via ExerciseClient
  TemperatureSensor.kt      optional SensorManager temperature probe
  HealthConnectSaver.kt     Health Connect + local JSON save
  Haptics.kt                toggle/alarm vibration patterns
  PermissionsRationaleActivity.kt
app/src/test/java/ch/loyly/sauna/SessionModelTest.kt
```

Free and open source under the MIT licence, like the Garmin original.
