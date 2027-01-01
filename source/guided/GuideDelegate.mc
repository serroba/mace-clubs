import Toybox.Lang;
import Toybox.WatchUi;

(:guided)
module Startup {
    class GuideDelegate extends MaceClubsDelegate {
        private var _guide as GuideView;

        function initialize(view as GuideView) {
            MaceClubsDelegate.initialize(view);
            _guide = view;
        }

        function handleSelect() as Boolean {
            if (!_guide.guided() || _guide.paused || _guide.isStarting()) {
                return MaceClubsDelegate.handleSelect();
            }
            if (_guide.workout.isStarted()) {
                _guide.turn(1);
            } else if (_guide.reviewing) {
                _guide.startGuide();
            } else if (_guide.browsing) {
                _guide.reviewing = true;
            } else {
                _guide.browsing = true;
            }
            WatchUi.requestUpdate();
            return true;
        }

        // On touch-only menu devices, the bottom of the normal idle view
        // opens settings. The guided screens use that space for SELECT.
        function onTap(event as WatchUi.ClickEvent) as Boolean {
            if (_guide.guided() && !_guide.workout.isStarted() && DeviceInput.needsMenuTapTarget()) {
                return handleSelect();
            }
            return MaceClubsDelegate.onTap(event);
        }

        function onBack() as Boolean {
            if (_guide.reviewing) {
                _guide.reviewing = false;
                _guide.page = 0;
                WatchUi.requestUpdate();
                return true;
            }
            if (_guide.browsing && !_guide.isStarting() && !_guide.workout.isStarted()) {
                _guide.browsing = false;
                WatchUi.requestUpdate();
                return true;
            }
            return MaceClubsDelegate.onBack();
        }

        private function page(dir as Number) as Boolean {
            if (_guide.reviewing || (_guide.guided() && !_guide.paused && _guide.isResting())) {
                _guide.turn(dir);
            } else if (_guide.browsing && !_guide.isStarting() && !_guide.workout.isStarted()) {
                _guide.browse(dir);
            } else {
                return false;
            }
            return true;
        }

        function onPreviousPage() as Boolean {
            return page(-1) || MaceClubsDelegate.onPreviousPage();
        }

        function onNextPage() as Boolean {
            return page(1) || MaceClubsDelegate.onNextPage();
        }
    }
}
