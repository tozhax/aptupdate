import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls

import org.kde.kirigami as Kirigami

import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.components as PlasmaComponents

import "components" as Components
import "../service/CommandBuilder.js" as CmdBuilder

PlasmaExtras.Representation {
  id: full

  property string totalApt: main.tApt
  property string totalSnap: main.tSnap
  property string totalFlatpak: main.tFlatpak
  property string totalFwupd: (main.tFwupd !== undefined) ? main.tFwupd : "0"
  readonly property bool fwupdEnabled: Boolean(main.enableFwupdUpdates !== undefined ? (main.enableFwupdUpdates && main.hasFwupd) : (plasmoid.configuration.enableFwupdUpdates && plasmoid.configuration.hasFwupd))
  readonly property string rawListFwupd: (typeof main.listFwupd === "string") ? main.listFwupd : ""
  readonly property bool hasInstallablePackages: (aptListModel.count + snapListModel.count + flatpakListModel.count) > 0
  property bool _ready: false
  onRawListFwupdChanged: if (_ready) reloadPackages()
  onFwupdEnabledChanged: if (_ready) reloadPackages()
  property string packageList: ""
  readonly property string lastCheckFullText: {
    const iso = (typeof main.lastCheckIso === "string") ? main.lastCheckIso : ""
    if (iso) {
      const parsed = CmdBuilder.parseIsoDate(iso)
      if (parsed) return parsed.toLocaleString(Qt.locale(), Locale.ShortFormat)
    }
    return main.lastCheckTime
  }
  property bool onRefresh: Boolean(main.isChecking || main.isInstalling || main.isOnUpdate)
  property bool pendingTerminalCancelConfirm: false
  readonly property bool hasActiveTerminalUpdate: (main.hasActiveTerminalUpdate !== undefined)
    ? Boolean(main.hasActiveTerminalUpdate)
    : Boolean((main.isInstalling || main.isOnUpdate) && !Boolean(main.hasActiveSilentUpdate))
  onHasActiveTerminalUpdateChanged: {
    if (!hasActiveTerminalUpdate) {
      pendingTerminalCancelConfirm = false
    }
  }
  readonly property bool onError: main.hasError
  readonly property string localErrorMessage: ""
  readonly property string errorMessage: main.lastErrorMessage
  readonly property bool hasAnyError: main.hasError
  readonly property bool isBlockingUpdateError: Boolean(main.connectivityError || main.lastCheckOffline || (main.hasError && packageListModel.count === 0))
  property bool rebootRequired: main.rebootRequired

  focus: true
  anchors.fill: parent

  Layout.minimumHeight: Kirigami.Units.gridUnit * 12
  Layout.minimumWidth: Kirigami.Units.gridUnit * 18
  Layout.preferredWidth: Kirigami.Units.gridUnit * 24
  Layout.maximumWidth: Kirigami.Units.gridUnit * 35

  function updateAll() {
    if (!onRefresh) {
      updater.launchUpdate()
    }
  }

  function refresh() {
    if (!onRefresh && !main.isInstalling && !main.isOnUpdate) main.refreshAll()
  }

  function applyAdaptiveGrouping() {
    const adaptive = (typeof plasmoid !== "undefined" && plasmoid.configuration && plasmoid.configuration.adaptiveGrouping !== undefined)
      ? plasmoid.configuration.adaptiveGrouping
      : (full.adaptiveGrouping !== undefined ? full.adaptiveGrouping : true)
    const threshold = (typeof plasmoid !== "undefined" && plasmoid.configuration && plasmoid.configuration.adaptiveGroupingThreshold !== undefined)
      ? plasmoid.configuration.adaptiveGroupingThreshold
      : (full.adaptiveGroupingThreshold !== undefined ? full.adaptiveGroupingThreshold : 5)

    if (adaptive) {
      aptGroupCard.isExpanded = (aptListModel.count > 0 && aptListModel.count <= threshold)
      snapGroupCard.isExpanded = (snapListModel.count > 0 && snapListModel.count <= threshold)
      flatpakGroupCard.isExpanded = (flatpakListModel.count > 0 && flatpakListModel.count <= threshold)
      fwupdGroupCard.isExpanded = (fwupdListModel.count > 0 && fwupdListModel.count <= threshold)
    } else {
      aptGroupCard.isExpanded = false
      snapGroupCard.isExpanded = false
      flatpakGroupCard.isExpanded = false
      fwupdGroupCard.isExpanded = false
    }
  }

  function reloadPackages() {
    packageListModel.clear()
    aptListModel.clear()
    snapListModel.clear()
    flatpakListModel.clear()
    fwupdListModel.clear()
    let combined = ""
    if (main.listApt) {
      combined = main.listApt
      injectList(main.listApt)
    }
    if (main.enableSnapUpdates && main.hasSnap && main.listSnap) {
      combined += (combined ? "\n" : "") + main.listSnap
      injectList(main.listSnap)
    }
    if (main.enableFlatpakUpdates && main.hasFlatpak && main.listFlatpak) {
      combined += (combined ? "\n" : "") + main.listFlatpak
      injectList(main.listFlatpak)
    }
    if (full.fwupdEnabled && full.rawListFwupd) {
      combined += (combined ? "\n" : "") + full.rawListFwupd
      injectList(full.rawListFwupd)
    }
    full.packageList = combined
    applyAdaptiveGrouping()
  }

  Component.onCompleted: {
    full._ready = true
    reloadPackages()
  }

  function injectList(list: string) {
    if (!list) return
    const lines = list.trim().split("\n")

    lines.sort((a, b) => {
      const getPkgName = (str) => {
        if (!str) return ""
        if (str.indexOf("\t") !== -1) {
          const p = str.split("\t")
          return (p[1] || p[0] || "").trim()
        }
        return (str.trim().split(/\s+/)[0] || "").trim()
      }
      return getPkgName(a).localeCompare(getPkgName(b))
    })

    lines.forEach(line => {
      if (!line || !line.trim()) return
      let name = ""
      let appId = ""
      let fv = ""
      let tv = ""
      let branch = ""
      let repoType = "apt"
      let website = ""

      if (line.indexOf("\t") !== -1) {
        const parts = line.split("\t")
        appId = parts[0] ? parts[0].trim() : ""
        name = parts[1] ? parts[1].trim() : appId
        repoType = parts[2] ? parts[2].trim() : "flatpak"
        if (parts[3] !== undefined && parts[3].trim() === "->") {
          fv = "-"
          tv = (parts[4] !== undefined && parts[4].trim() !== "") ? parts[4].trim() : "-"
        } else {
          fv = (parts[3] !== undefined && parts[3].trim() !== "") ? parts[3].trim() : "-"
          tv = (parts[4] !== undefined && parts[4].trim() !== "") ? parts[4].trim() : "-"
        }
        if (repoType === "fwupd") {
          branch = ""
          website = CmdBuilder.sanitizeHttpUrl(parts[5] || "")
        } else {
          branch = (parts[5] !== undefined && parts[5].trim() !== "") ? parts[5].trim() : ""
          if (repoType === "flatpak" && parts.length >= 7) {
            const formattedFlatpak = CmdBuilder.formatFlatpakVersions(fv, tv, branch, parts[6], parts[7])
            fv = formattedFlatpak.fv
            tv = formattedFlatpak.tv
          }
          website = CmdBuilder.getPackageInfoUrl(repoType, name, appId, main.osId, main.osIdLike)
        }
      } else {
        const packageDetails = line.trim().split(/\s+/)
        name = packageDetails[0]
        appId = name
        fv = packageDetails[1] || ""
        tv = packageDetails[3] || packageDetails[2] || ""
        const isSnap = (fv === "snap" || line.indexOf(" snap ") !== -1)
        const isFlatpak = (fv === "flatpak" || line.indexOf(" flatpak ") !== -1)
        if (isSnap) {
          repoType = "snap"
        } else if (isFlatpak) {
          repoType = "flatpak"
        } else {
          repoType = "apt"
        }
        website = CmdBuilder.getPackageInfoUrl(repoType, name, appId, main.osId, main.osIdLike)
      }

      if (name && name.trim() !== "") {
        const itemObj = {
          name: name,
          appId: appId,
          fv: fv || "-",
          tv: tv || "-",
          branch: branch || "",
          repo: repoType,
          websiteUrl: website
        }
        packageListModel.append(itemObj)
        if (repoType === "apt") {
          aptListModel.append(itemObj)
        } else if (repoType === "snap") {
          snapListModel.append(itemObj)
        } else if (repoType === "flatpak") {
          flatpakListModel.append(itemObj)
        } else if (repoType === "fwupd") {
          fwupdListModel.append(itemObj)
        }
      }
    })
  }

  ListModel { id: packageListModel }
  ListModel { id: aptListModel }
  ListModel { id: snapListModel }
  ListModel { id: flatpakListModel }
  ListModel { id: fwupdListModel }

  readonly property bool shouldGroup: plasmoid.configuration.groupUpdates !== undefined ? plasmoid.configuration.groupUpdates : true
  readonly property bool adaptiveGrouping: plasmoid.configuration.adaptiveGrouping !== undefined ? plasmoid.configuration.adaptiveGrouping : true
  readonly property int adaptiveGroupingThreshold: plasmoid.configuration.adaptiveGroupingThreshold !== undefined ? plasmoid.configuration.adaptiveGroupingThreshold : 5
  readonly property bool isPrewarmed: main.isPrewarmed || main.expanded

  onAdaptiveGroupingChanged: applyAdaptiveGrouping()
  onAdaptiveGroupingThresholdChanged: applyAdaptiveGrouping()

  Connections {
    target: main

    function onListAptChanged() { full.reloadPackages() }
    function onListSnapChanged() { full.reloadPackages() }
    function onListFlatpakChanged() { full.reloadPackages() }
    function onEnableSnapUpdatesChanged() { full.reloadPackages() }
    function onEnableFlatpakUpdatesChanged() { full.reloadPackages() }
    function onHasSnapChanged() { full.reloadPackages() }
    function onHasFlatpakChanged() { full.reloadPackages() }
    function onOsIdChanged() { full.reloadPackages() }
    function onOsIdLikeChanged() { full.reloadPackages() }
  }

  Connections {
    target: (typeof plasmoid !== "undefined" && plasmoid.configuration) ? plasmoid.configuration : null

    function onAdaptiveGroupingChanged() { full.applyAdaptiveGrouping() }
    function onAdaptiveGroupingThresholdChanged() { full.applyAdaptiveGrouping() }
  }

  RowLayout {
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    width: parent.width

    ColumnLayout {
      Layout.alignment: Qt.AlignLeft
      Layout.fillWidth: true
      spacing: 0

      Controls.Label {
        Layout.fillWidth: true
        Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: {
          const apt = parseInt(full.totalApt, 10) || 0
          const snap = parseInt(full.totalSnap, 10) || 0
          const flatpak = parseInt(full.totalFlatpak, 10) || 0
          const fwupd = parseInt(full.totalFwupd, 10) || 0
          var parts = []
          parts.push("APT: " + apt)
          if (main.enableSnapUpdates && main.hasSnap) {
            parts.push("Snap: " + snap)
          }
          if (main.enableFlatpakUpdates && main.hasFlatpak) {
            parts.push("Flatpak: " + flatpak)
          }
          if (full.fwupdEnabled) {
            parts.push(i18n("Firmware: %1", fwupd))
          }
          return parts.join(" - ")
        }
      }

      Controls.Label {
        id: lastCheckLabel
        visible: main.lastCheckTime !== ""
        text: main.lastCheckOffline ? i18n("Last online check: %1", main.lastCheckTime) : i18n("Last check: %1", main.lastCheckTime)
        textFormat: Text.PlainText
        color: Kirigami.Theme.disabledTextColor
        font.pointSize: Kirigami.Theme.smallFont.pointSize

        HoverHandler {
          id: lastCheckHover
          enabled: lastCheckLabel.visible
        }

        PlasmaComponents.ToolTip {
          id: lastCheckToolTip
          parent: lastCheckLabel
          y: lastCheckLabel.height + Kirigami.Units.smallSpacing
          visible: lastCheckHover.hovered && text.length > 0
          textFormat: Text.PlainText
          text: (main.lastCheckTime !== "" && full.lastCheckFullText !== "")
            ? (main.lastCheckOffline
                ? i18n("Last online check: %1", full.lastCheckFullText)
                : i18n("Last check: %1", full.lastCheckFullText))
            : ""
        }
      }
    }

    RowLayout {
      Layout.alignment: Qt.AlignRight
      spacing: 0

      PlasmaComponents.BusyIndicator {
        id: busyIndicatorUpdatingAll
        Layout.preferredHeight: Kirigami.Units.iconSizes.medium
        Layout.preferredWidth: Kirigami.Units.iconSizes.medium
        visible: main.isUpdatingAll
        PlasmaComponents.ToolTip {
          text: i18n("Installing updates…")
        }
      }

      PlasmaComponents.ToolButton {
        id: cancelUpdateIcon
        Layout.preferredHeight: Kirigami.Units.iconSizes.medium
        icon.name: "dialog-cancel"
        display: PlasmaComponents.AbstractButton.IconOnly
        text: i18n("Cancel update")
        visible: main.isInstalling || main.isOnUpdate
        onClicked: {
          if (full.hasActiveTerminalUpdate) {
            full.pendingTerminalCancelConfirm = true
          } else {
            main.abortUpdate()
          }
        }
        PlasmaComponents.ToolTip {
          text: full.hasActiveTerminalUpdate ? i18n("Cancel terminal update (confirmation required)") : i18n("Abort running update process")
        }
      }

      PlasmaComponents.ToolButton {
        id: updateIcon
        Layout.preferredHeight: Kirigami.Units.iconSizes.medium
        icon.name: "install-symbolic"
        display: PlasmaComponents.AbstractButton.IconOnly
        text: i18n("Install all updates")
        enabled: main.canUpdateAll()
        onClicked: updateAll()
        visible: !main.isInstalling && !main.isUpdatingAll && full.hasInstallablePackages && !full.isBlockingUpdateError
        PlasmaComponents.ToolTip {
          text: (main.isPkgManagerBusy && (parseInt(main.tApt, 10) || 0) > 0) ? i18n("Package manager is currently in use by another process.") : (main.isInstalling ? i18n("An update is already in progress.") : parent.text)
        }
      }

      PlasmaComponents.BusyIndicator {
        id: busyIndicatorCheckUpdatesIcon
        visible: main.isChecking
      }

      PlasmaComponents.ToolButton {
        id: checkUpdatesIcon
        Layout.preferredHeight: Kirigami.Units.iconSizes.medium
        icon.name: "view-refresh-symbolic"
        display: PlasmaComponents.AbstractButton.IconOnly
        text: i18n("Refresh list")
        visible: !main.isChecking
        enabled: !main.isChecking && !main.isInstalling
        onClicked: refresh()
        PlasmaComponents.ToolTip {
          text: parent.text
        }
      }
    }
  }

  Rectangle {
    id: headerSeparator
    anchors.top: header.bottom
    width: parent.width
    height: 1
    color: Kirigami.Theme.textColor
    opacity: 0.25
    visible: true
  }

  Column {
    id: bannerColumn
    anchors.top: headerSeparator.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    spacing: 0

    Components.DismissibleMessage {
      id: confirmTerminalCancelMsg
      width: parent.width
      visible: full.pendingTerminalCancelConfirm && full.hasActiveTerminalUpdate
      type: Kirigami.MessageType.Warning
      onDismissRequested: full.pendingTerminalCancelConfirm = false
      text: i18n("Close the active update terminal and abort tracking? Interrupting an ongoing package transaction can leave packages half-configured.")
      actions: [
        Kirigami.Action {
          text: i18n("Terminate Terminal")
          icon.name: "dialog-cancel"
          onTriggered: {
            full.pendingTerminalCancelConfirm = false
            main.abortUpdate()
          }
        },
        Kirigami.Action {
          text: i18n("Keep Running")
          icon.name: "dialog-ok"
          onTriggered: full.pendingTerminalCancelConfirm = false
        }
      ]
    }

    Components.DismissibleMessage {
      id: longRunningUpdateMsg
      width: parent.width
      visible: Boolean(main.silentUpdateLongRunning) && Boolean(main.hasActiveSilentUpdate) && !Boolean(main.dismissedLongRunningMsg)
      type: Kirigami.MessageType.Warning
      onDismissRequested: main.dismissedLongRunningMsg = true
      text: i18n("Background update is still running (over 10 minutes). Wait for it to finish before restarting or closing.")
    }

    Components.DismissibleMessage {
      id: releaseUpgradeMsg
      width: parent.width
      visible: !CmdBuilder.isDebianFamilyNonUbuntu(main.osId, main.osIdLike) && main.releaseUpgradeAvailable && !main.dismissedReleaseUpgradeMsg
      type: Kirigami.MessageType.Information
      onDismissRequested: main.dismissedReleaseUpgradeMsg = true
      text: main.releaseUpgradeVersion !== "" ? i18n("Upgrade Available: Ubuntu %1", main.releaseUpgradeVersion) : i18n("Distribution upgrade available")
      actions: [
        Kirigami.Action {
          text: i18n("Open in Terminal")
          icon.name: "utilities-terminal"
          onTriggered: {
            var baseTerm = CmdBuilder.ensureShellDashC(plasmoid.configuration.termCmd)
            if (!baseTerm) {
              updater.sendNotify(i18n("Update Error"), i18n("No terminal command is configured."), "dialog-error", "critical")
              return
            }
            var closePrompt = i18n("Press Enter to close...")
            var innerScript = "sudo do-release-upgrade; echo ''; echo '" + updater.bashEscape(closePrompt) + "'; read -r"
            var fullTermCmd = baseTerm + " '" + updater.bashEscape(innerScript) + "'"
            if (typeof main.execTaggedJob === "function") {
              main.execTaggedJob(fullTermCmd, "helper", "release-upgrade")
            } else {
              cmd.exec(fullTermCmd)
            }
          }
        }
      ]
    }

    Components.DismissibleMessage {
      id: rebootMsg
      width: parent.width
      visible: full.rebootRequired && !main.dismissedRebootMsg
      type: Kirigami.MessageType.Warning
      onDismissRequested: main.dismissedRebootMsg = true
      text: i18n("A system restart is required to complete updates.")
      actions: [
        Kirigami.Action {
          text: i18n("Restart...")
          icon.name: "system-reboot"
          onTriggered: updater.promptReboot()
        }
      ]
    }

    Components.DismissibleMessage {
      id: busyLockMsg
      width: parent.width
      visible: main.isPkgManagerBusy && ((parseInt(main.tApt, 10) || 0) > 0 || main.lockBlockedUpdate) && !main.dismissedBusyLockMsg
      type: Kirigami.MessageType.Information
      onDismissRequested: main.dismissedBusyLockMsg = true
      text: i18n("Package manager is currently in use by another process.")
    }

    Components.DismissibleMessage {
      id: offlineMsg
      width: parent.width
      visible: main.lastCheckOffline && packageListModel.count > 0 && !main.dismissedOfflineMsg
      type: Kirigami.MessageType.Warning
      onDismissRequested: main.dismissedOfflineMsg = true
      text: i18n("Offline: displaying cached updates without verifying remote repositories.")
    }

    Components.DismissibleMessage {
      id: staleIndexMsg
      width: parent.width
      visible: !main.lastCheckOffline && main.aptIndexStale && !main.dismissedStaleIndexMsg
      type: Kirigami.MessageType.Information
      onDismissRequested: main.dismissedStaleIndexMsg = true
      text: i18n("Local APT package index is %1 days old. Run a refresh when online.", main.aptIndexAgeDays)
    }

    Rectangle {
      id: partialErrorBox
      width: parent.width
      visible: full.hasAnyError && packageListModel.count > 0 && !main.dismissedErrorMsg
      implicitHeight: partialErrorRow.implicitHeight + Kirigami.Units.smallSpacing * 2
      color: Qt.alpha(Kirigami.Theme.negativeBackgroundColor, 0.35)
      border.width: 1
      border.color: Kirigami.Theme.negativeTextColor
      radius: Kirigami.Units.smallSpacing

      RowLayout {
        id: partialErrorRow
        anchors.fill: parent
        anchors.margins: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing

        Kirigami.Icon {
          source: "dialog-warning"
          Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
          Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
        }

        Controls.Label {
          Layout.fillWidth: true
          text: full.errorMessage || i18n("One or more package sources failed to update.")
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
        }

        Components.DismissButton {
          onClicked: main.dismissedErrorMsg = true
        }
      }
    }
  }

  Item {
    id: contentArea
    anchors.top: bannerColumn.bottom
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: parent.right
  }

  Kirigami.ScrollablePage {
    id: scrollView
    visible: (packageList !== "" || (!main.isChecking && !main.isInstalling)) && packageListModel.count > 0
    background: Rectangle {
      anchors.fill: parent
      color: "transparent"
    }
    anchors.fill: contentArea
    leftPadding: Kirigami.Units.smallSpacing
    rightPadding: Kirigami.Units.smallSpacing

    ColumnLayout {
      id: listContainer
      spacing: Kirigami.Units.largeSpacing
      Layout.fillWidth: true

      ColumnLayout {
        id: flatView
        visible: !full.shouldGroup
        Layout.fillWidth: true
        spacing: 0
        Repeater {
          model: (!full.shouldGroup && full.isPrewarmed) ? packageListModel : null
          delegate: Components.ListItem {
            Layout.fillWidth: true
          }
        }
      }

      ColumnLayout {
        id: groupedView
        visible: full.shouldGroup
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing

        ColumnLayout {
          id: aptGroupCard
          visible: aptListModel.count > 0
          Layout.fillWidth: true
          spacing: Kirigami.Units.smallSpacing

          property bool isExpanded: false

          Item {
            Layout.fillWidth: true
            implicitHeight: aptHeaderRow.implicitHeight + Kirigami.Units.smallSpacing * 2

            Rectangle {
              anchors.fill: parent
              radius: Kirigami.Units.smallSpacing
              color: Kirigami.Theme.highlightColor
              opacity: 0.15
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: aptGroupCard.isExpanded = !aptGroupCard.isExpanded
            }

            RowLayout {
              id: aptHeaderRow
              anchors.fill: parent
              anchors.leftMargin: Kirigami.Units.smallSpacing
              anchors.rightMargin: Kirigami.Units.smallSpacing
              spacing: 8

              Kirigami.Icon {
                source: aptGroupCard.isExpanded ? "arrow-down" : "arrow-right"
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: implicitWidth
              }

              Kirigami.Icon {
                source: Qt.resolvedUrl("../assets/apt.svg")
                implicitWidth: Kirigami.Units.iconSizes.smallMedium
                implicitHeight: implicitWidth
              }

              Controls.Label {
                text: i18n("APT (%1)", aptListModel.count)
                font.bold: true
              }

              Item { Layout.fillWidth: true }

              PlasmaComponents.BusyIndicator {
                id: aptBusyIndicator
                Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                visible: !main.isUpdatingAll && main.isRepoBusy("apt")
                running: visible
              }

              PlasmaComponents.ToolButton {
                icon.name: "internet-services-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: i18n("Repository Home")
                onClicked: Qt.openUrlExternally(CmdBuilder.isDebianFamilyNonUbuntu(main.osId, main.osIdLike) ? "https://packages.debian.org" : "https://packages.ubuntu.com")
                PlasmaComponents.ToolTip {
                  text: i18n("Open APT repository website")
                }
              }

              PlasmaComponents.ToolButton {
                icon.name: "install-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: i18n("Install APT updates")
                enabled: main.canUpdate("apt")
                onClicked: updater.launchGroupUpdate("apt")
                PlasmaComponents.ToolTip {
                  text: main.isPkgManagerBusy ? i18n("Package manager is currently in use by another process.") : (main.isRepoBusy("apt") ? i18n("An update is already in progress.") : i18n("Install all APT updates"))
                }
              }
            }
          }

          ColumnLayout {
            Layout.fillWidth: true
            visible: aptGroupCard.isExpanded
            spacing: 0
            Repeater {
              model: (aptGroupCard.isExpanded && full.isPrewarmed) ? aptListModel : null
              delegate: Components.ListItem {
                Layout.fillWidth: true
              }
            }
          }
        }

        ColumnLayout {
          id: snapGroupCard
          visible: main.enableSnapUpdates && main.hasSnap && snapListModel.count > 0
          Layout.fillWidth: true
          spacing: Kirigami.Units.smallSpacing

          property bool isExpanded: false

          Item {
            Layout.fillWidth: true
            implicitHeight: snapHeaderRow.implicitHeight + Kirigami.Units.smallSpacing * 2

            Rectangle {
              anchors.fill: parent
              radius: Kirigami.Units.smallSpacing
              color: Kirigami.Theme.highlightColor
              opacity: 0.15
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: snapGroupCard.isExpanded = !snapGroupCard.isExpanded
            }

            RowLayout {
              id: snapHeaderRow
              anchors.fill: parent
              anchors.leftMargin: Kirigami.Units.smallSpacing
              anchors.rightMargin: Kirigami.Units.smallSpacing
              spacing: 8

              Kirigami.Icon {
                source: snapGroupCard.isExpanded ? "arrow-down" : "arrow-right"
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: implicitWidth
              }

              Kirigami.Icon {
                source: Qt.resolvedUrl("../assets/snap.svg")
                implicitWidth: Kirigami.Units.iconSizes.smallMedium
                implicitHeight: implicitWidth
              }

              Controls.Label {
                text: i18n("Snap (%1)", snapListModel.count)
                font.bold: true
              }

              Item { Layout.fillWidth: true }

              PlasmaComponents.BusyIndicator {
                id: snapBusyIndicator
                Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                visible: !main.isUpdatingAll && main.isRepoBusy("snap")
                running: visible
              }

              PlasmaComponents.ToolButton {
                icon.name: "internet-services-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: i18n("Repository Home")
                onClicked: Qt.openUrlExternally("https://snapcraft.io/store")
                PlasmaComponents.ToolTip {
                  text: i18n("Open Snapcraft store")
                }
              }

              PlasmaComponents.ToolButton {
                icon.name: "install-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: i18n("Install Snap updates")
                enabled: main.canUpdate("snap")
                onClicked: updater.launchGroupUpdate("snap")
                PlasmaComponents.ToolTip {
                  text: main.isRepoBusy("snap") ? i18n("An update is already in progress.") : i18n("Install all Snap updates")
                }
              }
            }
          }

          ColumnLayout {
            Layout.fillWidth: true
            visible: snapGroupCard.isExpanded
            spacing: 0
            Repeater {
              model: (snapGroupCard.isExpanded && full.isPrewarmed) ? snapListModel : null
              delegate: Components.ListItem {
                Layout.fillWidth: true
              }
            }
          }
        }

        ColumnLayout {
          id: flatpakGroupCard
          visible: main.enableFlatpakUpdates && main.hasFlatpak && flatpakListModel.count > 0
          Layout.fillWidth: true
          spacing: Kirigami.Units.smallSpacing

          property bool isExpanded: false

          Item {
            Layout.fillWidth: true
            implicitHeight: flatpakHeaderRow.implicitHeight + Kirigami.Units.smallSpacing * 2

            Rectangle {
              anchors.fill: parent
              radius: Kirigami.Units.smallSpacing
              color: Kirigami.Theme.highlightColor
              opacity: 0.15
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: flatpakGroupCard.isExpanded = !flatpakGroupCard.isExpanded
            }

            RowLayout {
              id: flatpakHeaderRow
              anchors.fill: parent
              anchors.leftMargin: Kirigami.Units.smallSpacing
              anchors.rightMargin: Kirigami.Units.smallSpacing
              spacing: 8

              Kirigami.Icon {
                source: flatpakGroupCard.isExpanded ? "arrow-down" : "arrow-right"
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: implicitWidth
              }

              Kirigami.Icon {
                source: Qt.resolvedUrl("../assets/flatpak.svg")
                implicitWidth: Kirigami.Units.iconSizes.smallMedium
                implicitHeight: implicitWidth
              }

              Controls.Label {
                text: i18n("Flatpak (%1)", flatpakListModel.count)
                font.bold: true
              }

              Item { Layout.fillWidth: true }

              PlasmaComponents.BusyIndicator {
                id: flatpakBusyIndicator
                Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                visible: !main.isUpdatingAll && main.isRepoBusy("flatpak")
                running: visible
              }

              PlasmaComponents.ToolButton {
                icon.name: "internet-services-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: i18n("Repository Home")
                onClicked: Qt.openUrlExternally("https://flathub.org")
                PlasmaComponents.ToolTip {
                  text: i18n("Open Flathub website")
                }
              }

              PlasmaComponents.ToolButton {
                icon.name: "install-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: i18n("Install Flatpak updates")
                enabled: main.canUpdate("flatpak")
                onClicked: updater.launchGroupUpdate("flatpak")
                PlasmaComponents.ToolTip {
                  text: main.isRepoBusy("flatpak") ? i18n("An update is already in progress.") : i18n("Install all Flatpak updates")
                }
              }
            }
          }

          ColumnLayout {
            Layout.fillWidth: true
            visible: flatpakGroupCard.isExpanded
            spacing: 0
            Repeater {
              model: (flatpakGroupCard.isExpanded && full.isPrewarmed) ? flatpakListModel : null
              delegate: Components.ListItem {
                Layout.fillWidth: true
              }
            }
          }
        }

        ColumnLayout {
          id: fwupdGroupCard
          visible: full.fwupdEnabled && fwupdListModel.count > 0
          Layout.fillWidth: true
          spacing: Kirigami.Units.smallSpacing

          property bool isExpanded: false

          Item {
            Layout.fillWidth: true
            implicitHeight: fwupdHeaderRow.implicitHeight + Kirigami.Units.smallSpacing * 2

            Rectangle {
              anchors.fill: parent
              radius: Kirigami.Units.smallSpacing
              color: Kirigami.Theme.neutralTextColor
              opacity: 0.15
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: fwupdGroupCard.isExpanded = !fwupdGroupCard.isExpanded
            }

            RowLayout {
              id: fwupdHeaderRow
              anchors.fill: parent
              anchors.leftMargin: Kirigami.Units.smallSpacing
              anchors.rightMargin: Kirigami.Units.smallSpacing
              spacing: 8

              Kirigami.Icon {
                source: fwupdGroupCard.isExpanded ? "arrow-down" : "arrow-right"
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: implicitWidth
              }

              Kirigami.Icon {
                source: "cpu"
                implicitWidth: Kirigami.Units.iconSizes.smallMedium
                implicitHeight: implicitWidth
              }

              Controls.Label {
                text: i18n("Firmware (%1)", fwupdListModel.count)
                font.bold: true
              }

              Item { Layout.fillWidth: true }

              PlasmaComponents.ToolButton {
                icon.name: "internet-services-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: i18n("Repository Home")
                onClicked: Qt.openUrlExternally("https://fwupd.org")
                PlasmaComponents.ToolTip {
                  text: i18n("Open LVFS firmware website")
                }
              }

              PlasmaComponents.ToolButton {
                id: fwupdDiscoverButton
                icon.name: "system-software-update"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: i18n("Open in Discover")
                onClicked: updater.launchFwupdGuidance(false)
                PlasmaComponents.ToolTip {
                  text: i18n("Open KDE Discover to install firmware updates (falls back to terminal)")
                }
              }

              PlasmaComponents.ToolButton {
                id: fwupdTerminalButton
                icon.name: "utilities-terminal"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: i18n("Open in Terminal")
                onClicked: updater.launchFwupdGuidance(true)
                PlasmaComponents.ToolTip {
                  text: i18n("Show firmware update details in terminal")
                }
              }
            }
          }

          ColumnLayout {
            Layout.fillWidth: true
            visible: fwupdGroupCard.isExpanded
            spacing: 0

            Controls.Label {
              Layout.fillWidth: true
              Layout.leftMargin: Kirigami.Units.smallSpacing
              Layout.rightMargin: Kirigami.Units.smallSpacing
              Layout.bottomMargin: Kirigami.Units.smallSpacing
              text: i18n("Read-only: install firmware via KDE Discover or terminal (fwupdmgr).")
              color: Kirigami.Theme.disabledTextColor
              font.pointSize: Kirigami.Theme.smallFont.pointSize
              wrapMode: Text.Wrap
            }

            Repeater {
              model: (fwupdGroupCard.isExpanded && full.isPrewarmed) ? fwupdListModel : null
              delegate: Components.ListItem {
                Layout.fillWidth: true
              }
            }
          }
        }
      }
    }
  }

  PlasmaExtras.PlaceholderMessage {
    id: waitingCheckLabel
    text: i18n("Waiting for update check…")
    anchors.centerIn: contentArea
    visible: (!main.hasCheckedOnce || main.isStartupDelaying) && !main.lastCheckOffline && !main.isChecking && !Boolean(main.isRetrying) && !main.isInstalling && !main.hasUpdate() && (packageList === "" || packageListModel.count === 0) && !full.hasAnyError
  }

  PlasmaExtras.PlaceholderMessage {
    id: offlinePlaceholderLabel
    text: i18n("Offline — unable to check for updates")
    anchors.centerIn: contentArea
    visible: main.lastCheckOffline && !main.isChecking && !Boolean(main.isRetrying) && !main.isInstalling && !main.hasUpdate() && (packageList === "" || packageListModel.count === 0) && !full.hasAnyError
  }

  PlasmaExtras.PlaceholderMessage {
    id: upToDateLabel
    text: i18n("You're up-to-date !")
    anchors.centerIn: contentArea
    visible: main.hasCheckedOnce && !main.lastCheckOffline && !main.isStartupDelaying && !main.isChecking && !Boolean(main.isRetrying) && !main.isInstalling && !main.hasUpdate() && (packageList === "" || packageListModel.count === 0) && !full.hasAnyError
  }

  Controls.Label {
    id: errorLabel
    width: Math.max(100, contentArea.width - (Kirigami.Units.largeSpacing * 2))
    text: i18n("Something went wrong:\n%1", full.errorMessage || i18n("Check log for details."))
    textFormat: Text.PlainText
    anchors.centerIn: contentArea
    visible: full.hasAnyError && packageListModel.count === 0
    wrapMode: Text.Wrap
    horizontalAlignment: Text.AlignHCenter
  }

  ColumnLayout {
    id: centralLoadingCol
    anchors.centerIn: contentArea
    spacing: Kirigami.Units.smallSpacing
    visible: (packageList === "" || packageListModel.count === 0) && (main.isChecking || main.isInstalling || Boolean(main.isRetrying)) && !full.hasAnyError

    PlasmaComponents.BusyIndicator {
      Layout.alignment: Qt.AlignHCenter
      running: centralLoadingCol.visible
    }

    Controls.Label {
      Layout.alignment: Qt.AlignHCenter
      text: main.isInstalling ? i18n("Installing updates…") : (Boolean(main.isRetrying) ? i18n("Retrying failed check…") : i18n("Checking for updates…"))
      color: Kirigami.Theme.disabledTextColor
    }
  }
}
