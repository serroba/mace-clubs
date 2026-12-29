import Toybox.Activity;
import Toybox.Application;
import Toybox.Attention;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

// Layout notes: the Instinct family (semi-octagon screens) has a physical
// subwindow cut-out in the top-right corner (x >= 114, y <= 62 on the 45mm
// per personality.mss) - top text is left-aligned to avoid it. All other
// shapes (round, rectangle) get centered top anchors, which stay inside a
// round screen's visible chord.
class MaceClubsView extends WatchUi.View {
    const START_DELAY_MS = 5000;
    // Free-flow rest repurposes UP/DOWN (otherwise idle mid-rest) to page
    // through extra info screens: 0 is the normal rest countup, 1 adds
    // wall-clock time + last-set swings, 2 adds last-set smoothness + load.
    const REST_PAGE_COUNT = 3;
    // How long the post-workout summary waits for a look before the app
    // exits on its own.
    const SUMMARY_EXIT_DELAY_MS = 60000;

    var metronome as Metronome;
    var workout as WorkoutSession;
    var paused as Boolean = false;
    var done as Boolean = false;
    var presetIndex as Number = 0;
    var plan as Intervals.Plan?;
    var freePhase as Number = FreeTraining.PHASE_WORK;

    private var _refreshTimer as Timer.Timer;
    private var _startTimer as Timer.Timer;
    private var _exitTimer as Timer.Timer;
    private var _starting as Boolean = false;
    private var _startDeadline as Number = 0;
    private var _lastPhase as Number?;
    private var _lastSet as Number = 0;
    private var _warnedSet as Number = 0;
    private var _icon as WatchUi.BitmapResource?;
    private var _subwindow as Boolean = false;
    private var _circleRounds as Boolean = true;
    private var _freePhaseStartMs as Number = 0;
    private var _summarySet as Number = 0;
    private var _trainingMode as Number = TrainingMode.INTERVAL;
    private var _repTarget as Number = TrainingMode.DEFAULT_TARGET;
    private var _lastRepCount as Number = 0;
    private var _targetAlerted as Boolean = false;
    private var _restPage as Number = 0;

    function initialize() {
        View.initialize();
        metronome = new Metronome();
        workout = new WorkoutSession();
        _refreshTimer = new Timer.Timer();
        _startTimer = new Timer.Timer();
        _exitTimer = new Timer.Timer();
        _icon = loadLauncherIcon();
        if (System has :SCREEN_SHAPE_SEMI_OCTAGON) {
            _subwindow = System.getDeviceSettings().screenShape == System.SCREEN_SHAPE_SEMI_OCTAGON;
        }
        loadSettings();
    }

    // The idle screen's crossed mace-and-club art, and the one loadResource()
    // call the app makes.
    //
    // The bitmap is not what it looks like on disk. launcher_icon.png is 295
    // bytes; loading it costs about 2.4KB of app memory - the decoded bitmap
    // plus the resource tables that the first loadResource() call brings in
    // with it. That is more than doubling the headroom of the five watches
    // that have the least, in exchange for a decoration on one screen, so
    // those five draw the idle screen without it. Everywhere else it stays.
    //
    // The measurements are in docs/e2e-testing.md, "What the launcher icon
    // costs", rather than repeated here - this comment carried its own copy
    // and the two had drifted 400 bytes apart.
    (:launcherIcon)
    private function loadLauncherIcon() as WatchUi.BitmapResource? {
        return WatchUi.loadResource(Rez.Drawables.LauncherIcon) as WatchUi.BitmapResource;
    }

    (:noLauncherIcon)
    private function loadLauncherIcon() as WatchUi.BitmapResource? {
        return null;
    }

    // Applies phone-editable settings; called at startup and from
    // AppBase.onSettingsChanged when edited mid-session.
    function loadSettings() as Void {
        metronome.loadSettings();
        workout.reloadEquipment();
        // metronome.loadSettings re-applies the phone pattern; a running
        // workout keeps its own preset or combo pattern, so restore it.
        if (workout.isStarted()) {
            applyMetronomePattern();
        }
        try {
            var c = Application.Properties.getValue("circleShows");
            if (c instanceof Number) {
                _circleRounds = c == 0;
            }
        } catch (e) {}
        _trainingMode = TrainingMode.normalize(SettingsMenu.numProp("trainingMode", TrainingMode.INTERVAL));
        _repTarget = SettingsMenu.numProp("repTarget", TrainingMode.DEFAULT_TARGET);
    }

    function onShow() as Void {
        _refreshTimer.start(method(:onRefresh), 1000, true);
    }

    function onHide() as Void {
        _refreshTimer.stop();
    }

    function onRefresh() as Void {
        checkPlan();
        checkRepTarget();
        WatchUi.requestUpdate();
    }

    private function checkRepTarget() as Void {
        if (!isRepMode() || paused || isFreeResting() || !workout.isStarted()) {
            return;
        }
        var current = workout.getCurrentSetSwings();
        if (!_targetAlerted && TrainingMode.crossedTarget(_lastRepCount, current, _repTarget)) {
            _targetAlerted = true;
            playTransitionCue(false);
        }
        _lastRepCount = current;
    }

    function isRepMode() as Boolean {
        return _trainingMode == TrainingMode.REPS;
    }

