# Löyly — Sauna Tracker for Apple Watch

Free, MIT-licensed sauna tracker for watchOS, ported from the Garmin
original in `../../sauna-fenix/`. Born in Höngg, Zürich; löyly is Finnish
for the steam that rises off the stones.

A visit opens with a **break** (changing, shower, bench). One huge button
at the cabin door toggles BREAK → SAUNA n → BREAK n, with a haptic tap to
confirm. Four screens — Live, HR chart (orange sauna / blue break shading),
Saunas, Breaks — track rounds, breaks, live heart rate and the post-sauna
heart-rate peak and 5-minute drop. Saving writes an `HKWorkout`
(`.other`, indoor) to Apple Health with a lap event per segment and summary
metadata (entries, breaks, sauna/break seconds, sauna HR avg/max, peak HR
after sauna, HR drop and average drop).

**Honest sensor limits:** watchOS exposes no live temperature or breathing
API to apps (wrist temperature is sleep-only; respiratory rate is
historical). Those cards therefore always show `--.-` / `--`, the chart is
HR-only, and no temperature/breathing values are written to the workout.
This is the same degradation the Garmin build already ships on Forerunner
models without a temperature sensor. If HealthKit authorization is denied,
the visit still times normally with HR `--`; saving then ends the visit
without writing a workout, and the app says so.

**Heat warning (also first-run in the app):** Apple rates Apple Watch
Series/SE for 0–35 °C and says to avoid saunas; Ultra can be worn on-wrist
to 55 °C but should avoid hotter saunas; all models should avoid steam
rooms. A traditional 80–100 °C sauna is outside spec — taking the watch in
is at the user's own risk. Löyly is not a medical device. Water Lock is
recommended so wet fingers/steam don't tap the screen; unlike Garmin,
touch cannot be disabled in-app on watchOS.

> **Status: written on Linux, never compiled.** This machine has no Xcode,
> SwiftUI or HealthKit SDK and no Swift toolchain, so nothing here has been
> compiled, run in a simulator, or tested on a watch. The pure session
> model has unit tests ready to run on a Mac (`swift test` in `LoylyCore/`),
> but they have not been executed yet either. Treat the first Mac build as
> the real start of verification; the checklist at the bottom lists exactly
> what remains unverified.

## Layout

```
project.yml                  XcodeGen spec (iOS companion + watch app)
LoylyCore/                   Swift package: pure session model + XCTest suite
  Sources/LoylyCore/SaunaSessionModel.swift   Foundation only, no HealthKit/SwiftUI
  Tests/LoylyCoreTests/                       behaviour tests ported from Garmin logic
LoylyWatch/                  watchOS app (SwiftUI + HealthKit)
  LoylyWatchApp.swift  ContentView.swift      4-page TabView, page dots
  LiveView.swift       ChartView.swift        Live cards; HR chart + phase shading
  SummaryViews.swift   StopSheetView.swift    Saunas/Breaks; Save/Resume/Discard
  HeatWarningView.swift                       first-run heat warning
  WorkoutController.swift                     HKWorkoutSession + HKLiveWorkoutBuilder
  LoylyWatch.entitlements                     HealthKit capability
  Assets.xcassets/                            generated placeholder icon (1024px)
Loyly/                       minimal iPhone companion (explains the watch app)
PRIVACY.md                   privacy policy draft to host for App Store Connect
LICENSE                      MIT
```

Bundle IDs: `ch.loyly.sauna` (iPhone) and `ch.loyly.sauna.watchkitapp`
(watch). Deployment targets iOS 17 / watchOS 10 — chosen because the code
uses `HKLiveWorkoutBuilder` segment/lap events, SwiftUI `Canvas`,
`confirmationDialog` and single-size app icons comfortably there, and
watchOS 10 covers Series 4 and later / SE / Ultra, which is effectively the
whole installed base that still gets updates. No newer API is needed.

## Build on a Mac

