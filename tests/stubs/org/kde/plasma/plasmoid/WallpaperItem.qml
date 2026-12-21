import QtQuick

// Stands in for Plasma's WallpaperItem.
Item {
    property var configuration
    property bool loading: false
    property list<QtObject> contextualActions
    property color accentColor: "transparent"
}
