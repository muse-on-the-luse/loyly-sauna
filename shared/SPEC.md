# Löyly multiplatform port — shared spec

Source of truth: `~/workspace/sauna-fenix/` (Garmin Connect IQ, v1.2.0,
public listing apps.garmin.com/apps/467adc23-1d71-48f6-9d5c-eb9c71cab182).
Free, MIT open source, no network, no accounts, no tracking, no data leaves
the watch except the workout the user saves to their own health store.
Store identity: "Löyly — Sauna Tracker", born in Höngg, Zürich; löyly is
Finnish for the steam that rises off the stones.

## Behaviour to port exactly

- Start visit: opens with a BREAK (changing, shower, bench), not sauna.
- One big toggle at the cabin door: BREAK -> SAUNA n, SAUNA -> BREAK n.
  Each segment is a lap/event in the saved workout. Vibrate/haptic on toggle
  (stronger entering sauna than leaving).
- Stop offers Save / Resume / Discard.
- Four screens, swipe/crown to flip, page dots:
  1. Live: SAUNA/BREAK band + entry number, big segment time, total + sauna
     time, HR / BRPM / TEMP cards. Missing sensor = `--` / `--.-`, never 0.
  2. Chart: HR (red) and temperature (orange, only where a live temperature
     sensor is actually exposed) over the whole visit, orange shading for
     sauna rounds, blue for breaks. Sample every 5 s, cap 2880 (4 h).
  3. Saunas: entries, total, average, longest, HR avg/max, breathing avg,
     temp max.
  4. Breaks: breaks, total, average, longest, HR lowest, peak HR after
     leaving sauna, HR drop over 5 min from that peak (or break end if the
     break ends sooner), average drop.
- Recovery logic: on sauna exit, peakAfter starts at exit HR and tracks the
  max during the break; at 300 s after exit (or break end / save), drop =
  peakAfter - HR then. Averages accumulate across breaks.
- Temperature alarm where live temp exists: vibrate hard at >= 44.0 C,
  re-arm below 42.5 C, show WATCH HOT.
- Save as a cardio/other workout with a lap/event per segment and summary
  metadata (entries, sauna/break seconds, max temp, sauna HR avg/max,
  avg breathing, peak after, HR drop) in whatever metadata the platform
  allows. Never invent a sensor value the platform did not provide.

## Platform sensor truth (checked 30 Dec 2026)

| Signal | Garmin (today) | watchOS | Wear OS |
|---|---|---|---|
| Live HR | yes | yes, HKWorkoutSession/HKLiveWorkoutBuilder | yes, Health Services ExerciseClient HEART_RATE_BPM ~1 Hz |
| Live watch/skin temp | yes on temp-sensor models, `--.-` otherwise | NO public live API. HealthKit wrist temp is `appleSleepingWristTemperature` (sleep only). Show `--.-`, HR-only chart | Not in Health Services. Optional: Android ambient/skin temp sensor where exposed (e.g. Pixel skin-temp sensor behind READ_SKIN_TEMPERATURE); Samsung skin+ambient only via Samsung Health Sensor SDK, which needs a Samsung partnership to distribute. Degrade to `--.-` |
| Live breathing | wrist estimate, often blank in heat (hold last good) | NO live API; respiratoryRate is sleep/historical. Show `--` | No public live respiratory data type in Health Services. Show `--` |
| Saved workout | Cardio + FIT developer fields charted in Connect | HKWorkout (.other) + workout events per segment + metadata; HR samples saved by builder | Health Connect ExerciseSessionRecord + HeartRateRecord series + segments; no custom chart fields |
| Heat limits | fenix ~45 C operating, alarm at 44 C | Apple: Series/SE 0-35 C, avoid sauna; Ultra on-wrist to 55 C, avoid sauna >55 C; all models avoid steam rooms. Disclaimer must say follow Apple guidance, traditional 80-100 C sauna is outside spec | Varies by OEM; Samsung/Pixel operating ranges are well below sauna air. Same disclaimer shape |

Consequence: on Apple Watch and most Wear OS watches Löyly is a rounds +
breaks + HR + recovery-drop tracker with an HR chart — the same degradation
already shipped for Forerunner 165/265 (TEMP `--.-`, HR-only chart). That is
the honest v1 on both platforms; temperature lights up only where a live
sensor is genuinely exposed to third-party apps.

## Input differences

Garmin disables touch (wet fingers) and uses physical buttons. Neither
Apple Watch nor Wear OS gives an app that button set: use one huge toggle
target + Digital Crown / swipe paging, confirm Save/Discard, and rely on
Water Lock guidance in the listing. Do not claim touch is disabled.