Requirements: a Mac with Xcode 15 or later (16 recommended; the project
uses Swift 5 language mode and iOS 17/watchOS 10 SDKs), an iPhone paired
with an Apple Watch for real-device testing, and an Apple ID for signing.
A paid Apple Developer Program membership is only needed for TestFlight /
App Store distribution, not for running on your own watch. TestFlight
itself is not available without the paid membership — there is no free
TestFlight. With a free Apple ID, Xcode signs as a "Personal Team":
HealthKit works, but installs stop launching after 7 days (re-run from
Xcode to renew), with limits of 3 test devices, 3 apps per device and
10 App IDs per rolling 7 days — this project uses 2 App IDs (iPhone +
watch), so keep the bundle IDs stable. Developer Mode must be on for
both the iPhone and the paired watch.

### Option A: XcodeGen (preferred)

```bash
brew install xcodegen
cd watchos/
xcodegen generate
open Loyly.xcodeproj
```

Then in Xcode:

1. Select the **Loyly** project → **LoylyWatch** target → Signing &
   Capabilities: choose your team. Confirm the **HealthKit** capability is
   present (it comes from `LoylyWatch.entitlements`; add it via
   "+ Capability" if XcodeGen's output differs).
2. Do the same team selection for the **Loyly** (iPhone) target.
3. Run the model tests first, no watch needed:
   `cd LoylyCore && swift test`
4. To run on the watch: select the **LoylyWatch** scheme and your Apple
   Watch as destination, then Run. First run on a real watch requires
   Developer Mode on the watch (Settings → Privacy & Security → Developer
   Mode, watchOS 9+) and trusting the developer certificate if prompted.
   Grant the HealthKit permission sheet when you tap **Start visit**.
5. To run the companion: select the **Loyly** scheme and your iPhone;
   installing it also embeds/installs the watch app.

If the bundle IDs are taken under your team, change them in `project.yml`
(keep the watch ID as `<iphone-id>.watchkitapp` and update
`WKCompanionAppBundleIdentifier` to match), regenerate, and rebuild.

### Option B: manual Xcode setup (fallback)

If XcodeGen is unavailable or its output needs repair, recreate the project
by hand — the sources need no changes:

1. Xcode → File → New → Project → watchOS → **App**. Product name
   `LoylyWatch`, interface SwiftUI, language Swift, **uncheck** "Include
   Tests" and "Include Notification Scene" if offered. If Xcode asks
   whether to create a companion iOS app, say yes and name it `Loyly`;
   otherwise add an iOS App target named `Loyly` afterwards and embed the
   watch app in it (iPhone target → General → Frameworks, Libraries, and
   Embedded Content / "Embed Watch Content" build phase).
2. Delete the template `ContentView.swift` / app files Xcode generated in
   each target, then drag in the sources: `LoylyWatch/*.swift` +
   `LoylyWatch/Assets.xcassets` into the watch target, `Loyly/*.swift` +
   `Loyly/Assets.xcassets` into the iPhone target. Make sure target
   membership checkboxes match.
3. File → Add Package Dependencies → Add Local… → select `LoylyCore/`.
   Add the **LoylyCore** library product to the **LoylyWatch** target only.
4. Watch target → General: deployment target watchOS 10.0, bundle ID
   `ch.loyly.sauna.watchkitapp`, display name `Löyly`.
   iPhone target: iOS 17.0, bundle ID `ch.loyly.sauna`, display name
   `Löyly`.
5. Watch target → Signing & Capabilities → "+ Capability" → **HealthKit**.
   (Background modes: the workout-processing mode is set in Info.plist
   below; Xcode's capability UI may also offer it under Background Modes —
   either route is fine, but check the final Info.plist contains it.)
6. Watch target Info.plist keys:
   - `WKApplication` = YES
   - `WKCompanionAppBundleIdentifier` = `ch.loyly.sauna`
   - `UIBackgroundModes` = [`workout-processing`]
   - `NSHealthShareUsageDescription` and `NSHealthUpdateUsageDescription`
     = the strings in `project.yml` (App Review reads these; keep them
     specific and truthful)
   - `ITSAppUsesNonExemptEncryption` = NO
7. iPhone target Info.plist: `ITSAppUsesNonExemptEncryption` = NO. No
   HealthKit keys or capability on the phone — the companion never touches
   health data.
8. Select your team on both targets, run `swift test` in `LoylyCore/`,
   then run the watch scheme on a real watch as in Option A.

## First on-watch test checklist

Mirror of the Garmin first-test list, adapted:

- [ ] First launch shows the heat warning; "I understand" is remembered.
- [ ] Start visit → HealthKit sheet appears once; granting shows live HR
      within ~30 s (HR `--` until the first reading, never 0).
- [ ] Visit opens as BREAK 1; Enter sauna → SAUNA 1 with the stronger
      haptic; Leave sauna → BREAK 2 with the softer one.
- [ ] BRPM `--` and TEMP `--.-` at all times. No temperature claims
      anywhere.
- [ ] Chart page draws the red HR line with orange/blue shading after a
      few minutes; crown/swipe flips pages, dots track.
- [ ] Saunas/Breaks pages fill in; after leaving a sauna, peak-after and
      (at 5 min or break end) HR drop appear.
- [ ] Stop → Save → workout appears in iPhone Health/Fitness as "Other"
      with HR samples, lap segments, and metadata; duration excludes time
      spent in the stop sheet.
- [ ] Stop → Resume continues the same segment; Stop → Discard (confirm)
      saves nothing.
- [ ] Deny HealthKit in Settings → Health → Data Access: timer still runs,
      HR `--`, Save becomes "End visit" with the explanation shown.
- [ ] Screen off / wrist down mid-visit: clock and HR collection continue;
      Water Lock on/off behaves.
- [ ] A full-length visit (or simulator time travel) doesn't degrade:
      chart caps at 2880 samples (4 h), timer keeps counting past it.

## TestFlight

1. Join the Apple Developer Program (below), create the app record in
   App Store Connect with bundle ID `ch.loyly.sauna`.
2. In Xcode: select the **Loyly** (iPhone) scheme → Any iOS Device →
   Product → Archive → Distribute App → TestFlight. The watch app rides
   inside the iPhone app; there is no separate watch upload.
3. Add internal testers (up to 100, no review) or external testers
   (first build needs Beta App Review). Testers install via the TestFlight
   iPhone app; the watch app installs from the Watch app / TestFlight
   companion flow.
4. Builds expire after 90 days. Test on at least one Series/SE and, if
   possible, an Ultra, since the heat guidance differs.

## App Store submission checklist

- [ ] **Apple Developer Program: $99/year.** Required for TestFlight
      external testing and App Store distribution. Enrolment is per
      person/organisation; renewal lapsing removes the app from sale.
- [ ] **Seller name:** an *individual* membership publishes under your
      legal personal name — there is no way to show a studio/brand name
      instead. Showing a brand requires an *organisation* membership,
      which needs a legal entity and a D-U-N-S number. Decide before
      enrolling; switching later means a new membership and app transfer.
- [ ] App record: name "Löyly — Sauna Tracker" (check availability;
      fallbacks "Löyly Sauna Tracker", "Loyly — Sauna Rounds"), primary
      category Health & Fitness, price Free, no in-app purchases.
- [ ] **Privacy nutrition label: "Data Not Collected."** The app has no
      network, accounts or analytics; heart rate is written only to the
      user's own HealthKit. Answer the questionnaire accordingly and be
      ready to explain that HealthKit data never leaves the device via
      the app. A **privacy policy URL is still required** — host
      `PRIVACY.md` (e.g. GitHub Pages / the repo) and link it.
- [ ] **HealthKit review notes** (App Review Information → Notes), draft:
      "Löyly is a sauna-round timer. On Start visit it requests HealthKit
      read access to heart rate (live display, chart, post-sauna recovery
      drop) and write access to save the visit as an HKWorkout (.other)
      with lap events per sauna/break segment and summary metadata. No
      health data is transmitted off the device; there are no accounts,
      analytics or network calls. watchOS exposes no live temperature or
      breathing API, so those fields deliberately show --.- / --. The app
      shows Apple's heat guidance on first launch (Series/SE avoid sauna,
      Ultra on-wrist to 55 °C, avoid steam rooms) and states that a
      traditional sauna is outside spec and at the user's own risk. To
      test without a sauna: start a visit, toggle Enter/Leave sauna a few
      times, then Stop → Save and inspect the workout in Health."
