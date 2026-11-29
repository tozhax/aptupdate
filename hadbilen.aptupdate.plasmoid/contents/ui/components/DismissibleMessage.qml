import QtQuick

import org.kde.kirigami as Kirigami

// InlineMessage with a close button pinned to the end of the message row.
// Kirigami's own showCloseButton assigns visible=false, which would break the
// caller's `visible` binding, so dismissal is reported through a signal instead.
Kirigami.InlineMessage {
    id: message

    signal dismissRequested()

    showCloseButton: false
    rightPadding: dismissButton.width + Kirigami.Units.smallSpacing * 2

    DismissButton {
        id: dismissButton
        anchors.right: parent.right
        anchors.rightMargin: Kirigami.Units.smallSpacing
        anchors.verticalCenter: parent.verticalCenter
        opacity: message.contentItem ? message.contentItem.opacity : 1
        onClicked: message.dismissRequested()
    }
}
