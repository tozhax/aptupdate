import QtQuick
import QtTest
import QtCore
import org.kde.plasma.plasmoid as PlasmoidMod
import org.kde.kirigami as Kirigami
import "../tozhax.aptupdate.plasmoid/contents/service/CommandBuilder.js" as CmdBuilder

Item {
    id: harness
    width: 480
    height: 520

    function i18n(text) {
        var out = String(text)
        for (var i = 1; i < arguments.length; i++) {
            out = out.replace("%" + i, String(arguments[i]))
        }
        return out
    }
    function i18np(singular, plural, count) {
        var out = (Number(count) === 1) ? String(singular) : String(plural)
        for (var i = 2; i < arguments.length; i++) {
            out = out.replace("%" + (i - 1), String(arguments[i]))
        }
        return out
    }
    function i18nc(ctx, text) {
        var args = [text]
        for (var i = 2; i < arguments.length; i++) args.push(arguments[i])
        return i18n.apply(this, args)
    }

    property var plasmoid: QtObject {
        property string id: "test-1"
        property int formFactor: 2
        property var configuration: PlasmoidMod.Plasmoid.configuration
    }

    property var cmd: QtObject {
        signal sourceConnected(string source)
        signal isUpdating(bool status)
        signal errorStatus(bool err)
        signal exited(string cmd, int exitCode, int exitStatus, string stdout, string stderr)
        signal totalApt(string count)
        signal totalSnap(string count)
        signal totalFlatpak(string count)
        signal updateRunning(bool busy)
        property var executed: []
        function exec(command) {
            executed.push(String(command))
        }
        function reset() {
            executed = []
        }
    }

    property var dbg: QtObject {
        property var logs: []
        function log(msg, err) { logs.push({ msg: msg, err: Boolean(err) }) }
    }

    property var main: QtObject {
        property string logDir: "/tmp/aptupdate-unit-logdir"
        property string osId: "ubuntu"
        property string osIdLike: "debian"
        property bool hasSystemdScope: false
        property string tApt: "0"
        property string tSnap: "0"
        property string tFlatpak: "0"
        property string listApt: ""
        property string listSnap: ""
        property string listFlatpak: ""
        property string lastCheckTime: "2026-11-13 10:00"
        property bool lastCheckOffline: false
        property bool aptIndexStale: false
        property int aptIndexAgeDays: 0
        property bool isChecking: false
        property bool isRetrying: false
        property bool isInstalling: false
        property bool isOnUpdate: false
        property bool isOnDebug: false
        property bool isUpdatingAll: false
        property bool hasError: false
        property bool updateError: false
        property bool connectivityError: false
        property bool hasCheckedOnce: true
        property bool isStartupDelaying: false
        property bool isPkgManagerBusy: false
        property bool lockBlockedUpdate: false
        property bool expanded: false
        property bool isPrewarmed: false
        property bool rebootRequired: false
        property bool releaseUpgradeAvailable: false
        property string releaseUpgradeVersion: ""
        property bool dismissedRebootMsg: false
        property bool dismissedReleaseUpgradeMsg: false
        property bool dismissedBusyLockMsg: false
        property bool dismissedOfflineMsg: false
        property bool dismissedStaleIndexMsg: false
        property bool dismissedErrorMsg: false
        property bool isConnected: true
        property string lastErrorMessage: ""
        property var repoErrors: ({ apt: false, snap: false, flatpak: false })
        property var checkErrors: ({ apt: false, snap: false, flatpak: false })
        property var updateErrors: ({ apt: false, snap: false, flatpak: false })
        property var activeUpdateJobs: ({})
        property bool enableSnapUpdates: PlasmoidMod.Plasmoid.configuration.enableSnapUpdates
        property bool enableFlatpakUpdates: PlasmoidMod.Plasmoid.configuration.enableFlatpakUpdates
        property bool hasSnap: PlasmoidMod.Plasmoid.configuration.hasSnap
        property bool hasFlatpak: PlasmoidMod.Plasmoid.configuration.hasFlatpak
        property var registeredJobs: []
        readonly property var startupDelayTimer: null

        function canUpdateAll() { return !isChecking && !isInstalling && !isOnUpdate && !isUpdatingAll && hasUpdate() }
        function isRepoBusy(repo) { return Boolean(updatingRepos[repo]) }
        property var updatingRepos: ({})
        function canUpdate(repo) { return !isChecking && !isUpdatingAll && !isRepoBusy(repo) && (repo !== "apt" || !isPkgManagerBusy) }
        function canUpdatePackage(repo, pkg, appId) { return canUpdate(repo) }
        function isPackageBusy(repo, pkg, appId) { return false }
        function clearPendingRetries() {}
        function clearRepoErrors() {}
        function hasUpdate() { return (parseInt(tApt, 10) || 0) + (enableSnapUpdates && hasSnap ? (parseInt(tSnap, 10) || 0) : 0) + (enableFlatpakUpdates && hasFlatpak ? (parseInt(tFlatpak, 10) || 0) : 0) > 0 }
        function refreshAll() {}
        function abortUpdate() {}
        function isHelperCommand(s) { return false }
        function registerUpdateJob(c, type, repo, pkg, appId, branch) {
            registeredJobs.push({ cmd: c, type: type, repo: repo, pkg: pkg, appId: appId, branch: branch })
        }
        function reset() {
            osId = "ubuntu"
            osIdLike = "debian"
            tApt = "0"
            tSnap = "0"
            tFlatpak = "0"
            listApt = ""
            listSnap = ""
            listFlatpak = ""
            lastCheckTime = "2026-11-13 10:00"
            lastCheckOffline = false
            aptIndexStale = false
            aptIndexAgeDays = 0
            isChecking = false
            isInstalling = false
            isOnUpdate = false
            isUpdatingAll = false
            hasError = false
            updateError = false
            connectivityError = false
            hasCheckedOnce = true
            isStartupDelaying = false
            isPkgManagerBusy = false
            lockBlockedUpdate = false
            expanded = false
            isPrewarmed = false
            rebootRequired = false
            releaseUpgradeAvailable = false
            releaseUpgradeVersion = ""
            dismissedRebootMsg = false
            dismissedReleaseUpgradeMsg = false
            dismissedBusyLockMsg = false
            dismissedOfflineMsg = false
            dismissedStaleIndexMsg = false
            dismissedErrorMsg = false
            isConnected = true
            lastErrorMessage = ""
            repoErrors = { apt: false, snap: false, flatpak: false }
            checkErrors = { apt: false, snap: false, flatpak: false }
            updateErrors = { apt: false, snap: false, flatpak: false }
            activeUpdateJobs = {}
            registeredJobs = []
        }
    }

    property var updater: null

    function resetConfig() {
        var cfg = PlasmoidMod.Plasmoid.configuration
        cfg.updateInterval = 60
        cfg.updateIntervalUnit = 0
        cfg.debugMode = false
        cfg.enableSnapUpdates = true
        cfg.enableFlatpakUpdates = true
        cfg.startupCheckMode = 0
        cfg.startupDelaySeconds = 10
        cfg.updateCommandOne = "sudo apt install --only-upgrade"
        cfg.termCmd = "konsole -e"
        cfg.termNoCloseCmd = "konsole --noclose -e"
        cfg.notCloseCommand = false
        cfg.termNoCloseSuffix = ""
        cfg.silentUpdate = false
        cfg.notifyOnSilentUpdate = true
        cfg.includePhasedUpdates = false
        cfg.useNala = false
        cfg.notifyOnUpdates = true
        cfg.notificationThreshold = 1
        cfg.notifyOnStartup = true
        cfg.notifyOnRebootRequired = true
        cfg.notifyOnReleaseUpgrade = true
        cfg.hasSnap = false
        cfg.hasFlatpak = false
        cfg.hasNala = false
        cfg.icon = "software-update-available.svg"
        cfg.secondaryIcon = "view-refresh.svg"
        cfg.iconUseCustomColor = false
        cfg.iconColor = "#ffffff"
        cfg.separateResult = false
        cfg.separator = " | "
        cfg.hideOnZero = false
        cfg.mainDot = false
        cfg.mainDotUseCustomColor = false
        cfg.mainDotColor = "#ff0000"
        cfg.mainDotPosition = 2
        cfg.secondDot = false
        cfg.secondDotUseCustomColor = false
        cfg.secondDotColor = "#00ff00"
        cfg.secondDotPosition = 3
        cfg.invertMouseAction = false
        cfg.mainIsRefresh = false
        cfg.groupUpdates = true
        cfg.adaptiveGrouping = true
        cfg.adaptiveGroupingThreshold = 5
        main.reset()
        cmd.reset()
        dbg.logs = []
    }

    function walkItems(item, predicate) {
        var matches = []
        if (!item) return matches
        if (predicate(item)) matches.push(item)
        var lists = []
        if (item.children) lists.push(item.children)
        if (item.contentData) lists.push(item.contentData)
        for (var l = 0; l < lists.length; l++) {
            var arr = lists[l]
            for (var i = 0; i < arr.length; i++) {
                var sub = walkItems(arr[i], predicate)
                for (var k = 0; k < sub.length; k++) matches.push(sub[k])
            }
        }
        return matches
    }

    function hasRedAccentPixel(imgA, imgB) {
        for (var y = 0; y < imgB.height; y++) {
            for (var x = 0; x < imgB.width; x++) {
                var pB = imgB.pixel(x, y)
                var pA = imgA ? imgA.pixel(x, y) : Qt.rgba(0, 0, 0, 0)
                if (pB.a > 0.45 && (pB.r - pB.g > 0.15) && (pB.r - pB.b > 0.15)) {
                    if (!imgA || Math.abs(pB.r - pA.r) > 0.1 || Math.abs(pB.g - pA.g) > 0.1 || Math.abs(pB.b - pA.b) > 0.1) {
                        return true
                    }
                }
            }
        }
        return false
    }

    TestCase {
        name: "AC1toAC4Seams"
        when: windowShown

        function init() {
            harness.resetConfig()
            harness.updater = null
        }

        function createUpdater() {
            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/service/Updater.qml"))
            compare(comp.status, Component.Ready, comp.errorString())
            var u = comp.createObject(harness)
            verify(u !== null)
            harness.updater = u
            return u
        }

        function test_ac1_full_reboot_removes_systemctl_fallback() {
            var u = createUpdater()
            main.rebootRequired = true
            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/Full.qml"))
            compare(comp.status, Component.Ready, comp.errorString())
            var f = comp.createObject(harness, { width: 420, height: 500 })
            verify(f !== null)

            var msgs = walkItems(f, function(it) {
                return it.actions && it.text && String(it.text).indexOf("restart is required") !== -1
            })
            verify(msgs.length >= 1)
            verify(msgs[0].actions.length >= 1)
            msgs[0].actions[0].trigger()

            compare(cmd.executed.length, 1)
            verify(cmd.executed[0].indexOf("systemctl") === -1, "Forbidden systemctl fallback present: " + cmd.executed[0])

            f.destroy()
            u.destroy()
        }

        function test_ac2_nala_enforces_no_autoremove() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            cfg.useNala = true
            cfg.hasNala = true
            var u = createUpdater()

            var upgradeCmd = u.getTerminalAptUpgradeCommand()
            verify(upgradeCmd.indexOf("nala upgrade") !== -1, "Expected nala upgrade: " + upgradeCmd)
            verify(upgradeCmd.indexOf("--no-autoremove") !== -1, "Missing --no-autoremove on nala upgrade: " + upgradeCmd)

            cmd.reset()
            u.launchOneUpdate("firefox", "apt", "firefox")
            compare(cmd.executed.length, 1)
            verify(cmd.executed[0].indexOf("nala install") !== -1, "Expected nala install: " + cmd.executed[0])
            verify(cmd.executed[0].indexOf("--no-autoremove") !== -1, "Missing --no-autoremove on nala install: " + cmd.executed[0])

            u.destroy()
        }

        function test_ac2_silent_apt_conffile_and_stdin() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            cfg.silentUpdate = true
            cfg.enableSnapUpdates = false
            cfg.enableFlatpakUpdates = false
            var u = createUpdater()

            var silentCmd = u.getEffectiveSilentUpdateCommand(true, false, false)
            verify(silentCmd.indexOf("--force-confdef") !== -1, "Missing --force-confdef: " + silentCmd)
            verify(silentCmd.indexOf("--force-confold") !== -1, "Missing --force-confold: " + silentCmd)
            verify(silentCmd.indexOf("APT_LISTCHANGES_FRONTEND=none") !== -1, "Missing APT_LISTCHANGES_FRONTEND=none: " + silentCmd)
            verify(silentCmd.indexOf("NEEDRESTART_MODE=a") !== -1, "Missing NEEDRESTART_MODE=a: " + silentCmd)
            verify(silentCmd.indexOf("< /dev/null") !== -1, "Missing stdin </dev/null guard: " + silentCmd)

            u.destroy()
        }

        function test_ac2_send_notify_uses_option_delimiter() {
            var u = createUpdater()
            u.sendNotify("--urgency=critical", "Message", "dialog-information", "normal")
            compare(cmd.executed.length, 1)
            verify(cmd.executed[0].indexOf(" -- ") !== -1, "Missing -- delimiter before notification title/body: " + cmd.executed[0])
            u.destroy()
        }

        function test_ac3_token_boundaries_apt_fast_and_dash_y() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            cfg.silentUpdate = false
            var u = createUpdater()

            cfg.updateCommandOne = "sudo apt-fast install -y"
            u.updateCommandOne = cfg.updateCommandOne
            cmd.reset()
            u.launchOneUpdate("vim", "apt", "vim")
            compare(cmd.executed.length, 1)
            verify(cmd.executed[0].indexOf("apt-fast") !== -1, "apt-fast token corrupted: " + cmd.executed[0])
            verify(cmd.executed[0].indexOf("apt -o") === -1, "Corrupted apt-fast into apt -o...: " + cmd.executed[0])

            cfg.updateCommandOne = "sudo my-apt-y install"
            u.updateCommandOne = cfg.updateCommandOne
            cmd.reset()
            u.launchOneUpdate("vim", "apt", "vim")
            compare(cmd.executed.length, 1)
            verify(/(?:^|\s)-y(?:\s|$)/.test(cmd.executed[0]), "Standalone -y missing when command contains -y inside name: " + cmd.executed[0])

            u.destroy()
        }

        function test_ac3_flatpak_branch_preserved_on_single_update() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            cfg.hasFlatpak = true
            cfg.enableFlatpakUpdates = true
            cfg.silentUpdate = false
            var u = createUpdater()

            cmd.reset()
            u.launchOneUpdate("GNOME Platform", "flatpak", "org.gnome.Platform", "46")
            compare(cmd.executed.length, 1)
            verify(cmd.executed[0].indexOf("org.gnome.Platform//46") !== -1, "Terminal flatpak update lost branch: " + cmd.executed[0])

            cfg.silentUpdate = true
            u.silentUpdate = true
            cmd.reset()
            u.launchOneUpdate("GNOME Platform", "flatpak", "org.gnome.Platform", "46")
            compare(cmd.executed.length, 1)
            verify(cmd.executed[0].indexOf("org.gnome.Platform//46") !== -1, "Silent flatpak update lost branch: " + cmd.executed[0])

            u.destroy()
        }

        function test_ac3_command_builder_notification_and_job_seams() {
            // Package literally named "security" from noble-updates must NOT count as security origin
            var nonSecList = "libsecurity-dev 1.0 -> 2.0 Ubuntu:24.04/noble-updates amd64"
            verify(!CmdBuilder.isSecurityUpdateList(nonSecList), "Package named security without security origin should be non-security")
            var secList = "libssl3t64 3.0 -> 3.1 Ubuntu:24.04/noble-security amd64"
            verify(CmdBuilder.isSecurityUpdateList(secList), "Origin containing noble-security must match")

            // Notification critical single-shot latch & expanded suppression preserving previousTotal
            var r1 = CmdBuilder.evaluateNotification({
                numApt: 2, numSnap: 0, numFlatpak: 0,
                enableSnap: false, hasSnap: false,
                enableFlatpak: false, hasFlatpak: false,
                notifyOnUpdates: true, notifyOnStartup: false,
                busy: false, expanded: false, threshold: 1,
                previousTotal: 0, lastNotifiedTotal: 0, lastNotifiedHasSecurity: false,
                listApt: secList
            })
            compare(r1.action, "notify_critical")
            verify(r1.lastNotifiedHasSecurity)

            // Subsequent new non-critical batch while security already notified must NOT emit critical spam
            var r2 = CmdBuilder.evaluateNotification({
                numApt: 8, numSnap: 0, numFlatpak: 0,
                enableSnap: false, hasSnap: false,
                enableFlatpak: false, hasFlatpak: false,
                notifyOnUpdates: true, notifyOnStartup: false,
                busy: false, expanded: false, threshold: 1,
                previousTotal: 2, lastNotifiedTotal: 2, lastNotifiedHasSecurity: true,
                listApt: secList
            })
            compare(r2.action, "notify_normal")
            verify(!r2.isCritical)

            // Expanded popup preserves previousTotal so notification is not lost when closed
            var r3 = CmdBuilder.evaluateNotification({
                numApt: 3, numSnap: 0, numFlatpak: 0,
                enableSnap: false, hasSnap: false,
                enableFlatpak: false, hasFlatpak: false,
                notifyOnUpdates: true, notifyOnStartup: false,
                busy: false, expanded: true, threshold: 1,
                previousTotal: 1, lastNotifiedTotal: 1, lastNotifiedHasSecurity: false,
                listApt: nonSecList
            })
            compare(r3.action, "expanded_suppress")
            compare(r3.previousTotal, 1)

            // Silent failure log classification
            var cPk = CmdBuilder.classifySilentLog("[PKEXEC_FAILED] code=127")
            compare(cPk.status, "pkexec_failed")
            verify(cPk.pkexecFailed)
            compare(cPk.code, 127)
            var cCan = CmdBuilder.classifySilentLog("[CANCELLED]")
            compare(cCan.status, "cancelled")
            var cFail = CmdBuilder.classifySilentLog("[FAILED] apt\n[FAILED] snap")
            compare(cFail.status, "failed")
            compare(cFail.failedRepos.length, 2)

            // systemd-run user scope wrapping & silent --with-new-pkgs parity
            var scoped = CmdBuilder.wrapWithSystemdScope("echo hi", "aptupdate-job-1", true)
            verify(scoped.indexOf("systemd-run --user --scope --quiet --unit='aptupdate-job-1'") === 0)
            var silentApt = CmdBuilder.buildSilentAptUpgradeCmd(false, "")
            verify(silentApt.indexOf("--with-new-pkgs") !== -1)
        }

        function test_ac4_plasmoid_icon_reverse_dns_theme_icon() {
            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/components/PlasmoidIcon.qml"))
            compare(comp.status, Component.Ready, comp.errorString())

            var objTheme = comp.createObject(harness, { width: 32, height: 32, source: "org.kde.plasma.softwareupdate" })
            verify(objTheme !== null)
            var iconTheme = walkItems(objTheme, function(it) { return it.isMask !== undefined })[0]
            verify(iconTheme !== undefined)
            compare(String(iconTheme.source), "org.kde.plasma.softwareupdate")

            var objAsset = comp.createObject(harness, { width: 32, height: 32, source: "software-update-available.svg" })
            verify(objAsset !== null)
            var iconAsset = walkItems(objAsset, function(it) { return it.isMask !== undefined })[0]
            verify(String(iconAsset.source).indexOf("/assets/software-update-available.svg") !== -1)

            objTheme.destroy()
            objAsset.destroy()
        }

        function test_ac4_compact_maindot_and_badge_error_visuals() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/Compact.qml"))
            compare(comp.status, Component.Ready, comp.errorString())

            // Case 1: mainDot = true with zero counts + error state MUST visibly differ from idle & show red indicator
            cfg.mainDot = true
            main.hasError = false
            main.tApt = "0"
            var okDot = comp.createObject(harness, { width: 48, height: 48 })
            verify(okDot !== null)
            waitForRendering(okDot)
            var okDotImg = grabImage(okDot)

            main.hasError = true
            var errDot = comp.createObject(harness, { width: 48, height: 48 })
            verify(errDot !== null)
            waitForRendering(errDot)
            var errDotImg = grabImage(errDot)

            verify(!okDotImg.equals(errDotImg), "Compact mainDot rendered identically on error vs idle")
            verify(hasRedAccentPixel(okDotImg, errDotImg), "Compact mainDot error state lacks negative red error indicator pixels")

            okDot.destroy()
            errDot.destroy()

            // Case 2: mainDot = false with error state MUST render high-contrast negative red error badge
            cfg.mainDot = false
            main.hasError = false
            var okBadge = comp.createObject(harness, { width: 48, height: 48 })
            waitForRendering(okBadge)
            var okBadgeImg = grabImage(okBadge)

            main.hasError = true
            var errBadge = comp.createObject(harness, { width: 48, height: 48 })
            waitForRendering(errBadge)
            var errBadgeImg = grabImage(errBadge)

            var badges = walkItems(errBadge, function(it) { return it.text === "!" && it.customColor !== undefined })
            compare(badges.length, 1, "Expected error badge with '!' text")
            verify(hasRedAccentPixel(okBadgeImg, errBadgeImg), "Compact error badge lacks high-contrast negative red styling")

            okBadge.destroy()
            errBadge.destroy()
        }

        function test_ac4_full_error_plaintext_partial_repo_and_debian_urls() {
            var u = createUpdater()
            main.osId = "debian"
            main.osIdLike = ""
            main.expanded = true
            main.isPrewarmed = true
            main.hasError = true
            main.lastErrorMessage = "<b>XSS-Payload</b>"
            main.repoErrors = { apt: false, snap: true, flatpak: false }
            main.tApt = "2"
            main.listApt = "bash 5.2 -> 5.2.15 Debian/bookworm\nvim 9.0 -> 9.1 Debian/bookworm"

            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/Full.qml"))
            compare(comp.status, Component.Ready, comp.errorString())
            var f = comp.createObject(harness, { width: 420, height: 500 })
            verify(f !== null)
            try {
                f.reloadPackages()
                wait(50)

                var labels = walkItems(f, function(it) {
                    return it.text !== undefined && String(it.text).indexOf("XSS-Payload") !== -1
                })
                verify(labels.length >= 1, "Error label not found")
                compare(labels[0].textFormat, Text.PlainText, "errorLabel must use Text.PlainText")

                var scrollViews = walkItems(f, function(it) {
                    return it.contentItem !== undefined && it.background !== undefined && it.title !== undefined
                })
                verify(scrollViews.length >= 1, "ScrollablePage not found")
                verify(scrollViews[0].visible, "Partial Snap error must not hide healthy APT package list")

                verify(f.packageList.indexOf("bash") !== -1)
                var debianLinks = walkItems(f, function(it) {
                    return it.websiteUrl !== undefined && String(it.websiteUrl).indexOf("packages.debian.org") !== -1
                })
                verify(debianLinks.length >= 1, "Debian osId should route package URLs to packages.debian.org")
            } finally {
                f.destroy()
                u.destroy()
                main.expanded = false
                main.isPrewarmed = false
                main.osId = "ubuntu"
                main.osIdLike = "debian"
                main.hasError = false
                main.lastErrorMessage = ""
                main.repoErrors = { apt: false, snap: false, flatpak: false }
                main.tApt = "0"
                main.listApt = ""
            }
        }

        function test_ac4_debug_service_never_writes_kconfig() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            compare(cfg.debugLog, undefined, "Deprecated debugLog property must not exist on ConfigDefaults")
            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/service/Debug.qml"))
            compare(comp.status, Component.Ready, comp.errorString())
            var d = comp.createObject(harness)
            verify(d !== null)

            d.log("xdg-cache-sentinel", false)
            wait(450)
            compare(cfg.debugLog, undefined, "Debug.qml must not write debug logs into plasmoid.configuration.debugLog")

            d.destroy()
        }

        function test_ac3_apt_fast_phased_and_dash_dash_token() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            var origCmd = cfg.updateCommandOne
            var origPhased = cfg.includePhasedUpdates
            var origNala = cfg.useNala
            var origSilent = cfg.silentUpdate
            try {
                cfg.silentUpdate = false
                cfg.useNala = false
                cfg.includePhasedUpdates = true
                cfg.updateCommandOne = "sudo apt-fast install --only-upgrade -y"
                var u = createUpdater()
                cmd.reset()
                u.launchOneUpdate("firefox", "apt", "firefox")
                compare(cmd.executed.length, 1)
                var launched = cmd.executed[0]
                verify(launched.indexOf("apt-fast") !== -1, "apt-fast token preserved: " + launched)
                verify(launched.indexOf("apt -o") === -1, "Must not corrupt apt-fast prefix: " + launched)
                verify(launched.indexOf("DPkg::Lock::Timeout=10") !== -1, "Missing DPkg::Lock::Timeout=10: " + launched)
                verify(launched.indexOf("Always-Include-Phased-Updates=true") !== -1, "Missing phased flag: " + launched)
                verify(launched.indexOf(" -- firefox") !== -1, "Missing -- option delimiter: " + launched)
                u.destroy()
            } finally {
                cfg.updateCommandOne = origCmd
                cfg.includePhasedUpdates = origPhased
                cfg.useNala = origNala
                cfg.silentUpdate = origSilent
            }
        }

        function test_ac3_flatpak_multi_branch_listitem_and_html_escape() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            var origHasFlatpak = cfg.hasFlatpak
            var origEnableFlatpak = cfg.enableFlatpakUpdates
            var origSilent = cfg.silentUpdate
            try {
                cfg.hasFlatpak = true
                cfg.enableFlatpakUpdates = true
                cfg.silentUpdate = false
                var u = createUpdater()
                harness.updater = u

                var liComp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/components/ListItem.qml"))
                compare(liComp.status, Component.Ready, liComp.errorString())
                var li = liComp.createObject(harness, {
                    width: 400,
                    height: 60,
                    name: "<script>GNOME</script>",
                    repo: "flatpak",
                    fv: "<img src=x onerror=alert(1)>",
                    tv: "47",
                    branch: "47",
                    websiteUrl: "",
                    appId: "org.gnome.Platform"
                })
                verify(li !== null)

                var richLabels = walkItems(li, function(it) {
                    return it.text !== undefined && String(it.text).indexOf("&lt;img") !== -1
                })
                verify(richLabels.length >= 1, "ListItem must HTML-escape version/name strings inside styled text")
                var rawImg = walkItems(li, function(it) {
                    return it.text !== undefined && String(it.text).indexOf("<img") !== -1
                })
                compare(rawImg.length, 0)

                var buttons = walkItems(li, function(it) {
                    return it.clicked !== undefined && it.icon && it.icon.name === "system-run-symbolic"
                })
                verify(buttons.length >= 1, "actionToolButton not found on ListItem")
                cmd.reset()
                buttons[0].clicked()
                compare(cmd.executed.length, 1)
                verify(cmd.executed[0].indexOf("org.gnome.Platform//47") !== -1, "Multi-branch ListItem click lost //47 target: " + cmd.executed[0])

                li.destroy()
                u.destroy()
            } finally {
                cfg.hasFlatpak = origHasFlatpak
                cfg.enableFlatpakUpdates = origEnableFlatpak
                cfg.silentUpdate = origSilent
            }
        }

        function test_ac4_full_qml_empty_error_offline_lock_retrying_and_debian_banners() {
            var u = createUpdater()
            var fComp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/Full.qml"))
            compare(fComp.status, Component.Ready, fComp.errorString())
            var f = fComp.createObject(harness, { width: 420, height: 500 })
            verify(f !== null)

            try {
                // 1. isRetrying = true hides upToDate / waiting labels and shows retry feedback
                main.tApt = "0"
                main.tSnap = "0"
                main.tFlatpak = "0"
                main.hasCheckedOnce = false
                main.hasError = false
                main.lastCheckOffline = false
                main.isChecking = false
                main.isRetrying = true
                wait(20)
                var retryLbls = walkItems(f, function(it) { return it.visible && it.text && String(it.text).indexOf("Retrying failed check") !== -1 })
                verify(retryLbls.length >= 1, "Retrying feedback label missing when main.isRetrying=true")
                var upToDateLbls = walkItems(f, function(it) { return it.visible && it.text && String(it.text).indexOf("You're up-to-date !") !== -1 })
                compare(upToDateLbls.length, 0)

                // 2. Empty model + error uses PlainText & hides upToDate/waiting labels
                main.isRetrying = false
                main.hasCheckedOnce = true
                main.hasError = true
                main.lastErrorMessage = "<img src=x onerror=alert(1)>"
                wait(20)
                var errLbls = walkItems(f, function(it) { return it.visible && it.text && String(it.text).indexOf("<img src=x") !== -1 })
                verify(errLbls.length >= 1, "Error label missing on empty model error state")
                compare(errLbls[0].textFormat, Text.PlainText)
                // A failure outside the sources keeps the label (Milestone 59); a failed source check must hide it
                main.checkErrors = { apt: true, snap: true, flatpak: true }
                wait(20)
                var upLblsOnErr = walkItems(f, function(it) { return it.visible && it.text && String(it.text).indexOf("You're up-to-date !") !== -1 })
                compare(upLblsOnErr.length, 0)
                main.checkErrors = { apt: false, snap: false, flatpak: false }

                // 3. Offline placeholder without error
                main.hasError = false
                main.lastErrorMessage = ""
                main.lastCheckOffline = true
                wait(20)
                var offLbls = walkItems(f, function(it) { return it.visible && it.text && String(it.text).indexOf("Offline") !== -1 })
                verify(offLbls.length >= 1, "Offline placeholder missing when lastCheckOffline=true")
                main.lastCheckOffline = false

                // 4. Busy lock banner
                main.isPkgManagerBusy = true
                main.lockBlockedUpdate = true
                main.dismissedBusyLockMsg = false
                wait(20)
                var lockMsgs = walkItems(f, function(it) { return it.visible && it.text && String(it.text).indexOf("Package manager is currently in use") !== -1 })
                verify(lockMsgs.length >= 1, "Busy lock banner missing when isPkgManagerBusy=true")
                main.isPkgManagerBusy = false
                main.lockBlockedUpdate = false

                // 5. Debian stale APT index banner & no Ubuntu upgrade banner
                main.osId = "debian"
                main.osIdLike = ""
                main.releaseUpgradeAvailable = true
                main.releaseUpgradeVersion = "26.04"
                main.aptIndexStale = true
                main.aptIndexAgeDays = 5
                wait(20)
                var staleMsgs = walkItems(f, function(it) { return it.visible && it.text && String(it.text).indexOf("Local APT package index is 5 days old") !== -1 })
                verify(staleMsgs.length >= 1, "Stale APT index banner missing for Debian")
                var ubuntuMsgs = walkItems(f, function(it) { return it.visible && it.text && String(it.text).indexOf("Upgrade Available: Ubuntu") !== -1 })
                compare(ubuntuMsgs.length, 0)
            } finally {
                main.osId = "ubuntu"
                main.osIdLike = "debian"
                main.releaseUpgradeAvailable = false
                main.releaseUpgradeVersion = ""
                main.aptIndexStale = false
                main.aptIndexAgeDays = 0
                main.isPkgManagerBusy = false
                main.hasError = false
                main.lastErrorMessage = ""
                main.isRetrying = false
                main.lastCheckOffline = false
                f.destroy()
                u.destroy()
            }
        }

        function test_ac4_full_qml_every_banner_has_trailing_dismiss_button() {
            var u = createUpdater()
            main.tApt = "1"
            main.listApt = "bash 5.2 -> 5.2.15 Ubuntu/noble"
            var fComp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/Full.qml"))
            compare(fComp.status, Component.Ready, fComp.errorString())
            var f = fComp.createObject(harness, { width: 420, height: 500 })
            verify(f !== null)

            function banner(fragment) {
                var hits = walkItems(f, function(it) {
                    return it.visible && it.text !== undefined && String(it.text).indexOf(fragment) !== -1
                })
                return hits.length > 0 ? hits[0] : null
            }
            function dismissButtonOf(item) {
                // Climb to the banner root, then look for its close button.
                for (var p = item; p && p !== f; p = p.parent) {
                    var btns = walkItems(p, function(it) {
                        return it.visible && it.text === "Dismiss" && typeof it.clicked === "function"
                    })
                    if (btns.length === 1) return { button: btns[0], root: p }
                }
                return null
            }

            try {
                f.reloadPackages()
                wait(50)

                var cases = [
                    { flag: "dismissedReleaseUpgradeMsg", text: "Upgrade Available: Ubuntu", arm: function() { main.releaseUpgradeAvailable = true; main.releaseUpgradeVersion = "26.04" } },
                    { flag: "dismissedRebootMsg", text: "A system restart is required", arm: function() { main.rebootRequired = true } },
                    { flag: "dismissedBusyLockMsg", text: "Package manager is currently in use", arm: function() { main.isPkgManagerBusy = true; main.lockBlockedUpdate = true } },
                    { flag: "dismissedStaleIndexMsg", text: "Local APT package index is 5 days old", arm: function() { main.aptIndexStale = true; main.aptIndexAgeDays = 5 } },
                    { flag: "dismissedErrorMsg", text: "Snap refresh timed out", arm: function() { main.hasError = true; main.lastErrorMessage = "Snap refresh timed out" } },
                    { flag: "dismissedOfflineMsg", text: "Offline: displaying cached updates", arm: function() { main.lastCheckOffline = true } }
                ]
                for (var i = 0; i < cases.length; i++) {
                    var c = cases[i]
                    c.arm()
                    wait(20)
                    var shown = banner(c.text)
                    verify(shown !== null, "Banner not shown: " + c.text)
                    var found = dismissButtonOf(shown)
                    verify(found !== null, "No dismiss button on banner: " + c.text)
                    var btn = found.button
                    var btnRight = btn.mapToItem(found.root, btn.width, 0).x
                    verify(btnRight > found.root.width - btn.width, "Dismiss button must sit at the trailing edge: " + c.text)
                    verify(!main[c.flag])
                    btn.clicked()
                    wait(20)
                    verify(main[c.flag], c.flag + " must be set by the dismiss button")
                    compare(banner(c.text), null, "Banner must hide once dismissed: " + c.text)
                }
            } finally {
                f.destroy()
                u.destroy()
                main.reset()
            }
        }

        function test_ac4_tooltip_partial_error_counts_and_plaintext_release() {
            main.hasError = true
            main.lastErrorMessage = "Snap refresh timed out"
            main.rebootRequired = true
            main.releaseUpgradeAvailable = true
            main.releaseUpgradeVersion = "<b>26.04</b>"
            main.tApt = "3"

            var ttComp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/Tooltip.qml"))
            compare(ttComp.status, Component.Ready, ttComp.errorString())
            var tt = ttComp.createObject(harness, { width: 320, height: 220 })
            verify(tt !== null)

            try {
                wait(20)
                var rebootRows = walkItems(tt, function(it) { return it.visible && it.text && String(it.text).indexOf("System restart required") !== -1 })
                verify(rebootRows.length >= 1, "Tooltip hid rebootRequired row during partial error")

                var ruRows = walkItems(tt, function(it) { return it.visible && it.text && String(it.text).indexOf("<b>26.04</b>") !== -1 })
                verify(ruRows.length >= 1, "Tooltip hid releaseUpgradeVersion row during partial error")
                compare(ruRows[0].textFormat, Text.PlainText)

                var aptRows = walkItems(tt, function(it) { return it.visible && it.text && String(it.text) === "APT:" })
                verify(aptRows.length >= 1, "Tooltip hid healthy APT count row during partial error")
            } finally {
                main.hasError = false
                main.lastErrorMessage = ""
                main.rebootRequired = false
                main.releaseUpgradeAvailable = false
                main.releaseUpgradeVersion = ""
                main.tApt = "0"
                tt.destroy()
            }
        }

        function test_ac4_compact_dual_palette_click_vertical_hide_and_icon_tilde() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            var origForm = harness.plasmoid.formFactor
            var origDot = cfg.mainDot
            var origHideZero = cfg.hideOnZero
            var origText = Kirigami.Theme.textColor
            var origBg = Kirigami.Theme.backgroundColor

            var iconComp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/components/PlasmoidIcon.qml"))
            compare(iconComp.status, Component.Ready, iconComp.errorString())
            var homeIcon = iconComp.createObject(harness, { width: 32, height: 32, source: "~/custom-icon.svg" })
            verify(homeIcon !== null)
            var kirIcon = walkItems(homeIcon, function(it) { return it.isMask !== undefined })[0]
            verify(kirIcon !== undefined)
            verify(String(kirIcon.source).indexOf("file://") === 0 && String(kirIcon.source).indexOf("/custom-icon.svg") !== -1, "Expected resolved ~/ path: " + kirIcon.source)
            verify(!kirIcon.isMask, "~/ custom icon path should not force isMask=true")
            homeIcon.destroy()

            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/Compact.qml"))
            compare(comp.status, Component.Ready, comp.errorString())

            // Dual light vs dark palette Compact verification
            cfg.mainDot = false
            cfg.hideOnZero = false
            main.tApt = "2"
            main.hasError = false
            Kirigami.Theme.backgroundColor = "#ffffff"
            Kirigami.Theme.textColor = "#111111"
            var lightC = comp.createObject(harness, { width: 64, height: 48 })
            verify(lightC !== null)
            waitForRendering(lightC)
            var lightImg = grabImage(lightC)

            Kirigami.Theme.backgroundColor = "#111111"
            Kirigami.Theme.textColor = "#f5f5f5"
            var darkC = comp.createObject(harness, { width: 64, height: 48 })
            verify(darkC !== null)
            waitForRendering(darkC)
            var darkImg = grabImage(darkC)
            verify(!lightImg.equals(darkImg), "Compact must adapt visibly between light and dark palettes")
            lightC.destroy()
            darkC.destroy()

            // Vertical panel, hideOnZero, click behavior
            Kirigami.Theme.backgroundColor = origBg
            Kirigami.Theme.textColor = origText
            harness.plasmoid.formFactor = 3 // PlasmaCore.Types.Vertical
            cfg.hideOnZero = true
            main.tApt = "0"
            main.expanded = false
            var c = comp.createObject(harness, { width: 48, height: 48 })
            verify(c !== null)
            try {
                wait(20)
                var zeroCountBadges = walkItems(c, function(it) { return it.visible && it.text === "0" })
                compare(zeroCountBadges.length, 0)
                mouseClick(c, c.width / 2, c.height / 2, Qt.LeftButton)
                verify(main.expanded, "Left click on Compact should toggle main.expanded")
            } finally {
                harness.plasmoid.formFactor = origForm
                cfg.mainDot = origDot
                cfg.hideOnZero = origHideZero
                main.tApt = "0"
                main.expanded = false
                c.destroy()
            }
        }

        function test_ac3_evaluate_notification_matrix_and_os_release() {
            // Skip when disabled or busy
            compare(CmdBuilder.evaluateNotification({
                numApt: 5, numSnap: 0, numFlatpak: 0,
                enableSnap: false, hasSnap: false, enableFlatpak: false, hasFlatpak: false,
                notifyOnUpdates: false, busy: false, expanded: false, threshold: 1,
                previousTotal: -1, lastNotifiedTotal: 0, lastNotifiedHasSecurity: false, listApt: ""
            }).action, "skip")
            compare(CmdBuilder.evaluateNotification({
                numApt: 5, numSnap: 0, numFlatpak: 0,
                enableSnap: false, hasSnap: false, enableFlatpak: false, hasFlatpak: false,
                notifyOnUpdates: true, busy: true, expanded: false, threshold: 1,
                previousTotal: -1, lastNotifiedTotal: 0, lastNotifiedHasSecurity: false, listApt: ""
            }).action, "skip")

            // Reset at 0
            var rReset = CmdBuilder.evaluateNotification({
                numApt: 0, numSnap: 0, numFlatpak: 0,
                enableSnap: false, hasSnap: false, enableFlatpak: false, hasFlatpak: false,
                notifyOnUpdates: true, busy: false, expanded: false, threshold: 1,
                previousTotal: 4, lastNotifiedTotal: 4, lastNotifiedHasSecurity: true, listApt: ""
            })
            compare(rReset.action, "reset")
            compare(rReset.lastNotifiedTotal, 0)
            verify(!rReset.lastNotifiedHasSecurity)

            // Below threshold when non-security vs security
            compare(CmdBuilder.evaluateNotification({
                numApt: 2, numSnap: 0, numFlatpak: 0,
                enableSnap: false, hasSnap: false, enableFlatpak: false, hasFlatpak: false,
                notifyOnUpdates: true, busy: false, expanded: false, threshold: 5,
                previousTotal: -1, lastNotifiedTotal: 0, lastNotifiedHasSecurity: false,
                listApt: "bash 1 -> 2 Ubuntu:24.04/noble-updates amd64"
            }).action, "below_threshold")

            compare(CmdBuilder.evaluateNotification({
                numApt: 1, numSnap: 0, numFlatpak: 0,
                enableSnap: false, hasSnap: false, enableFlatpak: false, hasFlatpak: false,
                notifyOnUpdates: true, busy: false, expanded: false, threshold: 5,
                previousTotal: -1, lastNotifiedTotal: 0, lastNotifiedHasSecurity: false,
                listApt: "libssl3t64 1 -> 2 Ubuntu:24.04/noble-security amd64"
            }).action, "notify_critical")

            // Startup & +5 batch hysteresis (+1..+4 suppressed, +5 triggers)
            compare(CmdBuilder.evaluateNotification({
                numApt: 3, numSnap: 0, numFlatpak: 0,
                enableSnap: false, hasSnap: false, enableFlatpak: false, hasFlatpak: false,
                notifyOnUpdates: true, notifyOnStartup: true, busy: false, expanded: false, threshold: 1,
                previousTotal: -1, lastNotifiedTotal: 0, lastNotifiedHasSecurity: false, listApt: ""
            }).action, "notify_normal")

            for (var delta = 1; delta <= 4; delta++) {
                compare(CmdBuilder.evaluateNotification({
                    numApt: 2 + delta, numSnap: 0, numFlatpak: 0,
                    enableSnap: false, hasSnap: false, enableFlatpak: false, hasFlatpak: false,
                    notifyOnUpdates: true, notifyOnStartup: false, busy: false, expanded: false, threshold: 1,
                    previousTotal: 2, lastNotifiedTotal: 2, lastNotifiedHasSecurity: false, listApt: ""
                }).action, "noop")
            }
            compare(CmdBuilder.evaluateNotification({
                numApt: 7, numSnap: 0, numFlatpak: 0,
                enableSnap: false, hasSnap: false, enableFlatpak: false, hasFlatpak: false,
                notifyOnUpdates: true, notifyOnStartup: false, busy: false, expanded: false, threshold: 1,
                previousTotal: 6, lastNotifiedTotal: 2, lastNotifiedHasSecurity: false, listApt: ""
            }).action, "notify_normal")

            // OS release parsing & Debian-family check
            var uInfo = CmdBuilder.parseOsRelease("ID=ubuntu\nID_LIKE=\"debian\"\n")
            compare(uInfo.id, "ubuntu")
            compare(uInfo.idLike, "debian")
            verify(!CmdBuilder.isDebianFamilyNonUbuntu("ubuntu", "debian"))
            verify(CmdBuilder.isDebianFamilyNonUbuntu("debian", ""))
            verify(!CmdBuilder.isDebianFamilyNonUbuntu("linuxmint", "ubuntu debian"))
        }

        function test_ac4_config_command_preview_parity() {
            var ccComp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/config/configCommand.qml"))
            compare(ccComp.status, Component.Ready, ccComp.errorString())
            var cc = ccComp.createObject(harness, {
                width: 500,
                height: 600,
                cfg_hasNala: false,
                cfg_useNala: false,
                cfg_hasSnap: false,
                cfg_hasFlatpak: false,
                cfg_enableSnapUpdates: false,
                cfg_enableFlatpakUpdates: false,
                cfg_silentUpdate: false,
                cfg_notCloseCommand: false,
                cfg_includePhasedUpdates: true,
                cfg_termCmd: "konsole -e",
                cfg_termNoCloseCmd: "konsole --noclose -e",
                cfg_termNoCloseSuffix: "; exec $SHELL"
            })
            verify(cc !== null)
            try {
                wait(20)
                var seenAptPreviews = []
                var countLbls = walkItems(cc, function(it) {
                    if (it.readOnly === true && it.text && String(it.text).indexOf("apt-get -s --with-new-pkgs -o DPkg::Lock::Timeout=10 upgrade -o APT::Get::Always-Include-Phased-Updates=true") !== -1 && seenAptPreviews.indexOf(it) === -1) {
                        seenAptPreviews.push(it)
                        return true
                    }
                    return false
                })
                compare(countLbls.length, 1, "configCommand single-pass APT check preview must match CommandBuilder phased APT command")
            } finally {
                cc.destroy()
            }
        }

        function test_ac1_full_last_check_tooltip_and_legacy_mock_fallback() {
            // 1. Legacy mock without lastCheckIso must keep lastCheckTime fallback with no warnings/errors
            resetConfig()
            main.lastCheckTime = "2026-11-13 10:00"
            main.lastCheckOffline = false
            var uLegacy = createUpdater()
            var fComp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/Full.qml"))
            compare(fComp.status, Component.Ready, fComp.errorString())
            var fLegacy = fComp.createObject(harness, { width: 420, height: 500 })
            verify(fLegacy !== null)
            try {
                wait(20)
                compare(fLegacy.lastCheckFullText, "2026-11-13 10:00")
            } finally {
                fLegacy.destroy()
                uLegacy.destroy()
            }

            // 2. Full.qml with lastCheckIso displays relative label text and reveals full date+time ToolTip on hover
            var u = createUpdater()
            var sampleDate = new Date(2026, 10, 14, 9, 30, 0)
            var sampleIso = sampleDate.toISOString()
            var sampleToday = "Today " + sampleDate.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
            var uiDirUrl = Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui")
            var wrap = Qt.createQmlObject(
                'import QtQuick; import "' + uiDirUrl + '" as UI;\n' +
                'Item {\n' +
                '    width: 420; height: 500\n' +
                '    property alias fullView: fullInst\n' +
                '    property var main: QtObject {\n' +
                '        property string tApt: "0"\n' +
                '        property string tSnap: "0"\n' +
                '        property string tFlatpak: "0"\n' +
                '        property string listApt: ""\n' +
                '        property string listSnap: ""\n' +
                '        property string listFlatpak: ""\n' +
                '        property bool isChecking: false\n' +
                '        property bool isRetrying: false\n' +
                '        property bool isInstalling: false\n' +
                '        property bool isOnUpdate: false\n' +
                '        property bool isOnDebug: false\n' +
                '        property bool isUpdatingAll: false\n' +
                '        property bool hasError: false\n' +
                '        property bool updateError: false\n' +
                '        property bool connectivityError: false\n' +
                '        property bool hasCheckedOnce: true\n' +
                '        property bool isStartupDelaying: false\n' +
                '        property bool isPkgManagerBusy: false\n' +
                '        property bool lockBlockedUpdate: false\n' +
                '        property bool expanded: false\n' +
                '        property bool isPrewarmed: false\n' +
                '        property bool rebootRequired: false\n' +
                '        property bool releaseUpgradeAvailable: false\n' +
                '        property string releaseUpgradeVersion: ""\n' +
                '        property bool dismissedRebootMsg: false\n' +
                '        property bool dismissedReleaseUpgradeMsg: false\n' +
                '        property bool dismissedBusyLockMsg: false\n' +
                '        property bool dismissedOfflineMsg: false\n' +
                '        property bool dismissedStaleIndexMsg: false\n' +
                '        property bool dismissedErrorMsg: false\n' +
                '        property bool isConnected: true\n' +
                '        property string lastErrorMessage: ""\n' +
                '        property bool lastCheckOffline: false\n' +
                '        property bool aptIndexStale: false\n' +
                '        property int aptIndexAgeDays: 0\n' +
                '        property string lastCheckTime: ""\n' +
                '        property string lastCheckIso: ""\n' +
                '        property string osId: "ubuntu"\n' +
                '        property string osIdLike: "debian"\n' +
                '        property bool enableSnapUpdates: false\n' +
                '        property bool enableFlatpakUpdates: false\n' +
                '        property bool hasSnap: false\n' +
                '        property bool hasFlatpak: false\n' +
                '        property var repoErrors: ({ apt: false, snap: false, flatpak: false })\n' +
                '        property var checkErrors: ({ apt: false, snap: false, flatpak: false })\n' +
                '        property var updateErrors: ({ apt: false, snap: false, flatpak: false })\n' +
                '        property var activeUpdateJobs: ({})\n' +
                '        property var updatingRepos: ({})\n' +
                '        function isRepoBusy(repo) { return Boolean(updatingRepos[repo]) }\n' +
                '        function canUpdate(repo) { return !isChecking && !isUpdatingAll && !isRepoBusy(repo) }\n' +
                '        function canUpdatePackage(repo, pkg, appId) { return canUpdate(repo) }\n' +
                '        function isPackageBusy(repo, pkg, appId) { return false }\n' +
                '        function clearPendingRetries() {}\n' +
                '        function clearRepoErrors() {}\n' +
                '        function hasUpdate() { return (parseInt(tApt, 10) || 0) > 0 }\n' +
                '        function canUpdateApt() { return false }\n' +
                '        function canUpdateSnap() { return false }\n' +
                '        function canUpdateFlatpak() { return false }\n' +
                '        function canUpdateAll() { return false }\n' +
                '        function canCheckUpdates() { return true }\n' +
                '        function refreshAll(manual) {}\n' +
                '        function abortUpdate() {}\n' +
                '        function registerUpdateJob() {}\n' +
                '        function isHelperCommand(c) { return false }\n' +
                '    }\n' +
                '    UI.Full { id: fullInst; anchors.fill: parent }\n' +
                '}', harness)
            verify(wrap !== null)
            var mockMain = wrap.main
            var f = wrap.fullView
            mockMain.lastCheckIso = sampleIso
            mockMain.lastCheckTime = sampleToday
            mockMain.lastCheckOffline = false

            try {
                waitForRendering(wrap)
                wait(20)
                var expectedFullDateTime = sampleDate.toLocaleString(Qt.locale(), Locale.ShortFormat)
                compare(f.lastCheckFullText, expectedFullDateTime)

                var checkLbls = walkItems(f, function(it) {
                    return it.text !== undefined && String(it.text).indexOf("Last check: Today ") === 0
                })
                verify(checkLbls.length >= 1, "Full.qml must display Last check: Today ... header label")
                var lbl = checkLbls[0]

                var toolTipObj = null
                for (var i = 0; i < lbl.data.length; i++) {
                    var itemData = lbl.data[i]
                    if (itemData && itemData.text !== undefined && itemData.delay !== undefined && itemData.visible !== undefined) {
                        toolTipObj = itemData
                        break
                    }
                }
                verify(toolTipObj !== null, "lastCheckLabel must own a PlasmaComponents.ToolTip")
                compare(toolTipObj.textFormat, Text.PlainText)
                verify(!toolTipObj.visible, "ToolTip must stay hidden before hover")
                compare(toolTipObj.text, "Last check: " + expectedFullDateTime)

                mouseMove(lbl, Math.max(1, lbl.width / 2), Math.max(1, lbl.height / 2))
                tryCompare(toolTipObj, "visible", true, (toolTipObj.delay || 700) + 500)

                mockMain.lastCheckOffline = true
                wait(20)
                compare(lbl.text, "Last online check: " + sampleToday)
                compare(toolTipObj.text, "Last online check: " + expectedFullDateTime)

                mouseMove(wrap, 1, 1)
                tryCompare(toolTipObj, "visible", false, 1000)

                // Invalid non-empty lastCheckIso falls back cleanly to lastCheckTime
                mockMain.lastCheckIso = "not-an-iso"
                mockMain.lastCheckTime = "2026-11-13 10:00"
                wait(20)
                compare(f.lastCheckFullText, "2026-11-13 10:00")
            } finally {
                wrap.destroy()
                u.destroy()
            }
        }

        function test_ac3_flatpak_commit_formatting_and_version_comparison() {
            compare(CmdBuilder.shortCommitHash("f97247d9e87d0000111122223333444455556666"), "f97247d")
            compare(CmdBuilder.shortCommitHash("abc12"), "abc12")
            compare(CmdBuilder.shortCommitHash(""), "")
            compare(CmdBuilder.shortCommitHash("-"), "")

            compare(CmdBuilder.compareAppVersions("7.4.3", "7.4.1"), 1)
            compare(CmdBuilder.compareAppVersions("7.4.1", "7.4.10"), -1)
            compare(CmdBuilder.compareAppVersions("5.2", "5.2"), 0)
            compare(CmdBuilder.compareAppVersions("5.2", "5.2.0"), 0)
            compare(CmdBuilder.compareAppVersions("5.2.1", "5.2"), 1)
            compare(CmdBuilder.compareAppVersions("2.0-beta", "2.0"), -1)
            compare(CmdBuilder.compareAppVersions("2.0", "2.0-beta"), 1)
            compare(CmdBuilder.compareAppVersions("1.0rc1", "1.0"), -1)
            compare(CmdBuilder.compareAppVersions("v1.2", "1.2"), 0)
            compare(CmdBuilder.compareAppVersions("stable", "stable"), 0)
            verify(CmdBuilder.compareAppVersions("-", "47") === null)
            verify(CmdBuilder.compareAppVersions("47", "stable") === null)
            verify(CmdBuilder.compareAppVersions("master", "stable") === null)

            // 1. Legacy 6-col (no commits)
            var leg = CmdBuilder.formatFlatpakVersions("1.0", "2.0", "stable", "", "")
            compare(leg.fv, "1.0")
            compare(leg.tv, "2.0")

            // 2. Normal version increase with commits
            var norm = CmdBuilder.formatFlatpakVersions("6.8", "6.9", "6.9", "aaa11119999", "bbb22229999")
            compare(norm.fv, "6.8 (aaa1111)")
            compare(norm.tv, "6.9 (bbb2222)")

            // 3. Identical version rebuild
            var reb = CmdBuilder.formatFlatpakVersions("5.2", "5.2", "stable", "f97247d9e87d", "3e510e350730")
            compare(reb.fv, "5.2 (f97247d)")
            compare(reb.tv, "5.2 (3e510e3)")

            // 4. Empty version extension (branch fallback "stable") and dash fallback
            var ext = CmdBuilder.formatFlatpakVersions("stable", "stable", "stable", "2bbd555a9031", "102459c033d4")
            compare(ext.fv, "stable (2bbd555)")
            compare(ext.tv, "stable (102459c)")
            var dashFallback = CmdBuilder.formatFlatpakVersions("-", "-", "stable", "aaa11119999", "bbb22229999")
            compare(dashFallback.fv, "aaa1111")
            compare(dashFallback.tv, "stable (bbb2222)")

            // 5. Single-sided commits (remote-only and stale without toCommit)
            var remoteOnly = CmdBuilder.formatFlatpakVersions("-", "2.0", "stable", "", "eee55556666")
            compare(remoteOnly.fv, "-")
            compare(remoteOnly.tv, "2.0 (eee5555)")
            var staleNoTc = CmdBuilder.formatFlatpakVersions("7.4.3", "7.4.1", "stable", "3da0f2a359b0", "")
            compare(staleNoTc.fv, "7.4.3 (3da0f2a)")
            compare(staleNoTc.tv, "7.4.1 (meta)")
            verify(CmdBuilder.parseFlatpakStaleMetadata(staleNoTc.fv, staleNoTc.tv) === null)

            // 6. Regressed remote AppStream metadata
            var reg = CmdBuilder.formatFlatpakVersions("7.4.3", "7.4.1", "stable", "3da0f2a359b0", "9fe9eee3feec")
            compare(reg.fv, "7.4.3 (3da0f2a)")
            compare(reg.tv, "9fe9eee (meta: 7.4.1)")

            var parsedStale = CmdBuilder.parseFlatpakStaleMetadata(reg.fv, reg.tv)
            verify(parsedStale !== null)
            compare(parsedStale.commit, "9fe9eee")
            compare(parsedStale.installedVer, "7.4.3")
            compare(parsedStale.remoteMetaVer, "7.4.1")
            verify(CmdBuilder.parseFlatpakStaleMetadata(reb.fv, reb.tv) === null)
            verify(CmdBuilder.parseFlatpakStaleMetadata("<img src=x>", "9fe9eee (meta: 7.4.1)") === null)
            verify(CmdBuilder.parseFlatpakStaleMetadata("7.4.3 (3da0f2a)", "9fe9eee (meta: <b>1.0</b>)") === null)
        }

        function test_ac3_full_inject_flatpak_commits_and_listitem_display() {
            resetConfig()
            var cfg = PlasmoidMod.Plasmoid.configuration
            var origHasFlatpak = cfg.hasFlatpak
            var origEnableFlatpak = cfg.enableFlatpakUpdates
            var origGroup = cfg.groupUpdates
            var origTvCustom = cfg.tvUseCustomColor
            var origTvColor = cfg.tvColor
            try {
                cfg.hasFlatpak = true
                cfg.enableFlatpakUpdates = true
                cfg.groupUpdates = false
                cfg.tvUseCustomColor = false

                main.expanded = true
                main.isPrewarmed = true
                main.tFlatpak = "4"
                main.listFlatpak = [
                    "org.blender.Blender\tBlender\tflatpak\t5.2\t5.2\tstable\tf97247d9e87d\t3e510e350730",
                    "org.blender.Blender.Codecs\tCodecs\tflatpak\tstable\tstable\tstable\t2bbd555a9031\t102459c033d4",
                    "org.telegram.desktop\tTelegram Desktop\tflatpak\t7.4.3\t7.4.1\tstable\t3da0f2a359b0\t9fe9eee3feec",
                    "org.legacy.App\tLegacy App\tflatpak\t1.0\t2.0\tstable"
                ].join("\n")

                var u = createUpdater()
                harness.updater = u
                var fComp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/Full.qml"))
                compare(fComp.status, Component.Ready, fComp.errorString())
                var f = fComp.createObject(harness, { width: 420, height: 500 })
                verify(f !== null)
                try {
                    waitForRendering(f)
                    wait(30)
                    var items = walkItems(f, function(it) {
                        return it.websiteUrl !== undefined && it.appId !== undefined && it.fv !== undefined
                    })
                    var byApp = {}
                    for (var i = 0; i < items.length; i++) {
                        byApp[items[i].appId] = items[i]
                    }
                    verify(byApp["org.blender.Blender"] !== undefined, "Blender ListItem missing")
                    compare(byApp["org.blender.Blender"].fv, "5.2 (f97247d)")
                    compare(byApp["org.blender.Blender"].tv, "5.2 (3e510e3)")

                    verify(byApp["org.blender.Blender.Codecs"] !== undefined, "Codecs ListItem missing")
                    compare(byApp["org.blender.Blender.Codecs"].fv, "stable (2bbd555)")
                    compare(byApp["org.blender.Blender.Codecs"].tv, "stable (102459c)")

                    verify(byApp["org.telegram.desktop"] !== undefined, "Telegram ListItem missing")
                    compare(byApp["org.telegram.desktop"].fv, "7.4.3 (3da0f2a)")
                    compare(byApp["org.telegram.desktop"].tv, "9fe9eee (meta: 7.4.1)")

                    verify(byApp["org.legacy.App"] !== undefined, "Legacy 6-col ListItem missing")
                    compare(byApp["org.legacy.App"].fv, "1.0")
                    compare(byApp["org.legacy.App"].tv, "2.0")
                } finally {
                    f.destroy()
                }

                // Direct ListItem seam test: neutralTextColor + tooltip on regressed metadata vs normal positiveTextColor
                var liComp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/components/ListItem.qml"))
                compare(liComp.status, Component.Ready, liComp.errorString())

                var liNorm = liComp.createObject(harness, {
                    width: 400, height: 60,
                    name: "Blender", repo: "flatpak",
                    fv: "5.2 (f97247d)", tv: "5.2 (3e510e3)",
                    branch: "stable", websiteUrl: "", appId: "org.blender.Blender"
                })
                verify(liNorm !== null)
                try {
                    waitForRendering(liNorm)
                    verify(liNorm.staleMetaInfo === null)
                    verify(liNorm.generateVersion().indexOf(String(Kirigami.Theme.positiveTextColor)) !== -1, "Non-regressed Flatpak rebuild must keep positiveTextColor")
                    var normLabels = walkItems(liNorm, function(it) {
                        return it.text !== undefined && String(it.text).indexOf("5.2 (3e510e3)") !== -1
                    })
                    verify(normLabels.length >= 1)
                    var normLbl = normLabels[0]
                    var normTip = null
                    for (var n = 0; n < normLbl.data.length; n++) {
                        var nd = normLbl.data[n]
                        if (nd && nd.text !== undefined && nd.delay !== undefined && nd.visible !== undefined) {
                            normTip = nd
                            break
                        }
                    }
                    verify(normTip !== null)
                    compare(normTip.text, "")
                    mouseMove(normLbl, Math.max(1, normLbl.width / 2), Math.max(1, normLbl.height / 2))
                    wait((normTip.delay || 700) + 150)
                    verify(!normTip.visible, "Non-stale Flatpak ListItem must keep ToolTip hidden on hover")
                    mouseMove(harness, 1, 1)
                } finally {
                    liNorm.destroy()
                }

                // Non-flatpak item must ignore (meta: ...) pattern and HTML-escape tv
                var liApt = liComp.createObject(harness, {
                    width: 400, height: 60,
                    name: "<b>pkg</b>", repo: "apt",
                    fv: "1.0", tv: "<img src=y>9fe9eee (meta: 7.4.1)",
                    branch: "", websiteUrl: "", appId: "pkg"
                })
                verify(liApt !== null)
                try {
                    verify(liApt.staleMetaInfo === null, "Non-flatpak ListItem must not trigger Flatpak staleMetaInfo")
                    verify(liApt.generateName().indexOf("&lt;b&gt;pkg") !== -1)
                    verify(liApt.generateVersion().indexOf("&lt;img src=y&gt;9fe9eee") !== -1)
                    compare(walkItems(liApt, function(it) { return it.text !== undefined && String(it.text).indexOf("<img") !== -1 }).length, 0)
                } finally {
                    liApt.destroy()
                }

                var liStale = liComp.createObject(harness, {
                    width: 400, height: 60,
                    name: "Telegram Desktop", repo: "flatpak",
                    fv: "7.4.3 (3da0f2a)", tv: "9fe9eee (meta: 7.4.1)",
                    branch: "stable", websiteUrl: "", appId: "org.telegram.desktop"
                })
                verify(liStale !== null)
                try {
                    waitForRendering(liStale)
                    verify(liStale.staleMetaInfo !== null, "Regressed Flatpak metadata must populate staleMetaInfo")
                    var verHtml = liStale.generateVersion()
                    verify(verHtml.indexOf(String(Kirigami.Theme.neutralTextColor)) !== -1, "Regressed Flatpak metadata must use neutralTextColor instead of positiveTextColor")

                    cfg.tvUseCustomColor = true
                    cfg.tvColor = "#123456"
                    verify(liStale.generateVersion().indexOf("#123456") !== -1, "Custom tvColor must override stale neutralTextColor when enabled")
                    cfg.tvUseCustomColor = false

                    var verLabels = walkItems(liStale, function(it) {
                        return it.text !== undefined && String(it.text).indexOf("9fe9eee (meta: 7.4.1)") !== -1
                    })
                    verify(verLabels.length >= 1, "Version label not found on ListItem")
                    var verLbl = verLabels[0]

                    var staleTip = null
                    for (var j = 0; j < verLbl.data.length; j++) {
                        var d = verLbl.data[j]
                        if (d && d.text !== undefined && d.delay !== undefined && d.visible !== undefined) {
                            staleTip = d
                            break
                        }
                    }
                    verify(staleTip !== null, "ListItem version label must own a PlasmaComponents.ToolTip")
                    compare(staleTip.textFormat, Text.PlainText)
                    verify(staleTip.text.indexOf("9fe9eee") !== -1 && staleTip.text.indexOf("7.4.3") !== -1 && staleTip.text.indexOf("7.4.1") !== -1)
                    verify(!staleTip.visible)

                    mouseMove(verLbl, Math.max(1, verLbl.width / 2), Math.max(1, verLbl.height / 2))
                    tryCompare(staleTip, "visible", true, (staleTip.delay || 700) + 500)

                    mouseMove(harness, 1, 1)
                    tryCompare(staleTip, "visible", false, 1000)
                } finally {
                    liStale.destroy()
                    u.destroy()
                }
            } finally {
                cfg.hasFlatpak = origHasFlatpak
                cfg.enableFlatpakUpdates = origEnableFlatpak
                cfg.groupUpdates = origGroup
                cfg.tvUseCustomColor = origTvCustom
                cfg.tvColor = origTvColor
                main.listFlatpak = ""
                main.tFlatpak = "0"
                main.expanded = false
                main.isPrewarmed = false
            }
        }

        function test_w1_1_compact_pill_badge_refresh_centering_and_separated_counts() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            var origDot = cfg.mainDot
            var origSep = cfg.separateResult
            var origSepStr = cfg.separator
            var origSnap = cfg.hasSnap
            var origFlatpak = cfg.hasFlatpak
            var origEnSnap = cfg.enableSnapUpdates
            var origEnFlatpak = cfg.enableFlatpakUpdates
            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/Compact.qml"))
            compare(comp.status, Component.Ready, comp.errorString())

            try {
                // Case 1: Refresh pill badge renders centered view-refresh-symbolic icon without Kirigami.Badge
                cfg.mainDot = false
                cfg.separateResult = false
                main.hasError = false
                main.isChecking = true
                main.tApt = "0"
                var refItem = comp.createObject(harness, { width: 48, height: 48 })
                verify(refItem !== null)
                try {
                    waitForRendering(refItem)
                    var pills = walkItems(refItem, function(it) { return it.customColor !== undefined && it.text !== undefined })
                    compare(pills.length, 1, "Expected self-contained pill badge exposing customColor/text")
                    var pill = pills[0]
                    verify(pill.visible, "Refresh pill badge must be visible while checking")
                    compare(pill.text, "")
                    verify(String(pill).indexOf("Badge") === -1, "Must not use Kirigami.Badge or BadgeOverlay: " + String(pill))
                    var icons = walkItems(pill, function(it) { return it.visible && it.source !== undefined && String(it.source) === "view-refresh-symbolic" })
                    compare(icons.length, 1, "Refresh badge must display view-refresh-symbolic icon")
                    // Pixel-level centering check inside the rendered pill bounding box
                    var refImg = grabImage(refItem)
                    var pos = pill.mapToItem(refItem, 0, 0)
                    var px0 = Math.max(0, Math.floor(pos.x))
                    var py0 = Math.max(0, Math.floor(pos.y))
                    var px1 = Math.min(refImg.width - 1, Math.ceil(pos.x + pill.width) - 1)
                    var py1 = Math.min(refImg.height - 1, Math.ceil(pos.y + pill.height) - 1)
                    var bgPixel = refImg.pixel(Math.min(px0 + 2, px1), Math.floor((py0 + py1) / 2))
                    var minX = px1 + 1
                    var maxX = px0 - 1
                    for (var y = py0 + 2; y <= py1 - 2; y++) {
                        for (var x = px0 + 2; x <= px1 - 2; x++) {
                            var p = refImg.pixel(x, y)
                            var diff = Math.abs(p.r - bgPixel.r) + Math.abs(p.g - bgPixel.g) + Math.abs(p.b - bgPixel.b)
                            if (diff > 0.15) {
                                if (x < minX) minX = x
                                if (x > maxX) maxX = x
                            }
                        }
                    }
                    verify(minX <= maxX, "Refresh icon pixels must render inside pill badge")
                    var leftGap = minX - px0
                    var rightGap = px1 - maxX
                    verify(Math.abs(leftGap - rightGap) <= 2, "Refresh glyph off-center inside pill badge (leftGap=" + leftGap + ", rightGap=" + rightGap + ")")
                } finally {
                    refItem.destroy()
                }

                // Case 2: Separated multi-source pill expands cleanly
                main.isChecking = false
                cfg.separateResult = true
                cfg.separator = "~"
                cfg.hasSnap = true
                cfg.hasFlatpak = true
                cfg.enableSnapUpdates = true
                cfg.enableFlatpakUpdates = true
                main.hasSnap = true
                main.hasFlatpak = true
                main.enableSnapUpdates = true
                main.enableFlatpakUpdates = true
                main.tApt = "3"
                main.tSnap = "1"
                main.tFlatpak = "2"
                var sepItem = comp.createObject(harness, { width: 64, height: 48 })
                verify(sepItem !== null)
                try {
                    waitForRendering(sepItem)
                    var sepPills = walkItems(sepItem, function(it) { return it.customColor !== undefined && it.text === "3~1~2" })
                    compare(sepPills.length, 1, "Separated pill must show 3~1~2")
                    verify(sepPills[0].width > sepPills[0].height, "Multi-character separated pill must expand horizontally")
                } finally {
                    sepItem.destroy()
                }
            } finally {
                main.isChecking = false
                main.tApt = "0"
                main.tSnap = "0"
                main.tFlatpak = "0"
                cfg.mainDot = origDot
                cfg.separateResult = origSep
                cfg.separator = origSepStr
                cfg.hasSnap = origSnap
                cfg.hasFlatpak = origFlatpak
                cfg.enableSnapUpdates = origEnSnap
                cfg.enableFlatpakUpdates = origEnFlatpak
                main.hasSnap = origSnap
                main.hasFlatpak = origFlatpak
                main.enableSnapUpdates = origEnSnap
                main.enableFlatpakUpdates = origEnFlatpak
            }
        }

        function test_w1_2_single_package_no_remove_apt_only_never_nala() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            var origCmd = cfg.updateCommandOne
            var origNala = cfg.useNala
            var origHasNala = cfg.hasNala
            var origSilent = cfg.silentUpdate
            try {
                // 1. Default terminal apt single-package enforces --no-remove
                cfg.silentUpdate = false
                cfg.useNala = false
                cfg.hasNala = false
                cfg.updateCommandOne = "sudo apt install --only-upgrade"
                var u = createUpdater()
                try {
                    cmd.reset()
                    u.launchOneUpdate("curl", "apt", "curl")
                    compare(cmd.executed.length, 1)
                    verify(cmd.executed[0].indexOf("--no-remove") !== -1, "Default apt single-package must include --no-remove: " + cmd.executed[0])
                    verify(cmd.executed[0].indexOf("--only-upgrade") !== -1, "Must keep --only-upgrade: " + cmd.executed[0])
                    verify(cmd.executed[0].indexOf(" -- curl") !== -1)

                    // 2. Custom apt-get single-package enforces --no-remove
                    cfg.updateCommandOne = "sudo apt-get install --only-upgrade"
                    u.updateCommandOne = cfg.updateCommandOne
                    cmd.reset()
                    u.launchOneUpdate("curl", "apt", "curl")
                    compare(cmd.executed.length, 1)
                    verify(cmd.executed[0].indexOf("apt-get") !== -1 && cmd.executed[0].indexOf("--no-remove") !== -1, "apt-get single-package must include --no-remove: " + cmd.executed[0])

                    // 3. Silent single-package apt-get enforces --no-remove
                    cfg.silentUpdate = true
                    u.silentUpdate = true
                    cmd.reset()
                    u.launchOneUpdate("curl", "apt", "curl")
                    compare(cmd.executed.length, 1)
                    verify(cmd.executed[0].indexOf("install --only-upgrade --no-remove -yq -- curl") !== -1, "Silent apt-get single-package must include --no-remove: " + cmd.executed[0])

                    // 4. Nala (toggle and custom command) MUST NEVER receive --no-remove
                    cfg.silentUpdate = false
                    u.silentUpdate = false
                    cfg.useNala = true
                    cfg.hasNala = true
                    u.useNala = true
                    cfg.updateCommandOne = "sudo apt install --only-upgrade"
                    u.updateCommandOne = cfg.updateCommandOne
                    cmd.reset()
                    u.launchOneUpdate("curl", "apt", "curl")
                    compare(cmd.executed.length, 1)
                    verify(cmd.executed[0].indexOf("nala install --no-autoremove") !== -1, "Expected nala --no-autoremove: " + cmd.executed[0])
                    compare(cmd.executed[0].indexOf("--no-remove"), -1, "Nala must NEVER receive --no-remove: " + cmd.executed[0])

                    cfg.updateCommandOne = "sudo nala install"
                    u.updateCommandOne = cfg.updateCommandOne
                    cmd.reset()
                    u.launchOneUpdate("curl", "apt", "curl")
                    compare(cmd.executed.length, 1)
                    verify(cmd.executed[0].indexOf("--no-autoremove") !== -1)
                    compare(cmd.executed[0].indexOf("--no-remove"), -1, "Custom nala command must NEVER receive --no-remove: " + cmd.executed[0])

                    // 5. apt-fast must NOT receive --no-remove
                    cfg.useNala = false
                    u.useNala = false
                    cfg.updateCommandOne = "sudo apt-fast install --only-upgrade -y"
                    u.updateCommandOne = cfg.updateCommandOne
                    cmd.reset()
                    u.launchOneUpdate("curl", "apt", "curl")
                    compare(cmd.executed.length, 1)
                    compare(cmd.executed[0].indexOf("--no-remove"), -1, "apt-fast must not receive --no-remove: " + cmd.executed[0])
                } finally {
                    u.destroy()
                }
            } finally {
                cfg.updateCommandOne = origCmd
                cfg.useNala = origNala
                cfg.hasNala = origHasNala
                cfg.silentUpdate = origSilent
            }
        }

        function test_w1_2_full_terminal_cancel_inline_confirmation_and_long_running_banner() {
            var u = createUpdater()
            var uiDirUrl = Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui")
            var wrap = Qt.createQmlObject(
                'import QtQuick; import "' + uiDirUrl + '" as UI;\n' +
                'Item {\n' +
                '    width: 420; height: 500\n' +
                '    property alias fullView: fullInst\n' +
                '    property int abortCount: 0\n' +
                '    property var main: QtObject {\n' +
                '        property string tApt: "1"\n' +
                '        property string tSnap: "0"\n' +
                '        property string tFlatpak: "0"\n' +
                '        property string listApt: "curl 1.0 -> 2.0 Ubuntu/noble"\n' +
                '        property string listSnap: ""\n' +
                '        property string listFlatpak: ""\n' +
                '        property bool isChecking: false\n' +
                '        property bool isRetrying: false\n' +
                '        property bool isInstalling: true\n' +
                '        property bool isOnUpdate: true\n' +
                '        property bool hasActiveSilentUpdate: false\n' +
                '        property bool hasActiveTerminalUpdate: true\n' +
                '        property bool silentUpdateLongRunning: false\n' +
                '        property bool dismissedLongRunningMsg: false\n' +
                '        property bool isOnDebug: false\n' +
                '        property bool isUpdatingAll: true\n' +
                '        property bool hasError: false\n' +
                '        property bool updateError: false\n' +
                '        property bool connectivityError: false\n' +
                '        property bool hasCheckedOnce: true\n' +
                '        property bool isStartupDelaying: false\n' +
                '        property bool isPkgManagerBusy: false\n' +
                '        property bool lockBlockedUpdate: false\n' +
                '        property bool expanded: true\n' +
                '        property bool isPrewarmed: true\n' +
                '        property bool rebootRequired: false\n' +
                '        property bool releaseUpgradeAvailable: false\n' +
                '        property string releaseUpgradeVersion: ""\n' +
                '        property bool dismissedRebootMsg: false\n' +
                '        property bool dismissedReleaseUpgradeMsg: false\n' +
                '        property bool dismissedBusyLockMsg: false\n' +
                '        property bool dismissedOfflineMsg: false\n' +
                '        property bool dismissedStaleIndexMsg: false\n' +
                '        property bool dismissedErrorMsg: false\n' +
                '        property bool isConnected: true\n' +
                '        property string lastErrorMessage: ""\n' +
                '        property bool lastCheckOffline: false\n' +
                '        property bool aptIndexStale: false\n' +
                '        property int aptIndexAgeDays: 0\n' +
                '        property string lastCheckTime: ""\n' +
                '        property string lastCheckIso: ""\n' +
                '        property string osId: "ubuntu"\n' +
                '        property string osIdLike: "debian"\n' +
                '        property bool enableSnapUpdates: false\n' +
                '        property bool enableFlatpakUpdates: false\n' +
                '        property bool hasSnap: false\n' +
                '        property bool hasFlatpak: false\n' +
                '        property var repoErrors: ({ apt: false, snap: false, flatpak: false })\n' +
                '        property var checkErrors: ({ apt: false, snap: false, flatpak: false })\n' +
                '        property var updateErrors: ({ apt: false, snap: false, flatpak: false })\n' +
                '        property var activeUpdateJobs: ({})\n' +
                '        property var updatingRepos: ({ apt: true })\n' +
                '        function isRepoBusy(repo) { return Boolean(updatingRepos[repo]) }\n' +
                '        function canUpdate(repo) { return false }\n' +
                '        function canUpdatePackage(repo, pkg, appId) { return false }\n' +
                '        function isPackageBusy(repo, pkg, appId) { return false }\n' +
                '        function clearPendingRetries() {}\n' +
                '        function clearRepoErrors() {}\n' +
                '        function hasUpdate() { return true }\n' +
                '        function canUpdateAll() { return false }\n' +
                '        function refreshAll(manual) {}\n' +
                '        function abortUpdate() { abortCount += 1 }\n' +
                '        function registerUpdateJob() {}\n' +
                '        function isHelperCommand(c) { return false }\n' +
                '    }\n' +
                '    UI.Full { id: fullInst; anchors.fill: parent }\n' +
                '}', harness)
            verify(wrap !== null)
            var f = wrap.fullView
            var m = wrap.main
            try {
                wait(30)
                var cancelBtns = walkItems(f, function(it) { return it.visible && it.text === "Cancel update" && typeof it.clicked === "function" })
                verify(cancelBtns.length >= 1, "Cancel update button must be visible while updating")

                // Single click during terminal update opens confirmation without calling abortUpdate
                cancelBtns[0].clicked()
                wait(20)
                compare(wrap.abortCount, 0, "Single click on cancel during terminal update must NOT immediately abort")
                verify(f.pendingTerminalCancelConfirm, "Terminal cancel must arm inline confirmation")
                var confirmMsgs = walkItems(f, function(it) { return it.visible && it.actions && it.text !== undefined && String(it.text).indexOf("Close the active update terminal") !== -1 })
                verify(confirmMsgs.length >= 1, "Inline confirmation banner must be visible")

                function pickAction(msgItem, label) {
                    for (var ai = 0; ai < msgItem.actions.length; ai++) {
                        if (String(msgItem.actions[ai].text) === label) return msgItem.actions[ai]
                    }
                    return null
                }

                // Clicking "Keep Running" dismisses confirmation without aborting
                var keepAct = pickAction(confirmMsgs[0], "Keep Running")
                verify(keepAct !== null, "Keep Running action must exist")
                keepAct.trigger()
                wait(20)
                compare(wrap.abortCount, 0)
                verify(!f.pendingTerminalCancelConfirm)

                // Re-arm and confirm "Terminate Terminal"
                cancelBtns[0].clicked()
                wait(20)
                var termAct = pickAction(confirmMsgs[0], "Terminate Terminal")
                verify(termAct !== null, "Terminate Terminal action must exist")
                termAct.trigger()
                wait(20)
                compare(wrap.abortCount, 1, "Explicit Terminate Terminal action must invoke abortUpdate")
                verify(!f.pendingTerminalCancelConfirm)

                // Silent update >10 min long-running banner is visible and dismissible
                m.hasActiveTerminalUpdate = false
                m.hasActiveSilentUpdate = true
                m.silentUpdateLongRunning = true
                wait(20)
                var longMsgs = walkItems(f, function(it) { return it.visible && it.text !== undefined && String(it.text).indexOf("over 10 minutes") !== -1 })
                verify(longMsgs.length >= 1, "Long-running silent update warning banner must display")
                cancelBtns[0].clicked()
                wait(20)
                compare(wrap.abortCount, 2, "Silent update cancel invokes abortUpdate directly without terminal prompt")
            } finally {
                wrap.destroy()
                u.destroy()
            }
        }

        function test_w1_3_config_notification_documents_security_bypass() {
            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/config/configNotification.qml"))
            compare(comp.status, Component.Ready, comp.errorString())
            var page = comp.createObject(harness, { width: 480, height: 480 })
            verify(page !== null)
            try {
                wait(20)
                var infoMsgs = walkItems(page, function(it) {
                    return it.visible && it.text !== undefined && String(it.text).indexOf("security updates") !== -1
                })
                verify(infoMsgs.length >= 1, "configNotification.qml must document security update threshold/startup bypass")
                var txt = String(infoMsgs[0].text)
                verify(txt.indexOf("critical") !== -1 && txt.indexOf("threshold") !== -1, "Documentation must mention threshold bypass and critical urgency: " + txt)
            } finally {
                page.destroy()
            }
        }

        function test_w2_1_parse_fwupd_json_and_guidance_cmd_seams() {
            // 1. buildListFwupdCmd invariants
            var listCmd = CmdBuilder.buildListFwupdCmd()
            verify(listCmd.indexOf("LC_ALL=C timeout --kill-after=5s 20s fwupdmgr get-updates --json") !== -1, "Missing passive fwupdmgr get-updates --json command: " + listCmd)
            compare(listCmd.indexOf("fwupdmgr refresh"), -1, "Passive check command must NEVER call fwupdmgr refresh")
            compare(listCmd.indexOf("pkexec"), -1, "Passive check command must NEVER call pkexec")

            // 2. parseFwupdJson: empty Devices, missing Releases, valid pending devices, URL sanitization, deduplication, malformed JSON
            var emptyRes = CmdBuilder.parseFwupdJson('{"Devices": []}')
            verify(emptyRes.ok)
            compare(emptyRes.items.length, 0)
            compare(emptyRes.tsv, "")

            var pendingRes = CmdBuilder.parseFwupdJson(JSON.stringify({
                Devices: [
                    { DeviceId: "skip-no-rel", Name: "Keyboard", Version: "1.0" },
                    { DeviceId: "skip-empty-rel", Name: "Mouse", Version: "1.0", Releases: [] },
                    {
                        DeviceId: "dev-1",
                        Name: "ThinkPad\tBIOS\nFirmware",
                        Version: "0.1.32",
                        Releases: [
                            { Version: "0.1.35", Homepage: "file:///etc/passwd", DetailsUrl: "https://fwupd.org/lvfs/devices/dev-1" }
                        ]
                    },
                    {
                        DeviceId: "dev-1",
                        Name: "Duplicate Should Skip",
                        Version: "0.1.32",
                        Releases: [{ Version: "0.1.36" }]
                    },
                    {
                        DeviceId: "dev-2",
                        Name: "UEFI dbx",
                        Version: "217",
                        Releases: [{ Version: "371", Homepage: "javascript:alert(1)" }]
                    }
                ]
            }))
            verify(pendingRes.ok)
            compare(pendingRes.items.length, 2)
            compare(pendingRes.items[0].name, "ThinkPad BIOS Firmware")
            compare(pendingRes.items[0].fv, "0.1.32")
            compare(pendingRes.items[0].tv, "0.1.35")
            compare(pendingRes.items[0].url, "https://fwupd.org/lvfs/devices/dev-1")
            compare(pendingRes.items[1].name, "UEFI dbx")
            compare(pendingRes.items[1].url, "")
            compare(pendingRes.tsv.split("\n").length, 2)

            verify(!CmdBuilder.parseFwupdJson("").ok)
            verify(!CmdBuilder.parseFwupdJson("{broken").ok)
            verify(!CmdBuilder.parseFwupdJson("[]").ok)
            verify(!CmdBuilder.parseFwupdJson('{"error":"daemon"}').ok)
            compare(CmdBuilder.getPackageInfoUrl("fwupd", "System Firmware", "dev-1", "ubuntu", "debian"), "")
            compare(CmdBuilder.sanitizeHttpUrl("https://fwupd.org/lvfs"), "https://fwupd.org/lvfs")
            compare(CmdBuilder.sanitizeHttpUrl("javascript:alert(1)"), "")
            compare(CmdBuilder.sanitizeHttpUrl("file:///etc/shadow"), "")

            // 3. buildFwupdGuidanceCmd invariants
            var discCmd = CmdBuilder.buildFwupdGuidanceCmd({ preferTerminal: false, termCmd: "konsole -e bash -c" })
            verify(discCmd.indexOf("command -v plasma-discover") !== -1)
            verify(discCmd.indexOf("plasma-discover --mode update") !== -1)
            verify(discCmd.indexOf("konsole -e bash -c") !== -1)
            compare(discCmd.indexOf("pkexec"), -1)

            var termOnlyCmd = CmdBuilder.buildFwupdGuidanceCmd({ preferTerminal: true, termCmd: "konsole -e bash -c" })
            compare(termOnlyCmd.indexOf("plasma-discover"), -1, "preferTerminal=true must bypass Discover")
            verify(termOnlyCmd.indexOf("fwupdmgr get-updates") !== -1)
            compare(termOnlyCmd.indexOf("pkexec"), -1)

            var noTermDiscCmd = CmdBuilder.buildFwupdGuidanceCmd({ preferTerminal: false, termCmd: "" })
            verify(noTermDiscCmd.indexOf("plasma-discover --mode update") !== -1)
            verify(noTermDiscCmd.indexOf("exit 127") !== -1)

            // 4. evaluateNotification counts fwupd when enabled & present
            var fwNotif = CmdBuilder.evaluateNotification({
                numApt: 0, numSnap: 0, numFlatpak: 0, numFwupd: 2,
                enableSnap: false, hasSnap: false, enableFlatpak: false, hasFlatpak: false,
                enableFwupd: true, hasFwupd: true,
                notifyOnUpdates: true, notifyOnStartup: true, busy: false, expanded: false, threshold: 2,
                previousTotal: -1, lastNotifiedTotal: 0, lastNotifiedHasSecurity: false, listApt: ""
            })
            compare(fwNotif.action, "notify_normal")
            compare(fwNotif.currentTotal, 2)
        }

        function test_w2_2_fwupd_ui_compact_tooltip_full_and_config_command() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            var origHasFwupd = cfg.hasFwupd
            var origEnFwupd = cfg.enableFwupdUpdates
            var origHasSnap = cfg.hasSnap
            var origEnSnap = cfg.enableSnapUpdates
            var origHasFlatpak = cfg.hasFlatpak
            var origEnFlatpak = cfg.enableFlatpakUpdates
            var origSep = cfg.separateResult
            var origSepStr = cfg.separator
            var origDot = cfg.mainDot
            var origSecondDot = cfg.secondDot
            var origGroup = cfg.groupUpdates
            var origSilent = cfg.silentUpdate

            var uiDirUrl = Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui")
            var u = createUpdater()
            harness.updater = u
            try {
                cfg.hasSnap = true
                cfg.enableSnapUpdates = true
                cfg.hasFlatpak = false
                cfg.enableFlatpakUpdates = false
                cfg.hasFwupd = true
                cfg.enableFwupdUpdates = true
                cfg.separateResult = false
                cfg.separator = "~"
                cfg.mainDot = false
                cfg.secondDot = false
                cfg.groupUpdates = true

                var wrap = Qt.createQmlObject(
                    'import QtQuick; import "' + uiDirUrl + '" as UI;\n' +
                    'Item {\n' +
                    '    width: 460; height: 540\n' +
                    '    property alias compactView: cInst\n' +
                    '    property alias tooltipView: tInst\n' +
                    '    property alias fullView: fInst\n' +
                    '    property var main: QtObject {\n' +
                    '        property string tApt: "0"\n' +
                    '        property string tSnap: "0"\n' +
                    '        property string tFlatpak: "0"\n' +
                    '        property string tFwupd: "2"\n' +
                    '        property string listApt: ""\n' +
                    '        property string listSnap: ""\n' +
                    '        property string listFlatpak: ""\n' +
                    '        property string listFwupd: "dev-bios-1\\tSystem Firmware\\tfwupd\\t0.1.32\\t0.1.35\\thttps://fwupd.org/lvfs/dev-1\\ndev-nvme-2\\tNVMe SSD\\tfwupd\\t1B2Q\\t2B2Q\\t"\n' +
                    '        property bool isChecking: false\n' +
                    '        property bool isRetrying: false\n' +
                    '        property bool isInstalling: false\n' +
                    '        property bool isOnUpdate: false\n' +
                    '        property bool hasActiveSilentUpdate: false\n' +
                    '        property bool hasActiveTerminalUpdate: false\n' +
                    '        property bool silentUpdateLongRunning: false\n' +
                    '        property bool dismissedLongRunningMsg: false\n' +
                    '        property bool isOnDebug: false\n' +
                    '        property bool isUpdatingAll: false\n' +
                    '        property bool hasError: false\n' +
                    '        property bool updateError: false\n' +
                    '        property bool connectivityError: false\n' +
                    '        property bool hasCheckedOnce: true\n' +
                    '        property bool isStartupDelaying: false\n' +
                    '        property bool isPkgManagerBusy: false\n' +
                    '        property bool lockBlockedUpdate: false\n' +
                    '        property bool expanded: true\n' +
                    '        property bool isPrewarmed: true\n' +
                    '        property bool rebootRequired: false\n' +
                    '        property bool releaseUpgradeAvailable: false\n' +
                    '        property string releaseUpgradeVersion: ""\n' +
                    '        property bool dismissedRebootMsg: false\n' +
                    '        property bool dismissedReleaseUpgradeMsg: false\n' +
                    '        property bool dismissedBusyLockMsg: false\n' +
                    '        property bool dismissedOfflineMsg: false\n' +
                    '        property bool dismissedStaleIndexMsg: false\n' +
                    '        property bool dismissedErrorMsg: false\n' +
                    '        property bool isConnected: true\n' +
                    '        property string lastErrorMessage: ""\n' +
                    '        property bool lastCheckOffline: false\n' +
                    '        property bool aptIndexStale: false\n' +
                    '        property int aptIndexAgeDays: 0\n' +
                    '        property string lastCheckTime: "Today 12:00"\n' +
                    '        property string lastCheckIso: ""\n' +
                    '        property string osId: "ubuntu"\n' +
                    '        property string osIdLike: "debian"\n' +
                    '        property bool enableSnapUpdates: true\n' +
                    '        property bool enableFlatpakUpdates: false\n' +
                    '        property bool enableFwupdUpdates: true\n' +
                    '        property bool hasSnap: true\n' +
                    '        property bool hasFlatpak: false\n' +
                    '        property bool hasFwupd: true\n' +
                    '        property var repoErrors: ({ apt: false, snap: false, flatpak: false, fwupd: false })\n' +
                    '        property var checkErrors: ({ apt: false, snap: false, flatpak: false, fwupd: false })\n' +
                    '        property var updateErrors: ({ apt: false, snap: false, flatpak: false })\n' +
                    '        property var activeUpdateJobs: ({})\n' +
                    '        property var updatingRepos: ({ apt: false, snap: false, flatpak: false })\n' +
                    '        function isRepoBusy(repo) { return Boolean(updatingRepos[repo]) }\n' +
                    '        function canUpdate(repo) { return repo !== "fwupd" && !isChecking && !isUpdatingAll && !isRepoBusy(repo) }\n' +
                    '        function canUpdatePackage(repo, pkg, appId) { return canUpdate(repo) }\n' +
                    '        function isPackageBusy(repo, pkg, appId) { return false }\n' +
                    '        function hasInstallableUpdate() { return (parseInt(tApt, 10) || 0) + (enableSnapUpdates && hasSnap ? (parseInt(tSnap, 10) || 0) : 0) + (enableFlatpakUpdates && hasFlatpak ? (parseInt(tFlatpak, 10) || 0) : 0) > 0 }\n' +
                    '        function hasUpdate() { return hasInstallableUpdate() || (enableFwupdUpdates && hasFwupd && (parseInt(tFwupd, 10) || 0) > 0) }\n' +
                    '        function canUpdateAll() { return hasInstallableUpdate() && !isChecking && !isInstalling }\n' +
                    '        function clearPendingRetries() {}\n' +
                    '        function clearRepoErrors() {}\n' +
                    '        function refreshAll(manual) {}\n' +
                    '        function abortUpdate() {}\n' +
                    '        function registerUpdateJob() {}\n' +
                    '        function isHelperCommand(c) { return false }\n' +
                    '    }\n' +
                    '    UI.Compact { id: cInst; width: 64; height: 48 }\n' +
                    '    UI.Tooltip { id: tInst; width: 320; height: 180 }\n' +
                    '    UI.Full { id: fInst; anchors.fill: parent }\n' +
                    '}', harness)
                verify(wrap !== null)
                try {
                    waitForRendering(wrap)
                    wait(30)
                    // 1. Compact merged, separated, and secondDot counts
                    compare(wrap.compactView.generateResult(), "2")
                    verify(wrap.compactView.isUpdateNeeded())
                    verify(wrap.compactView.isSecondaryUpdateNeeded())

                    cfg.separateResult = true
                    wrap.main.tApt = "1"
                    wrap.main.tSnap = "0"
                    wait(10)
                    compare(wrap.compactView.generateResult(), "1~0~2")
                    wrap.main.tApt = "0"
                    cfg.separateResult = false

                    // 2. Tooltip displays Updates are available + Firmware: 2
                    verify(!wrap.tooltipView.noUpdateAvailable())
                    var ttFw = walkItems(wrap.tooltipView, function(it) { return it.visible && it.text === "Firmware:" })
                    verify(ttFw.length >= 1, "Tooltip must show Firmware: label when fwupd has updates")

                    // 3. Full.qml with Firmware-only updates: hides Install All, hides up-to-date, shows Firmware (2) card + Discover & Terminal actions
                    var upToDateHits = walkItems(wrap.fullView, function(it) { return it.visible && it.text === "You're up-to-date !" })
                    compare(upToDateHits.length, 0, "Firmware updates must hide up-to-date placeholder")
                    var installAllBtns = walkItems(wrap.fullView, function(it) { return it.visible && it.text === "Install all updates" })
                    compare(installAllBtns.length, 0, "Firmware-only state must hide Install all updates button")
                    var fwCardLabels = walkItems(wrap.fullView, function(it) { return it.visible && it.text === "Firmware (2)" })
                    verify(fwCardLabels.length >= 1, "Grouped Firmware (2) card must be visible")

                    var discoverBtns = walkItems(wrap.fullView, function(it) { return it.visible && it.text === "Open in Discover" && typeof it.clicked === "function" })
                    verify(discoverBtns.length >= 1, "Open in Discover button must be visible on Firmware card")
                    cmd.reset()
                    discoverBtns[0].clicked()
                    compare(cmd.executed.length, 1)
                    verify(cmd.executed[0].indexOf("plasma-discover --mode update") !== -1, "Discover button must invoke plasma-discover --mode update")
                    compare(cmd.executed[0].indexOf("pkexec"), -1)

                    var termBtns = walkItems(wrap.fullView, function(it) { return it.visible && it.text === "Open in Terminal" && typeof it.clicked === "function" })
                    verify(termBtns.length >= 1, "Open in Terminal button must be visible on Firmware card")
                    cmd.reset()
                    termBtns[0].clicked()
                    compare(cmd.executed.length, 1)
                    verify(cmd.executed[0].indexOf("fwupdmgr get-updates") !== -1)
                    compare(cmd.executed[0].indexOf("plasma-discover"), -1, "Terminal guidance button must bypass Discover")

                    // 4. Flat view renders fwupd ListItems with Discover button (no system-run-symbolic install)
                    cfg.groupUpdates = false
                    wait(20)
                    var fwItems = walkItems(wrap.fullView, function(it) { return it.repo === "fwupd" && it.name === "System Firmware" })
                    verify(fwItems.length >= 1, "Flat view must render Firmware ListItem")
                    var sysRunBtns = walkItems(fwItems[0], function(it) { return it.visible && it.icon && String(it.icon.name) === "system-run-symbolic" })
                    compare(sysRunBtns.length, 0, "Firmware ListItem must never render direct system-run-symbolic install button")

                    // 5. Coexistence with APT: Install all updates button becomes visible & enabled
                    cfg.groupUpdates = true
                    wrap.main.tApt = "1"
                    wrap.main.listApt = "bash 5.2 -> 5.2.15 Ubuntu/noble"
                    wait(20)
                    var installAllWithApt = walkItems(wrap.fullView, function(it) { return it.visible && it.enabled && it.text === "Install all updates" })
                    verify(installAllWithApt.length >= 1, "Install all updates must be enabled when APT updates coexist with firmware")
                } finally {
                    wrap.destroy()
                }

                // 6. configCommand.qml toggle & read-only preview (never puts fwupdmgr in final update command)
                var ccComp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/config/configCommand.qml"))
                compare(ccComp.status, Component.Ready, ccComp.errorString())
                cfg.hasFwupd = true
                cfg.enableFwupdUpdates = true
                var cc = ccComp.createObject(harness, {
                    width: 600,
                    height: 600,
                    cfg_hasFwupd: true,
                    cfg_enableFwupdUpdates: true,
                    cfg_silentUpdate: false
                })
                verify(cc !== null)
                try {
                    wait(20)
                    var fwToggle = walkItems(cc, function(it) { return it.text && String(it.text).indexOf("Enable Firmware (fwupd) updates (read-only)") !== -1 })
                    verify(fwToggle.length >= 1, "configCommand.qml must expose read-only Firmware toggle when hasFwupd=true")
                    var fwPreview = walkItems(cc, function(it) { return it.visible && it.readOnly === true && it.text && String(it.text).indexOf("fwupdmgr get-updates --json") !== -1 })
                    verify(fwPreview.length >= 1, "configCommand.qml must display read-only fwupdmgr preview")
                    compare(cc.getEffectivePreviewCommand().indexOf("fwupdmgr"), -1, "Terminal update preview must NEVER include fwupdmgr")
                    cc.cfg_silentUpdate = true
                    compare(cc.getEffectivePreviewCommand().indexOf("fwupdmgr"), -1, "Silent pkexec update preview must NEVER include fwupdmgr")
                } finally {
                    cc.destroy()
                }
            } finally {
                cfg.hasFwupd = origHasFwupd
                cfg.enableFwupdUpdates = origEnFwupd
                cfg.hasSnap = origHasSnap
                cfg.enableSnapUpdates = origEnSnap
                cfg.hasFlatpak = origHasFlatpak
                cfg.enableFlatpakUpdates = origEnFlatpak
                cfg.separateResult = origSep
                cfg.separator = origSepStr
                cfg.mainDot = origDot
                cfg.secondDot = origSecondDot
                cfg.groupUpdates = origGroup
                cfg.silentUpdate = origSilent
                u.destroy()
            }
        }

        function test_w2_3_tier3_audit_ui_security_and_reactive_guards() {
            // 1. CommandBuilder security, URL, prototype, HTML escaping, logDir, APT scoping, and terminal hardening
            compare(CmdBuilder.sanitizeHttpUrl("https://fwupd.org/lvfs/devices/dev-1"), "https://fwupd.org/lvfs/devices/dev-1")
            compare(CmdBuilder.sanitizeHttpUrl("http://fwupd.org/lvfs"), "", "HTTP (non-HTTPS) URLs must be rejected")
            compare(CmdBuilder.sanitizeHttpUrl("https://fwupd.org@evil.example/"), "", "URLs with userinfo must be rejected")
            compare(CmdBuilder.sanitizeHttpUrl("https:///etc/passwd"), "", "Hostless URLs must be rejected")
            compare(CmdBuilder.sanitizeHttpUrl("https://127.0.0.1/admin"), "", "IPv4 loopback URLs must be rejected")
            compare(CmdBuilder.sanitizeHttpUrl("https://[::1]/admin"), "", "IPv6 loopback URLs must be rejected")
            compare(CmdBuilder.sanitizeHttpUrl("https://localhost/admin"), "", "localhost URLs must be rejected")
            compare(CmdBuilder.sanitizeHttpUrl("https://fwupd.org/a\nb"), "", "URLs with control chars must be rejected")

            var protoRes = CmdBuilder.parseFwupdJson(JSON.stringify({
                Devices: [
                    { DeviceId: "toString", Name: "Proto Device 1", Version: "1.0", Releases: [{ Version: "1.1" }] },
                    { DeviceId: "__proto__", Name: "Proto Device 2", Version: "2.0", Releases: [{ Version: "2.1" }] }
                ]
            }))
            verify(protoRes.ok)
            compare(protoRes.items.length, 2, "Object.create(null) seenIds must handle prototype property names safely")

            var notifyHtml = CmdBuilder.buildNotifyCmd("<b>Title</b>", '<a href="https://evil.example">Click</a>', "dialog-information", "normal")
            verify(notifyHtml.indexOf("&lt;b&gt;Title&lt;/b&gt;") !== -1)
            verify(notifyHtml.indexOf("&lt;a href=&quot;https://evil.example&quot;&gt;") !== -1)
            verify(notifyHtml.indexOf("kdialog --passivepopup -- ") !== -1)

            compare(CmdBuilder.resolveSafeLogDir("//tmp/evil"), "")
            compare(CmdBuilder.resolveSafeLogDir("/var/tmp/evil"), "")
            compare(CmdBuilder.resolveSafeLogDir("/dev/shm/evil"), "")
            compare(CmdBuilder.resolveSafeLogDir("/var/cache/../../tmp/evil"), "")
            compare(CmdBuilder.resolveSafeLogDir("relative/path"), "")
            compare(CmdBuilder.resolveSafeLogDir("/run/user/1000/aptupdate/"), "/run/user/1000/aptupdate")

            var chainedApt = CmdBuilder.injectAptOptions("sudo apt update && sudo apt install --only-upgrade", false, true, true)
            compare(chainedApt.indexOf("apt update --no-remove"), -1, "--no-remove must NOT attach to apt update subcommand")
            verify(chainedApt.indexOf("apt install -o DPkg::Lock::Timeout=10 --no-remove --only-upgrade") !== -1, "--no-remove must attach to apt install subcommand: " + chainedApt)

            var flaggedNala = CmdBuilder.injectAptOptions("sudo nala -y install", false, true, true)
            verify(flaggedNala.indexOf("--no-autoremove") !== -1, "Flagged nala -y install must receive --no-autoremove")
            compare(flaggedNala.indexOf("--no-remove"), -1, "nala must never receive --no-remove")

            compare(CmdBuilder.sanitizePackageToken("bash-"), "bash", "Trailing '-' removal suffix must be stripped")
            compare(CmdBuilder.sanitizePackageToken("curl+"), "curl+", "Trailing '+' is part of real names such as g++ and must be kept")

            var tildeTerm = CmdBuilder.buildTerminalCommand({
                innerCmd: "true", notCloseCommand: false, termCmd: "~/bin/myterm -e bash -c",
                useScope: true, unitName: "aptupdate-tilde"
            })
            compare(tildeTerm.indexOf("command -v -- '~/bin/myterm'"), -1, "Tilde termCmd must skip quoted command -v precheck")

            var envTerm = CmdBuilder.buildTerminalCommand({
                innerCmd: "true", notCloseCommand: false, termCmd: "QT_SCALE_FACTOR=1 konsole -e bash -c",
                useScope: true, unitName: "aptupdate-env"
            })
            verify(envTerm.indexOf("command -v -- 'konsole'") !== -1, "Env-prefixed termCmd must precheck executable token")
            verify(envTerm.indexOf("env -- QT_SCALE_FACTOR=1 konsole") !== -1, "Scoped env-prefixed termCmd must wrap with env --")

            var condSuffix = CmdBuilder.buildTerminalCommand({
                innerCmd: "false", notCloseCommand: true, termNoCloseCmd: "konsole -e bash -c",
                termNoCloseSuffix: "&& echo OK", rcFile: "/run/user/1000/aptupdate/rc1", logDir: "/run/user/1000/aptupdate"
            })
            verify(condSuffix.indexOf("; (exit $__rc) && echo OK") !== -1, "Conditional suffix must restore $__rc before &&/||")

            // 2. UI seam: Full.qml reactive fwupd updates, auto-clear terminal cancel confirm, ListItem fwupd action & URL re-sanitization, asymmetric flags (TA H1, H5, H7, M11, M12)
            var cfg = PlasmoidMod.Plasmoid.configuration
            var origHasFwupd = cfg.hasFwupd
            var origEnFwupd = cfg.enableFwupdUpdates
            var origHasSnap = cfg.hasSnap
            var origEnSnap = cfg.enableSnapUpdates
            var origHasFlatpak = cfg.hasFlatpak
            var origEnFlatpak = cfg.enableFlatpakUpdates
            var origGroup = cfg.groupUpdates

            var uComp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/service/Updater.qml"))
            compare(uComp.status, Component.Ready, uComp.errorString())
            var u = uComp.createObject(harness)
            verify(u !== null)
            try {
                cfg.hasSnap = false
                cfg.enableSnapUpdates = false
                cfg.hasFlatpak = false
                cfg.enableFlatpakUpdates = false
                cfg.hasFwupd = true
                cfg.enableFwupdUpdates = true
                cfg.groupUpdates = true

                var wrap = Qt.createQmlObject(
                    'import QtQuick\n' +
                    'import "../tozhax.aptupdate.plasmoid/contents/ui" as UI\n' +
                    'Item {\n' +
                    '    width: 440; height: 560\n' +
                    '    property alias main: mObj\n' +
                    '    property alias compactView: cInst\n' +
                    '    property alias tooltipView: tInst\n' +
                    '    property alias fullView: fInst\n' +
                    '    property var plasmoid: harness.plasmoid\n' +
                    '    property var cmd: harness.cmd\n' +
                    '    property var debug: harness.debug\n' +
                    '    property var updater: null\n' +
                    '    function i18n(t) { return harness.i18n.apply(harness, arguments) }\n' +
                    '    function i18np(s, p, c) { return harness.i18np.apply(harness, arguments) }\n' +
                    '    function i18nc(ctx, t) { return harness.i18nc.apply(harness, arguments) }\n' +
                    '    QtObject {\n' +
                    '        id: mObj\n' +
                    '        property string tApt: "0"\n' +
                    '        property string tSnap: "0"\n' +
                    '        property string tFlatpak: "0"\n' +
                    '        property string tFwupd: "0"\n' +
                    '        property string listApt: ""\n' +
                    '        property string listSnap: ""\n' +
                    '        property string listFlatpak: ""\n' +
                    '        property string listFwupd: ""\n' +
                    '        property bool isChecking: false\n' +
                    '        property bool isInstalling: true\n' +
                    '        property bool isOnUpdate: true\n' +
                    '        property bool isUpdatingAll: false\n' +
                    '        property bool hasActiveSilentUpdate: false\n' +
                    '        property bool hasActiveTerminalUpdate: true\n' +
                    '        property bool silentUpdateLongRunning: false\n' +
                    '        property bool dismissedLongRunningMsg: false\n' +
                    '        property bool isRetrying: false\n' +
                    '        property bool isStartupDelaying: false\n' +
                    '        property bool isPkgManagerBusy: false\n' +
                    '        property bool lockBlockedUpdate: false\n' +
                    '        property bool hasError: false\n' +
                    '        property bool updateError: false\n' +
                    '        property bool hasCheckedOnce: true\n' +
                    '        property bool expanded: true\n' +
                    '        property bool isPrewarmed: true\n' +
                    '        property bool rebootRequired: false\n' +
                    '        property bool releaseUpgradeAvailable: false\n' +
                    '        property string releaseUpgradeVersion: ""\n' +
                    '        property bool dismissedRebootMsg: false\n' +
                    '        property bool dismissedReleaseUpgradeMsg: false\n' +
                    '        property bool dismissedBusyLockMsg: false\n' +
                    '        property bool dismissedOfflineMsg: false\n' +
                    '        property bool dismissedStaleIndexMsg: false\n' +
                    '        property bool dismissedErrorMsg: false\n' +
                    '        property bool isConnected: true\n' +
                    '        property string lastErrorMessage: ""\n' +
                    '        property bool lastCheckOffline: false\n' +
                    '        property bool aptIndexStale: false\n' +
                    '        property int aptIndexAgeDays: 0\n' +
                    '        property string lastCheckTime: "Today 12:00"\n' +
                    '        property string lastCheckIso: ""\n' +
                    '        property string osId: "ubuntu"\n' +
                    '        property string osIdLike: "debian"\n' +
                    '        property bool enableSnapUpdates: false\n' +
                    '        property bool enableFlatpakUpdates: false\n' +
                    '        property bool enableFwupdUpdates: true\n' +
                    '        property bool hasSnap: false\n' +
                    '        property bool hasFlatpak: false\n' +
                    '        property bool hasFwupd: true\n' +
                    '        property var repoErrors: ({ apt: false, snap: false, flatpak: false, fwupd: false })\n' +
                    '        property var checkErrors: ({ apt: false, snap: false, flatpak: false, fwupd: false })\n' +
                    '        property var updateErrors: ({ apt: false, snap: false, flatpak: false })\n' +
                    '        property var activeUpdateJobs: ({})\n' +
                    '        property var updatingRepos: ({ apt: false, snap: false, flatpak: false })\n' +
                    '        function isRepoBusy(repo) { return false }\n' +
                    '        function canUpdate(repo) { return false }\n' +
                    '        function canUpdatePackage(repo, pkg, appId) { return false }\n' +
                    '        function isPackageBusy(repo, pkg, appId) { return false }\n' +
                    '        function hasInstallableUpdate() { return (parseInt(tApt, 10) || 0) > 0 }\n' +
                    '        function hasUpdate() { return hasInstallableUpdate() || (enableFwupdUpdates && hasFwupd && (parseInt(tFwupd, 10) || 0) > 0) }\n' +
                    '        function canUpdateAll() { return hasInstallableUpdate() && !isChecking && !isInstalling }\n' +
                    '        function clearPendingRetries() {}\n' +
                    '        function clearRepoErrors() {}\n' +
                    '        function refreshAll(manual) {}\n' +
                    '        function abortUpdate() {}\n' +
                    '        function registerUpdateJob() {}\n' +
                    '        function isHelperCommand(c) { return false }\n' +
                    '    }\n' +
                    '    UI.Compact { id: cInst; width: 64; height: 48 }\n' +
                    '    UI.Tooltip { id: tInst; width: 320; height: 180 }\n' +
                    '    UI.Full { id: fInst; anchors.fill: parent }\n' +
                    '}', harness)
                verify(wrap !== null)
                wrap.updater = u
                try {
                    waitForRendering(wrap)
                    wait(30)

                    // A. Auto-clear pendingTerminalCancelConfirm when hasActiveTerminalUpdate flips false (TA H1)
                    wrap.fullView.pendingTerminalCancelConfirm = true
                    verify(wrap.fullView.pendingTerminalCancelConfirm)
                    wrap.main.hasActiveTerminalUpdate = false
                    wrap.main.isInstalling = false
                    wrap.main.isOnUpdate = false
                    wait(20)
                    verify(!wrap.fullView.pendingTerminalCancelConfirm, "Clearing hasActiveTerminalUpdate must auto-clear pendingTerminalCancelConfirm")

                    // B. Reactive listFwupd mutation on prewarmed Full.qml (TA H7)
                    compare(walkItems(wrap.fullView, function(it) { return it.visible && it.text === "Firmware (2)" }).length, 0)
                    wrap.main.tFwupd = "2"
                    wrap.main.listFwupd =
                        "dev-1\tBIOS Update\tfwupd\t1.0\t1.1\thttps://fwupd.org/lvfs/devices/dev-1\n" +
                        "dev-2\tTampered Device\tfwupd\t2.0\t2.1\tjavascript:alert(1)"
                    wait(30)
                    verify(walkItems(wrap.fullView, function(it) { return it.visible && it.text === "Firmware (2)" }).length >= 1, "Prewarmed Full.qml must reactively render Firmware (2) card")

                    // C. Flat view: header "Firmware: 2", ListItem actionToolButton enabled + triggers Discover, tampered URL hides repoToolButton (TA H5, M11)
                    cfg.groupUpdates = false
                    wait(30)
                    verify(walkItems(wrap.fullView, function(it) { return it.visible && it.text && String(it.text).indexOf("Firmware: 2") !== -1 }).length >= 1, "Flat view header must show Firmware: 2")
                    var fwRows = walkItems(wrap.fullView, function(it) { return it.repo === "fwupd" && it.name === "BIOS Update" })
                    verify(fwRows.length >= 1)
                    var fwActionBtns = walkItems(fwRows[0], function(it) { return it.visible && it.icon && String(it.icon.name) === "system-software-update" })
                    verify(fwActionBtns.length >= 1, "Firmware ListItem must show system-software-update Discover button")
                    verify(fwActionBtns[0].enabled, "Firmware ListItem Discover button must remain enabled even though canUpdatePackage('fwupd')=false")
                    cmd.reset()
                    fwActionBtns[0].clicked()
                    compare(cmd.executed.length, 1)
                    verify(cmd.executed[0].indexOf("plasma-discover --mode update") !== -1, "Clicking Firmware ListItem button must launch Discover guidance")

                    var badRows = walkItems(wrap.fullView, function(it) { return it.repo === "fwupd" && it.name === "Tampered Device" })
                    verify(badRows.length >= 1)
                    compare(badRows[0].websiteUrl, "", "Tampered javascript: URL in listFwupd must be stripped to empty websiteUrl")
                    var badRepoBtns = walkItems(badRows[0], function(it) { return it.visible && it.icon && String(it.icon.name) === "internet-services-symbolic" })
                    compare(badRepoBtns.length, 0, "Tampered URL must hide repoToolButton")

                    // D. Asymmetric enableFwupdUpdates / hasFwupd flags (TA M12)
                    wrap.main.enableFwupdUpdates = false
                    wait(20)
                    compare(wrap.compactView.generateResult(), "0", "Compact must ignore tFwupd when enableFwupdUpdates=false")
                    verify(wrap.tooltipView.noUpdateAvailable(), "Tooltip must ignore tFwupd when enableFwupdUpdates=false")
                    verify(walkItems(wrap.fullView, function(it) { return it.visible && it.text === "You're up-to-date !" }).length >= 1, "Full.qml must return to up-to-date when enableFwupdUpdates=false")

                    wrap.main.enableFwupdUpdates = true
                    wrap.main.hasFwupd = false
                    wait(20)
                    compare(wrap.compactView.generateResult(), "0", "Compact must ignore tFwupd when hasFwupd=false")
                    verify(wrap.tooltipView.noUpdateAvailable(), "Tooltip must ignore tFwupd when hasFwupd=false")
                    var asymNotif = CmdBuilder.evaluateNotification({
                        numApt: 0, numSnap: 0, numFlatpak: 0, numFwupd: 2,
                        enableSnap: false, hasSnap: false, enableFlatpak: false, hasFlatpak: false,
                        enableFwupd: true, hasFwupd: false,
                        notifyOnUpdates: true, notifyOnStartup: true, busy: false, expanded: false, threshold: 1,
                        previousTotal: -1, lastNotifiedTotal: 0, lastNotifiedHasSecurity: false, listApt: ""
                    })
                    compare(asymNotif.action, "reset", "evaluateNotification must reset when numFwupd is ignored (hasFwupd=false)")
                    verify(!asymNotif.shouldNotify)
                    compare(asymNotif.previousTotal, 0)
                } finally {
                    wrap.destroy()
                }
            } finally {
                cfg.hasFwupd = origHasFwupd
                cfg.enableFwupdUpdates = origEnFwupd
                cfg.hasSnap = origHasSnap
                cfg.enableSnapUpdates = origEnSnap
                cfg.hasFlatpak = origHasFlatpak
                cfg.enableFlatpakUpdates = origEnFlatpak
                cfg.groupUpdates = origGroup
                u.destroy()
            }
        }

        function test_m58_silent_wrapper_dedup_and_clean_preview() {
            // 1. Runtime buildSilentWrapper embeds wrappedPipeline once via __pipe across direct, scope, and PGID modes
            var optsAll = {
                aptCount: 2,
                snapCount: 1,
                flatpakCount: 1,
                enableSnapUpdates: true,
                hasSnap: true,
                enableFlatpakUpdates: true,
                hasFlatpak: true,
                includePhasedUpdates: true,
                runApt: true,
                runSnap: true,
                runFlatpak: true
            }
            var runtimeDirect = CmdBuilder.buildEffectiveSilentUpdateCmd(optsAll)
            compare((runtimeDirect.match(/umask 077/g) || []).length, 1, "buildSilentWrapper must embed wrappedPipeline only once")
            verify(runtimeDirect.indexOf("unset __pipe; __pipe='") === 0, "Direct buildSilentWrapper must unset and assign __pipe upfront")
            verify(runtimeDirect.indexOf("exec systemd-inhibit") !== -1 && runtimeDirect.indexOf("bash -c \"$__pipe\"") !== -1, "Inhibit branch must exec systemd-inhibit with \"$__pipe\"")
            verify(runtimeDirect.indexOf("else exec bash -c \"$__pipe\"; fi") !== -1, "Fallback branch must exec bash -c \"$__pipe\"")
            verify(runtimeDirect.length < 3200, "Deduplicated runtime silent command must stay under 3200 chars, got: " + runtimeDirect.length)

            var runtimeScoped = CmdBuilder.buildEffectiveSilentUpdateCmd({
                aptCount: 1, runApt: true, runSnap: false, runFlatpak: false,
                useScope: true, unitName: "aptupdate-job-m58"
            })
            compare((runtimeScoped.match(/umask 077/g) || []).length, 1, "Scoped buildSilentWrapper must embed wrappedPipeline only once")
            verify(runtimeScoped.indexOf("systemd-run --user --scope --quiet --unit='aptupdate-job-m58'") === 0)

            var runtimePgid = CmdBuilder.buildEffectiveSilentUpdateCmd({
                aptCount: 1, runApt: true, runSnap: false, runFlatpak: false,
                useScope: false, pgidFile: "/run/user/1000/aptupdate/m58.pgid"
            })
            compare((runtimePgid.match(/umask 077/g) || []).length, 1, "PGID buildSilentWrapper must embed wrappedPipeline only once")
            verify(runtimePgid.indexOf("unset __pg_cmd; __pg_cmd='") === 0, "PGID wrapper must unset and assign __pg_cmd upfront")
            verify(runtimePgid.indexOf("setsid -w bash -c \"$__pg_cmd\" _ 1") !== -1 && runtimePgid.indexOf("else bash -c \"$__pg_cmd\" _ 0; fi") !== -1, "PGID wrapper must gate PGID file write on setsid leader flag")

            // 2. buildEffectiveSilentUpdatePreviewCmd covers all repo/phased combinations cleanly with independent exact strings
            var previewApt = CmdBuilder.buildEffectiveSilentUpdatePreviewCmd({
                aptCount: 1, runApt: true, runSnap: false, runFlatpak: false, includePhasedUpdates: false
            })
            compare(previewApt, "pkexec env DEBIAN_FRONTEND=noninteractive APT_LISTCHANGES_FRONTEND=none NEEDRESTART_MODE=a bash -c 'apt-get -o DPkg::Lock::Timeout=10 update && apt-get -o DPkg::Lock::Timeout=10 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold upgrade -yq --with-new-pkgs' < /dev/null")

            var previewAllPhased = CmdBuilder.buildEffectiveSilentUpdatePreviewCmd(optsAll)
            var expectedAllPhased =
                "pkexec env DEBIAN_FRONTEND=noninteractive APT_LISTCHANGES_FRONTEND=none NEEDRESTART_MODE=a bash -c '" +
                "rc=0; (apt-get -o DPkg::Lock::Timeout=10 update && apt-get -o DPkg::Lock::Timeout=10 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold -o APT::Get::Always-Include-Phased-Updates=true upgrade -yq --with-new-pkgs) || rc=$((rc | 1)); snap refresh || rc=$((rc | 2)); exit $rc" +
                "' < /dev/null; flatpak update -y"
            compare(previewAllPhased, expectedAllPhased, "All-repo phased silent preview must match independent expected string with '; ' separator")
            verify(previewAllPhased.length < 450, "All-repo phased silent preview must stay concise (<450 chars), got: " + previewAllPhased.length)
            compare(previewAllPhased.indexOf("systemd-inhibit"), -1, "Silent preview must not include systemd-inhibit plumbing")
            compare(previewAllPhased.indexOf("mktemp"), -1, "Silent preview must not include mktemp plumbing")
            compare(previewAllPhased.indexOf("umask 077"), -1, "Silent preview must not include umask wrapper plumbing")
            compare(previewAllPhased.indexOf("errtmp"), -1, "Silent preview must not include errtmp plumbing")
            compare(previewAllPhased.indexOf("fwupdmgr"), -1, "Silent preview must never include fwupdmgr")

            // Independent APT payload check against runtime silent command
            var literalAptCore = "apt-get -o DPkg::Lock::Timeout=10 update && apt-get -o DPkg::Lock::Timeout=10 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold -o APT::Get::Always-Include-Phased-Updates=true upgrade -yq --with-new-pkgs"
            verify(runtimeDirect.indexOf(literalAptCore) !== -1, "Runtime silent command must contain exact phased non-interactive apt-get payload")

            // Count-derived selection (hasExplicitRunFlags=false, matching Updater.launchUpdate)
            var countSnapOnly = CmdBuilder.buildEffectiveSilentUpdatePreviewCmd({
                aptCount: 0, snapCount: 2, flatpakCount: 0,
                enableSnapUpdates: true, hasSnap: true, enableFlatpakUpdates: true, hasFlatpak: true
            })
            compare(countSnapOnly, "pkexec env DEBIAN_FRONTEND=noninteractive APT_LISTCHANGES_FRONTEND=none NEEDRESTART_MODE=a bash -c 'snap refresh' < /dev/null")
            var countFlatpakOnly = CmdBuilder.buildEffectiveSilentUpdatePreviewCmd({
                aptCount: 0, snapCount: 0, flatpakCount: 3,
                enableSnapUpdates: true, hasSnap: true, enableFlatpakUpdates: true, hasFlatpak: true
            })
            compare(countFlatpakOnly, "flatpak update -y")
            var countAllZeroFallback = CmdBuilder.buildEffectiveSilentUpdatePreviewCmd({
                aptCount: 0, snapCount: 0, flatpakCount: 0,
                enableSnapUpdates: true, hasSnap: true, enableFlatpakUpdates: true, hasFlatpak: true
            })
            compare(countAllZeroFallback, previewApt)
            var countAllThree = CmdBuilder.buildEffectiveSilentUpdatePreviewCmd({
                aptCount: 1, snapCount: 1, flatpakCount: 1,
                enableSnapUpdates: true, hasSnap: true, enableFlatpakUpdates: true, hasFlatpak: true,
                includePhasedUpdates: true
            })
            compare(countAllThree, expectedAllPhased)

            var previewSnapOnly = CmdBuilder.buildEffectiveSilentUpdatePreviewCmd({ runApt: false, runSnap: true, runFlatpak: false })
            compare(previewSnapOnly, "pkexec env DEBIAN_FRONTEND=noninteractive APT_LISTCHANGES_FRONTEND=none NEEDRESTART_MODE=a bash -c 'snap refresh' < /dev/null")
            var previewFlatpakOnly = CmdBuilder.buildEffectiveSilentUpdatePreviewCmd({ runApt: false, runSnap: false, runFlatpak: true })
            compare(previewFlatpakOnly, "flatpak update -y")
            compare(CmdBuilder.buildEffectiveSilentUpdatePreviewCmd({ runApt: false, runSnap: false, runFlatpak: false }), "")

            // 3. configCommand.qml UI seam: concise preview + contextual InlineMessage visibility + full revert
            var cfg = PlasmoidMod.Plasmoid.configuration
            var origHasSnap = cfg.hasSnap
            var origHasFlatpak = cfg.hasFlatpak
            var origEnSnap = cfg.enableSnapUpdates
            var origEnFlatpak = cfg.enableFlatpakUpdates
            var origSilent = cfg.silentUpdate
            try {
                cfg.hasSnap = true
                cfg.hasFlatpak = true
                cfg.enableSnapUpdates = true
                cfg.enableFlatpakUpdates = true
                cfg.silentUpdate = false
                var ccComp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/config/configCommand.qml"))
                compare(ccComp.status, Component.Ready, ccComp.errorString())
                var cc = ccComp.createObject(harness, {
                    width: 800,
                    height: 600,
                    cfg_hasSnap: true,
                    cfg_hasFlatpak: true,
                    cfg_enableSnapUpdates: true,
                    cfg_enableFlatpakUpdates: true,
                    cfg_includePhasedUpdates: true,
                    cfg_silentUpdate: false
                })
                verify(cc !== null)
                try {
                    wait(20)
                    var infoMsgsHidden = walkItems(cc, function(it) {
                        return it.visible && it.text && String(it.text).indexOf("systemd-inhibit") !== -1
                    })
                    compare(infoMsgsHidden.length, 0, "Silent wrapper InlineMessage must be hidden in terminal mode")
                    var termPreview = cc.getEffectivePreviewCommand()
                    verify(termPreview.indexOf("sudo apt") !== -1 && termPreview.indexOf("pkexec") === -1)

                    cc.cfg_silentUpdate = true
                    wait(20)
                    var silentPreview = cc.getEffectivePreviewCommand()
                    compare(silentPreview, expectedAllPhased, "configCommand silent preview must match exact all-repo phased expected string")
                    verify(silentPreview.length < 450, "configCommand silent preview must stay concise (<450 chars), got: " + silentPreview.length)

                    var previewFields = walkItems(cc, function(it) {
                        return it.readOnly === true && it.text === silentPreview
                    })
                    verify(previewFields.length >= 1, "updateCommandPreview TextField must display concise silent preview")

                    var infoMsgsShown = walkItems(cc, function(it) {
                        return it.visible && it.text && String(it.text).indexOf("systemd-inhibit") !== -1 && String(it.text).indexOf("systemd-run / setsid") !== -1
                    })
                    verify(infoMsgsShown.length >= 1, "Silent wrapper InlineMessage must be visible when silentUpdate is checked")

                    cc.cfg_silentUpdate = false
                    wait(20)
                    compare(cc.getEffectivePreviewCommand(), termPreview, "Unchecking silentUpdate must restore terminal preview")
                    var revertedFields = walkItems(cc, function(it) {
                        return it.readOnly === true && it.text === termPreview
                    })
                    verify(revertedFields.length >= 1, "updateCommandPreview TextField must revert to terminal preview when silentUpdate is unchecked")
                    var infoMsgsHiddenAgain = walkItems(cc, function(it) {
                        return it.visible && it.text && String(it.text).indexOf("systemd-inhibit") !== -1
                    })
                    compare(infoMsgsHiddenAgain.length, 0, "Silent wrapper InlineMessage must hide again when silentUpdate is unchecked")
                } finally {
                    cc.destroy()
                }
            } finally {
                cfg.hasSnap = origHasSnap
                cfg.hasFlatpak = origHasFlatpak
                cfg.enableSnapUpdates = origEnSnap
                cfg.enableFlatpakUpdates = origEnFlatpak
                cfg.silentUpdate = origSilent
            }
        }

        function test_m59_nonblocking_error_banners_degraded_sources_and_compact_tooltip() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            var origHasSnap = cfg.hasSnap
            var origHasFlatpak = cfg.hasFlatpak
            var origHasFwupd = cfg.hasFwupd
            var origEnSnap = cfg.enableSnapUpdates
            var origEnFlatpak = cfg.enableFlatpakUpdates
            var origEnFwupd = cfg.enableFwupdUpdates
            var origGroup = cfg.groupUpdates
            var origSep = cfg.separateResult
            var origDot = cfg.mainDot
            try {
                cfg.hasSnap = true
                cfg.hasFlatpak = true
                cfg.hasFwupd = true
                cfg.enableSnapUpdates = true
                cfg.enableFlatpakUpdates = true
                cfg.enableFwupdUpdates = true
                cfg.groupUpdates = true
                cfg.separateResult = false
                cfg.mainDot = false

                var u = createUpdater()
                var wrapperQml =
                    'import QtQuick\n' +
                    'import "../tozhax.aptupdate.plasmoid/contents/ui" as UI\n' +
                    'Item {\n' +
                    '    width: 440; height: 520\n' +
                    '    property var plasmoid: harness.plasmoid\n' +
                    '    property var updater: harness.updater\n' +
                    '    property var cmd: harness.cmd\n' +
                    '    property var main: QtObject {\n' +
                    '        property string osId: "ubuntu"\n' +
                    '        property string osIdLike: "debian"\n' +
                    '        property string tApt: "0"\n' +
                    '        property string tSnap: "0"\n' +
                    '        property string tFlatpak: "0"\n' +
                    '        property string tFwupd: "0"\n' +
                    '        property string listApt: ""\n' +
                    '        property string listSnap: ""\n' +
                    '        property string listFlatpak: ""\n' +
                    '        property string listFwupd: ""\n' +
                    '        property string lastCheckTime: "Today 18:42"\n' +
                    '        property string lastCheckIso: ""\n' +
                    '        property bool lastCheckOffline: false\n' +
                    '        property bool aptIndexStale: false\n' +
                    '        property int aptIndexAgeDays: 0\n' +
                    '        property bool isChecking: false\n' +
                    '        property bool isRetrying: false\n' +
                    '        property bool isInstalling: false\n' +
                    '        property bool isOnUpdate: false\n' +
                    '        property bool isUpdatingAll: false\n' +
                    '        property bool hasActiveSilentUpdate: false\n' +
                    '        property bool hasActiveTerminalUpdate: false\n' +
                    '        property bool silentUpdateLongRunning: false\n' +
                    '        property bool hasError: false\n' +
                    '        property bool updateError: false\n' +
                    '        property bool connectivityError: false\n' +
                    '        property bool hasCheckedOnce: true\n' +
                    '        property bool isStartupDelaying: false\n' +
                    '        property bool isPkgManagerBusy: false\n' +
                    '        property bool lockBlockedUpdate: false\n' +
                    '        property bool expanded: true\n' +
                    '        property bool isPrewarmed: true\n' +
                    '        property bool rebootRequired: false\n' +
                    '        property bool releaseUpgradeAvailable: false\n' +
                    '        property string releaseUpgradeVersion: ""\n' +
                    '        property bool dismissedRebootMsg: false\n' +
                    '        property bool dismissedReleaseUpgradeMsg: false\n' +
                    '        property bool dismissedBusyLockMsg: false\n' +
                    '        property bool dismissedOfflineMsg: false\n' +
                    '        property bool dismissedStaleIndexMsg: false\n' +
                    '        property bool dismissedErrorMsg: false\n' +
                    '        property bool dismissedLongRunningMsg: false\n' +
                    '        property string lastErrorMessage: ""\n' +
                    '        property var repoErrors: ({ apt: false, snap: false, flatpak: false, fwupd: false })\n' +
                    '        property var checkErrors: ({ apt: false, snap: false, flatpak: false, fwupd: false })\n' +
                    '        property var checkErrorMessages: ({ apt: "", snap: "", flatpak: "", fwupd: "" })\n' +
                    '        property var updateErrors: ({ apt: false, snap: false, flatpak: false })\n' +
                    '        property var updatingRepos: ({ apt: false, snap: false, flatpak: false })\n' +
                    '        property bool enableSnapUpdates: plasmoid.configuration.enableSnapUpdates\n' +
                    '        property bool enableFlatpakUpdates: plasmoid.configuration.enableFlatpakUpdates\n' +
                    '        property bool enableFwupdUpdates: plasmoid.configuration.enableFwupdUpdates\n' +
                    '        property bool hasSnap: plasmoid.configuration.hasSnap\n' +
                    '        property bool hasFlatpak: plasmoid.configuration.hasFlatpak\n' +
                    '        property bool hasFwupd: plasmoid.configuration.hasFwupd\n' +
                    '        function isRepoCheckFailed(r) { return Boolean(checkErrors && checkErrors[r]) }\n' +
                    '        function isRepoBusy(r) { return Boolean(updatingRepos[r]) }\n' +
                    '        function isPackageBusy(r, p, a) { return false }\n' +
                    '        function canUpdate(r) { return r !== "fwupd" && !isChecking && !isUpdatingAll && !lastCheckOffline && !connectivityError && !isRepoCheckFailed(r) && !isRepoBusy(r) && (r !== "apt" || !isPkgManagerBusy) }\n' +
                    '        function canUpdatePackage(r, p, a) { return canUpdate(r) }\n' +
                    '        function hasHealthyInstallableUpdate() {\n' +
                    '            return ((!isRepoCheckFailed("apt") ? (parseInt(tApt, 10) || 0) : 0) +\n' +
                    '                ((enableSnapUpdates && hasSnap && !isRepoCheckFailed("snap")) ? (parseInt(tSnap, 10) || 0) : 0) +\n' +
                    '                ((enableFlatpakUpdates && hasFlatpak && !isRepoCheckFailed("flatpak")) ? (parseInt(tFlatpak, 10) || 0) : 0)) > 0\n' +
                    '        }\n' +
                    '        function hasInstallableUpdate() { return ((parseInt(tApt, 10) || 0) + (parseInt(tSnap, 10) || 0) + (parseInt(tFlatpak, 10) || 0)) > 0 }\n' +
                    '        function hasUpdate() { return hasInstallableUpdate() || (parseInt(tFwupd, 10) || 0) > 0 }\n' +
                    '        function canUpdateAll() { return hasHealthyInstallableUpdate() && !isChecking && !isInstalling && !lastCheckOffline && !connectivityError }\n' +
                    '        property int clearRepoErrorsCalls: 0\n' +
                    '        function refreshAll() {}\n' +
                    '        function abortUpdate() {}\n' +
                    '        function clearPendingRetries() {}\n' +
                    '        function clearRepoErrors() { clearRepoErrorsCalls += 1 }\n' +
                    '    }\n' +
                    '    property alias fullView: fullComp\n' +
                    '    property alias compactView: compactComp\n' +
                    '    property alias tooltipView: tooltipComp\n' +
                    '    UI.Full { id: fullComp; width: 440; height: 500 }\n' +
                    '    UI.Compact { id: compactComp; width: 48; height: 48; visible: false }\n' +
                    '    UI.Tooltip { id: tooltipComp; width: 320; height: 220; visible: false }\n' +
                    '}\n'

                var wrap = Qt.createQmlObject(wrapperQml, harness, "m59Harness")
                verify(wrap !== null)
                try {
                    // 1. Screenshot scenario: 0 updates everywhere, Snap check timed out
                    wrap.main.hasError = true
                    wrap.main.lastErrorMessage = "Snap: Update check timed out."
                    wrap.main.checkErrors = { apt: false, snap: true, flatpak: false, fwupd: false }
                    wrap.main.checkErrorMessages = { apt: "", snap: "Update check timed out.", flatpak: "", fwupd: "" }
                    wait(30)

                    // Top dismissible banner visible with PlainText, NO full-body "Something went wrong" blocker
                    var errBannerHits = walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text === "Snap: Update check timed out."
                    })
                    verify(errBannerHits.length >= 1, "Top error banner must show Snap timeout when count === 0")
                    compare(errBannerHits[0].textFormat, Text.PlainText)
                    var blockingErrHits = walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text && String(it.text).indexOf("Something went wrong") !== -1
                    })
                    compare(blockingErrHits.length, 0, "Full-body blocking errorLabel must no longer exist")

                    // Header shows muted StyledText '<font color=...>Snap: !</font>' and plain-text tooltip
                    var headerHits = walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text && String(it.text).indexOf("APT: 0") !== -1 && String(it.text).indexOf("Snap: !") !== -1
                    })
                    verify(headerHits.length >= 1, "Header summary must show muted 'Snap: !' for check-failed Snap")
                    compare(headerHits[0].textFormat, Text.StyledText, "Header summary must use Text.StyledText for muted degraded count")
                    verify(String(headerHits[0].text).indexOf("<font color=") !== -1, "Header summary must style failed Snap slot with muted font color")
                    compare(wrap.fullView.headerCheckErrorTooltip, "Snap: Update check timed out.", "Header check-error tooltip must expose plain-text Snap failure")

                    // Body shows honest partial up-to-date state + Unavailable: Snap
                    var partialUpHits = walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text === "Other sources are up-to-date"
                    })
                    verify(partialUpHits.length >= 1, "Body must show 'Other sources are up-to-date' on partial check failure")
                    verify(String(partialUpHits[0].explanation).indexOf("Unavailable: Snap") !== -1, "Partial up-to-date explanation must name Snap")

                    // Visual grab before & after clicking Dismiss
                    waitForRendering(wrap.fullView)
                    var beforeDismissImg = grabImage(wrap.fullView)

                    var dismissBtns = walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text === "Dismiss" && typeof it.clicked === "function"
                    })
                    verify(dismissBtns.length >= 1, "Top error banner must have a Dismiss button when count === 0")
                    dismissBtns[0].clicked()
                    wait(30)
                    verify(wrap.main.dismissedErrorMsg, "Clicking Dismiss must set main.dismissedErrorMsg = true")
                    compare(walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text === "Snap: Update check timed out."
                    }).length, 0, "Dismissing must hide the top error banner")
                    verify(walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text === "Other sources are up-to-date"
                    }).length >= 1, "Dismissing banner keeps honest partial status visible")

                    waitForRendering(wrap.fullView)
                    var afterDismissImg = grabImage(wrap.fullView)
                    verify(!beforeDismissImg.equals(afterDismissImg), "Rendered Full.qml must visibly change after dismissing top error banner")

                    // 2. Total check failure: (a) connectivityError=true, (b) all enabled repos failing with connectivityError=false and hasCheckedOnce=false
                    wrap.main.dismissedErrorMsg = false
                    wrap.main.connectivityError = true
                    wait(20)
                    verify(walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text === "Unable to check for updates"
                    }).length >= 1, "connectivityError with 0 items must show 'Unable to check for updates'")
                    compare(walkItems(wrap.fullView, function(it) {
                        return it.visible && (it.text === "You're up-to-date !" || it.text === "Other sources are up-to-date")
                    }).length, 0, "Total check failure must never show up-to-date placeholder")
                    wrap.main.connectivityError = false

                    wrap.main.hasCheckedOnce = false
                    wrap.main.checkErrors = { apt: true, snap: true, flatpak: true, fwupd: true }
                    wait(20)
                    verify(walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text === "Unable to check for updates"
                    }).length >= 1, "All 4 enabled repos failing (connectivityError=false) must show 'Unable to check for updates'")
                    compare(walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text === "Waiting for update check…"
                    }).length, 0, "All enabled repos failing on first boot must hide waitingCheckLabel")
                    verify(walkItems(wrap.fullView, function(it) {
                        return it.visible && it.source !== undefined && String(it.source) === "dialog-error"
                    }).length >= 1, "Total check failure banner must use dialog-error icon")

                    // With fwupd disabled and remaining 3 repos failing -> still total check failure
                    cfg.enableFwupdUpdates = false
                    wrap.main.checkErrors = { apt: true, snap: true, flatpak: true, fwupd: false }
                    wait(20)
                    verify(walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text === "Unable to check for updates"
                    }).length >= 1, "All enabled repos failing (fwupd disabled) must still set allSourcesCheckFailed")
                    cfg.enableFwupdUpdates = true
                    wrap.main.hasCheckedOnce = true

                    // 3. Helper/update error (no checkErrors) with 0 updates -> shows You're up-to-date ! below dismissible banner
                    wrap.main.checkErrors = { apt: false, snap: false, flatpak: false, fwupd: false }
                    wrap.main.checkErrorMessages = { apt: "", snap: "", flatpak: "", fwupd: "" }
                    wrap.main.hasError = true
                    wrap.main.lastErrorMessage = "Could not open the KDE logout prompt"
                    wait(20)
                    verify(walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text === "You're up-to-date !"
                    }).length >= 1, "Helper error with healthy repos must keep 'You're up-to-date !' visible")

                    // 4. Active checking/retrying during preserved error -> centralLoadingCol stays visible!
                    wrap.main.isChecking = true
                    wait(20)
                    verify(walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text === "Checking for updates…"
                    }).length >= 1, "centralLoadingCol must stay visible during active check even when hasError=true")
                    wrap.main.isChecking = false

                    // 5. Offline + secondary error -> offlinePlaceholderLabel stays visible
                    wrap.main.lastCheckOffline = true
                    wait(20)
                    verify(walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text === "Offline — unable to check for updates"
                    }).length >= 1, "Offline placeholder must stay visible even when secondary error banner is active")
                    wrap.main.lastCheckOffline = false

                    // 6. Edge case: tApt="5" with empty listApt and aptCheckFailed -> body is NOT blank
                    wrap.main.tApt = "5"
                    wrap.main.listApt = ""
                    wrap.main.checkErrors = { apt: true, snap: false, flatpak: false, fwupd: false }
                    wrap.main.checkErrorMessages = { apt: "listArch failed", snap: "", flatpak: "", fwupd: "" }
                    wait(20)
                    verify(walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text === "Other sources are up-to-date"
                    }).length >= 1, "tApt>0 with empty listApt + aptCheckFailed must not leave body blank")
                    wrap.main.tApt = "0"

                    // 7. Grouped & flat degraded cards/items: APT healthy (2) + Snap failed (0 cached, then 1 cached) + fwupd failed (1 cached)
                    wrap.main.tApt = "2"
                    wrap.main.listApt = "bash 5.2 -> 5.3 Ubuntu/noble\ncurl 8.0 -> 8.1 Ubuntu/noble"
                    wrap.main.tSnap = "0"
                    wrap.main.listSnap = ""
                    wrap.main.tFwupd = "1"
                    wrap.main.listFwupd = "dev-1\tBIOS\tfwupd\t1.0\t1.1\t"
                    wrap.main.checkErrors = { apt: false, snap: true, flatpak: false, fwupd: true }
                    wrap.main.checkErrorMessages = { apt: "", snap: "Snap timeout", flatpak: "", fwupd: "fwupd error" }
                    wrap.main.lastErrorMessage = "Snap: Snap timeout"
                    wrap.fullView.reloadPackages()
                    wait(30)

                    // Snap disabled card (0 cached) is visible with "Snap" + "Unavailable" and disabled install button
                    verify(walkItems(wrap.fullView, function(it) { return it.visible && it.text === "Snap" }).length >= 1, "Zero-count check-failed Snap card must appear alongside healthy updates")
                    verify(walkItems(wrap.fullView, function(it) { return it.visible && it.text === "Unavailable" }).length >= 2, "Check-failed Snap and Firmware cards must show Unavailable tag")
                    var snapInstallBtns = walkItems(wrap.fullView, function(it) { return it.visible && it.text === "Install Snap updates" })
                    verify(snapInstallBtns.length >= 1 && !snapInstallBtns[0].enabled, "Snap install button must be disabled when check-failed")
                    var aptInstallBtns = walkItems(wrap.fullView, function(it) { return it.visible && it.text === "Install APT updates" })
                    verify(aptInstallBtns.length >= 1 && aptInstallBtns[0].enabled, "Healthy APT install button must stay enabled")
                    var fwDiscBtns = walkItems(wrap.fullView, function(it) { return it.visible && it.text === "Open in Discover" })
                    verify(fwDiscBtns.length >= 1 && !fwDiscBtns[0].enabled, "Check-failed Firmware Discover button must be disabled")
                    var fwTermBtns = walkItems(wrap.fullView, function(it) { return it.visible && it.text === "Open in Terminal" })
                    verify(fwTermBtns.length >= 1 && !fwTermBtns[0].enabled, "Check-failed Firmware Terminal button must be disabled")
                    // Check-failed Firmware card (1 item <= threshold) must stay collapsed (BIOS row hidden)
                    compare(walkItems(wrap.fullView, function(it) { return it.visible && it.repo === "fwupd" && it.name === "BIOS" }).length, 0, "Check-failed Firmware card must remain collapsed by default")
                    // Clicking 0-item check-failed Snap card header must not expand it
                    var snapCards = walkItems(wrap.fullView, function(it) { return it.repo === "snap" && it.isExpanded !== undefined })
                    verify(snapCards.length >= 1 && !snapCards[0].isExpanded, "0-item check-failed Snap card must start collapsed")
                    var snapAreas = walkItems(snapCards[0], function(it) { return it.cursorShape !== undefined && typeof it.clicked === "function" })
                    verify(snapAreas.length >= 1)
                    compare(snapAreas[0].cursorShape, Qt.ArrowCursor, "0-item check-failed card must use ArrowCursor")
                    snapAreas[0].clicked(null)
                    wait(10)
                    verify(!snapCards[0].isExpanded, "Clicking 0-item check-failed Snap card must not expand it")
                    // Toggling aptCheckFailed=true collapses an already-expanded APT card
                    var aptCards = walkItems(wrap.fullView, function(it) { return it.repo === "apt" && it.isExpanded !== undefined })
                    verify(aptCards.length >= 1 && aptCards[0].isExpanded, "Healthy APT card (2 <= threshold) must start expanded")
                    wrap.main.checkErrors = { apt: true, snap: true, flatpak: false, fwupd: true }
                    wait(20)
                    verify(!aptCards[0].isExpanded, "Transitioning aptCheckFailed=true must collapse APT card")
                    wrap.main.checkErrors = { apt: false, snap: true, flatpak: false, fwupd: true }
                    wrap.fullView.reloadPackages()
                    wait(20)
                    var installAllBtn = walkItems(wrap.fullView, function(it) { return it.visible && it.text === "Install all updates" })
                    verify(installAllBtn.length >= 1 && installAllBtn[0].enabled, "Install all updates must stay enabled for healthy APT")

                    // Now give Snap 1 cached item -> flat view grays out Snap & Firmware ListItems, disables action buttons + tooltips, and shows flatUnavailableLabel
                    wrap.main.tSnap = "1"
                    wrap.main.listSnap = "firefox\tfirefox\tsnap\t130\t131"
                    wrap.fullView.reloadPackages()
                    cfg.groupUpdates = false
                    wait(30)
                    var snapItems = walkItems(wrap.fullView, function(it) { return it.repo === "snap" && it.name === "firefox" })
                    verify(snapItems.length >= 1, "Flat view must render cached Snap ListItem")
                    verify(snapItems[0].sourceCheckFailed, "Cached Snap ListItem must report sourceCheckFailed=true")
                    var mutedCols = walkItems(snapItems[0], function(it) { return Math.abs(it.opacity - 0.55) < 0.01 })
                    verify(mutedCols.length >= 1, "Check-failed ListItem text column must use 0.55 muted opacity")
                    var snapRowBtns = walkItems(snapItems[0], function(it) { return it.visible && it.icon && String(it.icon.name) === "system-run-symbolic" })
                    verify(snapRowBtns.length >= 1 && !snapRowBtns[0].enabled, "Check-failed Snap ListItem action button must be disabled")
                    var walkAll = function(node, pred, seen) {
                        var out = []
                        if (!node) return out
                        seen = seen || []
                        if (seen.indexOf(node) !== -1) return out
                        seen.push(node)
                        if (pred(node)) out.push(node)
                        var lists = []
                        if (node.children) lists.push(node.children)
                        if (node.contentData) lists.push(node.contentData)
                        if (node.resources) lists.push(node.resources)
                        for (var l = 0; l < lists.length; l++) {
                            var arr = lists[l]
                            for (var i = 0; i < arr.length; i++) {
                                var sub = walkAll(arr[i], pred, seen)
                                for (var k = 0; k < sub.length; k++) out.push(sub[k])
                            }
                        }
                        return out
                    }
                    var snapRowTips = walkAll(snapRowBtns[0], function(it) { return it.text !== undefined && String(it.text).indexOf("Snap timeout") !== -1 })
                    verify(snapRowTips.length >= 1, "Check-failed ListItem action tooltip must expose Snap timeout message")
                    var fwItemsFlat = walkItems(wrap.fullView, function(it) { return it.repo === "fwupd" && it.name === "BIOS" })
                    verify(fwItemsFlat.length >= 1)
                    var fwFlatBtns = walkItems(fwItemsFlat[0], function(it) { return it.visible && it.icon && String(it.icon.name) === "system-software-update" })
                    verify(fwFlatBtns.length >= 1 && !fwFlatBtns[0].enabled, "Flat view check-failed Firmware ListItem Discover button must be disabled")
                    // Offline tooltip on healthy APT ListItem
                    wrap.main.lastCheckOffline = true
                    wait(20)
                    var aptItemsFlat = walkItems(wrap.fullView, function(it) { return it.repo === "apt" && it.name === "bash" })
                    verify(aptItemsFlat.length >= 1)
                    var aptRowTips = walkAll(aptItemsFlat[0], function(it) { return it.text !== undefined && String(it.text).indexOf("Offline: cannot install updates.") !== -1 })
                    verify(aptRowTips.length >= 1, "Offline healthy ListItem action tooltip must explain offline state")
                    wrap.main.lastCheckOffline = false
                    verify(walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text && String(it.text).indexOf("Unavailable:") !== -1 && String(it.text).indexOf("Snap") !== -1
                    }).length >= 1, "Flat view must show Unavailable sources footer")

                    // When ONLY check-failed Snap has cached updates (APT=0), Install all updates is hidden
                    wrap.main.tApt = "0"
                    wrap.main.listApt = ""
                    wrap.fullView.reloadPackages()
                    wait(20)
                    compare(walkItems(wrap.fullView, function(it) {
                        return it.visible && it.text === "Install all updates"
                    }).length, 0, "Install all updates must hide when only check-failed repos have cached items")

                    // 8. Compact.qml & Tooltip.qml partial-error clarity + dismissed state
                    wrap.fullView.visible = false
                    wrap.compactView.visible = true
                    wrap.main.tApt = "3"
                    wrap.main.tSnap = "1"
                    wrap.main.tFlatpak = "0"
                    wrap.main.tFwupd = "0"
                    wrap.main.checkErrors = { apt: false, snap: true, flatpak: false, fwupd: false }
                    wrap.main.hasError = true
                    wrap.main.dismissedErrorMsg = false
                    wait(20)

                    // Merged partial error with healthy APT=3 -> "3!" (shows healthy count + error cue!)
                    compare(wrap.compactView.generateResult(), "3!", "Merged panel badge must preserve healthy count as '3!' during partial error")
                    waitForRendering(wrap.compactView)
                    var compactAlertImg = grabImage(wrap.compactView)
                    // Separated partial error -> "3 | ! | 0 | 0" (resetConfig uses " | " separator)
                    cfg.separateResult = true
                    wait(10)
                    compare(wrap.compactView.generateResult(), "3 | ! | 0 | 0", "Separated panel badge must mark only failed Snap slot as '!'")
                    cfg.separateResult = false
                    // Active refresh takes precedence over preserved error: refresh icon visible and not red error badge
                    wrap.main.isChecking = true
                    wait(20)
                    compare(wrap.compactView.generateResult(), "", "Refresh icon must not be suppressed by hasError")
                    var refreshIcons = walkItems(wrap.compactView, function(it) { return it.visible && it.source !== undefined && String(it.source) === "view-refresh-symbolic" })
                    verify(refreshIcons.length >= 1, "Refresh badge icon must be visible while checking even when hasError=true")
                    var badgeObjs = walkItems(wrap.compactView, function(it) { return it.isErrorBadge !== undefined && it.isRefreshBadge !== undefined })
                    verify(badgeObjs.length >= 1 && badgeObjs[0].isRefreshBadge && !badgeObjs[0].isErrorBadge, "Badge must switch to non-error refresh mode while checking")
                    wrap.main.isChecking = false

                    // Middle click launches update WITHOUT prematurely calling main.clearRepoErrors()
                    wrap.main.clearRepoErrorsCalls = 0
                    wrap.compactView.onMClick()
                    wait(20)
                    compare(wrap.main.clearRepoErrorsCalls, 0, "Compact onMClick must NOT wipe checkErrors before Updater.launchUpdate()")

                    // After dismissing popup banner, panel badge calms to healthy count "3" and loses red error badge
                    wrap.main.dismissedErrorMsg = true
                    wait(20)
                    compare(wrap.compactView.generateResult(), "3", "Dismissed error banner must calm panel badge to healthy count '3'")
                    waitForRendering(wrap.compactView)
                    var compactCalmImg = grabImage(wrap.compactView)
                    verify(!compactAlertImg.equals(compactCalmImg), "Compact badge must visually calm down after dismissing error banner")
                    verify(hasRedAccentPixel(compactCalmImg, compactAlertImg), "Active partial-error badge must render red alert accent compared to dismissed state")

                    // Check-failed cached Snap alone (tApt="0", tSnap="1", snapCheckFailed=true) must NOT count as healthy update
                    wrap.main.tApt = "0"
                    wrap.main.dismissedErrorMsg = false
                    wait(10)
                    verify(!wrap.compactView.isUpdateNeeded(), "Check-failed cached Snap must not count in isUpdateNeeded()")
                    verify(!wrap.compactView.isAptUpdateNeeded())
                    verify(!wrap.compactView.isSecondaryUpdateNeeded(), "Check-failed cached Snap must not count in isSecondaryUpdateNeeded()")
                    compare(wrap.compactView.generateResult(), "!", "Zero healthy updates + active error must show '!'")
                    wrap.main.dismissedErrorMsg = true
                    cfg.hideOnZero = true
                    wait(20)
                    compare(wrap.compactView.generateResult(), "0", "Dismissed zero-update error must calm panel badge to '0'")
                    compare(badgeObjs[0].visible, false, "hideOnZero=true must hide badge when dismissed and only check-failed cached counts exist")
                    cfg.hideOnZero = false

                    // separateResult with non-repo connectivity error & 0 updates: "!" before dismiss, "0 | 0 | 0 | 0" after dismiss
                    wrap.main.tSnap = "0"
                    wrap.main.checkErrors = { apt: false, snap: false, flatpak: false, fwupd: false }
                    wrap.main.connectivityError = true
                    wrap.main.hasError = true
                    wrap.main.dismissedErrorMsg = false
                    cfg.separateResult = true
                    wait(10)
                    compare(wrap.compactView.generateResult(), "!", "Separated mode with 0 updates + connectivityError must show '!' before dismiss")
                    wrap.main.dismissedErrorMsg = true
                    wait(10)
                    compare(wrap.compactView.generateResult(), "0 | 0 | 0 | 0", "Separated mode with dismissed connectivityError must calm to '0 | 0 | 0 | 0'")
                    cfg.separateResult = false
                    wrap.main.connectivityError = false

                    // mainDot + secondDot at colliding position: red error dot before dismiss, normal secondary dot after dismiss
                    wrap.main.checkErrors = { apt: false, snap: true, flatpak: false, fwupd: false }
                    wrap.main.tApt = "0"
                    wrap.main.tFlatpak = "2"
                    wrap.main.hasError = true
                    wrap.main.dismissedErrorMsg = false
                    cfg.mainDot = true
                    cfg.secondDot = true
                    cfg.mainDotPosition = 2
                    cfg.secondDotPosition = 2
                    wait(20)
                    verify(wrap.compactView.isSecondaryUpdateNeeded(), "Healthy Flatpak=2 must keep isSecondaryUpdateNeeded()=true")
                    waitForRendering(wrap.compactView)
                    var dotAlertImg = grabImage(wrap.compactView)
                    wrap.main.dismissedErrorMsg = true
                    wait(20)
                    waitForRendering(wrap.compactView)
                    var dotCalmImg = grabImage(wrap.compactView)
                    verify(!dotAlertImg.equals(dotCalmImg), "mainDot error visual must calm down after dismissing error banner")
                    verify(hasRedAccentPixel(dotCalmImg, dotAlertImg), "Active error mainDot must render red compared to dismissed state")
                    cfg.mainDot = false
                    cfg.secondDot = false
                    wrap.main.tFlatpak = "0"

                    // Tooltip with APT=3 + Snap check-failed: heading "Updates are available", APT: 3 and Snap: ! visible
                    wrap.compactView.visible = false
                    wrap.tooltipView.visible = true
                    wrap.main.tApt = "3"
                    wrap.main.dismissedErrorMsg = false
                    wait(20)
                    verify(walkItems(wrap.tooltipView, function(it) { return it.visible && it.text === "Updates are available" }).length >= 1, "Tooltip heading must stay 'Updates are available' when healthy updates exist alongside partial error")
                    verify(walkItems(wrap.tooltipView, function(it) { return it.visible && it.text === "Snap:" }).length >= 1, "Tooltip must display check-failed Snap row")
                    verify(walkItems(wrap.tooltipView, function(it) { return it.visible && it.text === "!" }).length >= 1, "Tooltip must mark check-failed Snap count as '!'")

                    // Tooltip with APT=0 + Snap check-failed: heading "Update Error" AND Snap: ! row remain visible
                    wrap.main.tApt = "0"
                    wait(20)
                    verify(walkItems(wrap.tooltipView, function(it) { return it.visible && it.text === "Update Error" }).length >= 1, "Tooltip heading must show 'Update Error' when no healthy updates exist")
                    verify(walkItems(wrap.tooltipView, function(it) { return it.visible && it.text === "Snap:" }).length >= 1, "Tooltip must keep Snap: row visible at 0 healthy updates when Snap failed")
                    verify(walkItems(wrap.tooltipView, function(it) { return it.visible && it.text === "!" }).length >= 1, "Tooltip must keep '!' visible at 0 healthy updates when Snap failed")

                    // Tooltip with lastCheckOffline=true AND hasError=true keeps offline notice visible
                    wrap.main.lastCheckOffline = true
                    wait(20)
                    verify(walkItems(wrap.tooltipView, function(it) { return it.visible && it.text && String(it.text).indexOf("Offline — cached update information") !== -1 }).length >= 1, "Tooltip must keep offline row visible even when hasError=true")
                    wrap.main.lastCheckOffline = false
                } finally {
                    wrap.destroy()
                    u.destroy()
                }
            } finally {
                cfg.hasSnap = origHasSnap
                cfg.hasFlatpak = origHasFlatpak
                cfg.hasFwupd = origHasFwupd
                cfg.enableSnapUpdates = origEnSnap
                cfg.enableFlatpakUpdates = origEnFlatpak
                cfg.enableFwupdUpdates = origEnFwupd
                cfg.groupUpdates = origGroup
                cfg.separateResult = origSep
                cfg.mainDot = origDot
            }
        }

        function test_m60_silent_flatpak_noninteractive_and_concurrent_contract() {
            var optsAll = {
                aptCount: 2, snapCount: 1, flatpakCount: 1,
                enableSnapUpdates: true, hasSnap: true,
                enableFlatpakUpdates: true, hasFlatpak: true,
                includePhasedUpdates: true,
                runApt: true, runSnap: true, runFlatpak: true
            }
            var runtimeAll = CmdBuilder.buildEffectiveSilentUpdateCmd(optsAll)
            verify(runtimeAll.length < 3200, "Concurrent unwrapped all-repo silent command must stay < 3200 chars, got: " + runtimeAll.length)
            var runtimeAllScoped = CmdBuilder.buildEffectiveSilentUpdateCmd(Object.assign({}, optsAll, { useScope: true, unitName: "aptupdate-job-m60" }))
            verify(runtimeAllScoped.length <= 3350, "Concurrent scoped all-repo silent command must stay <= 3350 chars, got: " + runtimeAllScoped.length)
            var runtimeAllPgid = CmdBuilder.buildEffectiveSilentUpdateCmd(Object.assign({}, optsAll, { useScope: false, pgidFile: "/run/user/1000/aptupdate/m60.pgid" }))
            verify(runtimeAllPgid.length <= 3850, "Concurrent PGID all-repo silent command must stay <= 3850 chars, got: " + runtimeAllPgid.length)
            verify(runtimeAll.indexOf("echo __PK_OK__ || exit 1; exec >/dev/null;") !== -1, "Concurrent silent command must fail closed on __PK_OK__ pipe error then close pipe via exec >/dev/null")
            verify(runtimeAll.indexOf("exec 3< <(pkexec env ") !== -1, "Concurrent silent command must use Bash process substitution on fd 3")
            verify(runtimeAll.indexOf("exec flatpak update -y --noninteractive < /dev/null") !== -1, "Concurrent silent command must exec flatpak with --noninteractive")
            verify(runtimeAll.indexOf("case $pkstatus in") !== -1, "Concurrent silent command must map pkstatus via case")

            var runtimeAptFp = CmdBuilder.buildEffectiveSilentUpdateCmd({
                runApt: true, runSnap: false, runFlatpak: true, includePhasedUpdates: false
            })
            verify(runtimeAptFp.indexOf("echo __PK_OK__ || exit 1; exec >/dev/null; ( apt-get ") !== -1, "APT+Flatpak concurrent path must normalize single-repo exit codes via || exit 1")
            verify(runtimeAptFp.indexOf(") || exit 1") !== -1, "APT+Flatpak concurrent path must append || exit 1")
            compare(runtimeAptFp.indexOf("2) echo"), -1, "Single-repo pkexec case must not map exit 2 to snap failure")

            var runtimeFpOnly = CmdBuilder.buildEffectiveSilentUpdateCmd({
                runApt: false, runSnap: false, runFlatpak: true
            })
            verify(runtimeFpOnly.indexOf("flatpak update -y --noninteractive") !== -1, "Flatpak-only silent Update All must pass --noninteractive")
            compare(runtimeFpOnly.indexOf("pkexec"), -1, "Flatpak-only silent Update All must not invoke pkexec")

            // Silent group & single Flatpak via Updater.qml
            resetConfig()
            var cfg = PlasmoidMod.Plasmoid.configuration
            cfg.silentUpdate = true
            cfg.hasFlatpak = true
            cfg.enableFlatpakUpdates = true
            var u = createUpdater()
            try {
                cmd.reset()
                u.launchGroupUpdate("flatpak")
                compare(cmd.executed.length, 1)
                verify(cmd.executed[0].indexOf("flatpak update -y --noninteractive") !== -1, "Silent Flatpak group update must include --noninteractive")

                cmd.reset()
                u.launchOneUpdate("App", "flatpak", "org.example.App", "stable")
                compare(cmd.executed.length, 1)
                verify(cmd.executed[0].indexOf("flatpak update -y --noninteractive -- org.example.App//stable") !== -1, "Silent Flatpak single update must place --noninteractive before --")
            } finally {
                u.destroy()
            }
        }

        function test_m61_group_reset_on_close_and_animated_toggle() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            cfg.groupUpdates = true
            cfg.adaptiveGrouping = false
            cfg.hasSnap = true
            cfg.enableSnapUpdates = true
            main.isPrewarmed = true
            main.expanded = true
            main.tApt = "2"
            main.listApt = "bash 5.2 -> 5.2.15 Ubuntu/noble\nvim 9.0 -> 9.1 Ubuntu/noble"
            main.tSnap = "1"
            main.listSnap = "firefox\tfirefox\tsnap\t130\t131"

            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/Full.qml"))
            compare(comp.status, Component.Ready, comp.errorString())
            var f = comp.createObject(harness, { width: 440, height: 500 })
            verify(f !== null)
            var animates = Kirigami.Units.longDuration > 0
            var settle = Kirigami.Units.longDuration + 2000
            var cardFor = function(repo) {
                var hits = walkItems(f, function(it) { return it.repo === repo && it.isExpanded !== undefined && it.openFraction !== undefined })
                return hits.length > 0 ? hits[0] : null
            }
            var rowsFor = function(repo) {
                // walkItems reaches page content through both children and contentData: count each row once
                var hits = walkItems(f, function(it) { return it.repo === repo && typeof it.updateOne === "function" })
                var unique = []
                for (var i = 0; i < hits.length; i++) {
                    if (unique.indexOf(hits[i]) === -1) unique.push(hits[i])
                }
                return unique
            }
            var headerOf = function(card) {
                var hits = walkItems(card, function(it) { return it.cursorShape !== undefined && typeof it.clicked === "function" })
                return hits.length > 0 ? hits[0] : null
            }
            try {
                wait(30)
                var aptCard = cardFor("apt")
                var snapCard = cardFor("snap")
                verify(aptCard !== null && snapCard !== null, "APT and Snap group cards must exist")
                var aptHeader = headerOf(aptCard)
                var snapHeader = headerOf(snapCard)
                verify(aptHeader !== null && snapHeader !== null)
                compare(aptHeader.cursorShape, Qt.PointingHandCursor)
                var arrows = walkItems(aptCard, function(it) { return it.source !== undefined && String(it.source) === "arrow-right" })
                verify(arrows.length >= 1, "Group header must use a single arrow-right icon that rotates")
                var aptArrow = arrows[0]

                // 1. Adaptive accordion off: groups start collapsed without instantiated rows
                verify(!aptCard.isExpanded && !snapCard.isExpanded)
                compare(aptCard.openFraction, 0)
                compare(rowsFor("apt").length, 0, "Collapsed group must not instantiate rows")
                compare(aptArrow.rotation, 0)
                var collapsedHeight = aptCard.implicitHeight

                // 2. Header click expands with animation: rows exist at once, the body grows to its full height
                aptHeader.clicked(null)
                verify(aptCard.isExpanded)
                verify(!aptCard.animateToggle, "Animation arming must be scoped to the click")
                compare(rowsFor("apt").length, 2, "Rows must be created as soon as the group expands")
                if (animates) verify(aptCard.openFraction < 1, "Click-driven expand must animate")
                tryCompare(aptCard, "openFraction", 1, settle)
                wait(30)
                var aptRows = rowsFor("apt")
                compare(aptRows.length, 2)
                verify(aptRows[0].visible && aptRows[1].visible, "Expanded rows must be visible")
                var rowsHeight = aptRows[0].height + aptRows[1].height
                verify(aptCard.implicitHeight >= collapsedHeight + rowsHeight,
                    "Expanded body must reveal every row: " + aptCard.implicitHeight + " < " + (collapsedHeight + rowsHeight))
                compare(aptArrow.rotation, 90, "Arrow must point down when expanded")

                // 3. Header click collapses with animation: rows stay until the body is shut, then are released
                aptHeader.clicked(null)
                verify(!aptCard.isExpanded)
                if (animates) {
                    verify(aptCard.openFraction > 0, "Click-driven collapse must animate")
                    compare(rowsFor("apt").length, 2, "Rows must stay alive while the body closes")
                }
                tryCompare(aptCard, "openFraction", 0, settle)
                compare(aptCard.bodyActive, false)
                compare(rowsFor("apt").length, 0, "Rows must be released once the body is shut")
                compare(aptArrow.rotation, 0)
                tryCompare(aptCard, "implicitHeight", collapsedHeight, settle)

                // 4. Programmatic collapse (check failure) is instant even while the popup is open
                aptHeader.clicked(null)
                tryCompare(aptCard, "openFraction", 1, settle)
                main.checkErrors = { apt: true, snap: false, flatpak: false }
                verify(!aptCard.isExpanded)
                compare(aptCard.openFraction, 0, "Check-failure collapse must not animate")
                compare(rowsFor("apt").length, 0)
                main.checkErrors = { apt: false, snap: false, flatpak: false }
                wait(20)

                // 5. Closing the popup collapses every group at once; reopening keeps them collapsed
                aptHeader.clicked(null)
                snapHeader.clicked(null)
                tryCompare(aptCard, "openFraction", 1, settle)
                tryCompare(snapCard, "openFraction", 1, settle)
                main.expanded = false
                verify(!aptCard.isExpanded && !snapCard.isExpanded, "Closing the popup must collapse every group when adaptive accordion is off")
                compare(aptCard.openFraction, 0, "Popup-close reset must not animate")
                compare(snapCard.openFraction, 0, "Popup-close reset must not animate")
                compare(rowsFor("apt").length + rowsFor("snap").length, 0, "Popup-close reset must release rows immediately")
                main.expanded = true
                wait(20)
                verify(!aptCard.isExpanded && !snapCard.isExpanded, "Reopened popup must show every group collapsed")

                // 6. Closing mid-animation snaps the group shut and the stopped animation never resumes
                aptHeader.clicked(null)
                main.expanded = false
                verify(!aptCard.isExpanded)
                compare(aptCard.openFraction, 0, "Closing mid-animation must snap the group shut")
                compare(rowsFor("apt").length, 0)
                wait(Kirigami.Units.longDuration + 100)
                compare(aptCard.openFraction, 0, "Stopped expand animation must not resume after the reset")
                main.expanded = true
                wait(20)

                // 7. Adaptive accordion on: closing re-applies the auto-expand rule without animation
                cfg.adaptiveGrouping = true
                wait(20)
                verify(aptCard.isExpanded && snapCard.isExpanded, "Groups within the threshold must auto-expand")
                aptHeader.clicked(null)
                tryCompare(aptCard, "openFraction", 0, settle)
                verify(!aptCard.isExpanded)
                main.expanded = false
                verify(aptCard.isExpanded, "Popup-close reset must re-apply the adaptive rule")
                compare(aptCard.openFraction, 1, "Adaptive re-expansion on close must not animate")
                compare(rowsFor("apt").length, 2)
                main.expanded = true
            } finally {
                f.destroy()
            }
        }

        function test_adaptive_group_reexpands_after_check_recovery() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            cfg.hasSnap = true
            cfg.enableSnapUpdates = true
            main.isPrewarmed = true
            main.expanded = true
            main.listApt = "bash 1 -> 2 x\nvim 1 -> 2 x"
            main.listSnap = "firefox\tfirefox\tsnap\t130\t131"

            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/Full.qml"))
            compare(comp.status, Component.Ready, comp.errorString())
            var f = comp.createObject(harness, { width: 440, height: 500 })
            verify(f !== null)
            var cardFor = function(repo) {
                return walkItems(f, function(it) { return it.repo === repo && it.isExpanded !== undefined && it.openFraction !== undefined })[0]
            }
            var setAptFailed = function(failed) {
                main.checkErrors = { apt: failed, snap: false, flatpak: false, fwupd: false }
            }
            try {
                wait(30)
                var aptCard = cardFor("apt")
                var snapCard = cardFor("snap")
                verify(aptCard.isExpanded && snapCard.isExpanded, "Groups within the threshold must start expanded")
                snapCard.toggleExpanded()

                // 1. Same list after recovery: no list change signal, only the error flag clears
                setAptFailed(true)
                verify(!aptCard.isExpanded, "A failed check must collapse the group")
                setAptFailed(false)
                verify(aptCard.isExpanded, "A recovered group within the threshold must auto-expand again")
                verify(!snapCard.isExpanded, "Recovery of one source must not reset a group the user collapsed")

                // 2. main.qml order: the new list arrives while the error flag is still set
                setAptFailed(true)
                main.listApt = "bash 1 -> 3 x\nvim 1 -> 3 x"
                verify(!aptCard.isExpanded)
                setAptFailed(false)
                verify(aptCard.isExpanded, "A new list followed by the cleared error must auto-expand")

                // 3. Above the threshold the recovered group stays collapsed
                cfg.adaptiveGroupingThreshold = 1
                setAptFailed(true)
                setAptFailed(false)
                verify(!aptCard.isExpanded, "A recovered group above the threshold must stay collapsed")

                // 4. Accordion off: recovery neither expands a group nor closes one the user opened
                cfg.adaptiveGroupingThreshold = 5
                cfg.adaptiveGrouping = false
                setAptFailed(true)
                setAptFailed(false)
                verify(!aptCard.isExpanded, "Recovery must not auto-expand when the adaptive accordion is off")
                setAptFailed(true)
                aptCard.toggleExpanded()
                setAptFailed(false)
                verify(aptCard.isExpanded, "Recovery must keep a group the user opened")
            } finally {
                f.destroy()
            }
        }

        function test_config_command_apt_refresh_setting() {
            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/config/configCommand.qml"))
            compare(comp.status, Component.Ready, comp.errorString())
            var page = comp.createObject(harness, { width: 500, height: 600, cfg_refreshAptLists: true, cfg_aptListMaxAgeMinutes: 120 })
            verify(page !== null)
            try {
                wait(20)
                var boxes = walkItems(page, function(it) { return it.checkable === true && String(it.text).indexOf("Refresh old APT package lists") === 0 })
                var spins = walkItems(page, function(it) { return it.from === 10 && it.to === 10080 })
                verify(boxes.length >= 1 && spins.length >= 1, "Refresh setting must be on the page")
                compare(spins[0].value, 120)
                verify(spins[0].enabled)
                boxes[0].checked = false
                compare(page.cfg_refreshAptLists, false)
                verify(!spins[0].enabled, "Threshold must be disabled with the refresh")
                spins[0].value = 45
                compare(page.cfg_aptListMaxAgeMinutes, 45)
            } finally {
                page.destroy()
            }
        }
    }
}
