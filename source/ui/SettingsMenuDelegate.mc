import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

// Applies settings-menu changes to the persisted app properties, then
// reloads the view so a change takes effect the moment the menu closes
// (or immediately, for the live display settings).
class SettingsMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _view as MaceClubsView;

    function initialize(view as MaceClubsView) {
        Menu2InputDelegate.initialize();
        _view = view;
    }

    (:history)
    private function openHistory() as Void {
        WatchUi.pushView(HistoryMenu.build(), new HistoryMenuDelegate(), WatchUi.SLIDE_UP);
    }

    (:customWorkout)
    private function openCustomWorkoutEditor(item as WatchUi.MenuItem) as Void {
        var customEditor = new CustomWorkoutEditorView();
        WatchUi.pushView(
            customEditor,
            new CustomWorkoutEditorDelegate(customEditor, _view, item),
            WatchUi.SLIDE_UP
        );
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId() as String;
        if (item instanceof WatchUi.ToggleMenuItem) {
            // Toggle items flip their own state; persist the new value.
            Application.Properties.setValue(id, (item as WatchUi.ToggleMenuItem).isEnabled());
        } else if (id.equals("trainingMode")) {
            var currentMode = SettingsMenu.numProp("trainingMode", TrainingMode.INTERVAL);
            Application.Properties.setValue("trainingMode", currentMode == TrainingMode.REPS ? 0 : 1);
            item.setLabel(SettingsMenu.trainingModeLabel());
        } else if (id.equals("repTarget")) {
            Application.Properties.setValue(
                "repTarget",
                TrainingMode.nextTarget(SettingsMenu.numProp("repTarget", TrainingMode.DEFAULT_TARGET))
            );
            item.setLabel(SettingsMenu.repTargetLabel());
        } else if (id.equals("watchWrist")) {
            Application.Properties.setValue("watchWrist", SettingsMenu.numProp("watchWrist", 0) == 0 ? 1 : 0);
            item.setLabel(SettingsMenu.wristLabel());
        } else if (id.equals("movementType")) {
            // Cycle only through movements the default equipment supports.
            var equipment = Equipment.type();
            Application.Properties.setValue(
                "movementType",
                Movement.nextTypeFor(Movement.typeFor(equipment), equipment)
            );
            item.setLabel(SettingsMenu.movementLabel());
        } else if (id.equals("workingSide")) {
            Application.Properties.setValue("workingSide", (Movement.workingSide() + 1) % Movement.SIDE_COUNT);
            item.setLabel(SettingsMenu.workingSideLabel());
        } else if (id.equals("maceWeight")) {
            openWeight(item, Equipment.TYPE_MACE);
        } else {
            selectExtra(item, id);
        }
        _view.loadSettings();
        WatchUi.requestUpdate();
    }

    private function openWeight(item as WatchUi.MenuItem, kind as Number) as Void {
        var editor = new WeightEditorView(kind);
        WatchUi.pushView(editor, new WeightEditorDelegate(editor, _view, item, kind), WatchUi.SLIDE_UP);
    }

    // Compile the handlers with their rows. The rest picker needs this
    // memory while FIT recording and motion tracking are both active.
    (:noFullSettings)
    private function selectExtra(item as WatchUi.MenuItem, id as String) as Void {}

    (:fullSettings)
    private function selectExtra(item as WatchUi.MenuItem, id as String) as Void {
        if (id.equals("history")) {
            openHistory();
        } else if (id.equals("circleShows")) {
            Application.Properties.setValue(
                "circleShows",
                SettingsMenu.numProp("circleShows", 0) == 0 ? 1 : 0
            );
            item.setLabel(SettingsMenu.cornerLabel());
        } else if (id.equals("cueMode")) {
            Application.Properties.setValue("cueMode", (SettingsMenu.numProp("cueMode", 0) + 1) % 3);
            item.setLabel(SettingsMenu.cueLabel());
        } else if (id.equals("customWorkout")) {
            openCustomWorkoutEditor(item);
        } else if (id.equals("clubWeight") || id.equals("bulavaWeight") || id.equals("mudgarWeight")) {
            var kind = Equipment.TYPE_CLUBS;
            if (id.equals("bulavaWeight")) {
                kind = Equipment.TYPE_BULAVA;
            } else if (id.equals("mudgarWeight")) {
                kind = Equipment.TYPE_MUDGAR;
            }
            openWeight(item, kind);
        }
    }
}
