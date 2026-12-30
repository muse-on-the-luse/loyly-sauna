# Löyly — Sauna Tracker

[![CI](https://github.com/muse-on-the-luse/loyly-sauna/actions/workflows/ci.yml/badge.svg)](https://github.com/muse-on-the-luse/loyly-sauna/actions/workflows/ci.yml)

![Four screens: live, temp+HR chart, sauna totals, break totals](preview.png)

Born in Höngg, Zürich, and raised in Swiss saunas from the Limmat to the Alps — Löyly (Finnish for the steam that rises off the stones) is a Swiss-made, free and open-source Connect IQ sauna tracker: every round and every break, with temperature and
heart rate charted together on the watch, saved to Garmin Connect as **Cardio**
with custom temperature / breathing / phase charts. Free and open source (MIT).
Public on the Connect IQ Store. Supports 74 device variants: fēnix 6 Pro–9 Pro,
epix (Gen 2)/Pro, Enduro 3/4, Forerunner 165/170/255/265/570/945–970,
Descent Mk2/Mk3, MARQ Gen 2/3. (Models without a temperature sensor show
TEMP `--.-` and an HR-only chart.)

## Also in this repo: Apple Watch and Wear OS ports

The same visit logic — opens with a break, one toggle at the cabin door,
a lap/segment per round and break, post-sauna HR peak and 5-minute drop —
ported to two more platforms. Both are **build-only for now**: not shipped
to the App Store or Google Play, and not yet tested on real hardware.
Shared behaviour spec: [`shared/SPEC.md`](shared/SPEC.md).

| Platform | Folder | Live HR | Live temp | Live breathing | Saved to |
| --- | --- | --- | --- | --- | --- |
| Garmin (Connect IQ) | repo root | yes | yes, where the watch has a sensor | yes, where supplied | Garmin Connect (Cardio) |
| Apple Watch (watchOS) | [`watchos/`](watchos/) | yes (HealthKit) | no public API — `--.-` | no — `--` | Apple Health workout, lap per segment |
| Wear OS | [`wearos/`](wearos/) | yes (Health Services) | only where the watch exposes a sensor to apps, else `--.-` | no — `--` | Health Connect + local JSON |

Simulated screenshots (illustrations from the layouts with a sample visit,
**not** device captures; regenerate with
`python3 tools/make_simulated_screenshots.py`):

![Löyly for Apple Watch — simulated screenshots](screenshots/watchos-preview.png)

![Löyly for Wear OS — simulated screenshots](screenshots/wearos-preview.png)

CI (`.github/workflows/ci.yml`) runs the watchOS core tests and simulator
builds on macOS, the Wear OS unit tests and a debug APK build, a Garmin
manifest sanity check, and re-renders the simulated screenshots.

## Screens (UP / DOWN to flip)

1. **Live** — SAUNA/BREAK band with entry number, big segment time, total +
   sauna time, cards for heart rate, breathing rate (brpm) and watch
   temperature.
2. **Temp + HR chart** — both lines over the whole visit, orange shading for
   sauna rounds, blue for breaks.
3. **Saunas** — entries, total/average/longest, HR avg/max, breathing avg,
   max watch temperature.
4. **Breaks** — breaks, total/average/longest, lowest HR, post-sauna HR peak,
   HR drop over 5 minutes (and average drop).

## Buttons (touch is disabled in-app — wet fingers can't trigger anything)

- **START** — begin the visit (opens with a break: changing, shower, bench)
- **LAP** (bottom-right) — press at the cabin door going in and coming out;
  each segment becomes a lap in the activity
- **START** again — Save / Resume / Discard menu
- **UP / DOWN** — change screen

The watch vibrates when its own temperature reaches 44 °C (the fēnix operating
limit is 45 °C; sauna air is 80–100 °C — the watch on your wrist warms much
more slowly, typically reading 35–40 °C in the cabin, but you take it in at
your own risk).

## Data saved

Activity type **Cardio**, laps per sauna/break segment, plus developer FIT
fields: watch temperature, breathing rate and phase every second; lap phase
and average temperature; session summaries (entries, sauna/break time, max
temperature, avg/max HR in sauna, avg breathing, peak HR after sauna, 5-min
HR drop).

Caveat: Garmin Connect only *displays* developer-field charts/summaries for
apps installed from the Connect IQ Store (a private beta upload counts). A
sideloaded build records all of it into the FIT file and shows everything on
the watch, but Connect will show a plain Cardio activity. For the Connect
charts, upload `bin/Sauna.iq` as a beta app under a free Garmin developer
account, then install from the store on each watch.

Notes on sensors: temperature is the watch-case sensor (skin-influenced,
laggy) — compare between visits, not with the wall thermometer. Breathing
rate comes from the wrist sensor and can freeze or go missing during
activities; the app holds the last good value. A chest strap improves both HR
and breathing.

## Sideloading

1. Pick the `.prg` for your exact model from `bin/`:
   `Sauna-fenix9pro43mm.prg`, `…47mm.prg`, `…51mm.prg`,
   `Sauna-fenix9prosolar47mm.prg`, `…solar51mm.prg`.
2. Plug the watch into a computer with its USB cable. Windows: it appears in
   Explorer. Mac: use Garmin Express or OpenMTP (the watch speaks MTP).
3. Copy the `.prg` into `GARMIN/APPS/` on the watch, eject, unplug.
4. "Sauna" appears in the apps/activities list. Same file-copy works on a
   second watch of the same model; a different model needs its own build
   (add the product id to `manifest.xml`, compile with `-d <deviceId>`).

## Building

Toolchain lives in `~/workspace/garmin-toolchain/` (Temurin JDK 21, Connect IQ
SDK 9.3.1, signing key, stand-in device definitions generated from the SDK —
see its README). Build:

```bash
. ~/workspace/garmin-toolchain/env.sh
cd ~/workspace/sauna-fenix
monkeyc -f monkey.jungle -d fenix9pro47mm \
  -y ~/workspace/garmin-toolchain/developer_key.der \
  -o bin/Sauna-fenix9pro47mm.prg -w -r
monkeyc -f monkey.jungle -y ~/workspace/garmin-toolchain/developer_key.der \
  -o bin/Sauna.iq -e -r -w   # store/beta package, all manifest devices
```

## First-test checklist

- Live screen shows HR / brpm / temperature before START (temperature is the
  main unknown — if it stays `--.-`, tell Mango).
- START → break band; LAP → SAUNA 1 with vibration; LAP → BREAK 2.
- Chart page draws both lines with shading after a few minutes.
- START → Save → activity syncs to Connect as Cardio with laps.
- Touch does nothing anywhere in the app.
