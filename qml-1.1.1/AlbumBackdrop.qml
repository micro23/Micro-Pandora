import QtQuick
import QtQuick.Effects
import qs.Commons as Commons

Rectangle {
  id: root

  required property color baseColor
  required property color secondaryColor
  property string artSource: ""
  property string backdropSource: ""
  property string failedBackdrop: ""
  property bool fullWindow: false
  property bool orbitStage: false
  property bool effectStage: false
  property bool artworkStage: false
  readonly property bool softenedArtwork: silhouetteSource === backdropSource && silhouetteSource !== artSource
  property bool holdArtworkDuringGap: true
  property bool showArtwork: true
  property bool animateColors: true
  readonly property string silhouetteSource: backdropSource && backdropSource !== failedBackdrop
    ? backdropSource : artSource

  onBackdropSourceChanged: failedBackdrop = ""
  readonly property bool silhouetteReady: !!(silhouette.item && silhouette.item.hasArtwork)

  Behavior on baseColor {
    enabled: root.animateColors
    ColorAnimation { duration: Commons.Style.duration(295); easing.type: Easing.OutCubic }
  }
  Behavior on secondaryColor {
    enabled: root.animateColors
    ColorAnimation { duration: Commons.Style.duration(295); easing.type: Easing.OutCubic }
  }

  gradient: Gradient {
    orientation: Gradient.Horizontal
    GradientStop { position: 0; color: root.baseColor }
    GradientStop { position: 0.22; color: root.baseColor }
    GradientStop { position: 0.62; color: Qt.tint(root.baseColor, Commons.Util.alpha(root.secondaryColor, 0.42)) }
    GradientStop { position: 1; color: root.secondaryColor }
  }

  Loader {
    id: silhouette
    anchors.fill: parent
    active: root.fullWindow && root.visible && root.showArtwork
    sourceComponent: CoverTransition {
      objectName: "fullWindowCoverArt"
      decodeSize: 960
      fillMode: Image.PreserveAspectCrop
      clip: true
      // Off restores the full blurred cover. Keep sharp fallback lettering quieter.
      artworkOpacity: root.orbitStage ? 0.035 : root.effectStage ? 0.026
        : root.artworkStage ? (root.softenedArtwork ? 0.93 : 0.52) : 0.34
      Behavior on artworkOpacity { NumberAnimation { duration: Commons.Style.duration(250) } }
      holdUntilReplaced: root.holdArtworkDuringGap
      requestedSource: root.silhouetteSource
      onSourceFailed: function(source) {
        if (source === root.backdropSource) root.failedBackdrop = source
      }
    }
  }

  Loader {
    anchors.fill: parent
    active: !root.fullWindow && root.visible && root.showArtwork && root.artSource !== ""

    sourceComponent: Item {
      readonly property real effectScale: 4

      ArtImage {
        id: coverTexture
        active: true
        requestedSource: root.artSource
        width: parent.width / parent.effectScale
        height: parent.height / parent.effectScale
        sourceSize.width: 160
        sourceSize.height: 160
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        clip: true
        visible: false
      }

      Rectangle {
        id: roundedMask
        width: coverTexture.width
        height: coverTexture.height
        radius: root.radius / parent.effectScale
        layer.enabled: root.radius > 0
        visible: false
      }

      MultiEffect {
        anchors.centerIn: parent
        width: coverTexture.width
        height: coverTexture.height
        scale: parent.effectScale
        visible: coverTexture.hasArtwork
        source: coverTexture
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 0.86
        blurMax: 20
        blurMultiplier: 1.0
        brightness: -0.36
        saturation: -0.18
        opacity: 0.23
        maskEnabled: root.radius > 0
        maskSource: roundedMask
      }
    }
  }

  Rectangle {
    anchors.fill: parent
    visible: root.showArtwork
    radius: root.radius
    gradient: Gradient {
      GradientStop { position: 0; color: Qt.rgba(0, 0, 0, root.silhouetteReady ? 0.34 : root.fullWindow ? 0.52 : 0.24) }
      GradientStop { position: 0.36; color: Qt.rgba(0, 0, 0, root.silhouetteReady ? 0.11 : root.fullWindow ? 0.19 : 0.08) }
      GradientStop { position: 0.73; color: Qt.rgba(0, 0, 0, root.silhouetteReady ? 0.20 : 0.33) }
      GradientStop { position: 1; color: Qt.rgba(0, 0, 0, root.silhouetteReady ? 0.47 : 0.72) }
    }
  }
}