- [ ] Usage-description strings in the watch Info.plist match the notes
      above (they are in `project.yml`).
- [ ] **Screenshots:** iPhone 6.9"/6.5" set for the companion (required
      sizes per App Store Connect at submission time) plus Apple Watch
      screenshots (410×502 for Ultra / current required watch size).
      Capture on device/simulator: Live in sauna, HR chart, Saunas,
      Breaks, heat warning. No temperature/breathing values in any shot.
- [ ] Description/subtitle/keywords: rounds + breaks + HR + recovery
      drop; heat disclaimer and Water Lock tip in the description; no
      live-temperature or breathing claims; "not a medical device".
- [ ] Age rating questionnaire: no objectionable content; answer the
      medical/wellness questions truthfully (wellness timer, no diagnosis
      or treatment claims) — expect 4+ or 9+ depending on current form.
- [ ] Export compliance: `ITSAppUsesNonExemptEncryption` is already NO
      (no custom encryption; actually no network at all).
- [ ] Support URL (repo issues page is fine) and marketing URL (optional).
- [ ] Replace the placeholder GitHub link in `Loyly/CompanionView.swift`
      if the public repo address differs, and consider a designed icon —
      the bundled 1024px flame is a generated placeholder.
- [ ] Archive the **Loyly** scheme, upload, attach build, submit. Watch
      apps are reviewed together with their iPhone companion.

