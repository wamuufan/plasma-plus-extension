import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Search field shown at the top or bottom of the overview.
Rectangle {
    id: searchPill

    // Scene context
    required property var container
    readonly property var controller: container.controller
    required property var primaryLayer
    property alias searchInput: searchInput
    readonly property Item searchResultsList: primaryLayer.searchResultsList

    x: container.searchBarAlignment === 1
       ? primaryLayer.searchLeftReserved
       : (container.searchBarAlignment === 2
          ? (primaryLayer.width - primaryLayer.searchRightReserved - width)
          : (primaryLayer.searchLeftReserved + Math.round((primaryLayer.searchAvailW - width) / 2)))
    y: primaryLayer.searchY
       + ((1.0 - container.ovFactor) * (primaryLayer.searchAtBottom ? Kirigami.Units.gridUnit * 2 : -Kirigami.Units.gridUnit * 2))
    width: Math.min(primaryLayer.searchAvailW, Math.max(Kirigami.Units.gridUnit * 14, Math.round(primaryLayer.searchAvailW * container.searchBarWidthFraction)))
    height: primaryLayer.searchHeight
    radius: container.plasmaFrameRadius
    z: 20
    opacity: container.searchBarPosition === 3
             ? 0.0
             : (container.searchBarPosition === 2
                ? (container.searchReveal * container.exitFastFade)
                : container.exitFastFade)
    visible: container.searchBarPosition !== 3 && opacity > 0.005
    color: searchInput.activeFocus || searchInput.text.length > 0
           ? container.glassSurfaceStrong
           : container.glassSurface
    border.width: 1
    border.color: searchInput.activeFocus
                  ? container.sysFocus
                  : container.glassBorder

    Behavior on color { ColorAnimation { duration: container.quickDuration } }
    Behavior on border.color { ColorAnimation { duration: container.quickDuration } }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Kirigami.Units.largeSpacing * 1.5
        anchors.rightMargin: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.smallSpacing * 2

        Kirigami.Icon {
            source: "search"
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            isMask: true
            color: searchInput.activeFocus ? container.sysText : container.sysSubText
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                text: "Type to search"
                font: Kirigami.Theme.defaultFont
                color: container.sysSubText
                visible: searchInput.text.length === 0
            }

            TextInput {
                id: searchInput
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                font: Kirigami.Theme.defaultFont
                color: container.sysText
                selectionColor: container.sysAccent
                selectedTextColor: container.sysHighlightText
                clip: true
                text: controller.searchText
                onTextEdited: {
                    controller.searchText = text
                    searchResultsList.currentIndex = 0
                }
                Keys.onReturnPressed: container.launchCurrentSearchResult()
                Keys.onEnterPressed: container.launchCurrentSearchResult()
                Keys.onDownPressed: {
                    searchResultsList.currentIndex = Math.min(controller.appsModel.count - 1, searchResultsList.currentIndex + 1)
                }
                Keys.onUpPressed: {
                    searchResultsList.currentIndex = Math.max(0, searchResultsList.currentIndex - 1)
                }
            }
        }

        Rectangle {
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
            radius: container.plasmaFrameRadius
            visible: searchInput.text.length > 0
            color: clearMouse.containsMouse ? container.glassHover : "transparent"

            Kirigami.Icon {
                anchors.centerIn: parent
                width: Kirigami.Units.iconSizes.small
                height: Kirigami.Units.iconSizes.small
                source: "edit-clear-symbolic"
                isMask: true
                color: container.sysText
            }

            MouseArea {
                id: clearMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: controller.searchText = ""
            }
        }
    }
}
