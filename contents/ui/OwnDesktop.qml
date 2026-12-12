/*
    The desktop whose dialog holds the settings page. A file of its own,
    loaded only in plasmashell: in older Plasma versions (6.3, for one)
    org.kde.plasma.plasmoid isn't an installed QML module but registered
    by the program, and a page that imports it might not load elsewhere.
*/
import QtQuick
import org.kde.plasma.plasmoid

Item {
    readonly property int desktop: Plasmoid.id
}
