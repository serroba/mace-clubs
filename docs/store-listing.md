# Connect IQ Store listing — DRAFT (review before submitting)

<!-- generated:upload -->
Upload file: `mace-clubs.iq` from the v0.19.0 GitHub release.
<!-- /generated:upload -->

Note: the store renders these fields as plain text — no markdown emphasis.

## App name
Mace and Clubs

## Summary (one line)
Metronome, interval timer, and swing tracking for mace, club, bulava, and mudgar.

## Description
Keep your swing cadence without watching the screen. Mace & Clubs is a
metronome and interval timer built for steel mace, Indian club, bulava, and
mudgar training, shaped by the way these implements are traditionally
trained.

Set your tempo and the watch holds it with a wrist buzz (and an optional
beep). The first beat of each loop is accented, so you feel when to switch
sides instead of reading the screen.

Pick your implement, then your movement: 360 and 10-to-2 for the mace, mill
and shield cast for clubs, 360 and mill for the mudgar, and mill, reverse
mill, bullwhip, or the traditional combination set for the bulava. Your
choice is saved with every work set in the activity.

The bulava Combo calls the whole sequence for you: mill, reverse mill, and
bullwhip on one hand, then the other. Each movement change gets an accented
pulse and the hand switch gets a distinct double pulse, with the current
hand and movement on screen. Beats per movement are configurable from your
phone.

During rest in Free or Rep mode, open the menu to change equipment,
movement or working side for the next set. Switch from two clubs to one
and keep a single activity. The summary shows your left/right set balance.

Challenge presets bring the traditional timed test: 5 or 10 minutes of
continuous mace swinging with an on-watch swing counter powered primarily by
the gyroscope. Detected swings show live while you work and are saved with
the activity per set and in total.

Also included:
- Metronome from 5 to 240 bpm, adjustable mid-workout; steady cadence or
  the classic club 4-2 pattern
- Interval presets with work and rest, free training with explicit
  work/rest phases, or a custom shape set from your phone or the watch
- Five-second start countdown and an advance warning before each work
  interval
- Rounds, heart rate, and set count on screen while you train
- Saves to Garmin Connect as a strength activity: per-set movement, side,
  equipment type, count, weight and durations
- Optional on-watch Rhythm Score with a private 12-session trend;
  nothing is uploaded
- On watches with History, browse your last 20 sessions with per-set
  Rhythm Scores and equipment
- Optional per-set load exposure from wrist motion: exposure, peak, active
  seconds, and weight-volume, saved with the activity
- Optional calibration logging records accelerometer and gyroscope data
  for private offline swing analysis

<!-- generated:whatsnew -->
## What's new — v0.19.0

- Switch equipment during rest in Free or Rep mode and keep all your sets in one activity.
- On Instinct 2, 2S, 2X, Instinct Crossover and Descent G1, a shorter Settings menu prevents crashes. You can still change the remaining settings in Garmin Connect.
<!-- /generated:whatsnew -->

## Icon
Upload `docs/brand/icon-1024.png` — the badge variant. Do not upload the app's
launcher icon: it is a white silhouette on transparency, correct against the
watch's black app list and invisible against the store's light grid. See
[docs/brand.md](brand.md).

## Category
Health & Fitness

## Permissions (shown to users)
- Records activities (FIT) and writes custom FIT data fields
- Sensor access (for heart rate, gyroscope swing counting, and optional motion capture)

## Support
Runs on 127 Connect IQ watches. Swing counting is validated on the Instinct 3
Solar 45 mm.

Everything else — the metronome, intervals, movement and side tracking, and
activity recording — behaves the same on all of them. Swing counting is the
exception: its detector is tuned against labelled recordings from that one
watch and its 25 Hz gyroscope. On other watches it still runs, falling back to
the accelerometer where there is no gyroscope, but the counts have not been
checked against known-correct numbers.

Five watches with 96 KB of app memory — Instinct 2, 2S, 2X, Descent G1 and Instinct Crossover — run a reduced build: no history browser, no on-watch workout editor and no Garmin Connect motion charts. The whole app does not fit in 96 KB, and before it was trimmed it did not start on them at all.

- Language: English

## Screenshots (need at least one)
`make release-shots VERSION=x.y.z` captures items 1-3 and 6 automatically for
instinct3solar45mm, fenix7 and venu3 into `docs/store-assets/v<version>/`; its
manifest.json lists which of the below still need a hand capture and why.

1. Start screen — workout name + `50 bpm | 4-2`
2. Movement picker after choosing an implement
3. In-workout — timer, bpm, rounds / HR
4. Combo work screen — `L REV MILL` with bpm below
5. Challenge screen — swing count in place of rounds
6. Paused summary — sets, L/R balance, per-set line
7. History list — saved sessions with dates and scores
