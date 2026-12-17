# Training reference

Everything the README's Controls table is too small to say: what each workout
shape does, how movements and sides are chosen, and what ends up in the
activity. For the model behind the Rhythm Score see
[smoothness-physics.md](smoothness-physics.md); for swing counting see
[swing-counting.md](swing-counting.md).

## Workout shapes

**Interval presets** (e.g. 5 × 2:00 work / 1:00 rest) call work and rest with
tone and vibration cues, run the metronome only during work, and count sets
automatically.

**Challenge presets** are one continuous work interval with no rest, after the
traditional timed max-swing gada competitions. Swing counting is forced on,
total swings are written to the session (`total_swings`) and to each work lap
(`swing_count`), and swings during rest or pause never count.

**The Custom preset** defaults to 5 × 2:00 work / 2:00 rest. Configure it on the
watch from MENU → Settings → Custom workout, or from the Garmin Connect phone
app. The on-watch editor walks through sets, work duration, and rest duration;
duration controls move in 30-second steps.

**Free training** has no prescribed interval. SELECT completes the current set
and enters REST; SELECT again begins the next WORK phase. Rest keeps activity
and heart-rate recording running. BACK remains a true whole-session
pause/resume control, separate from the work/rest boundary.

**Rep mode** is enabled from MENU → Settings → Mode, or from Garmin Connect. It
uses the same manual work/rest flow but keeps the metronome silent and makes the
current set's detected swings the primary metric. Its optional target (0 means
off) gives one cue when reached; on-watch target choices cycle through common
values, while Garmin Connect accepts any value from 0–999. UP/DOWN adds or
removes one rep while working, before SELECT commits that corrected count to the
set summary and the FIT lap.

## Guided Flow

On standard watches, press UP from Free training to reach Mace. Continue
with UP or DOWN to choose Single club, Two clubs, Bulava or Mudgar. On
touch devices, swipe to browse. The five 96 KB models keep their existing
preset list.

| Group | Routines |
|---|---|
| Mace | Even turns, Pendulum, Orbit mix |
| Single club | Cast ladder, Side by side, Steady post |
| Two clubs | Clock hands, Gatekeeper, Split duties |
| Bulava | Bookends, Whip pairs, Reverse wave |
| Mudgar | Compass, Mill ladder, Post and turn |

1. SELECT opens a group. Browse the routines with UP/DOWN. Each shows the
   starting tempo, set count, work and rest durations. A star after bpm
   means the watch supplies the starting tempo.
2. SELECT opens review. Read the three-line reminder or step through
   the individual cards with UP/DOWN. The last line of a card previews
   the next movement. BACK goes up one level.
3. SELECT from review starts the countdown. Repeat the sequence during
   each work interval. The metronome sets the rhythm. The cues advance
   manually, independently of swing counts. Leave the overview visible
   for hands-free practice or use SELECT for the next card.
4. During work, UP/DOWN adjust tempo. In rest they browse the cards.
   Each new interval returns to the overview. BACK pauses and resumes.
   SELECT while paused saves.

The guide uses the selected equipment's configured weight and records
each work interval as Flow / other. Changing cards never starts a new
lap. For example, Orbit mix repeats one left 360, two 10-to-2 swings
and one right 360 for 90 seconds. There are five sets with 45 seconds
between them.

## Tempo

The metronome covers 5-240 bpm and starts wherever the chosen preset puts it,
50 by default. **There is no tempo entry in Settings.** It is a control rather
than a setting: UP/DOWN move it in 5 bpm steps while a workout is running.
Before one starts those buttons choose the preset, so beginning at a different
tempo means picking a preset that carries one and adjusting once you are
swinging.

Two places where UP/DOWN do something else while a workout runs:

- **Rep mode** keeps the metronome silent, so they add or remove a rep instead
  (above).
- **Free-training rest** pages the extra info screens, because tempo is
  meaningless while the metronome is stopped. An interval preset's rest keeps
  the tempo control.

## Implements, movements, and sides

Starting a workout asks for the implement, then the movement. The movement list
follows the implement:

| Implement | Movements |
|---|---|
| Mace | 360, 10-to-2, flow / other |
| Clubs | Mill, shield cast, flow / other |
| Bulava | Combo, mill, reverse mill, bullwhip, flow / other |

The choice is saved with every work block.

The bulava **Combo** is the traditional combination set — mill, reverse mill,
bullwhip on one hand, then the other. The metronome calls the sequence: an
accent on each movement change, a double pulse on the hand switch, and the
screen shows the current hand and movement (e.g. `L REV MILL`). Beats per
movement are configurable from the phone (default 4-4-2), and combo sets always
record an alternating working side.

During Free or Rep rest, open MENU → Equipment to choose a different implement
or switch between one and two clubs. The rest timer keeps running. The next
set uses the selected equipment and its configured weight. If the movement
doesn’t suit the new implement, the app selects its first available movement.
You can change the movement or working side from the same rest menu.
Working side is also configurable in Settings,
separately from which wrist the watch is on.

Single-side work sets are tallied per hand, and the paused and completed
summaries show an `L3/R2` balance tag — the traditional convention being that
each hand gets the same number of sets.

## What reaches Garmin Connect

The activity name keeps the initial implement and weight (`Mace 4kg`,
`Clubs 2x1kg`), as sport Training / sub-sport Strength.

Garmin may label recorded set and rest boundaries as laps or as splits. Work
laps carry their one-based `set_number`; rest laps carry zero. Each boundary
also records its phase, duration, equipment type, count, weight, watch wrist and
the set's Rhythm Score where available.

Connect IQ does not expose Garmin's native strength-set message type, so the
Strength summary can still show `-- Sets` even though the set count is written
to the session. That is a platform limit, not a recording failure.

The paused and completed screens carry an on-watch set summary; UP/DOWN inspects
individual work and rest durations.
