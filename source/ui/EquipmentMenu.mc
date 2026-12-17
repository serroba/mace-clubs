import Toybox.Lang;
import Toybox.WatchUi;

module EquipmentMenu {
    function build() as WatchUi.Menu2 {
        var menu = new WatchUi.Menu2({:title => "Choose equipment"});
        add(menu, Equipment.TYPE_MACE, 1);
        add(menu, Equipment.TYPE_CLUBS, 1);
        add(menu, Equipment.TYPE_CLUBS, 2);
        add(menu, Equipment.TYPE_BULAVA, 1);
        add(menu, Equipment.TYPE_MUDGAR, 1);
        return menu;
    }

    // Use the implement code directly, reserving -1 for the pair of clubs.
    function add(menu as WatchUi.Menu2, kind as Number, count as Number) as Void {
        var label = Equipment.labelFor(kind, count, Equipment.defaultWeightGrams(kind));
        menu.addItem(new WatchUi.MenuItem(label, null, count == 2 ? -1 : kind, null));
    }
}

class EquipmentMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _view as MaceClubsView;

    function initialize(view as MaceClubsView) {
        Menu2InputDelegate.initialize();
        _view = view;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId() as Number;
        var kind = id == -1 ? Equipment.TYPE_CLUBS : id;
        _view.chooseEquipment(kind, id == -1 ? 2 : 1);
        if (_view.workout.isStarted()) {
            // Keep a compatible movement and return to the running rest timer.
            WatchUi.popView(WatchUi.SLIDE_DOWN);
            return;
        }
        // Movement follows equipment: replace this menu with the movement
        // picker, which starts the workout once a movement is chosen.
        WatchUi.switchToView(
            MovementMenu.build(kind),
            new MovementMenuDelegate(_view, true),
            WatchUi.SLIDE_LEFT
        );
    }
}
