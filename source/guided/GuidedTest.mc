import Toybox.Lang;
import Toybox.Test;

// Keep test helpers off the global symbol table on older watches.
(:guided)
module Startup {
    (:test, :guided)
    function testGuideNavigation(logger as Test.Logger) as Boolean {
        var view = new Startup.GuideView();
        var input = new Startup.GuideDelegate(view);
        Test.assert(!view.guided());
        input.onPreviousPage();
        Test.assert(view.guided());
        RenderTestSupport.render(view);
        input.handleSelect();
        Test.assert(view.browsing && !view.reviewing);
        var initial = view.position;
        input.onNextPage();
        Test.assertEqual((initial + 1) % view.size(), view.position);
        input.onPreviousPage();
        Test.assertEqual(initial, view.position);
        input.handleSelect();
        Test.assert(view.reviewing && !view.isStarting() && !view.workout.isStarted());
        var p = view.selectedPreset();
        var n = (p[:steps] as Array).size();
        Test.assert(n > 0);
        input.onPreviousPage();
        Test.assertEqual(n, view.page);
        input.onNextPage();
        Test.assertEqual(0, view.page);
        for (var i = 0; i <= n; i++) {
            RenderTestSupport.render(view);
            input.onNextPage();
        }
        input.onBack();
        Test.assert(!view.reviewing && view.page == 0);
        Test.assert(view.browsing);
        input.onBack();
        Test.assert(!view.browsing);
        input.onNextPage();
        Test.assertEqual(0, view.presetIndex);
        return true;
    }

    (:test, :guided)
    function testGuidePlanAndCancel(logger as Test.Logger) as Boolean {
        var view = new Startup.GuideView();
        var input = new Startup.GuideDelegate(view);
        view.metronome.setBpm(85);
        var side = view.workout.getWorkingSide();
        var kind = view.workout.getEquipmentType();
        for (var i = 0; i < Library.GROUPS.size(); i++) {
            input.onPreviousPage();
            input.handleSelect();
            var first = view.position;
            for (var j = 0; j < view.size(); j++) {
                var p = view.selectedPreset();
                RenderTestSupport.render(view);
                input.handleSelect();
                var cards = p[:steps] as Array;
                Test.assert(cards.size() > 0);
                Test.assertEqual(3, (p[:summary] as Array).size());
                for (var k = 0; k <= cards.size(); k++) {
                    RenderTestSupport.render(view);
                    input.onNextPage();
                }
                input.handleSelect();
                Test.assert(view.isStarting() && !view.reviewing && !view.isRepMode());
                Test.assertEqual(0, view.page);
                Test.assertEqual(p[:bpm] as Number, view.metronome.getBpm());
                Test.assertEqual(p[:equipment] as Number, view.workout.getEquipmentType());
                Test.assertEqual(p[:quantity] as Number, view.workout.getEquipmentCount());
                Test.assertEqual(p[:side] as Number, view.workout.getWorkingSide());
                Test.assertEqual(Movement.TYPE_FLOW_OTHER, view.workout.getMovementType());
                var plan = view.plan as Intervals.Plan;
                Test.assertEqual(p[:sets] as Number, plan.getSets());
                Test.assertEqual(p[:work] as Number, plan.getWorkSeconds());
                Test.assertEqual(p[:rest] as Number, plan.getRestSeconds());
                input.onBack();
                Test.assert(!view.isStarting() && view.plan == null);
                Test.assertEqual(85, view.metronome.getBpm());
                Test.assertEqual(side, view.workout.getWorkingSide());
                Test.assertEqual(kind, view.workout.getEquipmentType());
                input.onNextPage();
            }
            Test.assertEqual(first, view.position);
            input.onBack();
        }
        return true;
    }

    (:test, :guided)
    class GuideClock extends Startup.GuideView {
        var now as Number = 0;
        function initialize() {
            Startup.GuideView.initialize();
        }

        function timerReading() as Number? {
            return now;
        }
    }

    (:test, :guided)
    function testGuideWorkRestAndResume(logger as Test.Logger) as Boolean {
        var view = new GuideClock();
        var input = new Startup.GuideDelegate(view);
        input.onPreviousPage();
        view.workout = new RenderTestSupport.StartedWorkoutStub();
        view.plan = new Intervals.Plan(2, 60, 30);
        view.onRefresh();
        input.handleSelect();
        Test.assertEqual(1, view.page);
        Test.assertEqual(0, view.workout.getSets());
        RenderTestSupport.render(view);
        view.metronome.setBpm(70);
        input.onNextPage();
        Test.assertEqual(65, view.metronome.getBpm());
        view.now = 60000;
        view.onRefresh();
        Test.assert(view.isResting() && view.page == 0);
        input.onNextPage();
        Test.assertEqual(1, view.page);
        Test.assertEqual(65, view.metronome.getBpm());
        RenderTestSupport.render(view);
        input.onBack();
        input.onBack();
        Test.assert(!view.metronome.isRunning());
        view.now = 90000;
        view.onRefresh();
        Test.assert(!view.isResting() && view.page == 0);
        Test.assert(view.metronome.isRunning());
        view.now = 150000;
        view.onRefresh();
        Test.assert(view.done && view.paused && !view.metronome.isRunning());
        Test.assertEqual(2, view.workout.getSets());
        Test.assertEqual(30, view.workout.getTotalRestSeconds());
        return true;
    }
}
