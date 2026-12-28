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
  readonly property bool aptCheckFailed: Boolean(main.checkErrors && main.checkErrors["apt"])
  readonly property bool snapCheckFailed: Boolean(main.enableSnapUpdates && main.hasSnap && main.checkErrors && main.checkErrors["snap"])
  readonly property bool flatpakCheckFailed: Boolean(main.enableFlatpakUpdates && main.hasFlatpak && main.checkErrors && main.checkErrors["flatpak"])
  readonly property bool fwupdCheckFailed: Boolean(full.fwupdEnabled && main.checkErrors && main.checkErrors["fwupd"])
  readonly property bool hasAnyRepoCheckError: Boolean(aptCheckFailed || snapCheckFailed || flatpakCheckFailed || fwupdCheckFailed)
  readonly property bool allSourcesCheckFailed: {
    if (main.connectivityError) return true
    if (!aptCheckFailed) return false
    if (main.enableSnapUpdates && main.hasSnap && !snapCheckFailed) return false
    if (main.enableFlatpakUpdates && main.hasFlatpak && !flatpakCheckFailed) return false
    if (full.fwupdEnabled && !fwupdCheckFailed) return false
    return true
  }
  readonly property var failedCheckSourceNames: {
    var names = []
    if (full.aptCheckFailed) names.push("APT")
    if (full.snapCheckFailed) names.push("Snap")
    if (full.flatpakCheckFailed) names.push("Flatpak")
    if (full.fwupdCheckFailed) names.push(i18n("Firmware"))
    return names
  }
  readonly property bool hasHealthyInstallablePackages:
    ((!full.aptCheckFailed ? aptListModel.count : 0) +
     (!full.snapCheckFailed ? snapListModel.count : 0) +
     (!full.flatpakCheckFailed ? flatpakListModel.count : 0)) > 0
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
  readonly property bool isLoadingEmptyBody: Boolean(main.isChecking || main.isInstalling || Boolean(main.isRetrying))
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
  property bool rebootRequired: main.rebootRequired

  function repoCheckErrorMessage(repo) {
    if (main.checkErrorMessages && main.checkErrorMessages[repo]) {
      return String(main.checkErrorMessages[repo])
    }
    return i18n("Update check failed for this source. Refresh to retry.")
  }

  readonly property string headerCheckErrorTooltip: {
    var lines = []
    if (full.aptCheckFailed) lines.push("APT: " + full.repoCheckErrorMessage("apt"))
    if (full.snapCheckFailed) lines.push("Snap: " + full.repoCheckErrorMessage("snap"))
    if (full.flatpakCheckFailed) lines.push("Flatpak: " + full.repoCheckErrorMessage("flatpak"))
    if (full.fwupdCheckFailed) lines.push(i18n("Firmware: %1", full.repoCheckErrorMessage("fwupd")))
    return lines.join("\n")
  }

  focus: true
  anchors.fill: parent

  function updateAll() {
    if (!onRefresh) {
      updater.launchUpdate()
    }
  }

  function refresh() {
    if (!onRefresh && !main.isInstalling && !main.isOnUpdate) main.refreshAll()
  }

  function shouldAutoExpand(card) {
    const adaptive = (typeof plasmoid !== "undefined" && plasmoid.configuration && plasmoid.configuration.adaptiveGrouping !== undefined)
      ? plasmoid.configuration.adaptiveGrouping
      : (full.adaptiveGrouping !== undefined ? full.adaptiveGrouping : true)
    const threshold = (typeof plasmoid !== "undefined" && plasmoid.configuration && plasmoid.configuration.adaptiveGroupingThreshold !== undefined)
      ? plasmoid.configuration.adaptiveGroupingThreshold
      : (full.adaptiveGroupingThreshold !== undefined ? full.adaptiveGroupingThreshold : 5)

    return Boolean(adaptive && !card.checkFailed && card.itemCount > 0 && card.itemCount <= threshold)
  }

  // keepUserChoice: a reloaded list leaves the groups alone that the user opened or closed.
  function applyAdaptiveGrouping(keepUserChoice) {
    for (const card of [aptGroupCard, snapGroupCard, flatpakGroupCard, fwupdGroupCard]) {
      if (keepUserChoice && card.userToggled && card.itemCount > 0) continue
      card.userToggled = false
      card.isExpanded = shouldAutoExpand(card)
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
      injectList(main.listApt, "apt")
    }
    if (main.enableSnapUpdates && main.hasSnap && main.listSnap) {
      combined += (combined ? "\n" : "") + main.listSnap
      injectList(main.listSnap, "snap")
    }
    if (main.enableFlatpakUpdates && main.hasFlatpak && main.listFlatpak) {
      combined += (combined ? "\n" : "") + main.listFlatpak
      injectList(main.listFlatpak, "flatpak")
    }
    if (full.fwupdEnabled && full.rawListFwupd) {
      combined += (combined ? "\n" : "") + full.rawListFwupd
      injectList(full.rawListFwupd, "fwupd")
    }
    full.packageList = combined
    applyAdaptiveGrouping(true)
  }

  Component.onCompleted: {
    full._ready = true
    reloadPackages()
  }

  function injectList(list: string, source: string) {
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
        repoType = parts[2] ? parts[2].trim() : source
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
        repoType = source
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

  component RepoGroupCard : ColumnLayout {
    id: card

    required property string repo
    property var listModel: null
    property bool checkFailed: false
    property string errorText: ""
    property var repoIcon: ""
    property string titleText: ""
    property string emptyTitleText: ""
    property color headerTint: Kirigami.Theme.highlightColor
    property string repoUrl: ""
    property string repoUrlTooltip: ""
    property string installButtonText: ""
    property string installButtonTooltip: ""
    property bool isFwupd: false
    property string subtitleText: ""
    property bool isExpanded: false
    property bool userToggled: false

    readonly property int itemCount: card.listModel ? card.listModel.count : 0
    readonly property bool showBody: card.isExpanded && card.itemCount > 0

    // 0 = collapsed, 1 = expanded; drives the body height and the arrow rotation. It animates only for header
    // clicks: programmatic changes (popup-close reset, list reloads, check failures) apply instantly.
    property bool animateToggle: false
    property real openFraction: card.showBody ? 1 : 0
    Behavior on openFraction {
      enabled: card.animateToggle
      NumberAnimation {
        duration: Kirigami.Units.longDuration
        easing.type: Easing.InOutQuad
      }
    }

    // Rows are created on expand, kept while the body closes, and released once it is fully shut.
    property bool bodyActive: false
    onShowBodyChanged: {
      if (card.showBody) {
        card.bodyActive = true
      } else if (card.openFraction <= 0) {
        card.bodyActive = false
      }
    }
    onOpenFractionChanged: if (card.openFraction <= 0 && !card.showBody) card.bodyActive = false

    // A recovered source gets the adaptive rule again; only this card, and never closing one the user opened.
    onCheckFailedChanged: {
      if (card.checkFailed) {
        card.userToggled = false
        card.isExpanded = false
      } else if (full.shouldAutoExpand(card)) {
        card.isExpanded = true
      }
    }

    function toggleExpanded() {
      if (card.itemCount <= 0) return
      card.userToggled = true
      card.animateToggle = true
      card.isExpanded = !card.isExpanded
      card.animateToggle = false
    }

    Layout.fillWidth: true
    spacing: 0

    Item {
      id: cardHeader
      Layout.fillWidth: true
      implicitHeight: headerRow.implicitHeight + Kirigami.Units.smallSpacing * 2

      activeFocusOnTab: card.itemCount > 0
      Keys.onSpacePressed: card.toggleExpanded()
      Keys.onReturnPressed: card.toggleExpanded()
      Keys.onEnterPressed: card.toggleExpanded()
      Accessible.role: Accessible.Button
      Accessible.name: groupTitle.text
      Accessible.description: card.checkFailed ? card.errorText : (card.isExpanded ? i18n("Expanded") : i18n("Collapsed"))
      Accessible.focusable: activeFocusOnTab
      Accessible.onPressAction: card.toggleExpanded()

      Rectangle {
        anchors.fill: parent
        radius: Kirigami.Units.smallSpacing
        color: card.checkFailed ? Kirigami.Theme.disabledTextColor : card.headerTint
        opacity: 0.15
      }

      Rectangle {
        anchors.fill: parent
        visible: cardHeader.activeFocus
        radius: Kirigami.Units.smallSpacing
        color: "transparent"
        border.width: 1
        border.color: Kirigami.Theme.focusColor
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: card.itemCount > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: card.toggleExpanded()
      }

      HoverHandler {
        id: cardHover
        enabled: card.checkFailed
      }

      PlasmaComponents.ToolTip {
        parent: cardHeader
        y: cardHeader.height + Kirigami.Units.smallSpacing
        visible: cardHover.hovered && card.checkFailed
        textFormat: Text.PlainText
        text: card.errorText
      }

      RowLayout {
        id: headerRow
        anchors.fill: parent
        anchors.leftMargin: Kirigami.Units.smallSpacing
        anchors.rightMargin: Kirigami.Units.smallSpacing
        spacing: 8

        Kirigami.Icon {
          readonly property bool showsWarning: card.checkFailed && card.itemCount === 0
          source: showsWarning ? "dialog-warning" : "arrow-right"
          rotation: showsWarning ? 0 : 90 * card.openFraction
          implicitWidth: Kirigami.Units.iconSizes.small
          implicitHeight: implicitWidth
          opacity: card.checkFailed ? 0.65 : 1.0
        }

        Kirigami.Icon {
          source: card.repoIcon
          implicitWidth: Kirigami.Units.iconSizes.smallMedium
          implicitHeight: implicitWidth
          opacity: card.checkFailed ? 0.55 : 1.0
        }

        Controls.Label {
          id: groupTitle
          Layout.fillWidth: true
          Layout.maximumWidth: Math.ceil(implicitWidth)
          elide: Text.ElideRight
          text: (card.checkFailed && card.itemCount === 0) ? card.emptyTitleText : card.titleText
          font.bold: true
          opacity: card.checkFailed ? 0.55 : 1.0
        }

        Controls.Label {
          visible: card.checkFailed
          Layout.fillWidth: true
          Layout.maximumWidth: Math.ceil(implicitWidth)
          elide: Text.ElideRight
          text: i18n("Unavailable")
          textFormat: Text.PlainText
          color: Kirigami.Theme.disabledTextColor
          font.pointSize: Kirigami.Theme.smallFont.pointSize
        }

        Item { Layout.fillWidth: true }

        PlasmaComponents.BusyIndicator {
          Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
          Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
          visible: !card.isFwupd && !main.isUpdatingAll && main.isRepoBusy(card.repo)
          running: visible
        }

        PlasmaComponents.ToolButton {
          icon.name: "internet-services-symbolic"
          display: PlasmaComponents.AbstractButton.IconOnly
          text: i18n("Repository Home")
          onClicked: Qt.openUrlExternally(card.repoUrl)
          PlasmaComponents.ToolTip {
            text: card.repoUrlTooltip
          }
        }

        PlasmaComponents.ToolButton {
          visible: !card.isFwupd
          icon.name: "install-symbolic"
          display: PlasmaComponents.AbstractButton.IconOnly
          text: card.installButtonText
          enabled: main.canUpdate(card.repo)
          onClicked: updater.launchGroupUpdate(card.repo)
          PlasmaComponents.ToolTip {
            textFormat: Text.PlainText
            text: card.checkFailed
              ? card.errorText
              : ((main.lastCheckOffline || main.connectivityError)
                  ? i18n("Offline: cannot install updates.")
                  : (main.isChecking
                      ? i18n("Checking for updates…")
                      : ((card.repo === "apt" && main.isPkgManagerBusy)
                          ? i18n("Package manager is currently in use by another process.")
                          : (main.isRepoBusy(card.repo) ? i18n("An update is already in progress.") : card.installButtonTooltip))))
          }
        }

        PlasmaComponents.ToolButton {
          visible: card.isFwupd
          icon.name: "system-software-update"
          display: PlasmaComponents.AbstractButton.IconOnly
          text: i18n("Open in Discover")
          enabled: !card.checkFailed
          onClicked: updater.launchFwupdGuidance(false)
          PlasmaComponents.ToolTip {
            textFormat: Text.PlainText
            text: card.checkFailed ? card.errorText : i18n("Open KDE Discover to install firmware updates (falls back to terminal)")
          }
        }

        PlasmaComponents.ToolButton {
          visible: card.isFwupd
          icon.name: "utilities-terminal"
          display: PlasmaComponents.AbstractButton.IconOnly
          text: i18n("Open in Terminal")
          enabled: !card.checkFailed
          onClicked: updater.launchFwupdGuidance(true)
          PlasmaComponents.ToolTip {
            textFormat: Text.PlainText
            text: card.checkFailed ? card.errorText : i18n("Show firmware update details in terminal")
          }
        }
      }
    }

    // Height follows the live body height scaled by openFraction, so it stays correct while rows are laid out.
    // The header gap sits inside the clip so it opens and closes with the body instead of jumping.
    Item {
      id: bodyClip
      Layout.fillWidth: true
      implicitHeight: Math.ceil((bodyColumn.implicitHeight + Kirigami.Units.smallSpacing) * card.openFraction)
      visible: card.showBody || card.openFraction > 0
      clip: card.openFraction < 1

      ColumnLayout {
        id: bodyColumn
        y: Kirigami.Units.smallSpacing
        width: parent.width
        spacing: 0

        Controls.Label {
          visible: card.subtitleText !== ""
          Layout.fillWidth: true
          Layout.leftMargin: Kirigami.Units.smallSpacing
          Layout.rightMargin: Kirigami.Units.smallSpacing
          Layout.bottomMargin: Kirigami.Units.smallSpacing
          text: card.subtitleText
          color: Kirigami.Theme.disabledTextColor
          font.pointSize: Kirigami.Theme.smallFont.pointSize
          wrapMode: Text.Wrap
        }

        Repeater {
          model: (card.bodyActive && full.isPrewarmed) ? card.listModel : null
          delegate: Components.ListItem {
            Layout.fillWidth: true
          }
        }
      }
    }
  }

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
    // Every popup open starts from the default group state (adaptive rule, or all collapsed). Applied on close,
    // without animation, so the popup reopens already laid out and the rows of closed groups are released.
    function onExpandedChanged() {
      if (!main.expanded) full.applyAdaptiveGrouping()
    }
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
        id: headerSummaryLabel
        Layout.fillWidth: true
        Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        textFormat: Text.StyledText
        text: {
          const apt = parseInt(full.totalApt, 10) || 0
          const snap = parseInt(full.totalSnap, 10) || 0
          const flatpak = parseInt(full.totalFlatpak, 10) || 0
          const fwupd = parseInt(full.totalFwupd, 10) || 0
          const mutedColor = CmdBuilder.escapeNotifyHtml(Kirigami.Theme.disabledTextColor)
          const fmt = function (label, failed) {
            const safe = CmdBuilder.escapeNotifyHtml(label)
            return failed ? ('<font color="' + mutedColor + '">' + safe + '</font>') : safe
          }
          var parts = []
          parts.push(fmt("APT: " + (full.aptCheckFailed ? "!" : apt), full.aptCheckFailed))
          if (main.enableSnapUpdates && main.hasSnap) {
            parts.push(fmt("Snap: " + (full.snapCheckFailed ? "!" : snap), full.snapCheckFailed))
          }
          if (main.enableFlatpakUpdates && main.hasFlatpak) {
            parts.push(fmt("Flatpak: " + (full.flatpakCheckFailed ? "!" : flatpak), full.flatpakCheckFailed))
          }
          if (full.fwupdEnabled) {
            parts.push(fmt(i18n("Firmware: %1", full.fwupdCheckFailed ? "!" : fwupd), full.fwupdCheckFailed))
          }
          return parts.join(" - ")
        }

        HoverHandler {
          id: headerSummaryHover
          enabled: full.hasAnyRepoCheckError
        }

        PlasmaComponents.ToolTip {
          id: headerSummaryToolTip
          parent: headerSummaryLabel
          y: headerSummaryLabel.height + Kirigami.Units.smallSpacing
          visible: headerSummaryHover.hovered && text.length > 0
          textFormat: Text.PlainText
          text: full.headerCheckErrorTooltip
        }
      }

      Controls.Label {
        id: lastCheckLabel
        Layout.fillWidth: true
        elide: Text.ElideRight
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
        visible: !main.isInstalling && !main.isUpdatingAll && full.hasHealthyInstallablePackages && !main.connectivityError && !main.lastCheckOffline
        PlasmaComponents.ToolTip {
          text: (main.isPkgManagerBusy && !full.aptCheckFailed && (parseInt(main.tApt, 10) || 0) > 0)
            ? i18n("Package manager is currently in use by another process.")
            : (main.isInstalling
                ? i18n("An update is already in progress.")
                : (full.hasAnyRepoCheckError ? i18n("Install available updates (failed sources skipped)") : updateIcon.text))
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

  // Banners never take more than half of the popup, so the package list stays reachable; the rest scrolls.
  Flickable {
    id: bannerArea
    anchors.top: headerSeparator.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    height: Math.min(contentHeight, Math.floor(full.height / 2))
    contentWidth: width
    contentHeight: bannerColumn.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    interactive: contentHeight > height
    clip: interactive
    Controls.ScrollBar.vertical: Controls.ScrollBar {}

    Column {
      id: bannerColumn
      width: bannerArea.width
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
            onTriggered: updater.launchReleaseUpgrade()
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
        visible: full.hasAnyError && !main.dismissedErrorMsg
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
            source: full.allSourcesCheckFailed ? "dialog-error" : "dialog-warning"
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
          }

          Controls.Label {
            Layout.fillWidth: true
            id: partialErrorLabel
            text: full.errorMessage || i18n("One or more package sources failed to update.")
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 6
            elide: Text.ElideRight

            HoverHandler {
              id: partialErrorHover
              enabled: partialErrorLabel.truncated
            }

            PlasmaComponents.ToolTip {
              visible: partialErrorHover.hovered
              textFormat: Text.PlainText
              text: partialErrorLabel.text
            }
          }

          Components.DismissButton {
            onClicked: main.dismissedErrorMsg = true
          }
        }
      }
    }
  }

  Item {
    id: contentArea
    anchors.top: bannerArea.bottom
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: parent.right
  }

  Kirigami.ScrollablePage {
    id: scrollView
    visible: packageListModel.count > 0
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

        Controls.Label {
          id: flatUnavailableLabel
          visible: full.hasAnyRepoCheckError
          Layout.fillWidth: true
          Layout.topMargin: Kirigami.Units.smallSpacing
          text: i18n("Unavailable: %1", full.failedCheckSourceNames.join(", "))
          textFormat: Text.PlainText
          color: Kirigami.Theme.disabledTextColor
          font.pointSize: Kirigami.Theme.smallFont.pointSize
          wrapMode: Text.Wrap
        }
      }

      ColumnLayout {
        id: groupedView
        visible: full.shouldGroup
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing

        RepoGroupCard {
          id: aptGroupCard
          repo: "apt"
          listModel: aptListModel
          visible: aptListModel.count > 0 || full.aptCheckFailed
          checkFailed: full.aptCheckFailed
          errorText: full.repoCheckErrorMessage("apt")
          repoIcon: Qt.resolvedUrl("../assets/apt.svg")
          titleText: i18n("APT (%1)", aptListModel.count)
          emptyTitleText: "APT"
          repoUrl: CmdBuilder.isDebianFamilyNonUbuntu(main.osId, main.osIdLike) ? "https://packages.debian.org" : "https://packages.ubuntu.com"
          repoUrlTooltip: i18n("Open APT repository website")
          installButtonText: i18n("Install APT updates")
          installButtonTooltip: i18n("Install all APT updates")
        }

        RepoGroupCard {
          id: snapGroupCard
          repo: "snap"
          listModel: snapListModel
          visible: main.enableSnapUpdates && main.hasSnap && (snapListModel.count > 0 || full.snapCheckFailed)
          checkFailed: full.snapCheckFailed
          errorText: full.repoCheckErrorMessage("snap")
          repoIcon: Qt.resolvedUrl("../assets/snap.svg")
          titleText: i18n("Snap (%1)", snapListModel.count)
          emptyTitleText: "Snap"
          repoUrl: "https://snapcraft.io/store"
          repoUrlTooltip: i18n("Open Snapcraft store")
          installButtonText: i18n("Install Snap updates")
          installButtonTooltip: i18n("Install all Snap updates")
        }

        RepoGroupCard {
          id: flatpakGroupCard
          repo: "flatpak"
          listModel: flatpakListModel
          visible: main.enableFlatpakUpdates && main.hasFlatpak && (flatpakListModel.count > 0 || full.flatpakCheckFailed)
          checkFailed: full.flatpakCheckFailed
          errorText: full.repoCheckErrorMessage("flatpak")
          repoIcon: Qt.resolvedUrl("../assets/flatpak.svg")
          titleText: i18n("Flatpak (%1)", flatpakListModel.count)
          emptyTitleText: "Flatpak"
          repoUrl: "https://flathub.org"
          repoUrlTooltip: i18n("Open Flathub website")
          installButtonText: i18n("Install Flatpak updates")
          installButtonTooltip: i18n("Install all Flatpak updates")
        }

        RepoGroupCard {
          id: fwupdGroupCard
          repo: "fwupd"
          listModel: fwupdListModel
          visible: full.fwupdEnabled && (fwupdListModel.count > 0 || full.fwupdCheckFailed)
          checkFailed: full.fwupdCheckFailed
          errorText: full.repoCheckErrorMessage("fwupd")
          repoIcon: "cpu"
          titleText: i18n("Firmware (%1)", fwupdListModel.count)
          emptyTitleText: i18n("Firmware")
          headerTint: Kirigami.Theme.neutralTextColor
          repoUrl: "https://fwupd.org"
          repoUrlTooltip: i18n("Open LVFS firmware website")
          isFwupd: true
          subtitleText: i18n("Read-only: install firmware via KDE Discover or terminal (fwupdmgr).")
        }
      }
    }
  }

  PlasmaExtras.PlaceholderMessage {
    id: waitingCheckLabel
    width: Math.max(100, contentArea.width - (Kirigami.Units.largeSpacing * 4))
    text: i18n("Waiting for update check…")
    anchors.centerIn: contentArea
    visible: packageListModel.count === 0 && !full.isLoadingEmptyBody && !main.lastCheckOffline && !full.allSourcesCheckFailed && (!main.hasCheckedOnce || main.isStartupDelaying)
  }

  PlasmaExtras.PlaceholderMessage {
    id: offlinePlaceholderLabel
    width: Math.max(100, contentArea.width - (Kirigami.Units.largeSpacing * 4))
    text: i18n("Offline — unable to check for updates")
    anchors.centerIn: contentArea
    visible: packageListModel.count === 0 && !full.isLoadingEmptyBody && main.lastCheckOffline
  }

  PlasmaExtras.PlaceholderMessage {
    id: unavailableCheckLabel
    width: Math.max(100, contentArea.width - (Kirigami.Units.largeSpacing * 4))
    iconName: "dialog-error"
    text: i18n("Unable to check for updates")
    explanation: i18n("Refresh to try again.")
    anchors.centerIn: contentArea
    visible: packageListModel.count === 0 && !full.isLoadingEmptyBody && !main.lastCheckOffline && full.allSourcesCheckFailed
  }

  PlasmaExtras.PlaceholderMessage {
    id: upToDateLabel
    width: Math.max(100, contentArea.width - (Kirigami.Units.largeSpacing * 4))
    text: full.hasAnyRepoCheckError ? i18n("Other sources are up-to-date") : i18n("You're up-to-date !")
    explanation: full.hasAnyRepoCheckError ? i18n("Unavailable: %1", full.failedCheckSourceNames.join(", ")) : ""
    anchors.centerIn: contentArea
    visible: packageListModel.count === 0 && !full.isLoadingEmptyBody && !main.lastCheckOffline && !full.allSourcesCheckFailed && main.hasCheckedOnce && !main.isStartupDelaying
  }

  ColumnLayout {
    id: centralLoadingCol
    anchors.centerIn: contentArea
    spacing: Kirigami.Units.smallSpacing
    visible: packageListModel.count === 0 && full.isLoadingEmptyBody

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