    function adjustRepCount(delta as Number) as Void {
        if (isRepMode() && !isFreeResting()) {
            workout.adjustCurrentSetSwings(delta);
            _lastRepCount = workout.getCurrentSetSwings();
        }
    }

    function selectedPreset() as Dictionary {
        return Presets.get(presetIndex);
    }

    // Short pattern tag for the idle screen: "4-2" for a varying club
    // pattern, "fixed 4" for a single uniform loop.
    private function patternLabel(preset as Dictionary) as String {
        var a = preset[:beatsA] as Number;
        var b = preset[:beatsB] as Number;
        return b > 0 ? Lang.format("$1$-$2$", [a, b]) : Lang.format("fixed $1$", [a]);
    }

    function cyclePreset(dir as Number) as Void {
        var n = Presets.count();
        presetIndex = (presetIndex + dir + n) % n;
    }

    function isStarting() as Boolean {
        return _starting;
    }

    function getStartCountdownRemaining() as Number {
        return _starting ? Intervals.countdownSeconds(System.getTimer(), _startDeadline) : 0;
    }

    // Prepare the selected preset, then wait five seconds before recording
    // or starting the metronome so the athlete can get into position.
    function startWorkout() as Void {
        if (_starting || workout.isStarted()) {
            return;
        }
        var preset = selectedPreset();
        var sets = preset[:sets] as Number;
        if (!isRepMode() && sets > 0) {
            plan = new Intervals.Plan(sets, preset[:work] as Number, preset[:rest] as Number);
        } else {
            plan = null;
        }
        done = false;
        var challenge = false;
        var challengeFlag = preset[:challenge];
        if (challengeFlag instanceof Boolean) {
            challenge = challengeFlag;
        }
        workout.forceSwingCounting(challenge || isRepMode());
        _lastPhase = null;
        _lastSet = 0;
        _warnedSet = 0;
        freePhase = FreeTraining.PHASE_WORK;
        _lastRepCount = 0;
        _targetAlerted = false;
        _restPage = 0;
        metronome.resetBeatCount();
        applyMetronomePattern();
        _starting = true;
        _startDeadline = System.getTimer() + START_DELAY_MS;
        _startTimer.start(method(:beginWorkout), START_DELAY_MS, false);
    }

    function chooseEquipment(kind as Number, quantity as Number) as Void {
        workout.selectEquipment(kind, quantity);
        if (workout.isStarted()) {
            applyMetronomePattern();
        }
    }

    function chooseMovement(movementType as Number) as Void {
        workout.selectMovement(movementType);
        applyMetronomePattern();
        if (workout.isStarted()) {
            return;
        }
        // Remember the choice as the default for the next session.
        try {
            Application.Properties.setValue("movementType", workout.getMovementType());
        } catch (e) {}
    }

    // The combo drives its own metronome sequence (one cycle per hand,
    // segment accents on movement changes, double pulse on the hand
    // switch); everything else uses the preset's loop pattern.
    private function applyMetronomePattern() as Void {
        var comboActive = workout.getMovementType() == Movement.TYPE_COMBO;
        if (comboActive) {
            metronome.setPattern(Combo.beats());
        } else {
            var preset = selectedPreset();
            metronome.applyPattern(preset[:beatsA] as Number, preset[:beatsB] as Number);
        }
        metronome.setCycleTopEmphasis(comboActive);
    }

    function chooseWorkingSide(side as Number) as Void {
        workout.selectWorkingSide(side);
        try {
            Application.Properties.setValue("workingSide", workout.getWorkingSide());
        } catch (e) {}
    }

    // Timer callbacks must be public methods: resolving a private method via
    // method(:beginWorkout) compiles but raises Invalid Value at runtime.
    function beginWorkout() as Void {
        if (!_starting) {
            return;
        }
        _starting = false;
        workout.start();
        _freePhaseStartMs = 0;
        if (!isRepMode()) {
            metronome.start();
        }
        playTransitionCue(false);
        WatchUi.requestUpdate();
    }

    function cancelStartCountdown() as Void {
        if (_starting) {
            _startTimer.stop();
            _starting = false;
            plan = null;
            WatchUi.requestUpdate();
        }
    }

    // Free training advances explicitly between work and rest. Unlike Pause,
    // rest keeps FIT recording and heart-rate capture running.
    function advanceFreeTraining() as Void {
        var elapsedMs = activityTimerMs();
        var duration = (elapsedMs - _freePhaseStartMs) / 1000;
        if (FreeTraining.completesSet(freePhase)) {
            workout.addSetWithDuration(duration);
            metronome.stop();
        } else {
            workout.endRestLapWithDuration(duration);
            workout.beginSmoothnessSet();
            metronome.resetBeatCount();
            if (!isRepMode()) {
                metronome.start();
            }
        }
        _freePhaseStartMs = elapsedMs;
        _summarySet = workout.getSets() - 1;
        freePhase = FreeTraining.nextPhase(freePhase);
        _lastRepCount = 0;
        _targetAlerted = false;
        _restPage = 0;
        playTransitionCue(false);
        WatchUi.requestUpdate();
    }

    function isResting() as Boolean {
        return isFreeResting() || _lastPhase == Intervals.PHASE_REST;
    }

    function isFreeResting() as Boolean {
        return plan == null && freePhase == FreeTraining.PHASE_REST;
    }

