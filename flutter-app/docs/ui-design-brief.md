# UI design brief: Watch Health (paste into your design tool)

## Product
Android app that reads health data from an HONOR CHOICE Haylou Watch over Bluetooth and shows it. Read-only: the app never changes watch settings. Works offline; all data is stored on the phone. Single user, portrait phone, dark theme preferred.

## What data exists (and how fresh it is)

| Data | Unit / range | How it arrives | History kept |
|---|---|---|---|
| **Heart rate, real time** | bpm, about 1 value per second while "Live" is on | Streamed from the watch. A Live switch turns it on or off. The app re-checks every 30 s to keep it alive. | Saved as one value per 15 s |
| **Heart rate, history** | bpm | Pulled from the watch every 5 min, on connect, on "Sync now" and on pull-to-refresh | Saved on the phone (90 days kept) |
| **Heart-rate zone** | Fitness, Warm-up, Fat burn, Aerobic, Anaerobic, or none | Calculated from the user's age. Max HR = 220 - age. Zones start at 50, 60, 70, 80, 90% of max. Below 50% = no zone. Needs the age setting. | Not stored; derived |
| **Blood oxygen (SpO2)** | % (1 to 100) | Periodic readings from the watch, only at sync time (not live) | Saved |
| **SpO2 band** | Normal 90 and above; Low 70 to 89; under 70 no label | Derived | |
| **Stress** | score 1 to 100 | From the watch at sync (sometimes pushed live) | Saved |
| **Stress band** | Relaxed 1-29, Normal 30-59, Medium 60-79, High 80-100 | Derived | |
| **Steps** | steps per minute records; today's total; daily goal 10,000 | Pulled at sync | Saved; daily totals |
| **Sleep, last night** | start, end, total minutes; stages Deep, Light, REM, Awake as a timeline of segments; minutes per stage | Pulled at sync, last 36 h window | Nights saved from first sync onward, so history grows over time |
| **Sleep score** | 0 to 100, plus five parts: Sleep time (weight 30%), Light-sleep share (25%), Light-sleep runs (15%), Snoring (20%, always "not measured" so counts as none), REM share (10%). Each part scores 20 to 100. | Calculated on the phone with Huawei Health's method | Per night |
| **Naps** | start, end, minutes | Same as sleep; currently not drawn | Saved |
| **Watch battery** | 0 to 100%, state: charging, not charging, full; time of reading | At connect and sync | Latest only |

**Not available** (do not design for these): HRV or RR intervals, resting heart rate, calories, distance, workouts or GPS routes, VO2max, recovery time, blood pressure, temperature, snoring data, step cadence.

## App states the UI must show
- **Connection:** Not connected, Connecting (up to 3 automatic tries), Connected, Error (with a plain-language message, such as "Connect failed. Is Honor Health holding the watch?"). Buttons: Connect / Retry, Disconnect.
- **Watch picker:** list of paired Bluetooth devices, shown only when not connected.
- **Syncing:** a busy indicator while a sync runs. "Last synced HH:MM" per data type.
- **Live:** badge when real-time heart rate is streaming.
- **Empty states:** no data yet, no sleep in the last 36 h, "Set your age for zones", no trend yet, not enough data for a chart.
- **Pull to refresh** on the main page starts a sync (shows a snackbar if not connected).
- **Protocol log:** developer screen with scrolling monospace log lines.

## Screens

### 1. Dashboard (landing, shows everything at a glance)
- Header: app name, battery level with charging state, link to the log.
- Status card: connection dot (green connected, amber connecting, red error, grey idle), status text, Sync button or spinner, Connect/Retry when idle, watch/device button.
- **Heart-rate hero:** big live bpm number, zone label, "at HH:MM" for the last reading, Live switch, age setting button. Pulses at the actual bpm. (Current version uses a rotating 3D wireframe globe that beats with the heart.)
- Tiles: Blood oxygen (value, band label, today's mini trend), Stress (value, band label, mini trend), Steps (ring toward 10,000, count, percent), Sleep (score ring, duration, bed to wake times, stage timeline bar).
- Every tile opens its detail screen.

### 2. Metric detail (one design used for heart rate, SpO2, stress and steps)
- Current value, band or zone label, unit.
- Range switch: **Today / 7 days / 30 days**.
- Chart: line chart you can scrub with a finger to read the value and time. Steps use daily bars with the goal line for 7 and 30 days, and a cumulative line for Today.
- Stats: Min, Average, Max (steps: Total, Daily average, Best day).
- "By day" list for 7 and 30 days: date and min-max, average (steps: total).
- One-line explanation of the metric and its bands.
- Today's chart updates live.

### 3. Sleep detail
- Last night: score ring, duration, bed time to wake time, stage timeline (Deep, Light, REM, Awake colours), minutes per stage.
- Score breakdown: five rows, each with its value (for example "7h 12m", "avg 34 min", "not measured"), part score, and a bar.
- Note: the score uses Huawei Health's method and can differ from Huawei's own number. Snoring counts as none.
- History: bar chart of score per night, then a list of nights with date, duration, score and a small stage bar.

### 4. Settings and small dialogs
- Age (5 to 120), used for zones. Live heart rate on/off.
- Watch picker and connect/disconnect.

## Interactions to support
Tap tile opens detail. Pull to refresh syncs. Scrub chart shows a tooltip. Range switch animates the chart. Numbers count up when values change. Smooth page transitions. Orb or heart visual speeds with the real bpm.

## Colour meaning used today (change freely, keep one colour per metric)
Heart rate pink, SpO2 green, stress amber, steps blue, sleep violet. Bands: green = normal or relaxed, amber = medium or aerobic, pink = high, low or anaerobic.

## Technical constraints for the design
- Flutter on Android, portrait. Charts and the 3D effect are drawn with CustomPainter, so avoid designs that need image assets or heavy video.
- Keep animations smooth on a mid-range phone (about 60 fps). The live heart rate updates once per second.
- Text must stay readable with large system fonts.
- Medical wording: this is not a medical device, so show values and bands, not diagnoses.

## Data names for the developer (how the UI reads the data)
`HealthMonitor` (a ChangeNotifier): `state`, `status`, `connectError`, `syncing`, `battery`, `batteryAt`, `liveHeartRate`, `liveHrEnabled`, `userAge`, `heartRate`, `spo2`, `stress`, `steps` (each a `Metric` with `latest`, `today`, `displayValue`, `levelOf(value)`, `lastSync`, `error`), `lastNight`, `lastNightScore`, `recentNaps`, `sleepSynced`, `sleepError`, `loadSeries(metric, HistoryRange.today|week|month)` returning a `MetricSeries` (`points` for charts, `stats`, `daily`, `total`, `dailyAverage`, `bestDay`, `isEmpty`), `sleepHistory(days)` returning (night, score) pairs.
Helper functions in `backend/analytics`: `statsOf`, `dailyPoints`, `downsample`, `spo2Level`, `stressLabel`, `HeartRateZones` (with `.bands` for drawing a zone scale: name, fromBpm, toBpm).
