/*
    The images of one folder, for the slideshow's scan (main.qml), the
    settings page's thumbnails (FolderImages.qml) and the Similar colors
    preview (ColorPreview.qml). Read the rows once it has `settled`, and
    not if the folder is `missing`.

    FolderListModel gets its folder when it is created and keeps it (see
    "FolderListModel" in AGENTS.md), but there are two folders it can't
    just be given:

    - One that doesn't exist (an unplugged drive, an unmounted share)
      makes it switch to the process's working directory, the home folder,
      so its `folder` no longer matches.
    - One with #, ? or % in its path. The model decodes the path a second
      time, so it lists "C" for "C#", and finds nothing or another
      folder's images. It needs the path encoded twice, but checks that
      the folder exists without the second decoding and would switch to
      the working directory. So it starts with the root folder, which
      always exists, and gets the path once that has been listed: earlier,
      the root's listing would arrive as the folder's.
*/
import QtQuick
import Qt.labs.folderlistmodel
import "images.js" as Images

FolderListModel {
    id: model

    required property url wanted
    // The rows are the wanted folder's, or it's missing.
    property bool settled: false
    property bool missing: false

    readonly property string encodedTwice: Images.encodedTwice(String(wanted))
    property bool atRoot: encodedTwice !== ""

    folder: encodedTwice !== "" ? "file:///" : wanted
    showDirs: false
    showFiles: true
    // Whoever reads the rows sorts them.
    sortField: FolderListModel.Unsorted
    caseSensitive: false
    nameFilters: Images.nameFilters

    function look() {
        if (status !== FolderListModel.Ready || missing) {
            return;
        }
        if (atRoot) {
            atRoot = false;
            folder = encodedTwice;
        } else {
            settle(encodedTwice === "" && String(folder) !== String(wanted));
        }
    }
    function settle(isMissing) {
        missing = isMissing;
        settled = true;
    }
    onStatusChanged: look()
    Component.onCompleted: {
        if (atRoot && !exists()) {
            settle(true);
        } else {
            look();
        }
    }

    // A model given a path encoded twice doesn't say that the folder is
    // missing, but a new one given it encoded once does.
    readonly property Component probe: FolderListModel {
        showDirs: false
        showFiles: false
    }
    function exists() {
        const other = probe.createObject(model, { folder: wanted });
        const found = String(other.folder) === String(wanted);
        other.destroy();
        return found;
    }

    // A folder the model finds nothing for stays Null, without a signal,
    // and the scan waits for every folder: it would never end.
    readonly property Timer unanswered: Timer {
        interval: 5000
        running: !model.settled
        onTriggered: {
            if (model.status === FolderListModel.Null) {
                model.settle(true);
            }
        }
    }
}