    // UP/DOWN otherwise has nothing to do mid-rest (tempo is meaningless
    // while the metronome is stopped), so free-flow rest repurposes it to
    // page through the extra info screens instead.
    function cycleRestPage(direction as Number) as Void {
        _restPage = (_restPage + direction + REST_PAGE_COUNT) % REST_PAGE_COUNT;
    }

    function getRestPage() as Number {
        return _restPage;
    }

    // Persists the session, then shows the post-workout summary instead of
    // exiting immediately. The summary itself calls exitApp() on BACK or
    // SELECT; this timer is only the backstop for a watch left face-up.
    function finishWorkout() as Void {
        // BACK can pause directly from work. Commit that last set before
        // Garmin closes its open lap, including the equipment in use.
        if (plan == null && !isFreeResting()) {
            var seconds = freePhaseElapsedSeconds();
            if (seconds > 0 || workout.getCurrentSetSwings() > 0) {
                workout.addSetWithDuration(seconds);
            }
        }
        workout.save();
        var summary = new WorkoutSummaryView(workout);
        WatchUi.pushView(summary, new WorkoutSummaryDelegate(summary), WatchUi.SLIDE_UP);
        _exitTimer.start(method(:exitApp), SUMMARY_EXIT_DELAY_MS, false);
    }

    function exitApp() as Void {
        System.exit();
    }

    // Throw the session away without saving and reset to the app's initial
    // preset screen. Reached via MENU behind a confirmation.
    function discardWorkout() as Void {
        metronome.stop();
        workout.discard();
        paused = false;
        done = false;
        plan = null;
        _lastPhase = null;
        _lastSet = 0;
        _warnedSet = 0;
        freePhase = FreeTraining.PHASE_WORK;
        _restPage = 0;
        metronome.resetBeatCount();
        WatchUi.requestUpdate();
    }

    // Detect work/rest/done transitions once per refresh tick and fire
    // the matching cues. Plan state comes from the FIT timer, so a
    // paused session holds its phase automatically.
    private function checkPlan() as Void {
        var p = plan;
        if (p == null || !workout.isStarted() || paused) {
            return;
        }
        var now = timerReading();
        if (now == null) {
            return;
        }
        var s = p.stateAt(now);
        var phase = s[:phase] as Number;
        var set = s[:set] as Number;
        var remaining = s[:remaining] as Number;
        if (Intervals.shouldWarnNextWork(phase, remaining, set, p.getSets(), _warnedSet)) {
            _warnedSet = set;
            playAdvanceWarningCue();
        }
        var oldPhase = _lastPhase;
        var oldSet = _lastSet;
        _lastPhase = phase;
        _lastSet = set;
        if (oldPhase == null || (phase == oldPhase && set == oldSet)) {
            return;
        }
        onPlanTransition(oldPhase as Number, oldSet, phase, set);
    }

    private function onPlanTransition(
        oldPhase as Number,
        oldSet as Number,
        phase as Number,
        set as Number
    ) as Void {
        var p = plan as Intervals.Plan;
        var actions = Intervals.actionsForTransition(oldPhase, oldSet, phase, set);
        var setsToAdd = actions[:setsToAdd] as Number;
        for (var i = 0; i < setsToAdd; i++) {
            workout.addSetWithDuration(p.getWorkSeconds());
        }
        if (actions[:stopMetronome] as Boolean) {
            metronome.stop();
        }
        if (actions[:resetBeatCount] as Boolean) {
            metronome.resetBeatCount();
        }
        if (actions[:startMetronome] as Boolean) {
            if (oldPhase == Intervals.PHASE_REST) {
                workout.endRestLapWithDuration(p.getRestSeconds());
            }
            workout.beginSmoothnessSet();
            metronome.start();
        }
        var finished = actions[:finished] as Boolean;
        playTransitionCue(finished);
        if (actions[:pauseWorkout] as Boolean) {
            workout.pause();
            paused = true;
            done = true;
            _summarySet = workout.getSets() - 1;
        }
    }

    // Missing FIT data must never rewind a running plan to the first set.
    function timerReading() as Number? {
        var info = Activity.getActivityInfo();
        if (info != null && info.timerTime != null) {
            return info.timerTime as Number;
        }
        return null;
    }

    function activityTimerMs() as Number {
        var now = timerReading();
        return now == null ? 0 : now;
    }

    // Seconds spent in the current free-training phase so far. Live, not the
    // final duration recorded at the phase boundary (see advanceFreeTraining).
    private function freePhaseElapsedSeconds() as Number {
        var elapsed = (activityTimerMs() - _freePhaseStartMs) / 1000;
        return elapsed < 0 ? 0 : elapsed;
    }

    function cycleSummary(direction as Number) as Void {
        var count = workout.getSets();
        if (count == 0) {
            _summarySet = 0;
            return;
        }
        _summarySet = (_summarySet + direction + count) % count;
        WatchUi.requestUpdate();
    }

