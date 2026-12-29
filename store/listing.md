# Connect IQ Store listing — draft

**Title:** Löyly — Sauna Tracker
**Category:** Health & Fitness (or closest offered for watch apps)
**Version:** 1.0.0
**Collects user data:** No — nothing leaves the watch except the activity you
save to your own Garmin Connect account. No network, no accounts, no tracking.
**Monetization:** None. Free, no paid features.
**Contact email:** (public — to confirm)

## Description

Every sauna round. Every break. Measured.

Born in Höngg, Zürich, and raised in Swiss saunas from the Limmat to the Alps: Löyly (Finnish for the steam that rises off the stones) is a Swiss-made, free and open-source sauna tracker for Garmin watches. The code is public under the MIT license at github.com/muse-on-the-luse/loyly-sauna — read it, fork it, improve it.

Garmin knows cardio. It doesn't know sauna. Löyly records your whole visit —
each entry into the heat and each break between — with one button, and charts
your watch temperature and heart rate together, live on the watch and in
Garmin Connect.

START begins the visit (it opens with a break: changing, shower, the first
minutes on the bench). LAP at the cabin door going in, LAP coming out. START
again to save. Touch is disabled inside the app, so wet fingers and towels
can't trigger anything — everything is buttons.

Four screens (UP/DOWN):
• Live — SAUNA/BREAK with entry number, segment time, total and sauna time,
  heart rate, breathing rate and watch temperature.
• Temp + HR chart — both lines over the whole visit, orange shading for sauna
  rounds, blue for breaks.
• Saunas — entries, total/average/longest round, average and max heart rate,
  average breathing, max watch temperature.
• Breaks — breaks, total/average/longest, lowest heart rate, the heart-rate
  peak after leaving the sauna, and how far your heart rate drops in the five
  minutes after (the peak usually comes a minute after you leave — that's
  where the drop is measured from).

Saved to Garmin Connect as a Cardio activity, with a lap per sauna/break
segment and custom charts and summaries: watch temperature, breathing rate
and phase every second; sauna entries and time; break time; max temperature;
average/max heart rate in the sauna; average breathing; post-sauna peak and
5-minute heart-rate drop.

The watch vibrates if its own temperature reaches 44 °C.

Important: Garmin watches are not designed for sauna use. Operating limits
are typically 45–60 °C depending on model, while sauna air is usually
80–100 °C. Heat and steam can damage the watch, its battery or seals and may
void the warranty. You use the watch and this app in a sauna entirely at your
own risk. The temperature shown is the watch's own sensor (on the wrist it
typically reads 35–40 °C in a hot cabin), not the sauna air temperature —
compare it between visits, not with the thermometer on the wall. Breathing
rate is estimated from the wrist sensor and can pause or go missing; a chest
strap improves heart-rate and breathing accuracy. This app is not a medical
device: if you feel unwell, leave the sauna, whatever the watch shows. Not
affiliated with Garmin.

## What's new (1.0.0)

First release.

## Beta upload (29 Dec 2026)

Submitted as beta under the developer account,
title "Löyly — Sauna Tracker", v1.0.0, Health & Fitness / Other, free, no data
collection. App page: https://apps.garmin.com/apps/08e71717-79ee-4c97-af8e-fa5f9624aab5
Status at submission: "App pending", BETA badge, only the uploading account can
download/test. Install via Connect IQ mobile app / Beta Apps section of the
developer dashboard once processing finishes. Public release = new upload with
the production manifest UUID (beta UUID is in beta-app-id.txt).

## Public release (29 Dec 2026)

Submitted for Garmin review as a new public app v1.1.1 (fresh production
manifest ID in production-app-id.txt; the original ID was already claimed by
the beta). App page: https://apps.garmin.com/apps/467adc23-1d71-48f6-9d5c-eb9c71cab182
Status at submission: "App pending", preview only, review up to 3 days.
