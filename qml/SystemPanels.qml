import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWinComponents

// Thumbnails of the real Plasma panels and dock.
Item {
    id: systemPanelsLayer

    // Scene context
    required property var container
    readonly property var controller: container.controller
    readonly property var targetScreen: container.targetScreen
    readonly property var stackModel: container.stackModel

    anchors.fill: parent
    z: 25
    visible: container.systemPanelsMode !== 3

    Repeater {
        model: KWinComponents.WindowFilterModel {
            windowModel: stackModel
            screenName: targetScreen.name
            minimizedWindows: true
            windowType: KWinComponents.WindowFilterModel.Dock
        }

        KWinComponents.WindowThumbnail {
            id: panelThumb
            readonly property bool isBottomPanel: (model.window.y - targetScreen.geometry.y) > (targetScreen.geometry.height * 0.5)
            readonly property bool isTopPanel: !isBottomPanel && (model.window.y - targetScreen.geometry.y) < (targetScreen.geometry.height * 0.25)
            property bool wasHiddenOnOpen: model.window.hidden === true
            // Stays in place while the scene closes: the real panel is about to be clicked there
            property bool held: false
            readonly property bool slides: wasHiddenOnOpen && !held
            Component.onCompleted: {
                wasHiddenOnOpen = (model.window.hidden === true)
            }
            visible: model.window.width > 0
                     && model.window.height > 0
                     && (container.systemPanelsMode === 0
                         || (container.systemPanelsMode === 1 && !isBottomPanel)
                         || (container.systemPanelsMode === 2 && isBottomPanel))
            wId: model.window.internalId
            x: model.window.x - targetScreen.geometry.x
            y: (model.window.y - targetScreen.geometry.y)
               + (slides
                  ? (isBottomPanel
                     ? (1.0 - container.ovFactor) * (model.window.height + Kirigami.Units.largeSpacing * 2)
                     : (isTopPanel
                        ? -(1.0 - container.ovFactor) * (model.window.height + Kirigami.Units.largeSpacing * 2)
                        : 0))
                  : 0)
            width: model.window.width
            height: model.window.height
            opacity: slides ? container.ovFactor : 1.0

            Connections {
                target: controller
                function onOverviewActiveChanged() {
                    if (controller.overviewActive) {
                        panelThumb.held = false
                    }
                }
            }

            // The real panel gets no input while the scene is open: the controller closes the
            // scene and repeats the click there.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: function(mouse) { mouse.accepted = true }
                onClicked: function(mouse) {
                    mouse.accepted = true
                    panelThumb.held = controller.requestPanelClick(
                        model.window, Qt.point(model.window.x + mouse.x, model.window.y + mouse.y),
                        mouse.button, panelThumb.isBottomPanel,
                        Qt.rect(targetScreen.geometry.x, targetScreen.geometry.y,
                                targetScreen.geometry.width, targetScreen.geometry.height))
                }
            }
        }
    }
}
