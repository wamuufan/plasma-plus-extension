import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.plasma.plasma5support as Plasma5Support

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    toolTipMainText: "Show Apps"
    toolTipSubText: "Open App Grid (Middle-click: Overview)"

    Plasma5Support.DataSource {
        id: runner
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName, data) {
            disconnectSource(sourceName)
        }

        function trigger(shortcutName) {
            const cmd = "sh -c 'if command -v qdbus6 >/dev/null 2>&1; then qdbus6 org.kde.kglobalaccel /component/kwin invokeShortcut \"" + shortcutName + "\"; "
                      + "elif command -v qdbus-qt6 >/dev/null 2>&1; then qdbus-qt6 org.kde.kglobalaccel /component/kwin invokeShortcut \"" + shortcutName + "\"; "
                      + "elif command -v qdbus >/dev/null 2>&1; then qdbus org.kde.kglobalaccel /component/kwin invokeShortcut \"" + shortcutName + "\"; "
                      + "elif command -v gdbus >/dev/null 2>&1; then gdbus call --session --dest org.kde.kglobalaccel --object-path /component/kwin --method org.kde.kglobalaccel.Component.invokeShortcut \"" + shortcutName + "\"; "
                      + "else dbus-send --session --type=method_call --dest=org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.invokeShortcut string:\"" + shortcutName + "\"; fi'"
            disconnectSource(cmd)
            connectSource(cmd)
        }
    }

    fullRepresentation: Item {
        id: buttonRoot
        readonly property bool isVertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
        readonly property real iconExtent: Math.max(Kirigami.Units.iconSizes.medium, Math.min(width, height))

        Layout.minimumWidth: Kirigami.Units.iconSizes.medium
        Layout.minimumHeight: Kirigami.Units.iconSizes.medium
        Layout.fillHeight: !isVertical
        Layout.fillWidth: isVertical
        Layout.preferredWidth: isVertical ? -1 : Math.max(Kirigami.Units.iconSizes.medium, height)
        Layout.preferredHeight: isVertical ? Math.max(Kirigami.Units.iconSizes.medium, width) : -1

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height) - 4
            height: width
            radius: Math.round(width * 0.24)
            color: mouseArea.pressed
                   ? Qt.alpha(Kirigami.Theme.textColor, 0.22)
                   : (mouseArea.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.12) : "transparent")
            Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }

            // Crisp 3x3 dot grid vector icon (matches dark/light system palette at any DPI)
            Grid {
                id: dotGrid
                anchors.centerIn: parent
                columns: 3
                rows: 3
                readonly property real dotSize: Math.max(3, Math.round(parent.width * 0.145))
                readonly property real dotGap: Math.max(2, Math.round(parent.width * 0.095))
                columnSpacing: dotGap
                rowSpacing: dotGap
                scale: mouseArea.pressed ? 0.88 : (mouseArea.containsMouse ? 1.08 : 1.0)
                Behavior on scale { NumberAnimation { duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic } }

                Repeater {
                    model: 9
                    Rectangle {
                        width: dotGrid.dotSize
                        height: dotGrid.dotSize
                        radius: Math.max(1.5, width * 0.35)
                        color: Kirigami.Theme.textColor
                        opacity: mouseArea.containsMouse ? 1.0 : 0.88
                    }
                }
            }
        }

        MouseArea {
            id: mouseArea
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor
            onClicked: function(mouse) {
                if (mouse.button === Qt.MiddleButton) {
                    runner.trigger("PlasmaPlusToggle")
                } else {
                    runner.trigger("PlasmaPlusApps")
                }
            }
        }
    }
}
