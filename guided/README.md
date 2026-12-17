# Guided Flow

Standard builds include 15 original routines across five equipment groups.
The 96 KB build excludes both the player and its catalogue. The public build
reads only the checked-in files in `guided/public`. To change its routines,
edit `guided/public/library.json`, run `python3 guided/compile_library.py` and
include the updated index and resources in the same change. Run
`make library-check` to check that the generated files match the JSON.

UP from Free training opens the last group. Groups follow Custom in the
preset list. UP and DOWN change the selection. SELECT opens a group, opens a
workout for review, then starts a five-second countdown. BACK returns
one level or cancels the countdown.

The workout screen shows its position, tempo, name and timer. Fixed uses
the routine's sets, work and rest. Custom uses the watch's Custom settings.
Mixed fills only missing fields from Custom. A star after bpm means the
watch tempo will be used. Review the displayed times before starting.

UP and DOWN walk the cue cards during review or rest. Each card has an
action, detail and next action. During work SELECT cycles those same pages
without marking a lap, and UP and DOWN adjust tempo. Each phase opens with
a three-line reminder. The metronome runs independently of the manual cues.
BACK pauses or resumes. SELECT while paused saves as usual.

## Personal builds

Create the ignored file `private-flows/library.json` with an array of
groups. Append workouts within a group or add another group. The optional
`first` selects a zero-based starting position. Use exactly three summary
lines and at least one pair of action and detail strings. Keep actions to
14 printable ASCII characters and other text to 16. Optional work and
rest durations are in seconds. Leave unknown timings out.

```json
[
  {
    "name": "Practice",
    "equipment": "mace",
    "quantity": 1,
    "first": 0,
    "workouts": [
      {
        "label": "Easy circles",
        "side": "both",
        "sets": 2, "work": 90, "rest": 30, "bpm": 60,
        "summary": ["Circle", "Centre", "Repeat"],
        "steps": [["Circle", "Both hands"], ["Centre", "Reset grip"]]
      }
    ]
  }
]
```

Equipment values are mace, clubs, bulava and mudgar. Only clubs allow
quantity 2. Side values are both, alternate, left and right.

Run `make guided-build` to replace the public catalogue with the local
one for the Instinct 3 Solar 45 mm. Python 3.9+ validates
the library and generates an index and separate Garmin JSON resources.
The watch loads one workout at a time. The binary is
`private-flows/bin/instinct3solar45mm.prg`. Run `make guided-test` with
the Garmin simulator open. The regular build does not read these files.

The library, generated resources and personal binaries are ignored by Git.
Keep the binaries private too, as they contain all the cues. Installing a
personal build replaces the regular app because both use the same app ID.
