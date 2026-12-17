import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;

// WorkoutSession tests mostly cover the pre-recording state and pure logic;
// save() needs System.exit() and stays simulator-only. start() itself gets
// one live smoke test below - a real ActivityRecording.Session plus every
// FitContributor field creation, run for real. It's cheap insurance: a
// createField() call with a bad option (e.g. a units string over the FIT
// SDK's actual length limit) throws at runtime with no compile-time warning
// and no other test in this suite would ever call it.

(:test)
function testWorkoutSessionStartsIdle(logger as Test.Logger) as Boolean {
    var ws = new WorkoutSession();
    Test.assertMessage(!ws.isStarted(), "not started before start()");
    Test.assertMessage(!ws.isRecording(), "not recording before start()");
    Test.assertEqualMessage(ws.getSets(), 0, "no sets before the workout");
    return true;
}

(:test)
function testAddSetCounts(logger as Test.Logger) as Boolean {
    var ws = new WorkoutSession();
    ws.addSet();
    ws.addSet();
    ws.addSet();
    Test.assertEqualMessage(ws.getSets(), 3, "three marks count three sets");

    // UP/DOWN correction before a set is committed. With no swing counter
    // running there is nothing to correct, and the guard is the whole point:
    // rep mode asks this on every press, including on the watches and in the
    // modes where counting is off.
    ws.adjustCurrentSetSwings(1);
    ws.adjustCurrentSetSwings(-1);
    ws.adjustCurrentSetSwings(0);
    Test.assertEqualMessage(ws.getCurrentSetSwings(), 0, "correction does nothing while nothing is counting");

    // pause() and resume() are called by the delegate on every BACK and every
    // resume, and there is no recording session here. They have to be safe
    // rather than throw: the same code path runs before start() during the
    // countdown, which is exactly when a user changes their mind.
    ws.pause();
    ws.resume();
    Test.assertMessage(!ws.isRecording(), "pausing and resuming without a session records nothing");
    return true;
}

(:test)
function testSetSummaryTracksWorkAndRestDurations(logger as Test.Logger) as Boolean {
    var ws = new WorkoutSession();
    ws.addSetWithDuration(120);
    ws.endRestLapWithDuration(60);
    ws.addSetWithDuration(90);
    Test.assertEqualMessage(ws.getSetWorkSeconds(0), 120, "first work duration");
    Test.assertEqualMessage(ws.getSetRestSeconds(0), 60, "first rest duration");
    Test.assertEqualMessage(ws.getSetWorkSeconds(1), 90, "second work duration");
    Test.assertEqualMessage(ws.getSetRestSeconds(1), 0, "unfinished rest defaults to zero");
    Test.assertEqualMessage(ws.getTotalWorkSeconds(), 210, "work durations sum");
    Test.assertEqualMessage(ws.getTotalRestSeconds(), 60, "rest durations sum");
    return true;
}

(:test)
function testZeroRestDoesNotEraseCompletedRest(logger as Test.Logger) as Boolean {
    var ws = new WorkoutSession();
    ws.addSetWithDuration(120);
    ws.endRestLapWithDuration(45);
    ws.endRestLap();
    Test.assertEqualMessage(ws.getSetRestSeconds(0), 45, "zero rest closure preserves the recorded rest");
    Test.assertEqualMessage(ws.getTotalRestSeconds(), 45, "zero rest closure adds no phantom duration");
    return true;
}

(:test)
function testEquipmentSelectionPreparesChosenSessionProfile(logger as Test.Logger) as Boolean {
    var session = new WorkoutSession();
    session.selectEquipment(Equipment.TYPE_CLUBS, 2);
    Test.assertEqualMessage(session.getEquipmentType(), Equipment.TYPE_CLUBS, "clubs selected");
    Test.assertEqualMessage(session.getEquipmentCount(), 2, "pair selected");
    Test.assertEqualMessage(
        session.getEquipmentWeightGrams(),
        Equipment.defaultWeightGrams(Equipment.TYPE_CLUBS),
        "selection uses the configured club default"
    );
    session.selectEquipment(Equipment.TYPE_MACE, 2);
    Test.assertEqualMessage(session.getEquipmentCount(), 1, "mace quantity is always one");
    return true;
}

(:test)
function testMovementSelectionResolvesAgainstEquipment(logger as Test.Logger) as Boolean {
    var session = new WorkoutSession();
    session.selectEquipment(Equipment.TYPE_MACE, 1);
    session.selectMovement(Movement.TYPE_10_TO_2);
    Test.assertEqualMessage(session.getMovementType(), Movement.TYPE_10_TO_2, "mace accepts the 10-to-2");
    session.selectMovement(Movement.TYPE_SHIELD_CAST);
    Test.assertEqualMessage(
        session.getMovementType(),
        Movement.TYPE_360,
        "a club movement falls back to the mace default"
    );
    session.selectEquipment(Equipment.TYPE_CLUBS, 2);
    Test.assertEqualMessage(
        session.getMovementType(),
        Movement.TYPE_MILL,
        "equipment change re-resolves the movement"
    );
    return true;
}

