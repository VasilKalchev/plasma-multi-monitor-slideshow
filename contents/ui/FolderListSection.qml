/*
    A titled, editable list of folder paths, used twice in config.qml
    (once for the individual folders, once for the spanning folders).
    Clicking a folder selects it, so config.qml can show its images.
*/
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Dialogs as QtDialogs
import org.kde.kirigami as Kirigami
import "images.js" as Images

ColumnLayout {
    id: root

    // The translation domain of every i18nd*() call in this file.
    readonly property string td: "plasma_wallpaper_com.github.vasilkalchev.multimonitorslideshow"

    property string title: ""
    property string toolTip: ""
    property list<string> paths: []
    property list<string> disabledPaths: []
    property string selectedFolder: ""
    // The header's height, with its add button: the images' header next
    // to it takes the same.
    readonly property real headerHeight: header.implicitHeight
    readonly property real minimumHeight: header.implicitHeight + scrollView.Layout.minimumHeight
    signal pathsEdited(var newPaths)
    signal folderSelected(string folder)
    signal folderEnabledToggled(string folder, bool enabled)

    // A folder URL as a readable path.
    function localPath(url) {
        const path = String(url).replace(/^file:\/\//, "").replace(/\/+$/, "");
        try {
            return decodeURIComponent(path);
        } catch (e) {
            return path;
        }
    }

    // Changing the list makes its rows anew and scrolls it to the top: these
    // put it back where it was.
    function editPaths(list) {
        const y = pathsView.contentY;
        root.pathsEdited(list);
        pathsView.forceLayout();
        pathsView.contentY = y;
        pathsView.returnToBounds();
    }
    function removePath(index, byKeyboard) {
        const list = root.paths.slice();
        list.splice(index, 1);
        root.editPaths(list);
        // On to the next folder's button, or Tab would start over at the
        // top of the page.
        const next = pathsView.itemAtIndex(Math.min(index, list.length - 1));
        if (byKeyboard && next) {
            next.removeButton.forceActiveFocus(Qt.TabFocusReason);
        }
    }
    function addPath(folder) {
        if (root.paths.indexOf(folder) === -1) {
            root.editPaths(root.paths.concat([folder]));
        }
        root.folderSelected(folder);
        const index = root.paths.indexOf(folder);
        if (index !== -1) {
            pathsView.positionViewAtIndex(index, ListView.Contain);
        }
    }

    // The width that shows every folder's name and parent path on one
    // line, with the row's buttons, and the header: config.qml starts the
    // folder column at it.
    readonly property real neededWidth: {
        let text = 0;
        for (const url of paths) {
            const path = localPath(url);
            text = Math.max(text, titleMetrics.advanceWidth(path.split("/").pop()),
                            subtitleMetrics.advanceWidth(path.replace(/\/[^/]*$/, "")));
        }
        const bar = scrollView.QQC2.ScrollBar.vertical;
        const row = protoDelegate.leftPadding + protoDelegate.rightPadding + protoCheck.implicitWidth
            + 2 * protoButton.implicitWidth + 4 * Kirigami.Units.smallSpacing + Math.ceil(text) + 2
            + (bar && bar.visible ? bar.width : 0);
        return Math.max(row, header.implicitWidth);
    }

    FontMetrics {
        id: titleMetrics
        font: Kirigami.Theme.defaultFont
    }
    FontMetrics {
        id: subtitleMetrics
        font: Kirigami.Theme.smallFont
    }
    // Hidden, only measured: the parts of a row around the text.
    Kirigami.SubtitleDelegate {
        id: protoDelegate
        visible: false
    }
    QQC2.CheckBox {
        id: protoCheck
        visible: false
    }
    QQC2.ToolButton {
        id: protoButton
        visible: false
        icon.name: "document-open-folder"
        display: QQC2.Button.IconOnly
    }

    spacing: 0

    Kirigami.InlineViewHeader {
        id: header
        Layout.fillWidth: true
        text: root.title
        actions: [
            Kirigami.Action {
                icon.name: "list-add-symbolic"
                // Only the plus: the header says what it adds to. Kept out
                // of the overflow menu a narrow header would make, whose
                // button is no smaller.
                displayHint: Kirigami.DisplayHint.IconOnly | Kirigami.DisplayHint.KeepVisible
                text: i18ndc(td, "@action:button", "Add Folder…")
                tooltip: text
                onTriggered: folderDialogLoader.active = true
            }
        ]

        HoverHandler {
            id: headerHover
        }
        QQC2.ToolTip.visible: headerHover.hovered && root.toolTip !== ""
        QQC2.ToolTip.text: root.toolTip
        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
    }

    QQC2.ScrollView {
        id: scrollView
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: Kirigami.Units.gridUnit * 4

        background: Rectangle {
            Kirigami.Theme.inherit: false
            Kirigami.Theme.colorSet: Kirigami.Theme.View
            color: Kirigami.Theme.backgroundColor
        }

        ListView {
            id: pathsView
            model: root.paths
            clip: true

            delegate: Kirigami.SubtitleDelegate {
                id: baseListItem

                required property string modelData
                required property int index
                readonly property string path: root.localPath(modelData)
                readonly property alias removeButton: removeButton
                readonly property bool folderEnabled: root.disabledPaths.indexOf(modelData) === -1

                width: pathsView.width
                highlighted: baseListItem.modelData === root.selectedFolder
                // The highlight starts after the checkbox: Breeze fills a
                // ticked box with the highlight color, so on a selected row
                // only the tick would show.
                leftInset: mirrored ? plainInset : leftPadding + enabledBox.width
                rightInset: mirrored ? rightPadding + enabledBox.width : plainInset
                // The style's own.
                readonly property real plainInset: Math.max(0, leftPadding - Kirigami.Units.smallSpacing)
                onClicked: root.folderSelected(baseListItem.modelData)

                text: path.split("/").pop()
                // The parent folder; a zero-width space after each slash lets
                // a long path wrap there.
                subtitle: path.replace(/\/[^/]*$/, "").replace(/\//g, "/\u200b")

                contentItem: RowLayout {
                    spacing: Kirigami.Units.smallSpacing

                    QQC2.CheckBox {
                        id: enabledBox
                        // With the spacing, the text keeps the usual distance
                        // from the highlight's edge.
                        Layout.rightMargin: Kirigami.Units.smallSpacing
                        checked: baseListItem.folderEnabled
                        onToggled: root.folderEnabledToggled(baseListItem.modelData, checked)
                        Accessible.name: i18nd(td, "Use %1 in the slideshow", baseListItem.text)
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.text: i18nd(td, "Use this folder in the slideshow")
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    }

                    Kirigami.TitleSubtitle {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        opacity: baseListItem.folderEnabled ? 1 : 0.5
                        title: Images.plainText(baseListItem.text)
                        subtitle: Images.plainText(baseListItem.subtitle)
                        selected: baseListItem.highlighted
                    }

                    QQC2.ToolButton {
                        id: removeButton
                        icon.name: "edit-delete-remove-symbolic"
                        text: i18nd(td, "Remove Folder")
                        display: QQC2.Button.IconOnly
                        onClicked: root.removePath(baseListItem.index, visualFocus)
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.text: text
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    }

                    QQC2.ToolButton {
                        icon.name: "document-open-folder"
                        text: i18nd(td, "Open Folder…")
                        display: QQC2.Button.IconOnly
                        onClicked: Qt.openUrlExternally(baseListItem.modelData)
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.text: text
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                }
            }

            Kirigami.PlaceholderMessage {
                anchors.centerIn: parent
                width: parent.width - Kirigami.Units.largeSpacing * 4
                visible: pathsView.count === 0
                text: i18nd(td, "There are no folders configured")
            }
        }
    }

    Loader {
        id: folderDialogLoader
        active: false
        sourceComponent: QtDialogs.FolderDialog {
            visible: folderDialogLoader.status === Loader.Ready
            onAccepted: {
                root.addPath(selectedFolder.toString());
                folderDialogLoader.active = false;
            }
            onRejected: folderDialogLoader.active = false
        }
    }
}
