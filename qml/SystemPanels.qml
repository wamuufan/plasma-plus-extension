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

        Item {
            id: panelItem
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
            x: model.window.x - targetScreen.geometry.x
            y: model.window.y - targetScreen.geometry.y
            width: model.window.width
            height: model.window.height

            Connections {
                target: controller
                function onOverviewActiveChanged() {
                    if (controller.overviewActive) {
                        panelItem.held = false
                    }
                }
            }

            KWinComponents.WindowThumbnail {
                wId: model.window.internalId
                y: panelItem.slides
                   ? (panelItem.isBottomPanel
                      ? (1.0 - container.ovFactor) * (panelItem.height + Kirigami.Units.largeSpacing * 2)
                      : (panelItem.isTopPanel
                         ? -(1.0 - container.ovFactor) * (panelItem.height + Kirigami.Units.largeSpacing * 2)
                         : 0))
                   : 0
                width: panelItem.width
                height: panelItem.height
                opacity: panelItem.slides ? container.ovFactor : 1.0
            }

            // The real panel gets no input while the scene is open: the controller closes the
            // scene and repeats the click there. This area does not slide in with the thumbnail, so
            // a click right after opening hits the panel and not the backdrop behind it.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: function(mouse) { mouse.accepted = true }
                onClicked: function(mouse) {
                    mouse.accepted = true
                    panelItem.held = controller.requestPanelClick(
                        model.window, Qt.point(model.window.x + mouse.x, model.window.y + mouse.y),
                        mouse.button, panelItem.isBottomPanel,
                        Qt.rect(targetScreen.geometry.x, targetScreen.geometry.y,
                                targetScreen.geometry.width, targetScreen.geometry.height))
                }
            }
        }
    }
}