## What remains unverified until a Mac + watch test

Everything below is written carefully against the documented APIs and the
Garmin behaviour, but none of it has been compiled or run:

1. **Compilation itself** — SwiftUI/HealthKit/WatchKit API signatures,
   XcodeGen's generated project (target type `application.watchapp2`,
   embed-watch-content phase, generated Info.plists/entitlements), asset
   catalog single-size icons, and the local Swift package wiring.
2. **The unit tests** — written and hand-checked against the Garmin logic,
   never executed. First step on a Mac: `cd LoylyCore && swift test`.
3. **HealthKit session lifecycle** — start/pause/resume/end ordering,
   `addWorkoutEvents` for lap segments (including the final segment added
   just before ending, and events added before `beginCollection`
   completes), `addMetadata` with custom keys, `finishWorkout` after
   saving from the paused stop-sheet state, and `discardWorkout` ordering
   relative to `session.end()`.
4. **Live HR behaviour** — delivery rate and latency from
   `HKLiveWorkoutBuilder`, the 10-second freshness cutoff, HR accuracy in
   heat, and behaviour with wrist detection off / loose fit / tattoos.
5. **Background behaviour** — timer and HR collection with screen off,
   wrist down, app backgrounded, or another workout app starting
   (system pause/resume sync is implemented but untested).
6. **Authorization edge cases** — partial grants (workout yes / HR no is
   currently treated as timer-only), read-only denial (undetectable by
   design; HR just never arrives), revoking access mid-visit.
7. **Layout on real watch sizes** — 40/41 mm vs 44/45/46/49 mm: Live page
   density, page-dot overlap, chart legibility, stop-sheet scrolling.
8. **Haptics** — `.notification` entering vs `.directionDown` leaving is
   the intended stronger/softer pairing; feel it and adjust.
9. **Saved-workout presentation** — how Health/Fitness renders `.other`
   workouts, lap events and custom metadata (custom metadata may only be
   visible via third-party HealthKit readers, not Apple's own UI).
10. **App Review outcomes** — HealthKit purpose strings, privacy label,
    heat-disclaimer sufficiency, and the sauna use case itself. The
    disclaimer follows Apple's published guidance, but review is Apple's
    call.

## Licence

MIT — see `LICENSE`. Free app, no in-app purchases, no subscriptions.
