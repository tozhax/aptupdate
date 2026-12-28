import QtQuick
import QtTest
import org.kde.plasma.plasmoid as PlasmoidMod
import "../mocks/org/kde/plasma/plasmoid" as MockCfg

// Runs main.qml on the real Plasma5Support command engine. tests/test_shell_seams.sh puts fake package managers first
// on PATH and points the XDG directories at a temporary folder.
Item {
    id: harness
    width: 400
    height: 400

    function i18n(text) {
        var out = String(text)
        for (var i = 1; i < arguments.length; i++) out = out.replace("%" + i, String(arguments[i]))
        return out
    }
    function i18np(singular, plural, count) { return i18n(Number(count) === 1 ? singular : plural, count) }

    MockCfg.ConfigDefaults {
        id: cfg
        startupCheckMode: 1
        hasSnap: true
        enableFwupdUpdates: false
        notifyOnUpdates: false
        termCmd: "konsole -e bash -c"
    }

    TestCase {
        name: "RealEngine"
        when: windowShown

        function test_check_and_failing_terminal_update() {
            PlasmoidMod.PlasmoidHarness.setConfiguration(cfg)
            var comp = Qt.createComponent(Qt.resolvedUrl("../../tozhax.aptupdate.plasmoid/contents/ui/main.qml"))
            compare(comp.status, Component.Ready, comp.errorString())
            var m = comp.createObject(harness)
            tryVerify(function() { return m.hasCheckedOnce && !m.isBusy }, 20000)
            compare(m.tApt, "1")
            compare(m.listApt.trim(), "vim 1 -> 2 Ubuntu:26.04/resolute amd64")
            compare(m.tSnap, "1")
            compare(m.lastErrorMessage, "")

            m.updaterService.launchGroupUpdate("apt")
            verify(m.isInstalling)
            tryVerify(function() { return m.updateErrors.apt && !m.isBusy }, 20000)
            verify(m.lastErrorMessage.indexOf("exit code 100") !== -1, m.lastErrorMessage)
            compare(m.tApt, "1", "The list is checked again after the update")
            wait(300)
            m.destroy()
        }
    }
}
