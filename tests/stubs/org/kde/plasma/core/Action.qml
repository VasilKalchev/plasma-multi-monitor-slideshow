import QtQuick

// Stands in for PlasmaCore.Action: an entry of the desktop's menu.
QtObject {
    property string text: ""
    property bool enabled: true
    property bool visible: true
    property ActionIcon icon: ActionIcon {}

    signal triggered()

    component ActionIcon: QtObject {
        property string name: ""
    }

    function trigger() {
        if (enabled) {
            triggered();
        }
    }
}
