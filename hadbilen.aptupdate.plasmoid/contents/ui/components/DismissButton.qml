import QtQuick

import org.kde.plasma.components as PlasmaComponents

PlasmaComponents.ToolButton {
    icon.name: "dialog-close"
    display: PlasmaComponents.AbstractButton.IconOnly
    text: i18n("Dismiss")

    PlasmaComponents.ToolTip {
        text: parent.text
    }
}