(:test)
function testWorkBlocksRecordTheMovementActiveAtCompletion(logger as Test.Logger) as Boolean {
    var session = new WorkoutSession();
    session.selectEquipment(Equipment.TYPE_MACE, 1);
    session.selectMovement(Movement.TYPE_360);
    session.addSetWithDuration(120);
    session.selectMovement(Movement.TYPE_10_TO_2);
    session.addSetWithDuration(90);
    var first = session.getBlock(0) as WorkBlockSummary;
    var second = session.getBlock(1) as WorkBlockSummary;
    Test.assertEqualMessage(first.getMovementType(), Movement.TYPE_360, "first block keeps the 360");
    Test.assertEqualMessage(
        second.getMovementType(),
        Movement.TYPE_10_TO_2,
        "a switch between sets applies to the next block"
    );
    return true;
}

(:test)
function testSideSetCountsFollowTheSideAtCompletion(logger as Test.Logger) as Boolean {
    var session = new WorkoutSession();
    session.selectWorkingSide(Movement.SIDE_LEFT);
    session.addSetWithDuration(60);
    session.selectWorkingSide(Movement.SIDE_RIGHT);
    session.addSetWithDuration(60);
    session.selectWorkingSide(Movement.SIDE_LEFT);
    session.addSetWithDuration(60);
    session.selectWorkingSide(Movement.SIDE_TWO_HANDED);
    session.addSetWithDuration(60);
    var counts = session.getSideSetCounts();
    Test.assertEqualMessage(counts[0], 2, "two left-hand sets");
    Test.assertEqualMessage(counts[1], 1, "one right-hand set");
    return true;
}

(:test)
function testComboForcesAlternatingSide(logger as Test.Logger) as Boolean {
    var session = new WorkoutSession();
    session.selectEquipment(Equipment.TYPE_BULAVA, 1);
    session.selectWorkingSide(Movement.SIDE_LEFT);
    session.selectMovement(Movement.TYPE_COMBO);
    Test.assertEqualMessage(session.getMovementType(), Movement.TYPE_COMBO, "combo selected");
    Test.assertEqualMessage(
        session.getWorkingSide(),
        Movement.SIDE_ALTERNATING,
        "one combo cycle works both hands, so the side is alternating"
    );
    return true;
}

(:test)
function testSelectWorkingSideRejectsUnknownValues(logger as Test.Logger) as Boolean {
    var session = new WorkoutSession();
    session.selectWorkingSide(Movement.SIDE_ALTERNATING);
    Test.assertEqualMessage(session.getWorkingSide(), Movement.SIDE_ALTERNATING, "valid side is kept");
    session.selectWorkingSide(99);
    Test.assertEqualMessage(
        session.getWorkingSide(),
        Movement.SIDE_TWO_HANDED,
        "out-of-range side falls back to two-handed"
    );
    return true;
}

(:test)
function testEquipmentLabelFollowsSelection(logger as Test.Logger) as Boolean {
    var session = new WorkoutSession();
    session.selectEquipment(Equipment.TYPE_BULAVA, 1);
    Test.assertEqualMessage(
        session.getEquipmentLabel(),
        Equipment.labelFor(Equipment.TYPE_BULAVA, 1, Equipment.defaultWeightGrams(Equipment.TYPE_BULAVA)),
        "the session label mirrors the selected profile"
    );
    return true;
}

(:test)
function testSmoothnessQueriesAreSafeWithoutData(logger as Test.Logger) as Boolean {
    var session = new WorkoutSession();
    // A bulava/bullwhip profile re-keys the comparable history to a profile
    // that cannot have stored sessions, keeping this test deterministic.
    session.selectEquipment(Equipment.TYPE_BULAVA, 1);
    session.selectMovement(Movement.TYPE_BULLWHIP);
    Test.assertEqualMessage(session.getSmoothnessScore(), -1, "no live score without motion");
    Test.assertEqualMessage(session.getSmoothnessWindows(), 0, "no scored windows without motion");
    Test.assertEqualMessage(session.getSetSmoothnessScore(0), -1, "missing set summary reads -1");
    Test.assertEqualMessage(session.getSetSmoothnessWindows(0), 0, "missing set summary has no windows");
    Test.assertEqualMessage(session.getLastSmoothnessScore(), -1, "no previous session on a fresh profile");
    Test.assertEqualMessage(session.getSmoothnessDelta(), 0, "no delta without history");
    Test.assertMessage(!session.hasSmoothnessDelta(), "no trend claim without history");
    return true;
}

