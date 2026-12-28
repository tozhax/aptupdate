import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls

import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami
import "components" as Components

Item {
  id: row

  property string iconUpdate: plasmoid.configuration.icon || "software-update-available.svg"
  property string iconRefresh: {
    let sec = plasmoid.configuration.secondaryIcon
    if (!sec || sec === "software-update-available.svg" || sec === "package-unknown.svg") {
      return "view-refresh.svg"
    }
    return sec
  }

  property string totalApt: main.tApt
  property string totalSnap: main.tSnap
  property string totalFlatpak: main.tFlatpak
  property string totalFwupd: (main.tFwupd !== undefined) ? main.tFwupd : "0"
  readonly property bool fwupdEnabled: Boolean(main.enableFwupdUpdates !== undefined ? (main.enableFwupdUpdates && main.hasFwupd) : (plasmoid.configuration.enableFwupdUpdates && plasmoid.configuration.hasFwupd))

  property bool separateResult: plasmoid.configuration.separateResult
  property string separator: plasmoid.configuration.separator

  property bool hideOnZero: plasmoid.configuration.hideOnZero

  property bool mainDot: plasmoid.configuration.mainDot
  property bool mainDotUseCustomColor: plasmoid.configuration.mainDotUseCustomColor
  property string mainDotColor: plasmoid.configuration.mainDotColor
  property int mainDotPosition: parseInt(plasmoid.configuration.mainDotPosition, 10)

  property bool secondDot: plasmoid.configuration.secondDot
  property bool secondDotUseCustomColor: plasmoid.configuration.secondDotUseCustomColor
  property string secondDotColor: plasmoid.configuration.secondDotColor
  property int secondDotPosition: parseInt(plasmoid.configuration.secondDotPosition, 10)

  readonly property bool onUpdate: Boolean(main.isInstalling || main.isOnUpdate)
  readonly property bool onRefresh: Boolean(main.isChecking)
  readonly property bool hasActiveErrorAlert: Boolean(main.hasError && !main.dismissedErrorMsg)
  readonly property bool aptCheckFailed: Boolean(main.checkErrors && main.checkErrors["apt"])
  readonly property bool snapCheckFailed: Boolean(main.enableSnapUpdates && main.hasSnap && main.checkErrors && main.checkErrors["snap"])
  readonly property bool flatpakCheckFailed: Boolean(main.enableFlatpakUpdates && main.hasFlatpak && main.checkErrors && main.checkErrors["flatpak"])
  readonly property bool fwupdCheckFailed: Boolean(row.fwupdEnabled && main.checkErrors && main.checkErrors["fwupd"])
  readonly property int healthyApt: row.aptCheckFailed ? 0 : Math.max(0, parseInt(row.totalApt, 10) || 0)
  readonly property int healthySnap: (main.enableSnapUpdates && main.hasSnap && !row.snapCheckFailed) ? Math.max(0, parseInt(row.totalSnap, 10) || 0) : 0
  readonly property int healthyFlatpak: (main.enableFlatpakUpdates && main.hasFlatpak && !row.flatpakCheckFailed) ? Math.max(0, parseInt(row.totalFlatpak, 10) || 0) : 0
  readonly property int healthyFwupd: (row.fwupdEnabled && !row.fwupdCheckFailed) ? Math.max(0, parseInt(row.totalFwupd, 10) || 0) : 0

  property bool isPanelVertical: plasmoid.formFactor === PlasmaCore.Types.Vertical

  property real itemSize: Math.min(row.height, row.width)

  // Separate counts are wider than a square icon: ask the panel for the room instead of drawing over the neighbours.
  // Measured from the counts, not the badge, so the panel does not move while a check replaces them with an icon.
  readonly property bool showsSeparateCounts: separateResult && !isPanelVertical && !mainDot && !(hideOnZero && !isUpdateNeeded())
  TextMetrics {
    id: countMetrics
    font: badgeLabel.font
    text: row.countText()
  }
  Layout.minimumWidth: showsSeparateCounts ? Math.max(row.height, Math.ceil(countMetrics.advanceWidth) + Kirigami.Units.smallSpacing * 2 + 2) : -1

  property bool invertMouseAction: plasmoid.configuration.invertMouseAction
  property bool mainIsRefresh: plasmoid.configuration.mainIsRefresh

  function onLClick() {
    if (!onRefresh && !onUpdate && !main.isChecking && !main.isInstalling && !main.isOnUpdate) {
      main.refreshAll()
    }
  }

  function onMClick() {
    if (!onRefresh && !onUpdate) {
      updater.launchUpdate()
    }
  }

  function generateResult() {
    return onRefresh ? "" : countText()
  }

  function countText() {
    const healthyTotal = row.healthyApt + row.healthySnap + row.healthyFlatpak + row.healthyFwupd
    if (separateResult && !isPanelVertical) {
      const anySlotFailed = row.aptCheckFailed || row.snapCheckFailed || row.flatpakCheckFailed || row.fwupdCheckFailed
      if (row.hasActiveErrorAlert && !anySlotFailed && healthyTotal === 0) {
        return "!"
      }
      let parts = [row.aptCheckFailed ? "!" : String(row.healthyApt)]
      if (main.enableSnapUpdates && main.hasSnap) {
        parts.push(row.snapCheckFailed ? "!" : String(row.healthySnap))
      }
      if (main.enableFlatpakUpdates && main.hasFlatpak) {
        parts.push(row.flatpakCheckFailed ? "!" : String(row.healthyFlatpak))
      }
      if (row.fwupdEnabled) {
        parts.push(row.fwupdCheckFailed ? "!" : String(row.healthyFwupd))
      }
      return parts.join(separator)
    }
    if (row.hasActiveErrorAlert) {
      return healthyTotal > 0 ? `${healthyTotal}!` : "!"
    }
    return `${healthyTotal}`
  }

  function isUpdateNeeded() {
    return isAptUpdateNeeded() || isSecondaryUpdateNeeded()
  }

  function isAptUpdateNeeded() {
    return row.healthyApt > 0
  }

  function isSecondaryUpdateNeeded() {
    return (row.healthySnap + row.healthyFlatpak + row.healthyFwupd) > 0
  }

  Item {
    id: container
    height: row.itemSize
    width: height

    anchors.centerIn: parent

    Components.PlasmoidIcon {
      id: updateIcon
      height: container.height
      width: height
      source: (row.onUpdate || row.onRefresh) ? row.iconRefresh : row.iconUpdate
      transformOrigin: Item.Center

      RotationAnimation {
        target: updateIcon
        property: "rotation"
        from: 0
        to: 360
        duration: 1200
        loops: Animation.Infinite
        running: row.onUpdate || row.onRefresh
        onRunningChanged: {
          if (!running) {
            updateIcon.rotation = 0
          }
        }
      }
    }

    // Primary status / error dot
    Rectangle {
      id: mainDotIndicator
      visible: mainDot && (row.hasActiveErrorAlert || (secondDot ? isAptUpdateNeeded() : isUpdateNeeded()))
      height: Math.max(6, Math.round(container.height * 0.175) * 2)
      width: height
      radius: height / 2
      color: row.hasActiveErrorAlert ? Kirigami.Theme.negativeTextColor : (mainDotUseCustomColor ? mainDotColor : Kirigami.Theme.textColor)
      x: (mainDotPosition === 0 || mainDotPosition === 2) ? (container.width - width) : 0
      y: (mainDotPosition === 2 || mainDotPosition === 3) ? (container.height - height) : 0
    }

    // Secondary repository indicator dot (Snap / Flatpak)
    Rectangle {
      id: secondDotIndicator
      visible: secondDot && mainDot && isSecondaryUpdateNeeded() && !(row.hasActiveErrorAlert && secondDotPosition === mainDotPosition)
      height: Math.max(6, Math.round(container.height * 0.175) * 2)
      width: height
      radius: height / 2
      color: secondDotUseCustomColor ? secondDotColor : Kirigami.Theme.textColor
      x: (secondDotPosition === 0 || secondDotPosition === 2) ? (container.width - width) : 0
      y: (secondDotPosition === 2 || secondDotPosition === 3) ? (container.height - height) : 0
    }

    Rectangle {
      id: countBadge
      readonly property bool isRefreshBadge: row.onRefresh
      readonly property bool isErrorBadge: row.hasActiveErrorAlert && !row.onRefresh
      readonly property bool isSeparateBadge: !row.onRefresh && row.separateResult && !row.isPanelVertical && !(isErrorBadge && countBadge.text === "!")
      readonly property int verticalPad: isRefreshBadge ? 2 : 1
      readonly property int horizontalPad: isSeparateBadge
        ? Kirigami.Units.smallSpacing
        : (isRefreshBadge ? 2 : Math.max(3, Math.round(Kirigami.Units.smallSpacing / 2)))
      property color customColor: isErrorBadge ? Kirigami.Theme.negativeTextColor : Qt.alpha(Kirigami.Theme.backgroundColor, 0.9)
      property color customTextColor: isErrorBadge ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
      property string text: generateResult()

      anchors {
        bottom: container.bottom
        horizontalCenter: container.horizontalCenter
      }
      implicitHeight: badgeContent.implicitHeight + verticalPad * 2
      implicitWidth: Math.max(implicitHeight, badgeContent.implicitWidth + horizontalPad * 2)
      height: implicitHeight
      width: Math.min(implicitWidth, row.isPanelVertical ? container.width : Math.max(container.width, row.width))
      radius: height / 2
      color: customColor
      border.width: isErrorBadge ? 0 : 1
      border.color: Qt.alpha(Kirigami.Theme.textColor, 0.25)
      visible: !mainDot && (isErrorBadge || !(hideOnZero && !isUpdateNeeded() && !onRefresh))

      RowLayout {
        id: badgeContent
        anchors.centerIn: parent
        width: Math.min(implicitWidth, Math.max(0, countBadge.width - countBadge.horizontalPad * 2))
        spacing: 0

        Kirigami.Icon {
          id: badgeIcon
          visible: countBadge.isRefreshBadge
          source: countBadge.isRefreshBadge ? "view-refresh-symbolic" : ""
          isMask: true
          color: countBadge.customTextColor
          implicitWidth: Math.max(8, Math.round(Kirigami.Units.iconSizes.sizeForLabels * 0.75))
          implicitHeight: implicitWidth
          Layout.alignment: Qt.AlignCenter
        }

        Controls.Label {
          id: badgeLabel
          visible: !countBadge.isRefreshBadge && countBadge.text.length > 0
          text: countBadge.text
          textFormat: Text.PlainText
          color: countBadge.customTextColor
          font.bold: countBadge.isErrorBadge
          font.pointSize: Math.max(6, Kirigami.Theme.smallFont.pointSize - 1)
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
          wrapMode: Text.NoWrap
          elide: Text.ElideRight
          Layout.fillWidth: true
          Layout.alignment: Qt.AlignCenter
        }
      }
    }

    MouseArea {
      anchors.fill: container
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton
      onClicked: (mouse) => {
        if (invertMouseAction) {
          if (mouse.button == Qt.MiddleButton) {
            mainIsRefresh ? onLClick() : main.expanded = !main.expanded
          }
          if (mouse.button == Qt.LeftButton) onMClick()
        } else {
          if (mouse.button == Qt.LeftButton) {
            mainIsRefresh ? onLClick() : main.expanded = !main.expanded
          }
          if (mouse.button == Qt.MiddleButton) onMClick()
        }
      }
    }
  }
}