    // Honours the same beep/vibrate toggles as the beat cue, so turning a
    // channel off silences it at set boundaries too, not just on beats.
    private function playTransitionCue(finished as Boolean) as Void {
        if (metronome.isToneEnabled() && Attention has :playTone) {
            Attention.playTone(finished ? Attention.TONE_SUCCESS : Attention.TONE_INTERVAL_ALERT);
        }
        if (metronome.isVibeEnabled() && Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(100, 400)]);
        }
    }

    // A double pulse distinguishes the five-second warning from the longer
    // transition pulse that announces the actual start of work.
    private function playAdvanceWarningCue() as Void {
        if (metronome.isToneEnabled() && Attention has :playTone) {
            Attention.playTone(Attention.TONE_INTERVAL_ALERT);
        }
        if (metronome.isVibeEnabled() && Attention has :vibrate) {
            Attention.vibrate([
                new Attention.VibeProfile(100, 120),
                new Attention.VibeProfile(0, 80),
                new Attention.VibeProfile(100, 120)
            ]);
        }
    }

    private function formatSecs(total as Number) as String {
        return Lang.format("$1$:$2$", [total / 60, (total % 60).format("%02d")]);
    }

    private function clockTimeLabel() as String {
        var clock = System.getClockTime();
        var hour = clock.hour % 12;
        if (hour == 0) {
            hour = 12;
        }
        var suffix = clock.hour < 12 ? "am" : "pm";
        return Lang.format("$1$:$2$ $3$", [hour, clock.min.format("%02d"), suffix]);
    }

    private function smoothnessText(useCurrent as Boolean) as String {
        var score = useCurrent ? workout.getSmoothnessScore() : workout.getLastSmoothnessScore();
        if (score < 0) {
            return "";
        }
        if (!workout.hasSmoothnessDelta()) {
            return Lang.format("rhythm $1$", [score]);
        }
        var delta = workout.getSmoothnessDelta();
        var change = delta > 0 ? Lang.format("+$1$", [delta]) : delta.toString();
        return Lang.format("rhythm $1$ ($2$)", [score, change]);
    }

    private function lastSetSmoothnessText() as String {
        var count = workout.getSetSmoothnessCount();
        if (count == 0) {
            return "";
        }
        var index = count - 1;
        var score = workout.getSetSmoothnessScore(index);
        if (score < 0) {
            return Lang.format("set $1$: not enough swings", [count]);
        }
        return Lang.format("set $1$: $2$ ($3$s)", [count, score, workout.getSetSmoothnessWindows(index)]);
    }

    // Which phase you are in is the only thing on a running screen that
    // changes meaning rather than value, so it is the one thing worth a
    // colour: work should be readable from a glance mid-swing without reading
    // the word. Rest stays white, and so does everything else. On a
    // two-colour panel the accent resolves to white and the screen is exactly
    // what it is today - see Palette for why that is the whole strategy.
    private function drawPhaseLine(
        dc as Dc,
        x as Number,
        y as Number,
        font as Graphics.FontDefinition,
        text as String,
        justify as Number,
        working as Boolean
    ) as Void {
        if (working) {
            dc.setColor(Palette.ACCENT, Palette.BACKGROUND);
        }
        dc.drawText(x, y, font, text, justify);
        dc.setColor(Palette.TEXT, Palette.BACKGROUND);
    }

    function onUpdate(dc as Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        var w = dc.getWidth();
        var cx = w / 2;
        var h = dc.getHeight();

        if (_starting) {
            // Centred in the clear area beside the cut-out, the same way the
            // PAUSED heading and its headline already are. Centred on the
            // screen it ran into the subwindow: at h*20 the ring is still
            // there, and "GET READY" is wide enough to reach it.
            var readyX = _subwindow ? Layout.clearWidthBesideSubwindow(w) / 2 : cx;
            dc.drawText(
                readyX,
                (h * 20) / 100,
                Graphics.FONT_SMALL,
                "GET READY",
                Graphics.TEXT_JUSTIFY_CENTER
            );
            dc.drawText(
                cx,
                (h * 38) / 100,
                Graphics.FONT_NUMBER_HOT,
                getStartCountdownRemaining().toString(),
                Graphics.TEXT_JUSTIFY_CENTER
            );
            dc.drawText(
                cx,
                (h * 74) / 100,
                Graphics.FONT_TINY,
                workout.getEquipmentLabel(),
                Graphics.TEXT_JUSTIFY_CENTER
            );
            dc.drawText(
                cx,
                (h * 85) / 100,
                Graphics.FONT_TINY,
                Movement.typeLabel(workout.getMovementType()),
                Graphics.TEXT_JUSTIFY_CENTER
            );
            return;
        }

        if (paused) {
            // The Instinct's circular subwindow occupies the upper-right of
            // the display. Shift the state heading into the clear left area.
            var pausedHeadingX = _subwindow ? (w * 32) / 100 : cx;
            dc.drawText(
                pausedHeadingX,
                (h * 22) / 100,
                Graphics.FONT_MEDIUM,
                done ? "DONE!" : "PAUSED",
                Graphics.TEXT_JUSTIFY_CENTER
            );
            var count = workout.getSets();
            var sideCounts = workout.getSideSetCounts();
            var balance = Movement.balanceLabel(sideCounts[0], sideCounts[1]);
            var setsLabel = count == 1 ? "1 set" : Lang.format("$1$ sets", [count]);
            // .equals(), not ==: Monkey C's == on Strings is reference
            // equality, not content equality.
            // On a subwindow watch this row only has the width left of the
            // cut-out - 113px of 176 on the 45mm - and "1 set  0:02 work"
            // measures 115px, so its tail was being drawn behind the bezel.
            // Shrinking does not help: FONT_XTINY and FONT_TINY have
            // identical metrics on this device. The "work" suffix is the
            // redundant part, since the row directly below already spells the
            // same figure out as W0:02, so that goes instead of the number.
            var workSuffix = _subwindow ? "" : " work";
            var headline = balance.equals("")
                ? Lang.format(
                    "$1$  $2$$3$",
                    [setsLabel, formatSecs(workout.getTotalWorkSeconds()), workSuffix]
                )
                : Lang.format("$1$  $2$", [setsLabel, balance]);
            // Centred in the clear area beside the cut-out, the same way the
            // PAUSED heading above it already is.
            var headlineX = _subwindow ? Layout.clearWidthBesideSubwindow(w) / 2 : cx;
            dc.drawText(headlineX, (h * 35) / 100, Graphics.FONT_TINY, headline, Graphics.TEXT_JUSTIFY_CENTER);
            if (count > 0) {
                var index = _summarySet;
                if (index < 0 || index >= count) {
                    index = count - 1;
                }
                dc.drawText(
                    cx,
                    (h * 45) / 100,
                    Graphics.FONT_TINY,
                    Lang.format(
                        "$1$ $2$/$3$ W$4$ R$5$",
                        [
                            SummaryText.side(workout, index),
                            index + 1,
                            count,
                            formatSecs(workout.getSetWorkSeconds(index)),
                            formatSecs(workout.getSetRestSeconds(index))
                        ]
                    ),
                    Graphics.TEXT_JUSTIFY_CENTER
                );
                var detail = SummaryText.detail(workout, index);
                if (!detail.equals("")) {
                    dc.drawText(cx, (h * 56) / 100, Graphics.FONT_TINY, detail, Graphics.TEXT_JUSTIFY_CENTER);
                }
            }
            // Every way off this screen is named, and leaving without saving
            // is named first among equals because it is the one nobody can
            // guess.
            //
            // It used to lose a fight for the third line: `count > 1` gave
            // that slot to the paging hint instead, so the discard line
            // vanished exactly when the athlete had done the most work. A
            // finished workout had it worst - no resume line either, so
            // "SELECT save" and "UP/DOWN sets" were the whole screen while
            // MENU quietly still discarded.
            //
            // Paging gives up its hint rather than discard, because the set
            // line above already reads "1/3" and a position implies there is
            // somewhere to page to. A fourth line is not an option: the block
            // is 69/79/89% and anything below it runs off the bottom of a
            // 156px Instinct 2S and under the bezel of any round screen.
            //
            // Discard stays at 89% in both states on purpose. That is inside
            // MaceClubsDelegate.HINT_BAND_TOP_PERCENT, which is what makes a
            // tap on the words do what the words say on the seven watches
            // with no MENU key. Moving this line up would silently turn those
            // taps back into a save.
            dc.drawText(cx, (h * 69) / 100, Graphics.FONT_XTINY, "SELECT save", Graphics.TEXT_JUSTIFY_CENTER);
            if (!done) {
                dc.drawText(
                    cx,
                    (h * 79) / 100,
                    Graphics.FONT_XTINY,
                    "BACK resume",
                    Graphics.TEXT_JUSTIFY_CENTER
                );
            } else if (count > 1) {
                dc.drawText(
                    cx,
                    (h * 79) / 100,
                    Graphics.FONT_XTINY,
                    Lang.format("$1$ sets", [DeviceInput.pageLabel()]),
                    Graphics.TEXT_JUSTIFY_CENTER
                );
            }
            dc.drawText(
                cx,
                (h * 89) / 100,
                Graphics.FONT_XTINY,
                Lang.format("$1$ discard", [DeviceInput.menuLabel()]),
                Graphics.TEXT_JUSTIFY_CENTER
            );
            return;
        }

        if (!workout.isStarted()) {
            // crossed mace-and-club art above the preset label; on subwindow
            // devices shifted left of the cut-out, elsewhere centered
            var preset = selectedPreset();
            var isFreeTraining = preset[:sets] as Number == 0;
            // Positioned from the icon's own dimensions rather than the
            // 31/45/70 pixel constants this used to carry: those centred a
            // 62px bitmap on a 176px screen and left it off-centre anywhere
            // the launcher icon is a different size.
            var icon = _icon;
            if (icon != null) {
                var iconX = cx - icon.getWidth() / 2;
                if (_subwindow) {
                    // Shift clear of the subwindow cut-out in the top-right.
                    iconX -= Layout.scaled(w, 14);
                }
                var iconY = (h * 38) / 100 - icon.getHeight() - Layout.scaled(w, 8);
                if (iconY < 2) {
                    iconY = 2;
                }
                dc.drawBitmap(iconX, iconY, icon);
            }
            // Every line below is centred text on what may be a round screen,
            // so each picks the largest face that still fits the chord at its
            // own height rather than the one face that suited the Instinct.
            // The faces are unchanged wherever they already fit, which is
            // every screen the layout was tuned on; the narrow round ones
            // (the 208px fr55 lost the tail of "MENU opens settings") step
            // down instead of drawing past the edge of the display.
            var smallFaces = [
                Graphics.FONT_SMALL,
                Graphics.FONT_TINY,
                Graphics.FONT_XTINY
            ] as Array<Graphics.FontDefinition>;
            var tinyFaces = [Graphics.FONT_TINY, Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>;
            var headingY = (h * 35) / 100;
            if (isRepMode() || !isFreeTraining) {
                var heading = isRepMode() ? "REP MODE" : preset[:label] as String;
                dc.drawText(
                    cx,
                    headingY,
                    Layout.fitCentredLine(dc, heading, smallFaces, w, h, headingY),
                    heading,
                    Graphics.TEXT_JUSTIFY_CENTER
                );
            }
            var summaryY = (h * (isFreeTraining ? 40 : 49)) / 100;
            var summary = isRepMode()
                ? Lang.format("target $1$ swings", [TrainingMode.targetLabel(_repTarget)])
                : Lang.format("$1$ bpm | $2$", [metronome.getBpm(), patternLabel(preset)]);
            dc.drawText(
                cx,
                summaryY,
                Layout.fitCentredLine(dc, summary, isFreeTraining ? smallFaces : tinyFaces, w, h, summaryY),
                summary,
                Graphics.TEXT_JUSTIFY_CENTER
            );
            var startY = (h * (isFreeTraining ? 55 : 62)) / 100;
            dc.drawText(
                cx,
                startY,
                Layout.fitCentredLine(
                    dc,
                    "SELECT to start",
                    isFreeTraining ? smallFaces : tinyFaces,
                    w,
                    h,
                    startY
                ),
                "SELECT to start",
                Graphics.TEXT_JUSTIFY_CENTER
            );
            var hintY = (h * (isFreeTraining ? 70 : 75)) / 100;
            var hint = Lang.format("$1$ opens settings", [DeviceInput.menuLabel()]);
            dc.drawText(
                cx,
                hintY,
                Layout.fitCentredLine(dc, hint, tinyFaces, w, h, hintY),
                hint,
                Graphics.TEXT_JUSTIFY_CENTER
            );
            // Last comparable session's smoothness (with trend), so the score
            // is glanceable before starting. Blank until there's history for
            // the selected implement/movement/side; sits clear of the lines
            // above on both the interval and free-training idle layouts.
            var lastSmooth = smoothnessText(false);
            if (!lastSmooth.equals("")) {
                var smoothY = (h * 88) / 100;
                dc.drawText(
                    cx,
                    smoothY,
                    Layout.fitCentredLine(dc, lastSmooth, tinyFaces, w, h, smoothY),
                    lastSmooth,
                    Graphics.TEXT_JUSTIFY_CENTER
                );
            }
            return;
        }

        var info = Activity.getActivityInfo();
        var timerMs = 0;
        if (info != null && info.timerTime != null) {
            timerMs = info.timerTime as Number;
        }

        var hr = "--";
        if (info != null && info.currentHeartRate != null) {
            hr = (info.currentHeartRate as Number).toString();
        }
        // With the swing counter running, detected swings replace metronome
        // rounds everywhere rounds would show: the count is the real reps.
        var counting = workout.isSwingCounting();
        var setSwings = counting ? workout.getCurrentSetSwings().toString() : metronome.getRounds().toString();
        var setSwingsLabel = counting ? "swng" : "rnds";
        var totalSwings = workout.getTotalSwings().toString();
        // The subwindow circle - the watch's literal top-right corner - always
        // shows the live, per-set count once counting is running, so it reads
        // zero right after every rest -> resume instead of a stale session
        // total; heart rate takes the corner the rest of the time.
        var circleValue = counting ? setSwings : _circleRounds ? setSwings : hr;
        var otherValue = counting ? hr : _circleRounds ? hr : setSwings;
        var otherLabel = counting ? "hr" : _circleRounds ? "hr" : setSwingsLabel;
        // BPM is a fixed setting for the whole activity, rarely worth a slot
        // once swing counting is running - the session total takes its place.
        var bpmSlotValue = counting ? totalSwings : metronome.getBpm().toString();
        var bpmSlotLabel = counting ? "total" : "bpm";

        var p = plan;
        if (p != null) {
            // Interval workout: phase + countdown drive the screen
            var s = p.stateAt(timerMs);
            var phase = s[:phase] as Number;
            if (_subwindow) {
                // elapsed sits inside the semi-octagon's diagonal corner cut,
                // so it is nudged inward; live HR gets the subwindow itself
                dc.drawText(
                    (w * 14) / 100,
                    (h * 8) / 100,
                    Graphics.FONT_TINY,
                    formatSecs(timerMs / 1000),
                    Graphics.TEXT_JUSTIFY_LEFT
                );
                drawSubwindowMetric(dc, circleValue);
            } else {
                dc.drawText(
                    cx,
                    (h * 6) / 100,
                    Graphics.FONT_TINY,
                    formatSecs(timerMs / 1000),
                    Graphics.TEXT_JUSTIFY_CENTER
                );
            }
            drawPhaseLine(
                dc,
                cx,
                (h * 30) / 100,
                Graphics.FONT_SMALL,
                Lang.format(
                    "SET $1$/$2$  $3$",
                    [s[:set], p.getSets(), phase == Intervals.PHASE_REST ? "REST" : "WORK"]
                ),
                Graphics.TEXT_JUSTIFY_CENTER,
                phase != Intervals.PHASE_REST
            );
            // No caption under this one, so the countdown may use the whole
            // gap down to the footer row - but still only as much of it as
            // the chosen face actually needs.
            var countdown = formatSecs(s[:remaining] as Number);
            dc.drawText(
                cx,
                (h * 40) / 100,
                Layout.fitFont(
                    dc,
                    countdown,
                    Layout.numberFonts(),
                    2 * Layout.usableHalfWidth(w, h, (h * 40) / 100),
                    (h * 32) / 100
                ),
                countdown,
                Graphics.TEXT_JUSTIFY_CENTER
            );
            if (_subwindow) {
                drawMetricRow(
                    dc,
                    (h * 72) / 100,
                    Layout.SUBWINDOW_COLUMN_PITCH,
                    [bpmSlotValue, otherValue] as Array<String>,
                    [bpmSlotLabel, otherLabel] as Array<String>
                );
            } else {
                drawMetricRow(
                    dc,
                    (h * 72) / 100,
                    Layout.COLUMN_PITCH,
                    [bpmSlotValue, setSwings, hr] as Array<String>,
                    [bpmSlotLabel, setSwingsLabel, "hr"] as Array<String>
                );
            }
            return;
        }

        // Free training: elapsed time front and center, with SELECT advancing
        // between WORK and REST while FIT recording continues. Unlike
        // Interval, there is no fixed duration to plan around, so both the
        // whole-session clock (row 1, unchanged position/format across every
        // mode) and a live this-phase clock (row 2) are always on screen -
        // "how long have I been resting" was previously unanswerable here.
        var freeResting = freePhase == FreeTraining.PHASE_REST;
        var phaseText = freeResting ? "REST" : "WORK";
        var phaseElapsed = formatSecs(freePhaseElapsedSeconds());
        // Resting already shows the rest countdown as the main value below,
        // so row 2 would otherwise repeat that same number - swap in the
        // wall clock there instead, which is otherwise only reachable by
        // paging (see restPageActive/_restPage == 1 below).
        var phaseLine = Lang.format("$1$  $2$", [phaseText, freeResting ? clockTimeLabel() : phaseElapsed]);
        var mainValue = freeResting ? phaseElapsed : bpmSlotValue;
        var mainLabel = freeResting ? "SELECT: work" : bpmSlotLabel;
        if (isRepMode()) {
            mainValue = freeResting ? phaseElapsed : workout.getCurrentSetSwings().toString();
            mainLabel = freeResting
                ? "SELECT: next set"
                : _repTarget > 0 ? Lang.format("swings / $1$", [_repTarget]) : "swings";
        }
        // Working a combo, the glanceable value is the current hand and
        // movement (e.g. "L REV MILL"), not the tempo.
        var comboWorking = !isRepMode() && !freeResting && workout.getMovementType() == Movement.TYPE_COMBO;
        if (comboWorking) {
            mainValue = Combo.statusLabel(metronome.getBeatCount(), Combo.beats());
            mainLabel = Lang.format("$1$ bpm", [metronome.getBpm()]);
        }
        // Rest is otherwise idle for UP/DOWN (tempo doesn't matter with the
        // metronome stopped), so it repurposes those buttons to page through
        // extra info; row 2 and the main value swap content per page while
        // the elapsed clock, the SELECT hint, and the sets/rounds/hr row
        // underneath all stay put so the athlete never loses their place.
        var restPageActive = freeResting && _restPage != 0 && workout.getSets() > 0;
        if (restPageActive) {
            var lastIndex = workout.getSets() - 1;
            if (_restPage == 1) {
                phaseLine = clockTimeLabel();
                mainValue = SummaryText.swings(workout, lastIndex);
                if (mainValue.equals("")) {
                    mainValue = "-- sw";
                }
            } else {
                phaseLine = SummaryText.smoothness(workout, lastIndex);
                if (phaseLine.equals("")) {
                    phaseLine = "rhythm --";
                }
                mainValue = SummaryText.load(workout, lastIndex);
                if (mainValue.equals("")) {
                    mainValue = "load --";
                }
            }
            mainLabel = "SELECT: work";
        }
        if (_subwindow) {
            drawSubwindowMetric(dc, circleValue);
            // Like the interval screen, the header sits left of the
            // subwindow cut-out; centered it loses its middle characters
            // to the circle. Row 2 stays in the same left column - the
            // cut-out only occupies the upper-right quadrant, so a narrow
            // left-justified line clears it at any height. The main value
            // starts below the cut-out (y > 62 on the 45mm) and its label
            // clears the medium font's 27px height - the old 48%/58% stack
            // drew them overlapping.
            dc.drawText(
                (w * 10) / 100,
                (h * 8) / 100,
                Graphics.FONT_TINY,
                formatSecs(timerMs / 1000),
                Graphics.TEXT_JUSTIFY_LEFT
            );
            drawPhaseLine(
                dc,
                (w * 10) / 100,
                (h * 20) / 100,
                Graphics.FONT_TINY,
                phaseLine,
                Graphics.TEXT_JUSTIFY_LEFT,
                !freeResting
            );
            dc.drawText(cx, (h * 36) / 100, Graphics.FONT_MEDIUM, mainValue, Graphics.TEXT_JUSTIFY_CENTER);
            dc.drawText(cx, (h * 52) / 100, Graphics.FONT_TINY, mainLabel, Graphics.TEXT_JUSTIFY_CENTER);
            drawMetricRow(
                dc,
                (h * 70) / 100,
                Layout.SUBWINDOW_FREE_COLUMN_PITCH,
                [workout.getSets().toString(), otherValue] as Array<String>,
                ["sets", otherLabel] as Array<String>
            );
            return;
        }
        dc.drawText(
            cx,
            (h * 6) / 100,
            Graphics.FONT_TINY,
            formatSecs(timerMs / 1000),
            Graphics.TEXT_JUSTIFY_CENTER
        );
        drawPhaseLine(
            dc,
            cx,
            (h * 18) / 100,
            Graphics.FONT_SMALL,
            phaseLine,
            Graphics.TEXT_JUSTIFY_CENTER,
            !freeResting
        );
        drawHeadline(dc, (h * 32) / 100, (h * 68) / 100, mainValue, mainLabel, comboWorking || restPageActive);
        drawMetricRow(
            dc,
            (h * 68) / 100,
            Layout.COLUMN_PITCH,
            [workout.getSets().toString(), setSwings, hr] as Array<String>,
            ["sets", setSwingsLabel, "hr"] as Array<String>
        );
        // On the seven watches with no MENU key, this is the only way to
        // change movement or side between sets - MaceClubsDelegate.onTap
        // routes taps in this band to the rest options menu. Below the metric
        // row and only while free-resting, so it never crowds a work screen.
        if (freeResting && DeviceInput.needsMenuTapTarget()) {
            var hintY = (h * 92) / 100;
            var hint = "TAP options";
            dc.drawText(
                cx,
                hintY,
                Layout.fitCentredLine(
                    dc,
                    hint,
                    [Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>,
                    w,
                    h,
                    hintY
                ),
                hint,
                Graphics.TEXT_JUSTIFY_CENTER
            );
        }
    }

    // A row of value-over-label columns, spread across the usable width
    // rather than at a fixed pixel pitch. `referencePitch` is the gap the
    // Instinct uses, so its layout is unchanged and wider screens scale off
    // it - at the old hardcoded 50px a 454px watch drew "sets" "rnds" "hr"
    // on top of each other.
    private function drawMetricRow(
        dc as Dc,
        valueY as Number,
        referencePitch as Number,
        values as Array<String>,
        labels as Array<String>
    ) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var labelY = Layout.labelBelow(w, valueY, Graphics.FONT_MEDIUM);
        for (var i = 0; i < values.size(); i++) {
            var x = Layout.columnX(w, h, i, values.size(), referencePitch, valueY);
            dc.drawText(x, valueY, Graphics.FONT_MEDIUM, values[i], Graphics.TEXT_JUSTIFY_CENTER);
            dc.drawText(
                Layout.columnX(w, h, i, values.size(), referencePitch, labelY),
                labelY,
                Graphics.FONT_TINY,
                labels[i],
                Graphics.TEXT_JUSTIFY_CENTER
            );
        }
    }

    // The big centre value plus its caption, sized to the space actually
    // available between the phase line and the footer row. FONT_NUMBER_HOT is
    // 30px tall on the Instinct but 131px on a 454px AMOLED, where it used to
    // run straight through the caption underneath; fitFont steps it down only
    // where it genuinely does not fit.
    private function drawHeadline(
        dc as Dc,
        topY as Number,
        footerY as Number,
        value as String,
        label as String,
        needsTextFace as Boolean
    ) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var captionHeight = Graphics.getFontHeight(Graphics.FONT_TINY);
        var available = footerY - topY - captionHeight - Layout.scaled(w, Layout.LABEL_GAP);
        // Number faces are digit-only; combo status and rest-page values
        // ("42 sw", "load 1.2k") carry letters and need a text face.
        var fonts = needsTextFace ? Layout.textFonts() : Layout.numberFonts();
        var font = Layout.fitFont(dc, value, fonts, 2 * Layout.usableHalfWidth(w, h, topY), available);
        dc.drawText(cx, topY, font, value, Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(
            cx,
            Layout.labelBelow(w, topY, font),
            Graphics.FONT_TINY,
            label,
            Graphics.TEXT_JUSTIFY_CENTER
        );
    }

    // Draw a metric (rounds or heart rate, per the circleShows setting)
    // inside the Instinct's circular subwindow. getSubscreen gives exact
    // bounds on CIQ 4.2+; older Instincts fall back to the family's
    // typical top-right placement.
    private function drawSubwindowMetric(dc as Dc, value as String) as Void {
        var sx = (dc.getWidth() * 82) / 100;
        var sy = (dc.getHeight() * 17) / 100;
        var sw = (dc.getWidth() * 20) / 100;
        var sh = (dc.getHeight() * 20) / 100;
        if (WatchUi has :getSubscreen) {
            var sub = WatchUi.getSubscreen();
            if (sub != null) {
                sx = (sub.x as Number) + (sub.width as Number) / 2;
                sy = (sub.y as Number) + (sub.height as Number) / 2;
                sw = sub.width as Number;
                sh = sub.height as Number;
            }
        }
        // Fill the circle: pick the largest font whose text fits the
        // subwindow, rather than a fixed small one floating in the middle.
        var fonts = [
            Graphics.FONT_LARGE,
            Graphics.FONT_MEDIUM,
            Graphics.FONT_SMALL,
            Graphics.FONT_TINY
        ] as Array<Graphics.FontDefinition>;
        var font = Graphics.FONT_TINY;
        for (var i = 0; i < fonts.size(); i++) {
            var dims = dc.getTextDimensions(value, fonts[i]);
            if (dims[0] <= (sw * 90) / 100 && dims[1] <= (sh * 95) / 100) {
                font = fonts[i];
                break;
            }
        }
        dc.drawText(sx, sy, font, value, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}
