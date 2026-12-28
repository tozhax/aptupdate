import QtQuick
import org.kde.kquickcontrols as KQuickControls

// Keeps the configured text ("white") as it is until the user picks a colour. Binding the setting to the button's
// color would turn it into "#ffffff" and make the settings page report unsaved changes.
KQuickControls.ColorButton {
    id: button

    property string value: "white"
    property string label: ""

    Accessible.name: button.label
    onValueChanged: button.color = button.value
    onAccepted: function (picked) { button.value = String(picked) }
}
