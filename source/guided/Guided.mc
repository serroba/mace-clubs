import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

// Standard watches use the same player with either the bundled or personal catalogue.
(:guided)
module Startup {
    function makeView() as MaceClubsView {
        return new GuideView();
    }

    function makeDelegate(view as MaceClubsView) as MaceClubsDelegate {
        return new GuideDelegate(view as GuideView);
    }

    // Page zero is a stationary memory aid. Never infer a step from swings
    // or elapsed time: a catch, hand change or pause can span several beats.
    class GuideView extends MaceClubsView {
        var browsing as Boolean = false;
        var position as Number = 0;
        private var _loaded as Dictionary?;
        var reviewing as Boolean = false;
        var page as Number = 0;
        private var _beforeBpm as Number = 0;

        function initialize() {
            MaceClubsView.initialize();
        }

        function guided() as Boolean {
            return presetIndex >= Presets.count();
        }

        function cyclePreset(dir as Number) as Void {
            var count = Presets.count() + Library.GROUPS.size();
            presetIndex = (presetIndex + count + dir) % count;
            position = guided() ? group()[:first] as Number : 0;
            _loaded = null;
            page = 0;
        }

        function group() as Dictionary {
            return Library.GROUPS[presetIndex - Presets.count()];
        }

        function size() as Number {
            return (group()[:ids] as Array).size();
        }

        function browse(dir as Number) as Void {
            position = (position + size() + dir) % size();
            page = 0;
            _loaded = null;
            WatchUi.requestUpdate();
        }

        function selectedPreset() as Dictionary {
            if (!guided()) {
                return MaceClubsView.selectedPreset();
            }
            var cached = _loaded;
            if (cached != null) {
                return cached;
            }
            var g = group();
            var ids = g[:ids] as Array;
            var data = WatchUi.loadResource(ids[position] as ResourceId) as Dictionary;
            var preset = Presets.custom();
            var overrides = 0;
            var names = ["sets", "work", "rest"];
            var keys = [:sets, :work, :rest];
            for (var i = 0; i < 3; i++) {
                var key = names[i];
                var value = data[key];
                if (value instanceof Number) {
                    preset[keys[i]] = value;
                    overrides++;
                }
            }
            preset[:origin] = overrides == 3 ? "Fixed" : (overrides == 0 ? "Custom" : "Mixed");
            preset[:label] = data["label"];
            preset[:equipment] = g[:kind];
            preset[:quantity] = g[:qty];
            preset[:side] = Library.SIDES[data["side"]];
            preset[:beatsA] = 1;
            preset[:beatsB] = 0;
            preset[:defaultTempo] = data["bpm"] == null;
            preset[:bpm] = data["bpm"] == null ? metronome.getBpm() : data["bpm"];
            preset[:summary] = data["summary"];
            preset[:steps] = data["steps"];
            _loaded = preset;
            return preset;
        }

        function isRepMode() as Boolean {
            return !guided() && MaceClubsView.isRepMode();
        }

        function turn(dir as Number) as Void {
            var count = (selectedPreset()[:steps] as Array).size() + 1;
            page = (page + count + dir) % count;
            WatchUi.requestUpdate();
        }

        // Never persist these choices as the user's ordinary workout defaults.
        private function configure() as Void {
            var p = selectedPreset();
            workout.selectEquipment(p[:equipment] as Number, p[:quantity] as Number);
            workout.selectMovement(Movement.TYPE_FLOW_OTHER);
            workout.selectWorkingSide(p[:side] as Number);
            metronome.setBpm(p[:bpm] as Number);
        }

        function startGuide() as Void {
            reviewing = false;
            page = 0;
            _beforeBpm = metronome.getBpm();
            configure();
            startWorkout();
        }

        function loadSettings() as Void {
            if (!isStarting() && !workout.isStarted()) {
                _loaded = null;
            }
            var bpm = metronome.getBpm();
            MaceClubsView.loadSettings();
            if (guided() && (isStarting() || workout.isStarted())) {
                _beforeBpm = metronome.getBpm();
                if (isStarting()) {
                    configure();
                    var p = selectedPreset();
                    metronome.applyPattern(p[:beatsA] as Number, p[:beatsB] as Number);
                }
                metronome.setBpm(bpm);
            }
        }

