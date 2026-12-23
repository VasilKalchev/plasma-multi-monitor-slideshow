/*
    The saved state's file (see "After a restart" and "The lock screen" in
    docs/how-it-works.md): written by plasmashell, read by it when it
    starts, by the lock screen and by the lock screen's settings page. One
    key, "state", with JSON as its value. Don't add properties: Settings
    would save them too. GenericStateLocation came with Qt 6.7; without it
    this mustn't be made.
*/
import QtCore

Settings {
    location: StandardPaths.writableLocation(StandardPaths.GenericStateLocation)
              + "/com.github.vasilkalchev.multimonitorslideshow/state.conf"
}
