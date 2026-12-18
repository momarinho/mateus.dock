import QtQuick
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DockModel.js" as DockModel

// KDE Plasma-style window thumbnail preview popup shown on hovering a running
// dock icon. Captures snapshots (`live: false`) via Quickshell's ScreencopyView
// so it stays light on GPU/VRAM while rendering real window previews.
BorderSurface {
  id: root

  property var dock: null
  property var item: null
  property Item anchorSlot: null
  property string position: "bottom"
  property bool vertical: false
  property bool shown: false
  property int maxWidth: 800
  property int maxHeight: 600
  property int edgeGap: Style.spacing.xs

  readonly property bool hovered: popupHover.hovered
  readonly property var previewWindows: {
    if (!item || !item.windows) return []
    return item.windows.slice(0, 4)
  }
  readonly property int cardWidth: Math.round(Style.space(204))
  readonly property int thumbHeight: Math.round(Style.space(116))
  readonly property int headerHeight: Math.round(Style.space(22))
  readonly property int cardPad: Style.spacing.xs
  readonly property int cardSpacing: Style.spacing.sm
  readonly property int cardHeight: headerHeight + thumbHeight + cardPad * 2 + Style.spacing.xxs

  signal windowActivated(var winData)
  signal windowClosed(var winData)
  signal dismissed()

  function tr(key) {
    return DockModel.tr(key, Commons.I18n.language)
  }

  visible: shown && !!item && previewWindows.length > 0
  opacity: visible ? 1 : 0
  radius: Style.cornerRadius
  color: Commons.Color.popups.background
  borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)
  padding: Style.spacing.sm

  width: (vertical ? cardWidth : (previewWindows.length * cardWidth + Math.max(0, previewWindows.length - 1) * cardSpacing)) + padding * 2
  height: (vertical ? (previewWindows.length * cardHeight + Math.max(0, previewWindows.length - 1) * cardSpacing) : cardHeight) + padding * 2

  x: {
    if (!anchorSlot || !parent) return 0
    if (position === "left") return anchorSlot.mapToItem(parent, anchorSlot.width, 0).x + edgeGap
    if (position === "right") return anchorSlot.mapToItem(parent, 0, 0).x - width - edgeGap
    var center = anchorSlot.mapToItem(parent, anchorSlot.width / 2, 0).x
    return Math.max(edgeGap, Math.min(parent.width - width - edgeGap, center - width / 2))
  }

  y: {
    if (!anchorSlot || !parent) return 0
    if (position === "top") return anchorSlot.mapToItem(parent, 0, anchorSlot.height).y + edgeGap
    if (position === "bottom") return anchorSlot.mapToItem(parent, 0, 0).y - height - edgeGap
    var center = anchorSlot.mapToItem(parent, 0, anchorSlot.height / 2).y
    return Math.max(edgeGap, Math.min(parent.height - height - edgeGap, center - height / 2))
  }

  Behavior on opacity {
    enabled: !Style.reduceMotion
    NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
  }

  HoverHandler {
    id: popupHover
  }

  Grid {
    id: cardsGrid
    x: root.contentLeftInset
    y: root.contentTopInset
    columns: root.vertical ? 1 : Math.max(1, root.previewWindows.length)
    rows: root.vertical ? Math.max(1, root.previewWindows.length) : 1
    spacing: root.cardSpacing

    Repeater {
      model: root.previewWindows

      delegate: Rectangle {
        id: card
        required property var modelData
        readonly property bool isActive: !!(modelData && modelData.toplevel && modelData.toplevel.activated)
        readonly property bool isMinimized: !!(modelData && modelData.minimized)
        readonly property string titleText: {
          var raw = modelData && modelData.toplevel ? modelData.toplevel.title : ""
          return DockModel.truncateLabel(raw || root.tr("untitledWindow"), 30)
        }
        readonly property bool cardHovered: cardMouse.containsMouse || closeMouse.containsMouse

        width: root.cardWidth
        height: root.cardHeight
        radius: Math.max(2, Style.cornerRadius - 2)
        color: cardHovered
          ? Util.alpha(Commons.Color.popups.text, 0.1)
          : (isActive ? Util.alpha(Commons.Color.accent, 0.12) : Util.alpha(Commons.Color.background, 0.45))
        border.width: (isActive || cardHovered) ? 1 : 0
        border.color: cardHovered ? Commons.Color.accent : Util.alpha(Commons.Color.accent, 0.65)

        MouseArea {
          id: cardMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          acceptedButtons: Qt.LeftButton | Qt.MiddleButton
          onClicked: function(event) {
            if (event.button === Qt.MiddleButton) {
              root.windowClosed(card.modelData)
              return
            }
            root.windowActivated(card.modelData)
          }
        }

        Column {
          anchors.fill: parent
          anchors.margins: root.cardPad
          spacing: Style.spacing.xxs

          // Card header: icon + title + close button
          Item {
            width: parent.width
            height: root.headerHeight

            Image {
              id: miniIcon
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(14)
              height: Style.space(14)
              source: root.dock && root.item ? root.dock.iconFor(root.item) : ""
              fillMode: Image.PreserveAspectFit
              asynchronous: true
              smooth: true
              mipmap: true
            }

            Text {
              anchors.left: miniIcon.right
              anchors.leftMargin: Style.spacing.xs
              anchors.right: closeBtn.left
              anchors.rightMargin: Style.spacing.xxs
              anchors.verticalCenter: parent.verticalCenter
              text: card.titleText
              textFormat: Text.PlainText
              elide: Text.ElideRight
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Math.max(10, Style.font.body - 1)
            }

            Rectangle {
              id: closeBtn
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(18)
              height: Style.space(18)
              radius: width / 2
              opacity: card.cardHovered ? 1 : 0.4
              color: closeMouse.containsMouse ? Util.alpha(Commons.Color.urgent || "#e05a5a", 0.85) : "transparent"

              Behavior on opacity { NumberAnimation { duration: Style.duration(100) } }

              Text {
                anchors.centerIn: parent
                text: "×"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.space(13)
              }

              MouseArea {
                id: closeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: function(event) {
                  event.accepted = true
                  root.windowClosed(card.modelData)
                }
              }
            }
          }

          // Thumbnail area
          Rectangle {
            id: thumbBox
            width: parent.width
            height: root.thumbHeight
            radius: Math.max(2, Style.cornerRadius - 4)
            color: Util.alpha(Commons.Color.background, 0.75)
            clip: true

            ScreencopyView {
              id: capture
              readonly property real srcW: sourceSize.width > 0 ? sourceSize.width : thumbBox.width
              readonly property real srcH: sourceSize.height > 0 ? sourceSize.height : thumbBox.height
              readonly property real fitScale: Math.min(thumbBox.width / srcW, thumbBox.height / srcH)

              width: Math.round(srcW * fitScale)
              height: Math.round(srcH * fitScale)
              anchors.centerIn: parent
              captureSource: root.visible && card.modelData && !card.isMinimized ? card.modelData.toplevel : null
              live: false
              paintCursor: false
              constraintSize: Qt.size(thumbBox.width, thumbBox.height)
              visible: hasContent
            }

            // Fallback when a minimized or off-workspace window cannot yield a frame.
            Column {
              anchors.centerIn: parent
              spacing: Style.spacing.xs
              visible: !capture.hasContent

              Image {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Style.space(32)
                height: Style.space(32)
                source: root.dock && root.item ? root.dock.iconFor(root.item) : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
                mipmap: true
                opacity: 0.75
              }

              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: card.isMinimized ? root.tr("minimizedLabel") : root.tr("noPreviewLabel")
                color: Util.alpha(Commons.Color.popups.text, 0.6)
                font.family: Style.font.family
                font.pixelSize: Math.max(10, Style.font.body - 2)
              }
            }
          }
        }
      }
    }
  }
}