        private function resetGuide() as Void {
            _loaded = null;
            if (_beforeBpm != 0) {
                workout.reloadEquipment();
                metronome.loadSettings();
                metronome.setBpm(_beforeBpm);
                _beforeBpm = 0;
            }
            page = 0;
        }

        function cancelStartCountdown() as Void {
            MaceClubsView.cancelStartCountdown();
            resetGuide();
        }

        function discardWorkout() as Void {
            MaceClubsView.discardWorkout();
            resetGuide();
        }

        function onRefresh() as Void {
            var wasRest = isResting();
            MaceClubsView.onRefresh();
            if (wasRest != isResting()) {
                page = 0;
            }
        }

        private function line(dc as Dc, y as Number, text as String, emphasis as Boolean) as Void {
            var w = dc.getWidth();
            var h = dc.getHeight();
            var top = y * h / 100;
            var faces = [
                emphasis ? Graphics.FONT_MEDIUM : Graphics.FONT_SMALL,
                Graphics.FONT_TINY,
                Graphics.FONT_XTINY
            ] as Array<Graphics.FontDefinition>;
            var x = w / 2;
            var width = w;
            if (y < 36) {
                width = Layout.clearWidthBesideSubwindow(w);
                x = width / 2;
            }
            var font = Layout.fitCentredLine(dc, text, faces, width, h, top);
            dc.setColor(emphasis ? Palette.ACCENT : Palette.TEXT, Palette.BACKGROUND);
            dc.drawText(x, top, font, text, Graphics.TEXT_JUSTIFY_CENTER);
        }

        function onUpdate(dc as Dc) as Void {
            if (!guided() || paused || isStarting()) {
                MaceClubsView.onUpdate(dc);
                return;
            }
            dc.setColor(Palette.TEXT, Palette.BACKGROUND);
            dc.clear();
            var active = plan;
            if (!browsing && active == null) {
                var g = group();
                line(dc, 10, "GUIDED", false);
                line(
                    dc,
                    23,
                    Lang.format("$1$/$2$", [presetIndex - Presets.count() + 1, Library.GROUPS.size()]),
                    false
                );
                line(dc, 38, g[:name] as String, true);
                line(dc, 52, size().toString() + " workouts", false);
                var kind = g[:kind] as Number;
                line(
                    dc,
                    65,
                    Equipment.labelFor(kind, g[:qty] as Number, Equipment.defaultWeightGrams(kind)),
                    false
                );
                line(dc, 79, "SEL browse", false);
                return;
            }
            var p = selectedPreset();
            if (!reviewing && active == null) {
                line(dc, 10, Lang.format("$1$/$2$", [position + 1, size()]), false);
                line(
                    dc,
                    23,
                    (p[:bpm] as Number).toString() + ((p[:defaultTempo] as Boolean) ? " bpm*" : " bpm"),
                    false
                );
                line(dc, 38, p[:label] as String, true);
                line(dc, 52, (p[:origin] as String) + " timer", false);
                line(
                    dc,
                    65,
                    Lang.format(
                        "$1$x $2$ / $3$",
                        [p[:sets], Presets.mmss(p[:work] as Number), Presets.mmss(p[:rest] as Number)]
                    ),
                    false
                );
                line(dc, 79, "SELECT review", false);
                return;
            }
            var hint = "SELECT start";
            if (active != null) {
                var s = active.stateAt(activityTimerMs());
                var rest = s[:phase] == Intervals.PHASE_REST;
                line(
                    dc,
                    10,
                    Lang.format("$1$ $2$/$3$", [rest ? "Rest" : "Work", s[:set], active.getSets()]),
                    false
                );
                line(dc, 23, Presets.mmss(s[:remaining] as Number), true);
                hint = rest ? DeviceInput.pageLabel() : "SEL >  " + metronome.getBpm().toString() + " bpm";
            } else {
                line(dc, 10, "REVIEW", false);
                line(dc, 23, DeviceInput.pageLabel(), false);
            }
            if (page == 0) {
                var summary = p[:summary] as Array<String>;
                for (var i = 0; i < 3; i++) {
                    line(dc, 38 + i * 13, summary[i], i == 0);
                }
            } else {
                var steps = p[:steps] as Array<Array<String>>;
                var step = steps[page - 1];
                line(dc, 38, Lang.format("$1$. $2$", [page, step[0]]), true);
                line(dc, 51, step[1], false);
                line(dc, 64, "> " + steps[page % steps.size()][0], false);
            }
            line(dc, 79, hint, false);
        }
    }
}
