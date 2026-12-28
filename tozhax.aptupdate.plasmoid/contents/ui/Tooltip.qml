import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasmoid

import "../service/CommandBuilder.js" as CmdBuilder

ColumnLayout {
    id: root

    property var dividerColor: Kirigami.Theme.textColor
    property var dividerOpacity: 0.1
    property string totalApt: main.tApt
    property string totalSnap: main.tSnap
    property string totalFlatpak: main.tFlatpak
    property string totalFwupd: (main.tFwupd !== undefined) ? main.tFwupd : "0"
    readonly property bool fwupdEnabled: Boolean(main.enableFwupdUpdates !== undefined ? (main.enableFwupdUpdates && main.hasFwupd) : (plasmoid.configuration.enableFwupdUpdates && plasmoid.configuration.hasFwupd))
    readonly property bool aptCheckFailed: Boolean(main.checkErrors && main.checkErrors["apt"])
    readonly property bool snapCheckFailed: Boolean(main.enableSnapUpdates && main.hasSnap && main.checkErrors && main.checkErrors["snap"])
    readonly property bool flatpakCheckFailed: Boolean(main.enableFlatpakUpdates && main.hasFlatpak && main.checkErrors && main.checkErrors["flatpak"])
    readonly property bool fwupdCheckFailed: Boolean(root.fwupdEnabled && main.checkErrors && main.checkErrors["fwupd"])
    readonly property bool hasAnyRepoCheckError: Boolean(aptCheckFailed || snapCheckFailed || flatpakCheckFailed || fwupdCheckFailed)
    property bool rebootRequired: main.rebootRequired
    property bool releaseUpgradeAvailable: !CmdBuilder.isDebianFamilyNonUbuntu(main.osId, main.osIdLike) && main.releaseUpgradeAvailable
    property string releaseUpgradeVersion: main.releaseUpgradeVersion

    function noUpdateAvailable() {
        const apt = root.aptCheckFailed ? 0 : (parseInt(totalApt, 10) || 0)
        const snap = (main.enableSnapUpdates && main.hasSnap && !root.snapCheckFailed) ? (parseInt(totalSnap, 10) || 0) : 0
        const flatpak = (main.enableFlatpakUpdates && main.hasFlatpak && !root.flatpakCheckFailed) ? (parseInt(totalFlatpak, 10) || 0) : 0
        const fwupd = (root.fwupdEnabled && !root.fwupdCheckFailed) ? (parseInt(totalFwupd, 10) || 0) : 0
        return (apt + snap + flatpak + fwupd) === 0
    }

    ColumnLayout {
        id: mainLayout
        Layout.topMargin: Kirigami.Units.gridUnit / 2
        Layout.leftMargin: Kirigami.Units.gridUnit / 2
        Layout.bottomMargin: Kirigami.Units.gridUnit / 2
        Layout.rightMargin: Kirigami.Units.gridUnit / 2
        Layout.maximumWidth: Kirigami.Units.gridUnit * 24

        PlasmaExtras.Heading {
            id: tooltipMaintext
            level: 3
            elide: Text.ElideRight
            text: (main.hasError && root.noUpdateAvailable()) ? i18n("Update Error") : (main.lastCheckOffline ? i18n("Offline") : (root.noUpdateAvailable() ? (root.releaseUpgradeAvailable ? i18n("Upgrade Available") : (main.hasCheckedOnce === false ? i18n("Waiting for update check…") : i18n("No updates available"))) : i18n("Updates are available")))
        }

        RowLayout {
            visible: main.hasError
            Layout.fillWidth: true
            Kirigami.Icon {
                source: "dialog-error"
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: Kirigami.Units.iconSizes.small
            }
            PlasmaComponents3.Label {
                Layout.fillWidth: true
                text: main.lastErrorMessage || i18n("Check log for details.")
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: Kirigami.Theme.negativeTextColor
                font.bold: true
            }
        }

        RowLayout {
            visible: main.lastCheckOffline
            Layout.fillWidth: true
            Kirigami.Icon {
                source: "network-offline"
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: Kirigami.Units.iconSizes.small
            }
            PlasmaComponents3.Label {
                Layout.fillWidth: true
                text: i18n("Offline — cached update information")
                color: Kirigami.Theme.neutralTextColor
                wrapMode: Text.Wrap
            }
        }

        RowLayout {
            visible: root.rebootRequired
            Kirigami.Icon {
                source: "system-reboot"
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: Kirigami.Units.iconSizes.small
            }
            PlasmaComponents3.Label {
                text: i18n("System restart required")
                color: Kirigami.Theme.negativeTextColor
                font.bold: true
            }
        }

        RowLayout {
            visible: root.releaseUpgradeAvailable
            Kirigami.Icon {
                source: "system-software-update"
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: Kirigami.Units.iconSizes.small
            }
            PlasmaComponents3.Label {
                text: root.releaseUpgradeVersion !== "" ? i18n("Distribution upgrade available: Ubuntu %1", root.releaseUpgradeVersion) : i18n("Distribution upgrade available")
                textFormat: Text.PlainText
                color: Kirigami.Theme.neutralTextColor
                font.bold: true
            }
        }

        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            visible: !root.noUpdateAvailable() || root.hasAnyRepoCheckError

            RowLayout {
                spacing: Kirigami.Units.smallSpacing
                visible: root.aptCheckFailed || (parseInt(root.totalApt, 10) || 0) > 0
                opacity: root.aptCheckFailed ? 0.6 : 1.0
                PlasmaComponents3.Label {
                    text: i18n("APT:")
                    opacity: 1
                }
                PlasmaComponents3.Label {
                    text: root.aptCheckFailed ? "!" : root.totalApt
                    opacity: .7
                }
            }

            RowLayout {
                spacing: Kirigami.Units.smallSpacing
                visible: main.enableSnapUpdates && main.hasSnap && (root.snapCheckFailed || (parseInt(root.totalSnap, 10) || 0) > 0)
                opacity: root.snapCheckFailed ? 0.6 : 1.0
                PlasmaComponents3.Label {
                    text: i18n("Snap:")
                    opacity: 1
                }
                PlasmaComponents3.Label {
                    text: root.snapCheckFailed ? "!" : root.totalSnap
                    opacity: .7
                }
            }

            RowLayout {
                spacing: Kirigami.Units.smallSpacing
                visible: main.enableFlatpakUpdates && main.hasFlatpak && (root.flatpakCheckFailed || (parseInt(root.totalFlatpak, 10) || 0) > 0)
                opacity: root.flatpakCheckFailed ? 0.6 : 1.0
                PlasmaComponents3.Label {
                    text: i18n("Flatpak:")
                    opacity: 1
                }
                PlasmaComponents3.Label {
                    text: root.flatpakCheckFailed ? "!" : root.totalFlatpak
                    opacity: .7
                }
            }

            RowLayout {
                spacing: Kirigami.Units.smallSpacing
                visible: root.fwupdEnabled && (root.fwupdCheckFailed || (parseInt(root.totalFwupd, 10) || 0) > 0)
                opacity: root.fwupdCheckFailed ? 0.6 : 1.0
                PlasmaComponents3.Label {
                    text: i18n("Firmware:")
                    opacity: 1
                }
                PlasmaComponents3.Label {
                    text: root.fwupdCheckFailed ? "!" : root.totalFwupd
                    opacity: .7
                }
            }
        }
    }
}
