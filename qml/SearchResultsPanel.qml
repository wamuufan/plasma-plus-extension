import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.plasmaplus.private 1.0

// Search results, grouped by kind.
Rectangle {
    id: searchPanel

    // Scene context
    required property var container
    readonly property var controller: container.controller
    required property var primaryLayer
    readonly property var searchPill: primaryLayer.searchPill
    readonly property var workspaceStrip: primaryLayer.workspaceStrip
    property alias searchResultsList: searchResultsList

    readonly property real panelMinY: container.safeTop + primaryLayer.smallGap
                                     + (primaryLayer.searchAtTop ? (primaryLayer.searchHeight + primaryLayer.largeGap) : 0)
                                     + ((primaryLayer.stripVisibleForSearch && container.effectiveStripSide === 1) ? (workspaceStrip.height + primaryLayer.largeGap) : 0)
    readonly property real panelMaxBottom: primaryLayer.height - primaryLayer.baseBottom - primaryLayer.smallGap
                                           - (primaryLayer.searchAtBottom ? (primaryLayer.searchHeight + primaryLayer.largeGap) : 0)
                                           - ((primaryLayer.stripVisibleForSearch && container.effectiveStripSide === 2) ? (workspaceStrip.height + primaryLayer.largeGap) : 0)
    readonly property real maxPanelH: Math.max(Kirigami.Units.gridUnit * 6, panelMaxBottom - panelMinY)
    property real activePanelH: Kirigami.Units.gridUnit * 6
    property bool heightAnimReady: false
    readonly property real desiredPanelH: Math.min(maxPanelH, Math.max(Kirigami.Units.gridUnit * 6, searchResultsList.contentHeight + Kirigami.Units.largeSpacing * 3))
    onDesiredPanelHChanged: {
        if (container.searching && controller.overviewActive) {
            activePanelH = desiredPanelH
        }
    }
    onVisibleChanged: {
        if (!visible) {
            heightAnimReady = false
        }
    }
    Connections {
        target: container
        function onSearchingChanged() {
            if (container.searching) {
                searchPanel.activePanelH = searchPanel.desiredPanelH
                searchPanel.heightAnimReady = true
            }
        }
    }
    width: Math.min(primaryLayer.searchAvailW, Math.max(searchPill.width, Kirigami.Units.gridUnit * 34))
    height: activePanelH
    x: Math.max(primaryLayer.searchLeftReserved,
                Math.min(primaryLayer.width - primaryLayer.searchRightReserved - width,
                         Math.round(searchPill.x + (searchPill.width - width) / 2)))
    y: primaryLayer.searchAtBottom ? (panelMaxBottom - height) : panelMinY
    radius: container.plasmaPopupRadius
    z: 16
    color: container.glassSurfaceStrong
    border.width: 1
    border.color: container.glassBorder
    clip: true
    opacity: {
        const raw = (container.searchBarPosition !== 3) ? (container.searchReveal * container.exitFastFade) : 0.0
        return raw < 0.005 ? 0.0 : raw
    }
    visible: container.searchBarPosition !== 3 && opacity > 0.005
    transformOrigin: primaryLayer.searchAtBottom ? Item.Bottom : Item.Top
    scale: 0.97 + (0.03 * container.searchReveal)
    transform: Translate {
        y: (1.0 - container.searchReveal) * (primaryLayer.searchAtBottom ? Kirigami.Units.gridUnit * 0.8 : -Kirigami.Units.gridUnit * 0.8)
    }
    layer.enabled: visible
    layer.smooth: true

    Behavior on height {
        enabled: searchPanel.heightAnimReady && container.searching && controller.overviewActive && searchPanel.visible && container.quickDuration > 0
        NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic }
    }

    readonly property real sizeScale: container.opt.SearchResultScalePct / 100.0

    Text {
        anchors.centerIn: parent
        visible: container.searching && controller.searchModel.count === 0
        text: "Nothing found"
        font: Kirigami.Theme.defaultFont
        color: container.sysSubText
    }

    ListView {
        id: searchResultsList
        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing * 1.5
        spacing: Kirigami.Units.smallSpacing
        clip: true
        model: controller.searchModel
        currentIndex: 0
        highlightMoveDuration: container.quickDuration
        boundsBehavior: Flickable.StopAtBounds
        // A reset selects nothing; the best result should always be ready for Enter
        onCountChanged: {
            if (currentIndex < 0 && count > 0) {
                currentIndex = 0
            }
        }

        section.property: "sectionTitle"
        section.delegate: Text {
            required property string section
            width: searchResultsList.width
            height: Math.round(Kirigami.Units.gridUnit * 1.7)
            leftPadding: Kirigami.Units.smallSpacing * 2
            verticalAlignment: Text.AlignVCenter
            text: section
            font.family: Kirigami.Theme.smallFont.family
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            font.bold: true
            color: container.sysSubText
        }

        delegate: Rectangle {
            id: resRow
            required property int index
            required property string name
            required property string comment
            required property var iconSource
            required property int kind
            required property string appId

            readonly property bool isCurrent: index === searchResultsList.currentIndex
            width: searchResultsList.width
            height: Math.round(Kirigami.Units.gridUnit * 3 * searchPanel.sizeScale)
            radius: container.plasmaFrameRadius
            color: isCurrent
                   ? container.accentTint
                   : (resMouse.containsMouse ? container.glassHover : "transparent")
            border.width: (isCurrent || resMouse.containsMouse) ? 1 : 0
            border.color: isCurrent
                          ? container.accentBorder
                          : (resMouse.containsMouse ? Qt.alpha(container.sysHover, 0.55) : "transparent")

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Kirigami.Units.largeSpacing * 1.5
                anchors.rightMargin: Kirigami.Units.largeSpacing * 1.5
                spacing: Kirigami.Units.largeSpacing * 1.5

                Kirigami.Icon {
                    source: resRow.iconSource
                    Layout.preferredWidth: Math.round(Kirigami.Units.iconSizes.medium * searchPanel.sizeScale)
                    Layout.preferredHeight: Math.round(Kirigami.Units.iconSizes.medium * searchPanel.sizeScale)
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        text: resRow.name
                        textFormat: Text.PlainText
                        font.family: Kirigami.Theme.defaultFont.family
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * searchPanel.sizeScale
                        font.bold: true
                        color: container.sysText
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: text.length > 0 && container.opt.SearchShowDescriptions
                        text: resRow.comment
                        textFormat: Text.PlainText
                        font.family: Kirigami.Theme.smallFont.family
                        font.pointSize: Kirigami.Theme.smallFont.pointSize * searchPanel.sizeScale
                        color: container.sysSubText
                        elide: Text.ElideRight
                    }
                }

                Rectangle {
                    visible: container.opt.ShowRunningIndicators && resRow.kind === SearchModel.Application
                             && container.runningApps[resRow.appId] !== undefined
                    Layout.preferredWidth: Kirigami.Units.smallSpacing * 2
                    Layout.preferredHeight: Kirigami.Units.smallSpacing * 2
                    radius: height / 2
                    color: container.sysAccent
                }
            }

            MouseArea {
                id: resMouse
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                // Not onEntered: rows that scroll below a resting pointer must not take the selection
                onPositionChanged: searchResultsList.currentIndex = resRow.index
                onClicked: function(mouse) {
                    if (mouse.button !== Qt.RightButton) {
                        container.openSearchResult(resRow.index, mouse.button === Qt.MiddleButton || (mouse.modifiers & Qt.ControlModifier))
                        return
                    }
                    const pos = mapToItem(container, mouse.x, mouse.y)
                    const result = controller.searchModel.get(resRow.index)
                    if (resRow.appId !== "") {
                        container.menu.open(pos.x, pos.y, container.appMenuEntries(resRow.appId))
                    } else if (result.window) {
                        container.openWindowMenu(result.window, pos.x, pos.y)
                    }
                }
            }
        }
    }
}
