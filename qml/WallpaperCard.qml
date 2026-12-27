import QtQuick
import org.kde.kirigami as Kirigami

// The wallpaper of a desktop, shrinking from the full screen to its card while the overview opens.
//
// All cards draw the scene's one wallpaper texture; only the part of it that is shown changes.
Item {
    id: card

    required property var container
    // Where the card is when the overview is fully open
    property real cardX: 0
    property real cardY: 0
    property real cardWidth: 1
    property real cardHeight: 1
    // Distance to the current desktop in desktops
    property real dx: 0
    property real dy: 0

    readonly property real progress: Math.max(0.0, Math.min(1.0, container.ovFactor))

    function between(from, to) {
        return from + (to - from) * progress
    }

    x: between(dx * container.width, cardX)
    y: between(dy * container.height, cardY)
    width: Math.max(1, between(container.width, cardWidth))
    height: Math.max(1, between(container.height, cardHeight))

    ShaderEffectSource {
        id: crop
        // Fill the card without distorting the picture
        readonly property real coverScale: Math.max(card.width / Math.max(1, container.width), card.height / Math.max(1, container.height))
        readonly property real shownWidth: card.width / coverScale
        readonly property real shownHeight: card.height / coverScale
        visible: false
        width: card.width
        height: card.height
        sourceItem: card.visible ? container.wallpaperSource : null
        sourceRect: Qt.rect((container.width - shownWidth) / 2, (container.height - shownHeight) / 2, shownWidth, shownHeight)
        // A fixed size, so that the texture is not allocated again for every frame of the animation
        textureSize: Qt.size(Math.max(1, Math.round(container.width * container.wallpaperSource.screenScale)),
                             Math.max(1, Math.round(container.height * container.wallpaperSource.screenScale)))
    }

    Kirigami.ShadowedTexture {
        anchors.fill: parent
        source: crop
        radius: container.plasmaPopupRadius * card.progress
        color: "transparent"
        shadow.size: Kirigami.Units.gridUnit * card.progress
        shadow.color: Qt.rgba(0, 0, 0, 0.35 * card.progress)
    }
}