(:test)
function testForceSwingCountingWaitsForALiveSession(logger as Test.Logger) as Boolean {
    var session = new WorkoutSession();
    session.forceSwingCounting(true);
    Test.assertMessage(
        !session.isSwingCounting(),
        "forcing only marks intent; counting starts with the live sensor stream"
    );
    Test.assertEqualMessage(session.getTotalSwings(), 0, "no swings counted before start");
    return true;
}

(:test)
function testBlocksWithoutSwingCounterCarryNoCount(logger as Test.Logger) as Boolean {
    var session = new WorkoutSession();
    session.addSetWithDuration(60);
    Test.assertMessage(!session.isSwingCounting(), "counter is off outside a live session");
    Test.assertEqualMessage(session.getTotalSwings(), 0, "no swings detected");
    Test.assertEqualMessage(
        (session.getBlock(0) as WorkBlockSummary).getSwings(),
        -1,
        "a block without the counter records -1, not a fake zero"
    );
    return true;
}

// Caught a real bug: counting_state's units string ("bit0=workOpen
// bit1=swingCounting", 33 chars) exceeded FIT's actual limit and threw at
// runtime inside createSwingDebugFields(), crashing every workout start
// once "Swing calibration logging" was on - invisible to every other test
// here since none of them call the real start(). Forcing the setting on
// covers every debug field (accel_min/counting_state/gyro_*/accel_mag_*),
// not just whichever one a user happens to have enabled.
//
// Runs on every device in the CI matrix, fenix5 included - it is the only
// 3.1 device there, so it is what covers WorkoutSession.trainingSport()'s
// fallback to the ActivityRecording sport symbols. fenix5 used to be
// excluded here precisely because that fallback did not exist and
// Activity.SPORT_TRAINING (@since 3.2.0) threw on it.
(:test, :liveSessionSmoke, :swingDebug)
function testStartWithDebugLoggingDoesNotThrow(logger as Test.Logger) as Boolean {
    Application.Properties.setValue("swingDebugEnabled", true);
    var session = new WorkoutSession();
    session.selectEquipment(Equipment.TYPE_CLUBS, 2);
    session.start();
    Test.assertMessage(session.isStarted(), "start() completed without throwing");
    session.selectEquipment(Equipment.TYPE_CLUBS, 1);
    Test.assertEqual(session.getEquipmentCount(), 2);
    session.adjustCurrentSetSwings(1);
    session.addSetWithDuration(30);
    session.selectEquipment(Equipment.TYPE_CLUBS, 1);
    Test.assertMessage(!session.isMixed(), "rest choice is pending");
    session.endRestLapWithDuration(10);
    session.beginSmoothnessSet();
    session.addSetWithDuration(20);
    Test.assertEqual((session.getBlock(0) as WorkBlockSummary).getEquipmentCount(), 2);
    Test.assertEqual((session.getBlock(1) as WorkBlockSummary).getEquipmentCount(), 1);
    Test.assertMessage(session.isMixed(), "one recording contains both profiles");
    Test.assertMessage(!session.hasSmoothnessDelta(), "mixed session has no single-profile trend");
    session.selectEquipment(Equipment.TYPE_MACE, 1);
    var total = session.getTotalSwings();
    session.beginSmoothnessSet();
    Test.assertEqual(session.getTotalSwings(), total);
    Test.assertEqual(session.getCurrentSetSwings(), 0);
    session.discard();
    Test.assertMessage(!session.isMixed(), "new workout starts clean");
    Application.Properties.setValue("swingDebugEnabled", false);
    return true;
}

(:test)
function testDiscardResetsSessionForAnotherWorkout(logger as Test.Logger) as Boolean {
    var session = new WorkoutSession();
    session.beginSmoothnessSet();
    session.addSet();
    Test.assertEqualMessage(
        session.getSetSmoothnessCount(),
        0,
        "disabled smoothness does not create an empty summary"
    );
    session.discard();
    Test.assertMessage(!session.isStarted(), "discard returns the session to idle");
    Test.assertEqualMessage(session.getSets(), 0, "discard clears the workout set count");
    Test.assertEqualMessage(
        session.getSmoothnessScore(),
        -1,
        "discard clears the in-progress smoothness score"
    );
    Test.assertEqualMessage(session.getSetSmoothnessCount(), 0, "discard clears per-set summaries");
    return true;
}

(:test)
function testBatteryDeltaMeasuresDrain(logger as Test.Logger) as Boolean {
    var ws = new WorkoutSession();
    Test.assertEqualMessage(ws.batteryDelta(80.0, 75.5), 4.5, "normal drain is start minus end");
    return true;
}

(:test)
function testBatteryDeltaFloorsSolarGains(logger as Test.Logger) as Boolean {
    var ws = new WorkoutSession();
    Test.assertEqualMessage(
        ws.batteryDelta(50.0, 60.0),
        0.0,
        "charging mid-session floors at zero rather than negative"
    );
    return true;
}
