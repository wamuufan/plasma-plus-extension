import QtQuick
import org.kde.kirigami as Kirigami

// The icon of a folder: small icons of its first applications.
Rectangle {
    id: folderPreview

    required property var container
    required property var icons

    radius: container.plasmaCardRadius
    color: container.glassSurface
    border.width: 1
    border.color: container.glassBorder

    Grid {
        id: previewGrid
        anchors.centerIn: parent
        columns: container.opt.FolderPreviewGrid
        spacing: Kirigami.Units.smallSpacing
        readonly property real iconSize: Math.max(8, Math.floor((folderPreview.width - Kirigami.Units.smallSpacing * (columns + 1)) / columns))

        Repeater {
            model: Math.min(previewGrid.columns * previewGrid.columns, folderPreview.icons.length)

            Kirigami.Icon {
                required property int index
                width: previewGrid.iconSize
                height: previewGrid.iconSize
                source: folderPreview.icons[index] || "application-x-executable"
            }
        }
    }
}
