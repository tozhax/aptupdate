import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls

import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

import "../../service/CommandBuilder.js" as CmdBuilder

PlasmaComponents.ItemDelegate {
    id: listItem

    // index      = index of the element in the model
    // repo       = name of the repo
    // websiteUrl = URL to the package repository page
    // name       = package name
    // fv         = from version
    // tv         = to version
    // appId      = application ID (reverse-DNS for flatpak)

    required property string name
    required property string repo
    required property string fv
    required property string tv
    required property string branch
    required property string websiteUrl
    required property string appId

    readonly property var staleMetaInfo: (listItem.repo === "flatpak") ? CmdBuilder.parseFlatpakStaleMetadata(listItem.fv, listItem.tv) : null
    readonly property bool sourceCheckFailed: Boolean(main.checkErrors && main.checkErrors[listItem.repo])
    readonly property string sourceCheckErrorText: (main.checkErrorMessages && main.checkErrorMessages[listItem.repo])
        ? String(main.checkErrorMessages[listItem.repo])
        : i18n("Update check failed for this source. Refresh to retry.")

    HoverHandler {
        id: sourceCheckErrorHover
        enabled: listItem.sourceCheckFailed
    }

    PlasmaComponents.ToolTip {
        parent: listItem
        y: listItem.height
        visible: sourceCheckErrorHover.hovered && listItem.sourceCheckFailed
        textFormat: Text.PlainText
        text: listItem.sourceCheckErrorText
    }

    Accessible.name: listItem.name
    Accessible.description: listItem.fv + " → " + listItem.tv

    width: ListView.view ? ListView.view.width : (parent ? parent.width : implicitWidth)

    function updateOne() {
        updater.launchOneUpdate(name, repo, appId, branch)
    }

    function openRepoPage() {
        var safeUrl = CmdBuilder.sanitizeHttpUrl(websiteUrl)
        if (safeUrl) {
            Qt.openUrlExternally(safeUrl)
        }
    }

    function escapeHtml(text) {
        if (text === undefined || text === null) return ""
        return String(text)
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;")
            .replace(/'/g, "&#39;")
    }

    // generate & style the name of the package
    function generateName() {
        const nc = plasmoid.configuration.nameUseCustomColor ? plasmoid.configuration.nameColor : Kirigami.Theme.textColor
        const sc = plasmoid.configuration.sourceUseCustomColor ? plasmoid.configuration.sourceColor : Kirigami.Theme.disabledTextColor
        return '<font color="' + escapeHtml(nc) + '"> ' + escapeHtml(name) + ' </font><font color="' + escapeHtml(sc) + '"> ' + i18n("from %1", escapeHtml(repo)) + '</font>'
    }

    // generate & style the version of the package
    function generateVersion() {
        const fvc = plasmoid.configuration.fvUseCustomColor ? plasmoid.configuration.fvColor : Kirigami.Theme.negativeTextColor
        const sc = plasmoid.configuration.separatorUseCustomColor ? plasmoid.configuration.separatorColor : Kirigami.Theme.textColor
        const tvc = plasmoid.configuration.tvUseCustomColor
            ? plasmoid.configuration.tvColor
            : (listItem.staleMetaInfo ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.positiveTextColor)
        return '<font color="' + escapeHtml(fvc) + '">' + escapeHtml(fv) + '</font><font color="' + escapeHtml(sc) + '"> ' + escapeHtml(plasmoid.configuration.separatorText) + ' </font><font color="' + escapeHtml(tvc) + '">' + escapeHtml(tv) + '</font>'
    }

    contentItem: RowLayout {
        spacing: Kirigami.Units.smallSpacing

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            opacity: listItem.sourceCheckFailed ? 0.55 : 1.0

            Kirigami.Heading {
                id: itemHeading
                level: 3
                Layout.fillWidth: true
                elide: Text.ElideRight
                textFormat: Text.StyledText
                text: generateName()
            }

            Controls.Label {
                id: itemLabel
                Layout.fillWidth: true
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                textFormat: Text.StyledText
                text: generateVersion()

                HoverHandler {
                    id: versionHover
                    enabled: listItem.staleMetaInfo !== null
                }

                PlasmaComponents.ToolTip {
                    id: staleMetaToolTip
                    parent: itemLabel
                    y: itemLabel.height + Kirigami.Units.smallSpacing
                    visible: versionHover.hovered && text.length > 0
                    textFormat: Text.PlainText
                    text: listItem.staleMetaInfo
                        ? i18n("OSTree commit %1 updates installed %2 (remote AppStream metadata still reports %3)", listItem.staleMetaInfo.commit, listItem.staleMetaInfo.installedVer, listItem.staleMetaInfo.remoteMetaVer)
                        : ""
                }
            }
        }
        RowLayout {
            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
            Layout.fillWidth: false
            spacing: Kirigami.Units.smallSpacing

            PlasmaComponents.BusyIndicator {
                id: itemBusyIndicator
                Layout.preferredHeight: Kirigami.Units.iconSizes.small
                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                visible: listItem.repo !== "fwupd" && !main.isUpdatingAll && !Boolean(main.updatingRepos[repo]) && main.isPackageBusy(repo, name, appId)
                running: visible
            }

            PlasmaComponents.ToolButton {
                id: repoToolButton
                icon.name: "internet-services-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: i18n("See repository")
                onClicked: openRepoPage()
                visible: websiteUrl !== ''
                PlasmaComponents.ToolTip {
                    text: repoToolButton.text
                }
            }
            PlasmaComponents.ToolButton {
                id: actionToolButton
                icon.name: listItem.repo === "fwupd" ? "system-software-update" : "system-run-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: listItem.repo === "fwupd" ? i18n("Open in Discover") : i18n("Update")
                // The button renders its text as rich text, even while only the icon shows. A package name, which its
                // publisher chooses, must not end up there.
                Accessible.name: listItem.repo === "fwupd" ? text : i18n("Update %1", listItem.name)
                enabled: listItem.repo === "fwupd" ? !listItem.sourceCheckFailed : main.canUpdatePackage(listItem.repo, listItem.name, listItem.appId)
                onClicked: listItem.repo === "fwupd" ? updater.launchFwupdGuidance(false) : listItem.updateOne()
                PlasmaComponents.ToolTip {
                    textFormat: Text.PlainText
                    text: listItem.sourceCheckFailed
                        ? listItem.sourceCheckErrorText
                        : (listItem.repo === "fwupd"
                            ? i18n("Open KDE Discover (or terminal) to review and install firmware updates")
                            : ((main.lastCheckOffline || main.connectivityError)
                                ? i18n("Offline: cannot install updates.")
                                : main.isChecking
                                ? i18n("Checking for updates…")
                                : ((listItem.repo === "apt" && main.isPkgManagerBusy)
                                    ? i18n("Package manager is currently in use by another process.")
                                    : (!main.canUpdatePackage(listItem.repo, listItem.name, listItem.appId)
                                        ? i18n("An update is already in progress.")
                                        : i18n("Update %1", listItem.name)))))
                }
            }
        }
    }

    // separator
    Rectangle {
        id: headerSeparator
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Kirigami.Theme.textColor
        opacity: 0.25
        visible: true
    }

}
