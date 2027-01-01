import Toybox.Application;
import Toybox.Lang;

// Movement and working-side context are intentionally separate from the watch
// wrist. The watch wrist locates the sensor; the working side describes the
// athlete's movement.
module Movement {
    const TYPE_360 = 0;
    const TYPE_10_TO_2 = 1;
    const TYPE_MILL = 2;
    const TYPE_SHIELD_CAST = 3;
    const TYPE_FLOW_OTHER = 4;
    // Appended so existing FIT movement_type values keep their meaning.
    const TYPE_REVERSE_MILL = 5;
    const TYPE_BULLWHIP = 6;
    const TYPE_COMBO = 7;
    const TYPE_COUNT = 8;

    const SIDE_LEFT = 0;
    const SIDE_RIGHT = 1;
    const SIDE_ALTERNATING = 2;
    const SIDE_TWO_HANDED = 3;
    const SIDE_COUNT = 4;

    function type() as Number {
        return clampProperty("movementType", TYPE_360, TYPE_COUNT);
    }

    // The traditional canon differs per implement: the gada's exercises are
    // the 360 and the 10-to-2, mills and shield casts come from club
    // swinging, and the bulava adds the reverse mill and the bullwhip.
    // Flow/other stays available everywhere as the catch-all.
    //
    // The mudgar sits between the gada and the clubs, and its list says so:
    // the swing behind the head is the 360, and the mill carries over from
    // club work. This is a judgement about the tradition rather than
    // something the code can derive - correct it here if it is wrong, and
    // MovementTest pins whatever it says.
    function optionsFor(equipmentType as Number) as Array<Number> {
        if (equipmentType == Equipment.TYPE_CLUBS) {
            return [TYPE_MILL, TYPE_SHIELD_CAST, TYPE_FLOW_OTHER] as Array<Number>;
        }
        if (equipmentType == Equipment.TYPE_MUDGAR) {
            return [TYPE_360, TYPE_MILL, TYPE_FLOW_OTHER] as Array<Number>;
        }
        if (equipmentType == Equipment.TYPE_BULAVA) {
            // The combination set leads: it is the traditional bulava session.
            return [TYPE_COMBO, TYPE_MILL, TYPE_REVERSE_MILL, TYPE_BULLWHIP, TYPE_FLOW_OTHER] as Array<Number>;
        }
        return [TYPE_360, TYPE_10_TO_2, TYPE_FLOW_OTHER] as Array<Number>;
    }

    // Maps any stored movement onto the equipment's list, so switching
    // implements never records a movement the implement cannot perform.
    function resolveFor(value as Number, equipmentType as Number) as Number {
        var options = optionsFor(equipmentType);
        for (var i = 0; i < options.size(); i++) {
            if (options[i] == value) {
                return value;
            }
        }
        return options[0];
    }

    function typeFor(equipmentType as Number) as Number {
        return resolveFor(type(), equipmentType);
    }

    function nextTypeFor(value as Number, equipmentType as Number) as Number {
        var options = optionsFor(equipmentType);
        for (var i = 0; i < options.size(); i++) {
            if (options[i] == value) {
                return options[(i + 1) % options.size()];
            }
        }
        return options[0];
    }

    function workingSide() as Number {
        return clampProperty("workingSide", SIDE_TWO_HANDED, SIDE_COUNT);
    }

    function typeLabel(value as Number) as String {
        if (value == TYPE_10_TO_2) {
            return "10-to-2";
        }
        if (value == TYPE_MILL) {
            return "Mill";
        }
        if (value == TYPE_SHIELD_CAST) {
            return "Shield cast";
        }
        if (value == TYPE_FLOW_OTHER) {
            return "Flow / other";
        }
        if (value == TYPE_REVERSE_MILL) {
            return "Reverse mill";
        }
        if (value == TYPE_BULLWHIP) {
            return "Bullwhip";
        }
        if (value == TYPE_COMBO) {
            return "Combo";
        }
        return "360";
    }

    // Compact side tag for the per-set summary lines.
    function sideShortLabel(value as Number) as String {
        if (value == SIDE_LEFT) {
            return "L";
        }
        if (value == SIDE_RIGHT) {
            return "R";
        }
        if (value == SIDE_ALTERNATING) {
            return "Alt";
        }
        return "Both";
    }

    // Traditional gada training gives each hand the same number of sets;
    // the balance tag makes an uneven session visible before it ends.
    // Compact on purpose: it shares a 176px summary line with the set count.
    function balanceLabel(leftSets as Number, rightSets as Number) as String {
        if (leftSets == 0 && rightSets == 0) {
            return "";
        }
        return Lang.format("L$1$/R$2$", [leftSets, rightSets]);
    }

    function sideLabel(value as Number) as String {
        if (value == SIDE_LEFT) {
            return "Left";
        }
        if (value == SIDE_RIGHT) {
            return "Right";
        }
        if (value == SIDE_ALTERNATING) {
            return "Alternating";
        }
        return "Two-handed";
    }

    function clampProperty(key as String, fallback as Number, count as Number) as Number {
        try {
            var value = Application.Properties.getValue(key);
            if (value instanceof Number && value >= 0 && value < count) {
                return value;
            }
        } catch (e) {
            // An unreadable property keeps the default.
        }
        return fallback;
    }
}
