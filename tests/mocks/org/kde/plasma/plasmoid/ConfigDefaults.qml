import QtQuick

QtObject {
    property int updateInterval: 30
    property int updateIntervalUnit: 0
    property bool debugMode: false
    property bool retryMode: false
    property bool enableSnapUpdates: true
    property bool enableFlatpakUpdates: true
    property bool enableFwupdUpdates: true
    property int startupCheckMode: 2
    property int startupDelaySeconds: 30
    property string updateCommandOne: "sudo apt install --only-upgrade"
    property string termCmd: "konsole -e bash -c"
    property string termNoCloseCmd: "konsole -e bash -c "
    property bool notCloseCommand: false
    property string termNoCloseSuffix: "; exec $SHELL"
    property bool silentUpdate: false
    property bool notifyOnSilentUpdate: true
    property bool includePhasedUpdates: false
    property bool refreshAptLists: true
    property int aptListMaxAgeMinutes: 60
    property bool useNala: false
    property bool notifyOnUpdates: false
    property int notificationThreshold: 1
    property bool notifyOnStartup: false
    property bool notifyOnRebootRequired: true
    property bool notifyOnReleaseUpgrade: true
    property bool hasSnap: true
    property bool hasFlatpak: true
    property bool hasFwupd: false
    property bool hasNala: false
    property string icon: "software-update-available.svg"
    property string secondaryIcon: "view-refresh.svg"
    property bool iconUseCustomColor: false
    property string iconColor: "white"
    property bool separateResult: false
    property string separator: "~"
    property bool hideOnZero: false
    property bool mainDot: false
    property bool mainDotUseCustomColor: false
    property string mainDotColor: "white"
    property int mainDotPosition: 2
    property bool secondDot: false
    property bool secondDotUseCustomColor: false
    property string secondDotColor: "white"
    property int secondDotPosition: 3
    property bool invertMouseAction: false
    property bool mainIsRefresh: false
    property bool groupUpdates: true
    property bool adaptiveGrouping: true
    property int adaptiveGroupingThreshold: 5
    property bool nameUseCustomColor: false
    property string nameColor: "white"
    property bool sourceUseCustomColor: false
    property string sourceColor: "white"
    property bool separatorUseCustomColor: false
    property string separatorColor: "white"
    property string separatorText: ">"
    property bool fvUseCustomColor: false
    property string fvColor: "white"
    property bool tvUseCustomColor: false
    property string tvColor: "white"
}
