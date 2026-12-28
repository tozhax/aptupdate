import QtQuick
import QtTest
import org.kde.plasma.plasmoid as PlasmoidMod
import org.kde.plasma.plasma5support as P5S
import "mocks/org/kde/plasma/plasmoid" as MockCfg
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

    Component {
        id: configFactory
        MockCfg.ConfigDefaults {}
    }

    TestCase {
        name: "MainStateSeams"
        when: windowShown

        function findDataObj(rootObj, pred) {
            if (!rootObj) return null
            if (rootObj.data) {
                for (var i = 0; i < rootObj.data.length; i++) {
                    var item = rootObj.data[i]
                    if (pred(item)) return item
                }
            }
            if (rootObj.children) {
                for (var j = 0; j < rootObj.children.length; j++) {
                    var child = rootObj.children[j]
                    if (pred(child)) return child
                }
            }
            return null
        }

        function findWatchdogTimer(m) {
            return findDataObj(m, function(o) {
                return o && o.interval === 45000 && o.repeat === false && typeof o.triggered === "function"
            })
        }

        function findInstallWatchdogTimer(m) {
            return findDataObj(m, function(o) {
                return o && o.interval === 600000 && o.repeat === false && typeof o.triggered === "function"
            })
        }

        function findRetryTimer(m) {
            return findDataObj(m, function(o) {
                return o && o.pendingJobs !== undefined && typeof o.triggered === "function"
            })
        }

        function createMain(overrides, handlerFn) {
            P5S.DataSourceRegistry.reset()
            var cfg = configFactory.createObject(harness, overrides || {})
            verify(cfg !== null)
            PlasmoidMod.PlasmoidHarness.setConfiguration(cfg)
            if (handlerFn) {
                P5S.DataSourceRegistry.handler = handlerFn
            }
            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/main.qml"))
            compare(comp.status, Component.Ready, comp.errorString())
            var m = comp.createObject(harness)
            verify(m !== null)
            return { main: m, cfg: cfg }
        }

        // A fully failed check stores the failure, but neither a new check time nor new counts
        function compareFailureOnlyCacheWrite(iso, aptCount) {
            var writes = P5S.DataSourceRegistry.history.map(function(h) { return String(h.source) }).filter(function(c) { return c.indexOf("cache.XXXXXX") !== -1 })
            compare(writes.length, 1, "Total check failure must store the failed sources once")
            var data = JSON.parse(writes[0].match(/\{"tApt".*?"\}/)[0])
            compare(data.lastCheckIso, iso, "Total check failure must keep the time of the last good check")
            compare(data.tApt, aptCount)
            compare(data.checkErrors.apt, true)
        }

        function defaultOnlineHandler(src) {
            if (src.indexOf("command -v snap") !== -1) return { exitCode: 0, stdout: "1\n" }
            if (src.indexOf("command -v flatpak") !== -1) return { exitCode: 0, stdout: "1\n" }
            if (src.indexOf("command -v nala") !== -1) return { exitCode: 0, stdout: "0\n" }
            if (src.indexOf("/etc/os-release") !== -1) return { exitCode: 0, stdout: "ID=ubuntu\nID_LIKE=debian\n" }
            if (src.indexOf("systemd-run") !== -1 && src.indexOf("--scope --quiet -- true") !== -1) return { exitCode: 0, stdout: "1\n" }
            if (src.indexOf("update-success-stamp") !== -1 || src.indexOf("stat -c %Y /var/lib/apt/lists") !== -1) {
                var twoDaysAgo = Math.floor(Date.now() / 1000) - (2 * 86400 + 60)
                return { exitCode: 0, stdout: String(twoDaysAgo) + "\n" }
            }
            if (src.indexOf("ip -o route get") !== -1) return { exitCode: 0, stdout: "1\n" }
            if (src.indexOf("lock-frontend") !== -1) return { exitCode: 0, stdout: "0\n" }
            if (src.indexOf("reboot-required") !== -1) return { exitCode: 0, stdout: "0\n" }
            if (src.indexOf("release-upgrade-available") !== -1) return { exitCode: 0, stdout: "" }
            if (src.indexOf("cache.json") !== -1 && src.indexOf("mktemp") === -1) return { exitCode: 0, stdout: "" }
            if (src.indexOf("apt-get -s") !== -1 && src.indexOf("END {print c+0}") !== -1) return { exitCode: 0, stdout: "0\n" }
            if (src.indexOf("apt-get -s") !== -1) return { exitCode: 0, stdout: "" }
            if (src.indexOf("snap refresh --list") !== -1) return { exitCode: 0, stdout: "" }
            if (src.indexOf("flatpak remote-ls") !== -1) return { exitCode: 0, stdout: "" }
            return { exitCode: 0, stdout: "" }
        }

        function test_01_startup_probe_preserves_cache_and_never_toggles_checking() {
            var expectedLastCheckIso = new Date(Date.now() - 86400 * 1000).toISOString()
            var cachedPayload = JSON.stringify({
                tApt: "4",
                tSnap: "1",
                tFlatpak: "2",
                listApt: "curl 1.0 -> 2.0 Ubuntu:24.04/noble-updates amd64",
                listSnap: "",
                listFlatpak: "",
                lastCheckIso: expectedLastCheckIso,
                lastCheckOffline: false
            })
            var env = createMain({
                startupCheckMode: 0,
                enableSnapUpdates: true,
                enableFlatpakUpdates: true,
                hasSnap: true,
                hasFlatpak: true
            }, function(src) {
                if (src.indexOf("cache.json") !== -1 && src.indexOf("mktemp") === -1) {
                    return { exitCode: 0, stdout: cachedPayload }
                }
                if (src.indexOf("command -v snap") !== -1) {
                    return { hold: true }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                compare(env.main.tApt, "4")
                compare(env.main.lastCheckIso, expectedLastCheckIso)
                verify(env.main.lastCheckTime !== "", "Loaded lastCheckIso must populate lastCheckTime")
                verify(!env.main.isChecking, "Startup provider probe must not set isChecking")
                verify(P5S.DataSourceRegistry.pendingList().some(function(s) { return s.indexOf("command -v snap") !== -1 }), "snap probe should be pending in DataSource")

                compare(P5S.DataSourceRegistry.completeMatching("command -v snap", 0, "1\n", ""), 1)
                wait(40)
                compare(env.main.tApt, "4")
                compare(env.main.tSnap, "1")
                verify(!env.main.isChecking, "Startup probe completion must not leave isChecking set")
                compare(P5S.DataSourceRegistry.countHistoryMatching("cache.XXXXXX"), 0)
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_02_connectivity_tracked_watchdog_and_offline_savecache_barrier() {
            var holdConnectivity = false
            var offlineReply = false
            var env = createMain({ startupCheckMode: 0 }, function(src) {
                if (src.indexOf("ip -o route get") !== -1) {
                    if (holdConnectivity) return { hold: true }
                    if (offlineReply) return { exitCode: 0, stdout: "0\n" }
                    return { exitCode: 0, stdout: "1\n" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                holdConnectivity = true
                env.main.refreshAll()
                verify(env.main.connectivityProbePending, "connectivityProbePending must be armed")
                verify(env.main.isChecking, "Connectivity check must set isChecking while in flight")
                verify(Object.keys(env.main.activeCheckSources).length >= 1, "activeCheckSources must track connectivity probe")

                var wd = findWatchdogTimer(env.main)
                verify(wd !== null, "watchdogTimer must exist")
                wd.triggered()
                verify(!env.main.isChecking, "Watchdog timeout must clear isChecking")
                verify(!env.main.connectivityProbePending, "Watchdog timeout must clear connectivityProbePending")
                verify(env.main.connectivityError, "Watchdog timeout on connectivity must set connectivityError")
                verify(env.main.hasError, "Watchdog timeout on connectivity must set hasError")
                verify(!env.main.canUpdateAll(), "Connectivity error must block updates")

                P5S.DataSourceRegistry.history = []
                holdConnectivity = false
                offlineReply = true
                env.cfg.hasSnap = true
                env.cfg.hasFlatpak = true
                env.cfg.enableSnapUpdates = true
                env.cfg.enableFlatpakUpdates = true
                env.main.tSnap = "2"
                env.main.tFlatpak = "1"
                env.main.refreshAll()
                wait(40)
                verify(env.main.lastCheckOffline, "Connectivity '0' must mark lastCheckOffline=true")
                compare(env.main.tSnap, "2")
                compare(env.main.tFlatpak, "1")
                compare(P5S.DataSourceRegistry.countHistoryMatching("snap refresh"), 0)
                compare(P5S.DataSourceRegistry.countHistoryMatching("flatpak remote-ls"), 0)
                compare(P5S.DataSourceRegistry.countHistoryMatching("cache.XXXXXX"), 0)
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_03_cross_repo_update_errors_and_trigger_autocheck_preserve() {
            var aptLogFail = true
            var env = createMain({
                startupCheckMode: 0,
                hasSnap: true,
                hasFlatpak: true,
                enableSnapUpdates: true,
                enableFlatpakUpdates: true,
                silentUpdate: true
            }, function(src) {
                if (src.indexOf("systemd-run") !== -1 && src.indexOf("aptupdate-job") !== -1) {
                    return { exitCode: 1, stdout: "", stderr: "failed" }
                }
                if (src.indexOf("cat \"$f\"") !== -1 && src.indexOf(".log") !== -1) {
                    return { exitCode: 0, stdout: aptLogFail ? "[FAILED] apt\n" : "[FAILED] snap\n" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                env.main.tApt = "1"
                env.main.tSnap = "1"
                env.main.updaterService.launchGroupUpdate("apt")
                wait(60)
                verify(env.main.updateErrors.apt, "APT update error should be recorded")
                verify(!env.main.updateErrors.snap, "Snap update error must still be false")

                aptLogFail = false
                env.main.updaterService.launchGroupUpdate("snap")
                wait(60)
                verify(env.main.updateErrors.apt, "Snap failure must preserve existing APT error")
                verify(env.main.updateErrors.snap, "Snap update error should also be recorded")
                verify(env.main.updateErrorMessages.apt !== "", "APT error message preserved")
                verify(env.main.updateErrorMessages.snap !== "", "Snap error message populated")

                env.main.setCheckError("apt", true, "Transient check error")
                env.main.triggerAutoCheck()
                wait(60)
                verify(!env.main.checkErrors.apt, "Healthy check via triggerAutoCheck clears checkErrors.apt")
                verify(env.main.updateErrors.apt, "triggerAutoCheck must preserve updateErrors.apt")
                verify(env.main.updateErrors.snap, "triggerAutoCheck must preserve updateErrors.snap")
                verify(env.main.hasError, "hasError must remain true while updateErrors remain")
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_04_all_job_post_update_rescan_preserves_partial_repo_errors() {
            var env = createMain({
                startupCheckMode: 0,
                hasSnap: true,
                hasFlatpak: true,
                enableSnapUpdates: true,
                enableFlatpakUpdates: true,
                silentUpdate: true
            }, function(src) {
                if (src.indexOf("systemd-run") !== -1 && src.indexOf("aptupdate-job") !== -1) {
                    return { exitCode: 1, stdout: "", stderr: "" }
                }
                if (src.indexOf("cat \"$f\"") !== -1 && src.indexOf(".log") !== -1) {
                    return { exitCode: 0, stdout: "[FAILED] snap\n" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                env.main.tApt = "1"
                env.main.tSnap = "1"
                P5S.DataSourceRegistry.history = []
                env.main.updaterService.launchUpdate()
                wait(80)
                verify(env.main.updateErrors.snap, "Partial failure from silent all-update log must set updateErrors.snap")
                verify(!env.main.updateErrors.apt, "Unaffected apt repo must not be marked failed when log names only snap")
                verify(P5S.DataSourceRegistry.countHistoryMatching("ip -o route get") >= 1, "All-update completion triggers post-update rescan")
                verify(env.main.updateErrors.snap, "Post-update rescan after all-update must preserve updateErrors.snap")
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_05_terminal_rc_read_non_zero_zero_and_missing() {
            var rcStdout = "1\n"
            var rcExitCode = 0
            var outerTermExit = 0
            var env = createMain({
                startupCheckMode: 0,
                hasSnap: true,
                enableSnapUpdates: true,
                silentUpdate: false,
                notCloseCommand: true,
                termNoCloseCmd: "konsole --noclose -e",
                termNoCloseSuffix: "; exec $SHELL"
            }, function(src) {
                if (src.indexOf("aptupdate_rc_") !== -1 && src.indexOf("cat \"$f\"") !== -1) {
                    return { exitCode: rcExitCode, stdout: rcStdout }
                }
                if (src.indexOf("konsole") !== -1) {
                    return { exitCode: outerTermExit, stdout: "" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                // Case A: terminal wrapper exits 0 (e.g. ; exec $SHELL), inner rcFile recorded "1"
                rcExitCode = 0
                rcStdout = "1\n"
                outerTermExit = 0
                env.main.updaterService.launchOneUpdate("curl", "apt", "curl")
                wait(60)
                verify(env.main.updateError, "Non-zero rcFile must set updateError even when terminal wrapper returned 0")
                verify(env.main.updateErrors.apt, "rcFile failure on curl must attribute to apt")
                verify(env.main.lastErrorMessage.indexOf("1") !== -1, "Error message must surface exit code 1: " + env.main.lastErrorMessage)

                // Case B: terminal wrapper exits 1 while rcFile recorded "0"
                env.main.clearRepoErrors()
                rcExitCode = 0
                rcStdout = "0\n"
                outerTermExit = 1
                env.main.updaterService.launchGroupUpdate("snap")
                wait(60)
                verify(!env.main.updateError, "rcFile '0' must succeed even if terminal wrapper exited non-zero")
                verify(!env.main.updateErrors.snap, "snap updateError must stay clear on rcFile '0'")

                // Case C: missing rcFile / empty output when outer exited 0
                rcExitCode = 1
                rcStdout = ""
                outerTermExit = 0
                env.main.updaterService.launchOneUpdate("bash", "apt", "bash")
                wait(60)
                verify(env.main.updateError, "Missing/unreadable rcFile must fail closed with updateError")
                verify(env.main.updateErrors.apt, "Unreadable rcFile for apt package must mark updateErrors.apt")

                // Case D: notCloseCommand = false disables rcFile and trusts direct terminal exit code
                env.main.clearRepoErrors()
                env.cfg.notCloseCommand = false
                outerTermExit = 2
                env.main.updaterService.launchOneUpdate("wget", "apt", "wget")
                wait(60)
                verify(env.main.updateError, "Direct non-zero terminal exit must set updateError when notCloseCommand=false")
                verify(env.main.updateErrors.apt, "Direct failure attributes to apt")
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_06_silent_log_read_empty_uses_job_repo_hint() {
            var env = createMain({
                startupCheckMode: 0,
                hasFlatpak: true,
                enableFlatpakUpdates: true,
                silentUpdate: true
            }, function(src) {
                if (src.indexOf("systemd-run") !== -1 && src.indexOf("aptupdate-job") !== -1) {
                    return { exitCode: 1, stdout: "", stderr: "" }
                }
                if (src.indexOf("cat \"$f\"") !== -1 && src.indexOf(".log") !== -1) {
                    return { exitCode: 1, stdout: "" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                env.main.updaterService.launchGroupUpdate("flatpak")
                wait(60)
                verify(env.main.updateError, "Empty failed silent log must raise updateError")
                verify(env.main.updateErrors.flatpak, "targetRepo hint must attribute empty silent log failure to flatpak")
                verify(!env.main.updateErrors.apt, "Empty flatpak silent log must not mark apt")
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_07_release_upgrade_nonzero_sets_helper_error() {
            var env = createMain({ startupCheckMode: 0 }, function(src) {
                if (src.indexOf("do-release-upgrade") !== -1) {
                    return { exitCode: 2, stdout: "", stderr: "upgrade failed" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                env.main.execTaggedJob("konsole -e 'sudo do-release-upgrade'", "helper", "release-upgrade")
                wait(50)
                verify(env.main.helperError, "Non-zero release-upgrade helper exit must set helperError")
                verify(env.main.hasError, "hasError must reflect helperError")
                verify(env.main.lastErrorMessage.indexOf("2") !== -1, "Helper error must include exit code 2: " + env.main.lastErrorMessage)
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_08_retry_timer_is_retrying_barrier_and_install_interruption() {
            var failAptCount = true
            var env = createMain({
                startupCheckMode: 0,
                retryMode: true,
                silentUpdate: true
            }, function(src) {
                if (src.indexOf("apt-get -s") !== -1 && failAptCount) {
                    return { exitCode: 2, stdout: "", stderr: "apt temporary err" }
                }
                if (src.indexOf("systemd-run") !== -1 && src.indexOf("aptupdate-job") !== -1) {
                    return { hold: true }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                P5S.DataSourceRegistry.history = []
                env.main.refreshAll()
                wait(60)
                verify(env.main.isRetrying, "Failed retryable check with retryMode=true must expose isRetrying=true")
                compare(P5S.DataSourceRegistry.countHistoryMatching("cache.XXXXXX"), 0)

                env.main.updaterService.launchOneUpdate("curl", "apt", "curl")
                wait(30)
                verify(env.main.isInstalling, "Install job should now be held in flight")
                verify(env.main.isPackageBusy("apt", "curl", "curl"), "Single package update must track updatingPackages")

                var rt = findRetryTimer(env.main)
                verify(rt !== null, "retryTimer must exist")
                var historyBefore = P5S.DataSourceRegistry.history.length
                rt.triggered()
                wait(30)
                verify(env.main.isInstalling, "retryTimer firing during install must not clobber active isInstalling")
                verify(env.main.isPackageBusy("apt", "curl", "curl"), "retryTimer must not wipe updatingPackages")
                compare(P5S.DataSourceRegistry.history.length, historyBefore)
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_09_install_watchdog_timeout_aborts_and_kills_pgid() {
            var env = createMain({
                startupCheckMode: 0,
                silentUpdate: true
            }, function(src) {
                if (src.indexOf("systemd-run") !== -1 && src.indexOf("--scope --quiet -- true") !== -1) {
                    return { exitCode: 0, stdout: "0\n" }
                }
                if (src.indexOf("setsid -w") !== -1 && src.indexOf("aptupdate_pgid_") !== -1) {
                    return { hold: true }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                verify(!env.main.hasSystemdScope, "Non-systemd probe path should leave hasSystemdScope=false")
                env.main.updaterService.launchGroupUpdate("apt")
                wait(40)
                verify(env.main.isInstalling, "Silent update must be active before watchdog fires")
                verify(env.main.hasActiveSilentUpdate, "hasActiveSilentUpdate must be true for silent job")

                var iwd = findInstallWatchdogTimer(env.main)
                verify(iwd !== null, "installWatchdogTimer must exist")
                P5S.DataSourceRegistry.history = []
                iwd.triggered()
                wait(40)
                verify(env.main.isInstalling, "installWatchdogTimer must keep isInstalling active instead of falsely aborting root pkexec")
                verify(env.main.hasActiveSilentUpdate, "installWatchdogTimer must keep hasActiveSilentUpdate active")
                verify(env.main.silentUpdateLongRunning, "installWatchdogTimer must surface silentUpdateLongRunning warning")
                verify(!env.main.updateError, "Non-destructive >10 min warning must not fabricate updateError")
                compare(P5S.DataSourceRegistry.countHistoryMatching("kill -TERM"), 0, "Watchdog warning must not kill process group")
                verify(P5S.DataSourceRegistry.countHistoryMatching("Update Still Running") >= 1, "Watchdog must emit non-destructive still-running notification")

                // Explicit manual abort must still clear state and issue PGID kill cleanup
                env.main.abortUpdate()
                wait(40)
                verify(!env.main.isInstalling, "Explicit manual abortUpdate must clear isInstalling")
                verify(!env.main.hasActiveSilentUpdate, "Explicit manual abortUpdate must clear hasActiveSilentUpdate")
                verify(!env.main.silentUpdateLongRunning, "Explicit manual abortUpdate must clear silentUpdateLongRunning")
                verify(P5S.DataSourceRegistry.countHistoryMatching("kill -TERM") >= 1, "Manual abort must issue PGID kill cleanup")
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_10_can_update_guards_offline_lock_checking_installing() {
            var env = createMain({
                startupCheckMode: 0,
                hasSnap: true,
                enableSnapUpdates: true
            }, defaultOnlineHandler)
            try {
                wait(40)
                env.main.tApt = "2"
                env.main.tSnap = "1"
                verify(env.main.canUpdateAll(), "Healthy online state allows canUpdateAll")
                verify(env.main.canUpdate("apt"), "Healthy online state allows canUpdate(apt)")
                verify(env.main.canUpdatePackage("apt", "curl", "curl"), "Healthy online state allows canUpdatePackage")

                env.main.lastCheckOffline = true
                verify(!env.main.canUpdateAll(), "Offline disables canUpdateAll")
                verify(!env.main.canUpdate("apt"), "Offline disables canUpdate")
                verify(!env.main.canUpdatePackage("apt", "curl", "curl"), "Offline disables canUpdatePackage")
                env.main.lastCheckOffline = false

                env.main.connectivityError = true
                verify(!env.main.canUpdateAll(), "connectivityError disables canUpdateAll")
                verify(!env.main.canUpdate("snap"), "connectivityError disables canUpdate")
                env.main.connectivityError = false

                env.main.isPkgManagerBusy = true
                verify(!env.main.canUpdate("apt"), "APT lock disables canUpdate(apt)")
                verify(!env.main.canUpdateAll(), "APT lock disables canUpdateAll when tApt > 0")
                verify(env.main.canUpdate("snap"), "APT lock must not block independent Snap update")
                env.main.isPkgManagerBusy = false

                env.main.isChecking = true
                verify(!env.main.canUpdate("snap"), "Checking disables canUpdate")
                verify(!env.main.canUpdateAll(), "Checking disables canUpdateAll")
                env.main.isChecking = false

                env.main.isInstalling = true
                verify(!env.main.canUpdateAll(), "isInstalling disables canUpdateAll")
                env.main.isInstalling = false
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_11_apt_index_stale_threshold() {
            var ageSeconds = 4 * 86400 + 60
            var env = createMain({ startupCheckMode: 0 }, function(src) {
                if (src.indexOf("update-success-stamp") !== -1 || src.indexOf("stat -c %Y /var/lib/apt/lists") !== -1) {
                    var ts = Math.floor(Date.now() / 1000) - ageSeconds
                    return { exitCode: 0, stdout: String(ts) + "\n" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                compare(env.main.aptIndexAgeDays, 4)
                verify(env.main.aptIndexStale, "APT index age 4 days must mark aptIndexStale=true")

                ageSeconds = 2 * 86400 + 60
                env.main.execTaggedJob("stat -c %Y /var/lib/apt/lists/*_InRelease", "probe", "apt-index")
                wait(40)
                compare(env.main.aptIndexAgeDays, 2)
                verify(!env.main.aptIndexStale, "APT index age 2 days must mark aptIndexStale=false")
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_11b_dismissed_banner_flags_rearm_when_condition_changes() {
            var env = createMain({ startupCheckMode: 0 }, defaultOnlineHandler)
            try {
                wait(40)
                var m = env.main

                m.lastCheckOffline = true
                m.dismissedOfflineMsg = true
                m.lastCheckOffline = false
                verify(!m.dismissedOfflineMsg, "Going back online must re-arm the offline banner")

                m.aptIndexStale = true
                m.dismissedStaleIndexMsg = true
                m.aptIndexStale = false
                verify(!m.dismissedStaleIndexMsg, "A fresh APT index must re-arm the stale banner")

                m.setCheckError("snap", true, "first failure")
                verify(m.hasError)
                m.dismissedErrorMsg = true
                m.setCheckError("snap", true, "second failure")
                verify(!m.dismissedErrorMsg, "A different error message must re-arm the error banner")

                m.dismissedErrorMsg = true
                m.setCheckError("snap", false, "")
                verify(!m.hasError)
                verify(!m.dismissedErrorMsg, "Clearing the error must re-arm the error banner")
            } finally {
                env.main.destroy()
                env.cfg.destroy()
            }
        }

        function test_12_relative_last_check_time_dst_and_midnight_rollover() {
            // Pure DST-safe local calendar day diff checks
            var dSameA = new Date(2026, 2, 29, 0, 5, 0)
            var dSameB = new Date(2026, 2, 29, 23, 55, 0)
            compare(CmdBuilder.localCalendarDayDiff(dSameA, dSameB), 0)

            var dFallA = new Date(2026, 9, 25, 0, 5, 0)
            var dFallB = new Date(2026, 9, 25, 23, 55, 0)
            compare(CmdBuilder.localCalendarDayDiff(dFallA, dFallB), 0)

            var dNewYearsEve = new Date(2025, 11, 31, 23, 59, 0)
            var dNewYearsDay = new Date(2026, 0, 1, 0, 1, 0)
            compare(CmdBuilder.localCalendarDayDiff(dNewYearsEve, dNewYearsDay), 1)

            var dTwoDaysAgo = new Date(2026, 0, 1, 23, 59, 0)
            var dJan3 = new Date(2026, 0, 3, 0, 1, 0)
            compare(CmdBuilder.localCalendarDayDiff(dTwoDaysAgo, dJan3), 2)

            var dFuture = new Date(2026, 0, 4, 8, 0, 0)
            compare(CmdBuilder.localCalendarDayDiff(dFuture, dJan3), -1)
            verify(isNaN(CmdBuilder.localCalendarDayDiff(null, dJan3)))
            verify(isNaN(CmdBuilder.localCalendarDayDiff(new Date("bad"), dJan3)))

            var env = createMain({ startupCheckMode: 0 }, defaultOnlineHandler)
            try {
                wait(40)
                var loc = Qt.locale()
                var refAnchor = new Date(2026, 2, 30, 0, 5, 0)
                var todayTarget = new Date(2026, 2, 30, 0, 1, 0)
                var expectedToday = "Today " + todayTarget.toLocaleTimeString(loc, Locale.ShortFormat)
                compare(env.main.formatLastCheckDisplay(todayTarget.toISOString(), refAnchor), expectedToday)

                var yestTarget = new Date(2026, 2, 29, 23, 55, 0)
                var expectedYest = "Yesterday " + yestTarget.toLocaleTimeString(loc, Locale.ShortFormat)
                compare(env.main.formatLastCheckDisplay(yestTarget.toISOString(), refAnchor), expectedYest)

                var olderTarget = new Date(2026, 2, 28, 14, 15, 0)
                var expectedOlder = olderTarget.toLocaleString(loc, Locale.ShortFormat)
                compare(env.main.formatLastCheckDisplay(olderTarget.toISOString(), refAnchor), expectedOlder)

                var futureTarget = new Date(2026, 2, 31, 9, 0, 0)
                compare(env.main.formatLastCheckDisplay(futureTarget.toISOString(), refAnchor), futureTarget.toLocaleString(loc, Locale.ShortFormat))

                compare(env.main.formatLastCheckDisplay("not-an-iso", refAnchor), "not-an-iso")
                compare(env.main.formatLastCheckDisplay("", refAnchor), "")

                // Midnight rollover on popup expansion: stale "Today 23:55" must refresh to "Yesterday <time>"
                var preDay = new Date()
                var liveYesterday = new Date(preDay.getFullYear(), preDay.getMonth(), preDay.getDate() - 1, 23, 55, 0)
                env.main.lastCheckIso = liveYesterday.toISOString()
                env.main.lastCheckTime = "Today 23:55"
                env.main.expanded = false
                env.main.expanded = true
                var postDay = new Date()
                if (CmdBuilder.localCalendarDayDiff(preDay, postDay) !== 0) {
                    liveYesterday = new Date(postDay.getFullYear(), postDay.getMonth(), postDay.getDate() - 1, 23, 55, 0)
                    env.main.lastCheckIso = liveYesterday.toISOString()
                    env.main.lastCheckTime = "Today 23:55"
                    env.main.expanded = false
                    env.main.expanded = true
                }
                compare(env.main.lastCheckTime, "Yesterday " + liveYesterday.toLocaleTimeString(loc, Locale.ShortFormat))

                // Periodic timer tick also refreshes stale timestamp across midnight
                var periodicTimer = findDataObj(env.main, function(o) {
                    return o && o.repeat === true && o.interval >= 60000 && typeof o.triggered === "function"
                })
                verify(periodicTimer !== null, "Periodic update timer must exist on main")
                env.main.lastCheckTime = "Today 23:55"
                periodicTimer.triggered()
                compare(env.main.lastCheckTime, "Yesterday " + liveYesterday.toLocaleTimeString(loc, Locale.ShortFormat))

                // applyLoadedCache formats loaded lastCheckIso relatively via formatLastCheckDisplay
                env.main.hasScannedThisSession = false
                env.main.isChecking = false
                env.main.lastCheckTime = ""
                env.main.applyLoadedCache(JSON.stringify({
                    tApt: "1",
                    lastCheckIso: liveYesterday.toISOString(),
                    lastCheckOffline: false
                }))
                compare(env.main.lastCheckTime, "Yesterday " + liveYesterday.toLocaleTimeString(loc, Locale.ShortFormat))

                // Full online check -> saveCache() writes relative "Today <time>" and persists lastCheckIso into cache payload
                P5S.DataSourceRegistry.history = []
                env.main.lastCheckIso = ""
                env.main.lastCheckTime = ""
                env.main.refreshAll()
                tryVerify(function() { return !env.main.isChecking && env.main.lastCheckIso !== "" }, 2000)
                var savedDate = new Date(env.main.lastCheckIso)
                compare(env.main.lastCheckTime, "Today " + savedDate.toLocaleTimeString(loc, Locale.ShortFormat))
                verify(P5S.DataSourceRegistry.history.some(function(entry) {
                    var src = entry && entry.source ? String(entry.source) : ""
                    return src.indexOf("cache.XXXXXX") !== -1 && src.indexOf('"lastCheckIso":"' + env.main.lastCheckIso + '"') !== -1
                }), "saveCache must write lastCheckIso into persisted cache payload")
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_13_silent_update_stderr_surfaces_with_debug_mode_false() {
            var logOut = "[FAILED] apt\n[STDERR]\n\x1b[31mE: Unmet dependencies. Try 'apt --fix-broken install'.\x1b[0m\n"
            var jobStderr = ""
            var env = createMain({
                startupCheckMode: 0,
                debugMode: false,
                silentUpdate: true,
                hasSnap: true,
                enableSnapUpdates: true
            }, function(src) {
                if (src.indexOf("systemd-run") !== -1 && src.indexOf("aptupdate-job") !== -1) {
                    return { exitCode: 1, stdout: "", stderr: jobStderr }
                }
                if (src.indexOf("cat \"$f\"") !== -1 && src.indexOf(".log") !== -1) {
                    return { exitCode: 0, stdout: logOut }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                // Case A: [STDERR] section inside silent log surfaces cleanly with ANSI stripped even when debugMode=false
                P5S.DataSourceRegistry.history = []
                env.main.updaterService.launchGroupUpdate("apt")
                wait(60)
                verify(env.main.updateErrors.apt)
                verify(env.main.lastErrorMessage.indexOf("E: Unmet dependencies") !== -1, "Expected sanitized stderr in lastErrorMessage: " + env.main.lastErrorMessage)
                compare(env.main.lastErrorMessage.indexOf("\x1b["), -1, "ANSI escape codes must be stripped")
                verify(P5S.DataSourceRegistry.countHistoryMatching("E: Unmet dependencies") >= 1, "Desktop notification must include sanitized stderr")

                // Case B: Empty [STDERR] in log falls back to DataSource stderr
                env.main.clearRepoErrors()
                logOut = "[FAILED] snap\n"
                jobStderr = "error: cannot communicate with server: dial unix /run/snapd.socket\n"
                env.main.updaterService.launchGroupUpdate("snap")
                wait(60)
                verify(env.main.updateErrors.snap)
                verify(env.main.lastErrorMessage.indexOf("cannot communicate with server") !== -1, "Fallback DataSource stderr must surface: " + env.main.lastErrorMessage)

                // Case C: Spoofed [CANCELLED] token inside [STDERR] body must NOT cancel failure classification
                env.main.clearRepoErrors()
                logOut = "[FAILED] apt\n[STDERR]\n[CANCELLED] fake stderr line\n"
                jobStderr = ""
                env.main.updaterService.launchGroupUpdate("apt")
                wait(60)
                verify(env.main.updateErrors.apt, "[CANCELLED] inside [STDERR] must never spoof user cancellation")
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_14_notification_order_independence_and_preserved_update_error_cache_progression() {
            var holdFlatpak = false
            var failFlatpak = true
            var env = createMain({
                startupCheckMode: 0,
                notifyOnUpdates: true,
                notifyOnStartup: false,
                notificationThreshold: 10,
                hasSnap: false,
                enableSnapUpdates: false,
                hasFlatpak: true,
                enableFlatpakUpdates: true
            }, function(src) {
                if (src.indexOf("apt-get -s") !== -1 && src.indexOf("END {print c+0}") !== -1) {
                    return { exitCode: 0, stdout: "1\n" }
                }
                if (src.indexOf("apt-get -s") !== -1) {
                    return { exitCode: 0, stdout: "libssl3t64 3.0.13-1 -> 3.0.13-2 Ubuntu:24.04/noble-security amd64\n" }
                }
                if (src.indexOf("flatpak remote-ls") !== -1) {
                    if (holdFlatpak) return { hold: true }
                    if (failFlatpak) return { exitCode: 1, stdout: "", stderr: "flathub timeout" }
                    return { exitCode: 0, stdout: "" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                // Order A: APT succeeds first (security update), Flatpak fails >550ms AFTER APT
                env.main.previousTotal = 0
                env.main.lastNotifiedHasSecurity = false
                holdFlatpak = true
                failFlatpak = true
                P5S.DataSourceRegistry.history = []
                env.main.refreshAll()
                wait(600)
                // Debounce already fired while Flatpak was still in-flight (skipped due to busy)
                compare(P5S.DataSourceRegistry.countHistoryMatching("Critical System Updates"), 0)
                // Now Flatpak finishes with error -> activeCheckJobs hits 0 -> notification MUST still fire
                compare(P5S.DataSourceRegistry.completeMatching("flatpak remote-ls", 1, "", "flathub timeout"), 1)
                tryVerify(function() {
                    return P5S.DataSourceRegistry.countHistoryMatching("Critical System Updates") >= 1
                }, 1500)
                verify(env.main.checkErrors.flatpak, "Flatpak check error must still be recorded")

                // Order B: Flatpak fails before APT -> notification also fires
                env.main.previousTotal = 0
                env.main.lastNotifiedHasSecurity = false
                holdFlatpak = false
                failFlatpak = true
                P5S.DataSourceRegistry.history = []
                env.main.refreshAll()
                tryVerify(function() {
                    return P5S.DataSourceRegistry.countHistoryMatching("Critical System Updates") >= 1
                }, 1500)

                // Preserved updateErrors must NOT block saveCache() or lastCheckIso/lastCheckTime progression
                failFlatpak = false
                env.main.clearRepoErrors()
                env.main.setUpdateErrorState(true, "Earlier snap error", ["snap"])
                var staleIso = new Date(Date.now() - 7 * 86400 * 1000).toISOString()
                env.main.lastCheckIso = staleIso
                env.main.lastCheckTime = "stale"
                P5S.DataSourceRegistry.history = []
                env.main.triggerAutoCheck()
                tryVerify(function() {
                    return !env.main.isChecking && env.main.lastCheckIso !== staleIso
                }, 2000)
                verify(env.main.updateErrors.snap, "Preserved updateErrors.snap must stay visible")
                verify(env.main.lastCheckTime !== "stale", "lastCheckTime must advance despite preserved updateError")
                verify(P5S.DataSourceRegistry.countHistoryMatching("cache.XXXXXX") >= 1, "saveCache must write cache.json when check jobs succeed despite preserved updateError")
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_15_release_upgrade_notified_version_persists_in_cache() {
            var releaseOut = "New release '26.04' available.\n"
            var env1 = createMain({
                startupCheckMode: 0,
                notifyOnReleaseUpgrade: true
            }, function(src) {
                if (src.indexOf("release-upgrade-available") !== -1) {
                    return { exitCode: 0, stdout: releaseOut }
                }
                return defaultOnlineHandler(src)
            })
            var persistedPayload = ""
            try {
                wait(40)
                P5S.DataSourceRegistry.history = []
                env1.main.refreshAll()
                tryVerify(function() {
                    return !env1.main.isChecking && env1.main.lastNotifiedReleaseUpgradeVersion === "26.04"
                }, 2000)
                compare(P5S.DataSourceRegistry.countHistoryMatching("Distribution Upgrade Available"), 1)
                verify(P5S.DataSourceRegistry.history.some(function(entry) {
                    var s = entry && entry.source ? String(entry.source) : ""
                    return s.indexOf('"lastNotifiedReleaseUpgradeVersion":"26.04"') !== -1
                }), "saveCache must persist lastNotifiedReleaseUpgradeVersion into cache.json")

                persistedPayload = JSON.stringify({
                    tApt: "0",
                    tSnap: "0",
                    tFlatpak: "0",
                    listApt: "",
                    listSnap: "",
                    listFlatpak: "",
                    lastCheckIso: env1.main.lastCheckIso,
                    lastCheckOffline: false,
                    lastNotifiedReleaseUpgradeVersion: env1.main.lastNotifiedReleaseUpgradeVersion
                })
            } finally {
                env1.main.destroy()
                env1.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }

            // Session 2: reload persisted cache -> same '26.04' release must NOT re-notify
            var env2 = createMain({
                startupCheckMode: 0,
                notifyOnReleaseUpgrade: true
            }, function(src) {
                if (src.indexOf("cache.json") !== -1 && src.indexOf("mktemp") === -1) {
                    return { exitCode: 0, stdout: persistedPayload }
                }
                if (src.indexOf("release-upgrade-available") !== -1) {
                    return { exitCode: 0, stdout: releaseOut }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                compare(env2.main.lastNotifiedReleaseUpgradeVersion, "26.04")
                P5S.DataSourceRegistry.history = []
                env2.main.refreshAll()
                tryVerify(function() { return !env2.main.isChecking }, 2000)
                compare(P5S.DataSourceRegistry.countHistoryMatching("Distribution Upgrade Available"), 0, "Persisted version must suppress duplicate login notification")

                // Newer target release '26.10' must notify once and update persisted version
                releaseOut = "New release '26.10' available.\n"
                P5S.DataSourceRegistry.history = []
                env2.main.refreshAll()
                tryVerify(function() {
                    return !env2.main.isChecking && env2.main.lastNotifiedReleaseUpgradeVersion === "26.10"
                }, 2000)
                compare(P5S.DataSourceRegistry.countHistoryMatching("Distribution Upgrade Available"), 1, "Newer release version must notify once")
            } finally {
                env2.main.destroy()
                env2.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_16_chunked_cache_write_systemd_missing_terminal_and_notclose_rc_polling() {
            var rcPollOut = ""
            var holdKonsole = false
            var termExitCode = 0
            var termStderr = ""
            var env = createMain({
                startupCheckMode: 0,
                silentUpdate: false,
                notCloseCommand: true,
                termCmd: "missing-term -e bash -c",
                termNoCloseCmd: "konsole --noclose -e bash -c",
                termNoCloseSuffix: "; exec $SHELL"
            }, function(src) {
                if (src.indexOf("aptupdate_rc_") !== -1 && src.indexOf("cat \"$f\"") !== -1) {
                    return { exitCode: 0, stdout: rcPollOut }
                }
                if (src.indexOf("missing-term") !== -1) {
                    return { exitCode: termExitCode, stdout: "", stderr: termStderr }
                }
                if (src.indexOf("konsole") !== -1) {
                    if (holdKonsole) return { hold: true }
                    return { exitCode: termExitCode, stdout: "", stderr: termStderr }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                // 1. Chunked flushCacheWrite() for >150 KiB payload (1500+ packages) stays well below 128 KiB MAX_ARG_STRLEN
                var bigLines = []
                for (var i = 0; i < 2000; i++) {
                    bigLines.push("pkg-" + i + "-example 1.0." + i + "-0ubuntu1 -> 1.1." + i + "-0ubuntu2 Ubuntu:26.04/resolute-updates amd64")
                }
                env.main.tApt = "2000"
                env.main.listApt = bigLines.join("\n")
                verify(env.main.listApt.length > 150000, "Fixture payload must exceed 150 KiB")
                P5S.DataSourceRegistry.history = []
                env.main.saveCache()
                tryVerify(function() { return !env.main.cacheWriting }, 3000)
                var writeCmds = P5S.DataSourceRegistry.history.filter(function(e) {
                    return e && e.source && String(e.source).indexOf("cache.stage.") !== -1
                })
                verify(writeCmds.length >= 4, "150+ KiB payload must split into >= 4 staged chunks, got: " + writeCmds.length)
                for (var w = 0; w < writeCmds.length; w++) {
                    verify(String(writeCmds[w].source).length < 65536, "Every chunk command must remain < 64 KiB (well under 128 KiB E2BIG)")
                }
                verify(String(writeCmds[writeCmds.length - 1].source).indexOf("mv -f \"$stagefile\" \"$cachefile\"") !== -1, "Final chunk must atomically commit stagefile to cachefile")

                // 2. systemd-run exit code 1 with missing-executable stderr reports missing terminal message
                env.main.clearRepoErrors()
                env.cfg.notCloseCommand = false
                termExitCode = 1
                termStderr = "Failed to execute: No such file or directory\n"
                env.main.updaterService.launchOneUpdate("curl", "apt", "curl")
                wait(60)
                verify(env.main.updateErrors.apt)
                verify(env.main.lastErrorMessage.indexOf("Failed to launch terminal (command not found:") !== -1, "systemd-run exit 1 missing terminal must map to command-not-found error: " + env.main.lastErrorMessage)

                // 3. notCloseCommand atomic rcFile polling exits isInstalling and refreshes WITHOUT closing Konsole
                env.main.clearRepoErrors()
                env.cfg.notCloseCommand = true
                holdKonsole = true
                rcPollOut = ""
                env.main.updaterService.launchOneUpdate("bash", "apt", "bash")
                wait(40)
                verify(env.main.isInstalling, "Konsole job must start with isInstalling=true")
                verify(env.main.hasPendingRcPollJobs, "notCloseCommand job must arm rcPollTimer")

                var rcPoller = findDataObj(env.main, function(o) {
                    return o && o.interval === 1500 && o.repeat === true && typeof o.triggered === "function"
                })
                verify(rcPoller !== null, "rcPollTimer must exist")

                // Poll while inner command is still running (rcFile not yet written -> empty stdout)
                rcPoller.triggered()
                wait(30)
                verify(env.main.isInstalling, "Empty rc poll must keep isInstalling=true while command runs")

                // Now inner command finishes and writes atomic rcFile "0\n" while Konsole remains open
                rcPollOut = "0\n"
                P5S.DataSourceRegistry.history = []
                rcPoller.triggered()
                wait(60)
                verify(!env.main.isInstalling, "Atomic rcFile '0' poll must clear isInstalling while Konsole stays open")
                verify(!env.main.hasPendingRcPollJobs, "rcPollTimer must disarm after completion")
                verify(!env.main.updateError, "rcFile '0' must keep updateError false")
                verify(P5S.DataSourceRegistry.countHistoryMatching("apt-get -s") >= 1, "rcFile completion must trigger post-update refresh")
                verify(P5S.DataSourceRegistry.pendingList().some(function(s) { return s.indexOf("konsole") !== -1 }), "Konsole process must remain connected/open")

                // Later, user manually closes Konsole -> must NOT raise missing-rcFile error or duplicate refresh
                rcPollOut = ""
                P5S.DataSourceRegistry.history = []
                compare(P5S.DataSourceRegistry.completeMatching("konsole", 0, "", ""), 1)
                wait(40)
                verify(!env.main.updateError, "Closing detached Konsole later must not raise error")
                compare(P5S.DataSourceRegistry.countHistoryMatching("apt-get -s"), 0, "Closing detached Konsole later must not trigger duplicate refresh")
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_17_fwupd_probe_19x_2x_pending_malformed_cache_and_update_isolation() {
            var fwupdPresent = false
            var fwupdReply = { exitCode: 0, stdout: '{"Devices":[]}\n', stderr: "" }
            var aptCountReply = "0\n"
            var aptListReply = ""
            var guidanceReply = { exitCode: 0, stdout: "", stderr: "" }
            var legacyCachePayload = JSON.stringify({
                tApt: "0",
                tSnap: "0",
                tFlatpak: "0",
                listApt: "",
                listSnap: "",
                listFlatpak: "",
                lastCheckIso: new Date(Date.now() - 3600 * 1000).toISOString(),
                lastCheckOffline: false
            })

            var env = createMain({
                startupCheckMode: 0,
                enableSnapUpdates: false,
                enableFlatpakUpdates: false,
                enableFwupdUpdates: true,
                hasSnap: false,
                hasFlatpak: false,
                hasFwupd: false,
                notifyOnUpdates: true,
                notificationThreshold: 5,
                silentUpdate: true
            }, function(src) {
                if (src.indexOf("cache.json") !== -1 && src.indexOf("mktemp") === -1) {
                    return { exitCode: 0, stdout: legacyCachePayload }
                }
                if (src.indexOf("command -v fwupdmgr") !== -1) {
                    return { exitCode: 0, stdout: fwupdPresent ? "1\n" : "0\n" }
                }
                if (src.indexOf("fwupdmgr get-updates --json") !== -1) {
                    return fwupdReply
                }
                if (src.indexOf("plasma-discover --mode update") !== -1 || src.indexOf("fwupdmgr refresh") !== -1) {
                    return guidanceReply
                }
                if (src.indexOf("apt-get -s") !== -1 && src.indexOf("END {print c+0}") !== -1) {
                    return { exitCode: 0, stdout: aptCountReply }
                }
                if (src.indexOf("apt-get -s") !== -1) {
                    return { exitCode: 0, stdout: aptListReply }
                }
                if (src.indexOf("systemd-run") !== -1 && src.indexOf("aptupdate-job") !== -1) {
                    return { exitCode: 0, stdout: "", stderr: "" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(50)
                // 1. Legacy cache.json without tFwupd/listFwupd loads cleanly and missing fwupdmgr never runs get-updates
                compare(env.main.hasFwupd, false)
                compare(env.main.tFwupd, "0")
                compare(env.main.listFwupd, "")
                verify(!env.main.hasError)
                compare(P5S.DataSourceRegistry.countHistoryMatching("fwupdmgr get-updates"), 0)

                // 2. fwupd 1.9.x direct exit code 2 is accepted as 0 pending updates without error
                fwupdPresent = true
                fwupdReply = { exitCode: 2, stdout: "", stderr: "Devices with no available firmware updates:" }
                P5S.DataSourceRegistry.history = []
                env.main.refreshAll()
                wait(60)
                compare(env.main.hasFwupd, true)
                compare(env.cfg.hasFwupd, true)
                compare(env.main.tFwupd, "0")
                compare(env.main.listFwupd, "")
                verify(!env.main.checkErrors.fwupd, "fwupd 1.9.x exit 2 must NOT set checkErrors.fwupd")
                verify(!env.main.hasError, "fwupd 1.9.x exit 2 must NOT set hasError")
                verify(P5S.DataSourceRegistry.countHistoryMatching("fwupdmgr get-updates --json") >= 1)
                compare(P5S.DataSourceRegistry.countHistoryMatching("fwupdmgr refresh"), 0, "Passive check must NEVER invoke fwupdmgr refresh")

                // 3. fwupd 2.x exit 0 with empty Devices array
                fwupdReply = { exitCode: 0, stdout: '{"Devices": []}\n', stderr: "" }
                env.main.refreshAll()
                wait(60)
                compare(env.main.tFwupd, "0")
                verify(!env.main.hasError)

                // 4. Pending firmware devices JSON -> populates tFwupd/listFwupd, persists in cache.json, and stays strictly read-only
                var pendingJson = JSON.stringify({
                    Devices: [
                        {
                            DeviceId: "dev-bios-1",
                            Name: "System\tFirmware",
                            Version: "0.1.32",
                            Releases: [
                                { Version: "0.1.35", Homepage: "javascript:alert(1)", DetailsUrl: "https://fwupd.org/lvfs/devices/dev-bios-1" }
                            ]
                        },
                        {
                            DeviceId: "dev-nvme-2",
                            Name: "NVMe SSD",
                            Version: "1B2Q",
                            Releases: [
                                { Version: "2B2Q" }
                            ]
                        },
                        {
                            DeviceId: "dev-no-rel",
                            Name: "USB Hub",
                            Version: "1.0",
                            Releases: []
                        }
                    ]
                })
                fwupdReply = { exitCode: 0, stdout: pendingJson, stderr: "" }
                P5S.DataSourceRegistry.history = []
                env.main.refreshAll()
                wait(80)
                compare(env.main.tFwupd, "2")
                verify(env.main.listFwupd.indexOf("dev-bios-1\tSystem Firmware\tfwupd\t0.1.32\t0.1.35\thttps://fwupd.org/lvfs/devices/dev-bios-1") !== -1, "Unexpected listFwupd: " + env.main.listFwupd)
                verify(env.main.listFwupd.indexOf("dev-nvme-2\tNVMe SSD\tfwupd\t1B2Q\t2B2Q\t") !== -1)
                compare(env.main.listFwupd.indexOf("USB Hub"), -1, "Devices without Releases must be skipped")
                verify(env.main.hasUpdate(), "Pending firmware must make hasUpdate() true")
                verify(!env.main.hasInstallableUpdate(), "Firmware-only must keep hasInstallableUpdate() false")
                verify(!env.main.canUpdateAll(), "Firmware-only must NOT arm Update All")
                verify(!env.main.canUpdate("fwupd"), "canUpdate('fwupd') must always be false")
                verify(!env.main.canUpdatePackage("fwupd", "System Firmware", "dev-bios-1"), "canUpdatePackage('fwupd') must always be false")

                // Cache write must persist tFwupd and listFwupd
                var cacheWrites = P5S.DataSourceRegistry.history.filter(function(h) {
                    var s = h && h.source ? String(h.source) : ""
                    return s.indexOf("cache.XXXXXX") !== -1
                })
                verify(cacheWrites.length >= 1, "Successful fwupd scan must persist cache.json")
                var lastCacheCmd = String(cacheWrites[cacheWrites.length - 1].source)
                verify(lastCacheCmd.indexOf('"tFwupd":"2"') !== -1, "cache.json must persist tFwupd")
                verify(lastCacheCmd.indexOf("dev-bios-1") !== -1, "cache.json must persist listFwupd")

                // Direct update calls for fwupd must be strictly refused (never run pkexec or apt)
                P5S.DataSourceRegistry.history = []
                env.main.updaterService.launchGroupUpdate("fwupd")
                env.main.updaterService.launchOneUpdate("System Firmware", "fwupd", "dev-bios-1", "")
                env.main.updaterService.launchUpdate()
                wait(30)
                compare(P5S.DataSourceRegistry.countHistoryMatching("pkexec"), 0, "fwupd must NEVER invoke pkexec")
                compare(P5S.DataSourceRegistry.countHistoryMatching("apt-get"), 0, "Firmware-only Update All must NEVER run apt-get")
                compare(P5S.DataSourceRegistry.countHistoryMatching("fwupdmgr update"), 0, "Widget must NEVER execute fwupdmgr update")

                // 5. Coexistence with APT: Update All succeeds for APT without ever including fwupd
                aptCountReply = "1\n"
                aptListReply = "libssl3t64 3.0 -> 3.1 Ubuntu:24.04/noble-security amd64\n"
                env.main.refreshAll()
                wait(80)
                compare(env.main.tApt, "1")
                compare(env.main.tFwupd, "2")
                verify(env.main.hasInstallableUpdate())
                verify(env.main.canUpdateAll(), "Pending firmware must NEVER block APT Update All")
                P5S.DataSourceRegistry.history = []
                env.main.updaterService.launchUpdate()
                wait(60)
                var silentRuns = P5S.DataSourceRegistry.history.filter(function(h) {
                    var s = h && h.source ? String(h.source) : ""
                    return s.indexOf("pkexec") !== -1
                })
                verify(silentRuns.length >= 1, "APT silent update must run normally alongside pending firmware")
                compare(String(silentRuns[0].source).indexOf("fwupdmgr"), -1, "Silent pkexec pipeline must NEVER contain fwupdmgr")

                // 6. Malformed JSON isolates error to fwupd without zeroing cached tFwupd or blocking APT security notifications / Update All
                fwupdReply = { exitCode: 0, stdout: "{not-valid-json", stderr: "" }
                env.main.lastNotifiedHasSecurity = false
                env.main.previousTotal = 0
                P5S.DataSourceRegistry.history = []
                env.main.refreshAll()
                wait(650)
                verify(env.main.checkErrors.fwupd, "Malformed fwupd JSON must set checkErrors.fwupd")
                verify(env.main.hasError)
                verify(env.main.lastErrorMessage.indexOf("Firmware:") !== -1)
                compare(env.main.tFwupd, "2", "Malformed fwupd JSON must preserve prior tFwupd instead of masking as 0")
                verify(env.main.canUpdateAll(), "fwupd check error must NOT block APT Update All")
                verify(P5S.DataSourceRegistry.countHistoryMatching("Critical System Updates") >= 1, "fwupd error must NOT drop APT security notifications")

                // 7. Firmware guidance helper reports exit 127 error and clears on exit 0
                guidanceReply = { exitCode: 127, stdout: "", stderr: "" }
                env.main.updaterService.launchFwupdGuidance(false)
                wait(40)
                verify(env.main.helperError, "Missing Discover/terminal guidance must set helperError")
                guidanceReply = { exitCode: 0, stdout: "", stderr: "" }
                env.main.updaterService.launchFwupdGuidance(false)
                wait(40)
                verify(!env.main.helperError, "Successful guidance launch must clear helperError")

                // 8. Disabling enableFwupdUpdates clears tFwupd, listFwupd, and fwupd check error
                env.cfg.enableFwupdUpdates = false
                wait(40)
                compare(env.main.tFwupd, "0")
                compare(env.main.listFwupd, "")
                verify(!env.main.checkErrors.fwupd)

                // 9. Loading new cache.json with tFwupd/listFwupd restores them cleanly
                env.cfg.enableFwupdUpdates = true
                env.main.hasScannedThisSession = false
                env.main.isChecking = false
                env.main.applyLoadedCache(JSON.stringify({
                    tApt: "0",
                    tSnap: "0",
                    tFlatpak: "0",
                    tFwupd: "1",
                    listApt: "",
                    listSnap: "",
                    listFlatpak: "",
                    listFwupd: "dev-bios-1\tSystem Firmware\tfwupd\t0.1.32\t0.1.35\thttps://fwupd.org/lvfs/devices/dev-bios-1",
                    lastCheckIso: new Date().toISOString(),
                    lastCheckOffline: false
                }))
                compare(env.main.tFwupd, "1")
                verify(env.main.listFwupd.indexOf("System Firmware") !== -1)
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_18_tier3_audit_remediations_and_mutation_guards() {
            // A. Terminal hasActiveTerminalUpdate, non-zero rcPoll (100), rc-clean, and poll-vs-exit overlap race (H1 + TA H1/H2)
            var rcPollOutA = ""
            var holdPoll = false
            var envA = createMain({
                startupCheckMode: 0,
                silentUpdate: false,
                notCloseCommand: true,
                termNoCloseCmd: "konsole --noclose -e bash -c",
                termNoCloseSuffix: "; exec $SHELL",
                enableSnapUpdates: false,
                enableFlatpakUpdates: false,
                enableFwupdUpdates: false
            }, function(src) {
                if (src.indexOf("konsole") !== -1) return { hold: true }
                if (src.indexOf("# poll") !== -1) {
                    if (holdPoll) return { hold: true }
                    return { exitCode: 0, stdout: rcPollOutA }
                }
                if (src.indexOf("# final") !== -1) {
                    return { exitCode: 0, stdout: "0\n" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                envA.main.tApt = "1"
                envA.main.listApt = "curl 1.0 -> 2.0 Ubuntu/noble"
                envA.main.updaterService.launchGroupUpdate("apt")
                wait(30)
                verify(envA.main.isInstalling, "Terminal update must set isInstalling")
                verify(envA.main.hasActiveTerminalUpdate, "Terminal update must set hasActiveTerminalUpdate=true")
                verify(!envA.main.hasActiveSilentUpdate, "Terminal update must keep hasActiveSilentUpdate=false")

                var rcPollerA = findDataObj(envA.main, function(o) {
                    return o && o.interval === 1500 && o.repeat === true && typeof o.triggered === "function"
                })
                verify(rcPollerA !== null)

                // Empty poll must use read-only # poll (never rm -f)
                P5S.DataSourceRegistry.history = []
                rcPollerA.triggered()
                wait(30)
                var pollCmds = P5S.DataSourceRegistry.history.filter(function(h) { return h && String(h.source).indexOf("# poll") !== -1 })
                verify(pollCmds.length >= 1, "rcPollTimer must emit tagged read-only # poll command")
                compare(String(pollCmds[0].source).indexOf("rm -f"), -1, "Read-only rc poll must NEVER unlink rcFile")

                // Non-zero poll "100\n" marks apt update error while Konsole stays open and cleans rcFile
                rcPollOutA = "100\n"
                P5S.DataSourceRegistry.history = []
                rcPollerA.triggered()
                wait(40)
                verify(!envA.main.isInstalling)
                verify(!envA.main.hasActiveTerminalUpdate, "rcPoll completion must clear hasActiveTerminalUpdate")
                verify(envA.main.updateError, "Non-zero rcPoll (100) must set updateError")
                verify(envA.main.updateErrors.apt, "Non-zero rcPoll (100) must attribute error to apt")
                verify(envA.main.lastErrorMessage.indexOf("100") !== -1)
                verify(P5S.DataSourceRegistry.countHistoryMatching("rm -f") >= 1, "Claimed rcPoll must trigger rc-clean removal")

                // Close detached Konsole cleanly
                compare(P5S.DataSourceRegistry.completeMatching("konsole", 0, "", ""), 1)
                wait(30)

                // Overlap race: hold empty # poll while Konsole exits and # final reads "0\n" -> must succeed with no false error
                rcPollOutA = ""
                holdPoll = true
                envA.main.updaterService.launchGroupUpdate("apt")
                wait(30)
                rcPollerA.triggered()
                wait(20)
                // Konsole exits while # poll is still pending
                compare(P5S.DataSourceRegistry.completeMatching("konsole", 0, "", ""), 1)
                wait(40)
                verify(!envA.main.updateError, "Final # final read '0' must succeed without colliding with in-flight # poll")
                // Late # poll resolves after terminal already finished -> safely ignored
                compare(P5S.DataSourceRegistry.completeMatching("# poll", 0, "", ""), 1)
                wait(30)
                verify(!envA.main.updateError, "Late empty # poll after terminal exit must never raise missing-rc error")
            } finally {
                envA.main.destroy()
                envA.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }

            // B. Silent "all" error clears genericUpdateErrorMessage once repo log loads (no sticky/duplicated error - H2)
            var silentFailAll = true
            var envB = createMain({
                startupCheckMode: 0,
                silentUpdate: true,
                enableSnapUpdates: false,
                enableFlatpakUpdates: false,
                enableFwupdUpdates: false
            }, function(src) {
                if (src.indexOf("pkexec") !== -1) {
                    return silentFailAll
                        ? { exitCode: 1, stdout: "", stderr: "E: dpkg was interrupted" }
                        : { exitCode: 0, stdout: "", stderr: "" }
                }
                if (src.indexOf("cat \"$f\"") !== -1 && src.indexOf(".log") !== -1) {
                    return { exitCode: 0, stdout: "[FAILED] apt\n[STDERR]\nE: dpkg was interrupted\n" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                envB.main.tApt = "1"
                envB.main.listApt = "bash 5.2 -> 5.3 Ubuntu/noble"
                envB.main.updaterService.launchUpdate()
                wait(80)
                verify(envB.main.updateError)
                verify(envB.main.updateErrors.apt)
                compare(envB.main.genericUpdateErrorMessage, "", "Repo-attributed silent-log-read must clear genericUpdateErrorMessage")
                var firstIdx = envB.main.lastErrorMessage.indexOf("dpkg was interrupted")
                verify(firstIdx !== -1)
                compare(envB.main.lastErrorMessage.indexOf("dpkg was interrupted", firstIdx + 1), -1, "Error detail must not be duplicated")

                // Recovering APT via group update clears hasError completely (not stuck on genericUpdateErrorMessage)
                silentFailAll = false
                envB.main.updaterService.launchGroupUpdate("apt")
                wait(80)
                verify(!envB.main.updateError, "APT recovery must clear updateError")
                verify(!envB.main.hasError, "APT recovery must clear hasError completely")
            } finally {
                envB.main.destroy()
                envB.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }

            // C. Retry-mode APT security alert preservation + provider-fwupd probe gate + !anyCheckErr saveCache guard (H3 + TA H3)
            var holdFwupdProbe = true
            var envC = createMain({
                startupCheckMode: 0,
                retryMode: true,
                enableSnapUpdates: false,
                enableFlatpakUpdates: true,
                enableFwupdUpdates: true,
                hasSnap: false,
                hasFlatpak: true,
                hasFwupd: true,
                notifyOnUpdates: true,
                notifyOnStartup: false,
                notificationThreshold: 10
            }, function(src) {
                if (src.indexOf("command -v fwupdmgr") !== -1) {
                    return holdFwupdProbe ? { hold: true } : { exitCode: 0, stdout: "0\n" }
                }
                if (src.indexOf("apt-get -s") !== -1 && src.indexOf("END {print c+0}") !== -1) {
                    return { exitCode: 0, stdout: "1\n" }
                }
                if (src.indexOf("apt-get -s") !== -1) {
                    return { exitCode: 0, stdout: "openssl 3.0 -> 3.1 Ubuntu:24.04/noble-security amd64\n" }
                }
                if (src.indexOf("flatpak remote-ls") !== -1) {
                    return { exitCode: 1, stdout: "", stderr: "error: Unable to load summary" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                P5S.DataSourceRegistry.history = []
                envC.main.refreshAll()
                wait(60)
                verify(envC.main.isChecking, "Pending provider-fwupd probe must keep isChecking=true until probe finishes")

                // Complete delayed provider-fwupd probe (absent)
                holdFwupdProbe = false
                compare(P5S.DataSourceRegistry.completeMatching("command -v fwupdmgr", 0, "0\n", ""), 1)
                wait(40)
                verify(envC.main.isRetrying, "First Flatpak failure must schedule retry")

                // Exhaust the 2 remaining retries manually via retryTimer stop + triggered()
                var rtC = findRetryTimer(envC.main)
                verify(rtC !== null)
                rtC.stop()
                rtC.triggered()
                wait(40)
                rtC.stop()
                rtC.triggered()
                wait(650)

                verify(!envC.main.isChecking, "Check cycle must finalize once retries and probes finish")
                verify(!envC.main.isRetrying)
                verify(envC.main.checkErrors.flatpak, "Exhausted Flatpak retries must set checkErrors.flatpak")
                verify(P5S.DataSourceRegistry.countHistoryMatching("cache.XXXXXX") >= 1, "Partial-success cycle (healthy APT + failed Flatpak) must persist healthy cache and advance lastCheckIso")
                verify(envC.main.hasCheckedOnce, "Partial-success cycle must mark hasCheckedOnce=true")
                verify(P5S.DataSourceRegistry.countHistoryMatching("Critical System Updates") >= 1, "APT security alert must still fire after Flatpak exhausts retries")
            } finally {
                envC.main.destroy()
                envC.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }

            // D. startupCheckMode=1 awaits loadCache() before refreshAll() & persists new release-check during isChecking (H4)
            var releaseOutD = "New release '26.04' available.\n"
            var persistedCacheD = JSON.stringify({
                tApt: "0", tSnap: "0", tFlatpak: "0", tFwupd: "0",
                listApt: "", listSnap: "", listFlatpak: "", listFwupd: "",
                lastCheckIso: new Date(Date.now() - 3600 * 1000).toISOString(),
                lastCheckOffline: false,
                lastNotifiedReleaseUpgradeVersion: "26.04"
            })
            var envD = createMain({
                startupCheckMode: 1,
                notifyOnReleaseUpgrade: true,
                enableSnapUpdates: false,
                enableFlatpakUpdates: false,
                enableFwupdUpdates: false
            }, function(src) {
                if (src.indexOf("cache.json") !== -1 && src.indexOf("mktemp") === -1) {
                    return { hold: true }
                }
                if (src.indexOf("release-upgrade-available") !== -1) {
                    return { exitCode: 0, stdout: releaseOutD }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(30)
                // refreshAll must NOT have dispatched release-check before loadCache completes!
                compare(P5S.DataSourceRegistry.countHistoryMatching("release-upgrade-available"), 0, "startupCheckMode=1 must await loadCache before refreshAll")
                compare(P5S.DataSourceRegistry.completeMatching("cache.json", 0, persistedCacheD, ""), 1)
                wait(80)
                compare(envD.main.lastNotifiedReleaseUpgradeVersion, "26.04")
                compare(P5S.DataSourceRegistry.countHistoryMatching("Distribution Upgrade Available"), 0, "Loaded cache must suppress duplicate release notification in startupCheckMode=1")

                // New release version persists to cache.json even while isChecking=true
                releaseOutD = "New release '26.10' available.\n"
                envD.main.isChecking = true
                P5S.DataSourceRegistry.history = []
                envD.main.updaterService.checkReleaseUpgrade()
                wait(60)
                compare(envD.main.lastNotifiedReleaseUpgradeVersion, "26.10")
                var relCacheWrites = P5S.DataSourceRegistry.history.filter(function(h) {
                    var s = h && h.source ? String(h.source) : ""
                    return s.indexOf("cache.XXXXXX") !== -1 && s.indexOf('"lastNotifiedReleaseUpgradeVersion":"26.10"') !== -1
                })
                verify(relCacheWrites.length >= 1, "release-check must persist new lastNotifiedReleaseUpgradeVersion even while isChecking=true")
            } finally {
                envD.main.destroy()
                envD.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }

            // E. Scoped terminal exit 1 with Qt/KF stderr noise is NOT misclassified as missing terminal (H6)
            var envE = createMain({
                startupCheckMode: 0,
                silentUpdate: false,
                notCloseCommand: false,
                termCmd: "konsole -e bash -c",
                enableSnapUpdates: false,
                enableFlatpakUpdates: false,
                enableFwupdUpdates: false
            }, function(src) {
                if (src.indexOf("systemd-run") !== -1 && src.indexOf("konsole") !== -1) return { hold: true }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                envE.main.tApt = "1"
                envE.main.updaterService.launchGroupUpdate("apt")
                wait(30)
                compare(P5S.DataSourceRegistry.completeMatching("konsole", 1, "", "kf.iconthemes: Icon theme breeze not found\n"), 1)
                wait(40)
                verify(envE.main.updateError)
                compare(envE.main.lastErrorMessage.indexOf("command not found"), -1, "KF/Qt stderr noise must NOT be misclassified as missing terminal")
                verify(envE.main.lastErrorMessage.indexOf("exit code 1") !== -1)
            } finally {
                envE.main.destroy()
                envE.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }

            // F. fwupd exit 1, watchdog timeout attribution, firmware-only notification, enable toggle, and terminal guidance error (TA H4 + M8/M9/M10)
            var fwModeF = "exit1"
            var envF = createMain({
                startupCheckMode: 0,
                enableSnapUpdates: false,
                enableFlatpakUpdates: false,
                enableFwupdUpdates: true,
                hasSnap: false,
                hasFlatpak: false,
                hasFwupd: true,
                notifyOnUpdates: true,
                notifyOnStartup: true,
                notificationThreshold: 1,
                termCmd: "missing-fw-term -e bash -c"
            }, function(src) {
                if (src.indexOf("command -v fwupdmgr") !== -1) return { exitCode: 0, stdout: "1\n" }
                if (src.indexOf("fwupdmgr get-updates --json") !== -1) {
                    if (fwModeF === "exit1") return { exitCode: 1, stdout: "", stderr: "Failed to connect to fwupd daemon" }
                    if (fwModeF === "hang") return { hold: true }
                    return {
                        exitCode: 0,
                        stdout: JSON.stringify({
                            Devices: [
                                { DeviceId: "d1", Name: "BIOS", Version: "1.0", Releases: [{ Version: "1.1" }] },
                                { DeviceId: "d2", Name: "SSD", Version: "2.0", Releases: [{ Version: "2.1" }] }
                            ]
                        })
                    }
                }
                if (src.indexOf("fwupdmgr refresh") !== -1) return { exitCode: 127, stdout: "", stderr: "" }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                // Direct fwupd exit 1
                envF.main.refreshAll()
                wait(60)
                verify(envF.main.checkErrors.fwupd, "fwupd exit 1 must set checkErrors.fwupd")
                verify(!envF.main.checkErrors.apt, "fwupd exit 1 must not attribute error to apt")

                // Watchdog timeout on hung fwupd
                fwModeF = "hang"
                envF.main.refreshAll()
                wait(40)
                var wdF = findWatchdogTimer(envF.main)
                verify(wdF !== null)
                wdF.triggered()
                wait(40)
                verify(envF.main.checkErrors.fwupd, "Hung fwupd watchdog timeout must set checkErrors.fwupd")
                verify(!envF.main.checkErrors.apt, "Hung fwupd watchdog timeout must NOT set checkErrors.apt")
                verify(envF.main.checkErrorMessages.fwupd.indexOf("timed out") !== -1)

                // Firmware-only 2 pending updates -> fires "2 Firmware" notification & refuses all install calls with 0 commands
                fwModeF = "two"
                P5S.DataSourceRegistry.history = []
                envF.main.refreshAll()
                wait(650)
                compare(envF.main.tFwupd, "2")
                verify(P5S.DataSourceRegistry.countHistoryMatching("2 Firmware") >= 1, "Firmware-only scan must dispatch desktop notification containing '2 Firmware'")
                P5S.DataSourceRegistry.history = []
                envF.main.updaterService.launchUpdate()
                envF.main.updaterService.launchGroupUpdate("fwupd")
                envF.main.updaterService.launchOneUpdate("BIOS", "fwupd", "d1", "")
                wait(20)
                compare(P5S.DataSourceRegistry.history.length, 0, "Firmware-only update invocations must dispatch zero commands")

                // Toggle enableFwupdUpdates false -> refreshAll skips fwupdmgr -> toggle true triggers fwupdmgr
                envF.cfg.enableFwupdUpdates = false
                wait(20)
                P5S.DataSourceRegistry.history = []
                envF.main.refreshAll()
                wait(60)
                compare(P5S.DataSourceRegistry.countHistoryMatching("fwupdmgr get-updates --json"), 0, "Disabled fwupd must skip fwupdmgr get-updates during refreshAll")
                P5S.DataSourceRegistry.history = []
                envF.cfg.enableFwupdUpdates = true
                wait(60)
                verify(P5S.DataSourceRegistry.countHistoryMatching("fwupdmgr get-updates --json") >= 1, "Re-enabling enableFwupdUpdates must trigger fwupdmgr check")

                // Terminal-only guidance failure reports terminal-specific message (not Discover)
                envF.main.updaterService.launchFwupdGuidance(true)
                wait(40)
                verify(envF.main.helperError)
                compare(envF.main.helperErrorMessage.indexOf("Discover"), -1, "preferTerminal guidance error must not mention KDE Discover")
                verify(envF.main.helperErrorMessage.indexOf("missing-fw-term") !== -1)
            } finally {
                envF.main.destroy()
                envF.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }

            // G. Chunked cache write mid-write failure cleans stage file, resets cacheWriting, and flushes queued payload (TA H6)
            var failChunk1 = true
            var envG = createMain({ startupCheckMode: 0 }, function(src) {
                if (src.indexOf("# chunk 1") !== -1 && failChunk1) {
                    return { exitCode: 1, stdout: "", stderr: "No space left on device" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                var bigArrG = []
                for (var gi = 0; gi < 3500; gi++) bigArrG.push("pkg-fail-" + gi + " 1.0 -> 2.0")
                envG.main.listApt = bigArrG.join("\n")
                envG.main.tApt = "3500"
                P5S.DataSourceRegistry.history = []
                // Queue a second small write while first multi-chunk write fails on chunk 1
                envG.main.pendingCacheWriteJson = JSON.stringify({ tApt: "3500", listApt: envG.main.listApt })
                envG.main.flushCacheWrite()
                envG.main.pendingCacheWriteJson = JSON.stringify({ tApt: "1", listApt: "recovered" })
                wait(80)
                verify(!envG.main.cacheWriting, "Failed chunked cache write must reset cacheWriting to false")
                verify(P5S.DataSourceRegistry.countHistoryMatching("# chunk 2") === 0, "Mid-write chunk failure must abort remaining chunks")
                verify(P5S.DataSourceRegistry.countHistoryMatching("cache.stage.") >= 2, "Mid-write chunk failure must clean up abandoned stage file")
                verify(P5S.DataSourceRegistry.countHistoryMatching('"listApt":"recovered"') >= 1, "Queued pendingCacheWriteJson must flush after mid-write failure recovery")
            } finally {
                envG.main.destroy()
                envG.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_19_m59_partial_check_degradation_and_cache_progression() {
            // A. Partial check failure isolates failed Snap, keeps APT actionable, skips Snap in Update All (silent + terminal),
            //    keeps updateErrors retryable, and allows Flatpak Update All when APT is both locked and check-failed.
            var failSnap = true
            var failApt = false
            var failFlatpak = false
            var holdSnap = false
            var aptCountStr = "2\n"
            var aptListStr = "bash 5.2 -> 5.3 Ubuntu/noble\ncurl 8.0 -> 8.1 Ubuntu/noble\n"
            var flatpakListStr = ""
            var env = createMain({
                startupCheckMode: 0,
                hasSnap: true,
                enableSnapUpdates: true,
                hasFlatpak: true,
                enableFlatpakUpdates: true,
                hasFwupd: false,
                enableFwupdUpdates: false,
                silentUpdate: true,
                termCmd: "konsole -e bash -c"
            }, function(src) {
                if (src.indexOf("command -v snap") !== -1) return { exitCode: 0, stdout: "1\n" }
                if (src.indexOf("command -v flatpak") !== -1) return { exitCode: 0, stdout: "1\n" }
                if (src.indexOf("command -v fwupdmgr") !== -1) return { exitCode: 0, stdout: "0\n" }
                if (src.indexOf("apt-get -s") !== -1 && src.indexOf("END {print c+0}") !== -1) {
                    if (failApt) return { exitCode: 100, stdout: "", stderr: "E: dpkg broken" }
                    return { exitCode: 0, stdout: aptCountStr }
                }
                if (src.indexOf("apt-get -s") !== -1) {
                    if (failApt) return { exitCode: 100, stdout: "", stderr: "E: list failed" }
                    return { exitCode: 0, stdout: aptListStr }
                }
                if (src.indexOf("snap refresh --list") !== -1) {
                    if (holdSnap) return { hold: true }
                    if (failSnap) return { exitCode: 124, stdout: "", stderr: "" }
                    return { exitCode: 0, stdout: "" }
                }
                if (src.indexOf("flatpak remote-ls") !== -1) {
                    if (failFlatpak) return { exitCode: 1, stdout: "", stderr: "flathub error" }
                    return { exitCode: 0, stdout: flatpakListStr }
                }
                if (src.indexOf("pkexec") !== -1 || src.indexOf("aptupdate-job") !== -1 || src.indexOf("konsole") !== -1) {
                    return { hold: true }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                // Seed cached Snap package before Snap times out
                env.main.tSnap = "1"
                env.main.listSnap = "firefox\tfirefox\tsnap\t130\t131"
                env.main.hasCheckedOnce = false
                env.main.lastCheckIso = ""
                P5S.DataSourceRegistry.history = []

                env.main.refreshAll()
                wait(80)

                verify(env.main.isRepoCheckFailed("snap"), "Timed-out Snap must be marked check-failed")
                verify(!env.main.isRepoCheckFailed("apt"), "Healthy APT must not be marked check-failed")
                verify(!env.main.allEnabledReposCheckFailed(), "Partial failure must keep allEnabledReposCheckFailed()=false")
                verify(env.main.hasCheckedOnce, "Partial-success cycle must set hasCheckedOnce=true")
                verify(env.main.lastCheckIso !== "", "Partial-success cycle must advance lastCheckIso")
                verify(P5S.DataSourceRegistry.countHistoryMatching("cache.XXXXXX") >= 1, "Partial-success cycle must persist cache.json")

                // Per-repo & Update All guards
                verify(!env.main.canUpdate("snap"), "Check-failed Snap must disable canUpdate('snap')")
                verify(!env.main.canUpdatePackage("snap", "firefox", "firefox"), "Check-failed Snap must disable canUpdatePackage")
                verify(env.main.canUpdate("apt"), "Healthy APT must stay actionable")
                verify(env.main.canUpdateAll(), "Healthy APT must keep canUpdateAll() enabled despite check-failed Snap")

                // Silent Update All must skip check-failed Snap and preserve checkErrors.snap until post-update rescan
                P5S.DataSourceRegistry.history = []
                env.main.updaterService.launchUpdate()
                wait(40)
                var silentExecs = P5S.DataSourceRegistry.history.filter(function(h) { return h && String(h.source).indexOf("pkexec") !== -1 })
                compare(silentExecs.length, 1, "Silent Update All must launch for healthy APT")
                compare(String(silentExecs[0].source).indexOf("snap refresh"), -1, "Silent Update All must exclude check-failed Snap")
                verify(env.main.isRepoCheckFailed("snap"), "launchUpdate() must not wipe checkErrors.snap before post-update rescan")
                env.main.abortUpdate()
                wait(40)

                // Terminal Update All must also exclude check-failed Snap
                env.cfg.silentUpdate = false
                env.main.setCheckError("snap", true, "Update check timed out.")
                P5S.DataSourceRegistry.history = []
                env.main.updaterService.launchUpdate()
                wait(40)
                var termExecs = P5S.DataSourceRegistry.history.filter(function(h) { return h && String(h.source).indexOf("konsole") !== -1 })
                compare(termExecs.length, 1, "Terminal Update All must launch for healthy APT")
                compare(String(termExecs[0].source).indexOf("snap refresh"), -1, "Terminal Update All must exclude check-failed Snap")
                env.main.abortUpdate()
                wait(40)

                // When ONLY check-failed Snap has cached updates, canUpdateAll() is false and launchUpdate() notifies Source Unavailable
                env.main.tApt = "0"
                env.main.listApt = ""
                env.main.tSnap = "1"
                env.main.setCheckError("snap", true, "Update check timed out.")
                verify(!env.main.hasHealthyInstallableUpdate(), "No healthy installable updates remain when only check-failed Snap has cached items")
                verify(!env.main.canUpdateAll(), "canUpdateAll() must be false when only check-failed repos have cached updates")
                P5S.DataSourceRegistry.history = []
                env.main.updaterService.launchUpdate()
                wait(30)
                verify(P5S.DataSourceRegistry.countHistoryMatching("Source Unavailable") >= 1, "Blocked launchUpdate must emit Source Unavailable notification")
                compare(P5S.DataSourceRegistry.countHistoryMatching("konsole"), 0, "Blocked launchUpdate must not launch terminal")

                // updateErrors (install failure with healthy check) must remain retryable
                env.main.setCheckError("snap", false, "")
                env.main.setUpdateErrorState(true, "Snap refresh failed once", ["snap"])
                verify(env.main.updateErrors.snap)
                verify(!env.main.isRepoCheckFailed("snap"))
                verify(env.main.canUpdate("snap"), "updateErrors.snap must NEVER disable retrying Snap install")
                verify(env.main.canUpdatePackage("snap", "firefox", "firefox"), "updateErrors.snap must keep single package retryable")
                env.main.setUpdateErrorState(false, "")

                // APT locked + APT check-failed must NOT block Update All for healthy Flatpak;
                // launchUpdate (silent + terminal) must run ONLY Flatpak without apt-get/sudo apt/pkexec
                // and preserve unrelated updateErrors.apt on the skipped check-failed repo.
                env.main.tApt = "2"
                env.main.tSnap = "0"
                env.main.tFlatpak = "1"
                env.main.isPkgManagerBusy = true
                env.main.setCheckError("apt", true, "APT check failed")
                env.main.setUpdateErrorState(true, "Earlier APT update failure", ["apt"])
                verify(env.main.canUpdateAll(), "Locked+check-failed APT must not block healthy Flatpak Update All")
                env.cfg.silentUpdate = true
                P5S.DataSourceRegistry.history = []
                env.main.updaterService.launchUpdate()
                wait(40)
                var fpSilentExecs = P5S.DataSourceRegistry.history.filter(function(h) { return h && String(h.source).indexOf("flatpak update -y") !== -1 })
                compare(fpSilentExecs.length, 1, "Silent Update All must launch Flatpak when APT is locked and check-failed")
                compare(String(fpSilentExecs[0].source).indexOf("apt-get"), -1, "Silent Update All must exclude check-failed APT")
                compare(String(fpSilentExecs[0].source).indexOf("pkexec"), -1, "Flatpak-only silent Update All must not invoke pkexec")
                verify(env.main.updateErrors.apt, "Skipping check-failed APT must preserve its unretried updateErrors.apt")
                env.main.abortUpdate()
                wait(40)
                env.cfg.silentUpdate = false
                env.main.setCheckError("apt", true, "APT check failed")
                P5S.DataSourceRegistry.history = []
                env.main.updaterService.launchUpdate()
                wait(40)
                var fpTermExecs = P5S.DataSourceRegistry.history.filter(function(h) { return h && String(h.source).indexOf("konsole") !== -1 })
                compare(fpTermExecs.length, 1, "Terminal Update All must launch Flatpak when APT is locked and check-failed")
                verify(String(fpTermExecs[0].source).indexOf("flatpak update -y") !== -1, "Terminal Update All must run flatpak update -y")
                compare(String(fpTermExecs[0].source).indexOf("sudo apt"), -1, "Terminal Update All must exclude check-failed APT")
                env.main.abortUpdate()
                wait(40)

                // Locked + check-failed APT with NO other healthy updates -> Source Unavailable (not Package Manager Busy)
                env.main.tFlatpak = "0"
                env.main.lockBlockedUpdate = false
                env.main.setCheckError("apt", true, "APT check failed")
                compare(env.main.updaterService.getEffectiveUpdateCommand(), "", "getEffectiveUpdateCommand must return '' when APT failed check and no healthy Snap/Flatpak exist")
                compare(env.main.updaterService.getEffectiveSilentUpdateCommand(), "", "getEffectiveSilentUpdateCommand must return '' when APT failed check and no healthy Snap/Flatpak exist")
                P5S.DataSourceRegistry.history = []
                env.main.updaterService.launchUpdate()
                wait(30)
                env.main.updaterService.launchGroupUpdate("apt")
                wait(30)
                verify(P5S.DataSourceRegistry.countHistoryMatching("Source Unavailable") >= 2, "Locked+check-failed APT must report Source Unavailable")
                verify(!env.main.lockBlockedUpdate, "Check-failed APT must not falsely latch lockBlockedUpdate")
                env.main.isPkgManagerBusy = false
                env.main.setCheckError("apt", false, "")
                env.main.setUpdateErrorState(false, "")

                // Flatpak-only check-failed cached update -> hasHealthyInstallableUpdate=false, canUpdateAll=false, launchGroup/launchOne notify Source Unavailable
                env.main.tApt = "0"
                env.main.tSnap = "0"
                env.main.tFlatpak = "1"
                env.main.setCheckError("flatpak", true, "Flathub timeout")
                verify(!env.main.hasHealthyInstallableUpdate(), "Check-failed Flatpak must not count as healthy installable update")
                verify(!env.main.canUpdateAll(), "Check-failed Flatpak-only must disable canUpdateAll()")
                P5S.DataSourceRegistry.history = []
                env.main.updaterService.launchUpdate()
                wait(30)
                env.main.updaterService.launchGroupUpdate("flatpak")
                wait(30)
                env.main.updaterService.launchOneUpdate("App", "flatpak", "org.example.App", "stable")
                wait(30)
                verify(P5S.DataSourceRegistry.countHistoryMatching("Source Unavailable") >= 3, "launchUpdate/launchGroup/launchOne on check-failed Flatpak must emit Source Unavailable")
                compare(P5S.DataSourceRegistry.countHistoryMatching("flatpak update"), 0, "Check-failed Flatpak must never dispatch flatpak update")
                env.main.setCheckError("flatpak", false, "")
                env.main.tFlatpak = "0"

                // checkNotification() must exclude check-failed APT cached security updates when Snap is healthy
                env.cfg.notifyOnUpdates = true
                env.cfg.notifyOnStartup = true
                env.cfg.notificationThreshold = 1
                env.main.previousTotal = 0
                env.main.lastNotifiedTotal = 0
                env.main.lastNotifiedHasSecurity = false
                env.main.tApt = "1"
                env.main.listApt = "openssl 3.0 -> 3.1 Ubuntu:24.04/noble-security amd64"
                env.main.tSnap = "0"
                env.main.setCheckError("apt", true, "APT failed")
                P5S.DataSourceRegistry.history = []
                env.main.checkNotification()
                wait(30)
                compare(P5S.DataSourceRegistry.countHistoryMatching("Critical System Updates"), 0, "checkNotification() must suppress stale security listApt when APT is check-failed")
                env.main.setCheckError("apt", false, "")
                env.main.tApt = "0"
                env.main.listApt = ""
                env.cfg.notifyOnUpdates = false

                // dismissedErrorMsg re-arming: repeated identical helper error re-arms; clearing unrelated check error does NOT re-arm dismissed updateError
                env.main.clearRepoErrors()
                env.main.setHelperError(true, "Could not open the KDE logout prompt via session D-Bus.")
                env.main.dismissedErrorMsg = true
                env.main.setHelperError(true, "Could not open the KDE logout prompt via session D-Bus.")
                verify(!env.main.dismissedErrorMsg, "Repeated identical helper failure must re-arm dismissedErrorMsg")
                env.main.clearRepoErrors()
                env.main.setUpdateErrorState(true, "Earlier snap error", ["snap"])
                env.main.setCheckError("flatpak", true, "Transient flatpak error")
                env.main.dismissedErrorMsg = true
                env.main.setCheckError("flatpak", false, "")
                verify(env.main.dismissedErrorMsg, "Clearing an unrelated check error must not spuriously re-open a dismissed updateError")
                env.main.clearRepoErrors()

                // Watchdog timeout on hung Snap while APT succeeded still persists cache & advances lastCheckIso
                aptCountStr = "0\n"
                aptListStr = ""
                holdSnap = true
                failSnap = false
                failFlatpak = false
                var beforeWdIso = "2025-01-01T00:00:00.000Z"
                env.main.lastCheckIso = beforeWdIso
                P5S.DataSourceRegistry.history = []
                env.main.refreshAll()
                wait(40)
                var wd = findWatchdogTimer(env.main)
                verify(wd !== null)
                wd.triggered()
                wait(40)
                verify(env.main.isRepoCheckFailed("snap"), "Watchdog timeout must mark Snap check-failed")
                verify(env.main.lastCheckIso !== beforeWdIso, "Partial-success watchdog timeout must advance lastCheckIso")
                verify(P5S.DataSourceRegistry.countHistoryMatching("cache.XXXXXX") >= 1, "Partial-success watchdog timeout must call saveCache()")

                // Total check failure (all enabled sources fail) must SKIP saveCache() and NOT advance lastCheckIso
                holdSnap = false
                failApt = true
                failSnap = true
                failFlatpak = true
                var frozenIso = env.main.lastCheckIso
                P5S.DataSourceRegistry.history = []
                env.main.refreshAll()
                wait(80)
                verify(env.main.allEnabledReposCheckFailed(), "All enabled sources failing must set allEnabledReposCheckFailed()=true")
                compare(env.main.lastCheckIso, frozenIso, "Total check failure must NOT advance lastCheckIso")
                compareFailureOnlyCacheWrite(frozenIso, env.main.tApt)
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }

            // B. Single-source APT where countArch() succeeds ("2") but listArch() fails or hangs ->
            //    allEnabledReposCheckFailed()=true -> skips saveCache() and never corrupts tApt
            var holdListArchB = false
            var envB = createMain({
                startupCheckMode: 0,
                hasSnap: false,
                enableSnapUpdates: false,
                hasFlatpak: false,
                enableFlatpakUpdates: false,
                hasFwupd: false,
                enableFwupdUpdates: false
            }, function(src) {
                if (src.indexOf("command -v snap") !== -1) return { exitCode: 0, stdout: "0\n" }
                if (src.indexOf("command -v flatpak") !== -1) return { exitCode: 0, stdout: "0\n" }
                if (src.indexOf("command -v fwupdmgr") !== -1) return { exitCode: 0, stdout: "0\n" }
                if (src.indexOf("apt-get -s") !== -1 && src.indexOf("END {print c+0}") !== -1) {
                    return { exitCode: 0, stdout: "2\n" }
                }
                if (src.indexOf("apt-get -s") !== -1) {
                    if (holdListArchB) return { hold: true }
                    return { exitCode: 100, stdout: "", stderr: "E: listArch failed" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                envB.main.tApt = "0"
                envB.main.listApt = ""
                envB.main.lastCheckIso = "2025-01-01T00:00:00.000Z"
                P5S.DataSourceRegistry.history = []
                envB.main.refreshAll()
                wait(80)
                verify(envB.main.isRepoCheckFailed("apt"), "Failed listArch must mark APT check-failed")
                verify(envB.main.allEnabledReposCheckFailed(), "APT-only listArch failure must mark allEnabledReposCheckFailed()=true")
                compare(envB.main.tApt, "0", "Failed listArch must not commit split-brain tApt='2' while listApt is empty")
                compare(envB.main.lastCheckIso, "2025-01-01T00:00:00.000Z", "APT-only listArch failure must not advance lastCheckIso")
                compareFailureOnlyCacheWrite("2025-01-01T00:00:00.000Z", "0")

                // Watchdog timeout on hung listArch after countArch("2") -> skips saveCache() and keeps lastCheckIso frozen
                holdListArchB = true
                P5S.DataSourceRegistry.history = []
                envB.main.refreshAll()
                wait(40)
                var wdB = findWatchdogTimer(envB.main)
                verify(wdB !== null)
                wdB.triggered()
                wait(40)
                verify(envB.main.isRepoCheckFailed("apt"), "Hung listArch watchdog timeout must mark APT check-failed")
                compare(envB.main.tApt, "0", "Hung listArch watchdog timeout must not commit split-brain tApt")
                compare(envB.main.lastCheckIso, "2025-01-01T00:00:00.000Z", "Hung listArch watchdog timeout must not advance lastCheckIso")
                compareFailureOnlyCacheWrite("2025-01-01T00:00:00.000Z", "0")
            } finally {
                envB.main.destroy()
                envB.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }

            // C. Watchdog connectivity timeout (while APT succeeded & preserved updateError dismissed) skips saveCache(),
            //    surfaces connectivity error message, re-arms dismissedErrorMsg; hung provider-snap probe marks Snap check-failed.
            var holdConnC = true
            var holdSnapProbeC = false
            var envC2 = createMain({
                startupCheckMode: 0,
                hasSnap: true,
                enableSnapUpdates: true,
                hasFlatpak: false,
                enableFlatpakUpdates: false,
                hasFwupd: false,
                enableFwupdUpdates: false
            }, function(src) {
                if (src.indexOf("ip -o route get") !== -1) {
                    return holdConnC ? { hold: true } : { exitCode: 0, stdout: "1\n" }
                }
                if (src.indexOf("command -v snap") !== -1) {
                    return holdSnapProbeC ? { hold: true } : { exitCode: 0, stdout: "1\n" }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                envC2.main.setUpdateErrorState(true, "Earlier apt update error", ["apt"])
                envC2.main.dismissedErrorMsg = true
                envC2.main.lastCheckIso = "2025-02-02T00:00:00.000Z"
                P5S.DataSourceRegistry.history = []
                envC2.main.refreshAll(true)
                wait(40)
                var wdC2 = findWatchdogTimer(envC2.main)
                verify(wdC2 !== null)
                wdC2.triggered()
                wait(40)
                verify(envC2.main.connectivityError, "Held connectivity watchdog must set connectivityError")
                verify(!envC2.main.dismissedErrorMsg, "Connectivity timeout must re-arm dismissedErrorMsg even with preserved updateError")
                verify(envC2.main.lastErrorMessage.indexOf("Connectivity check timed out or failed.") !== -1, "Connectivity timeout message must append even when preserved updateError exists")
                compare(envC2.main.lastCheckIso, "2025-02-02T00:00:00.000Z", "Connectivity timeout must not advance lastCheckIso even though APT succeeded")
                compare(P5S.DataSourceRegistry.countHistoryMatching("cache.XXXXXX"), 0, "Connectivity timeout must skip saveCache() even though APT succeeded")

                // Hung provider-snap probe -> watchdog marks checkErrors.snap = true
                holdConnC = false
                holdSnapProbeC = true
                envC2.main.refreshAll()
                wait(40)
                wdC2.triggered()
                wait(40)
                verify(envC2.main.isRepoCheckFailed("snap"), "Hung provider-snap probe must mark checkErrors.snap = true on watchdog timeout")
            } finally {
                envC2.main.destroy()
                envC2.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_23_m60_same_repo_serialization_and_single_pass_apt() {
            var aptOut = "curl 8.5-1 -> 8.5-2 Ubuntu:24.04/noble-updates amd64\nbash 5.2-1 -> 5.2-2 Ubuntu:24.04/noble-security amd64\n"
            var env = createMain({
                startupCheckMode: 0,
                hasSnap: true,
                enableSnapUpdates: true,
                hasFlatpak: true,
                enableFlatpakUpdates: true,
                hasFwupd: false,
                enableFwupdUpdates: false,
                silentUpdate: true
            }, function(src) {
                if (src.indexOf("command -v snap") !== -1) return { exitCode: 0, stdout: "1\n" }
                if (src.indexOf("command -v flatpak") !== -1) return { exitCode: 0, stdout: "1\n" }
                if (src.indexOf("command -v fwupdmgr") !== -1) return { exitCode: 0, stdout: "0\n" }
                if (src.indexOf("apt-get -s") !== -1) return { exitCode: 0, stdout: aptOut }
                if (src.indexOf("snap refresh --list") !== -1) return { exitCode: 0, stdout: "firefox\tfirefox\tsnap\t130\t131\ncode\tcode\tsnap\t1.95\t1.96\n" }
                if (src.indexOf("flatpak remote-ls") !== -1) return { exitCode: 0, stdout: "org.app.One\tOne\tflatpak\t1.0\t1.1\tstable\norg.app.Two\tTwo\tflatpak\t2.0\t2.1\tstable\n" }
                if (src.indexOf("pkexec") !== -1 || src.indexOf("flatpak update -y") !== -1 || src.indexOf("aptupdate-job") !== -1) {
                    return { hold: true }
                }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                // 1. Guard empty / fwupd repos in both canUpdate and canUpdatePackage, and reject empty/case-insensitive fwupd in launchOneUpdate
                verify(!env.main.canUpdate(""), "Empty repo must disable canUpdate")
                verify(!env.main.canUpdatePackage("", "curl", "curl"), "Empty repo must disable canUpdatePackage")
                verify(!env.main.canUpdate("fwupd"), "fwupd must disable canUpdate")
                verify(!env.main.canUpdatePackage("fwupd", "BIOS", "dev-1"), "fwupd must disable canUpdatePackage")
                P5S.DataSourceRegistry.history = []
                env.main.updaterService.launchOneUpdate("curl", "", "curl")
                env.main.updaterService.launchOneUpdate("curl", "   ", "curl")
                env.main.updaterService.launchOneUpdate("BIOS", "FWUPD", "dev-1")
                wait(20)
                compare(P5S.DataSourceRegistry.countHistoryMatching("install --only-upgrade"), 0, "Empty or case-insensitive fwupd repo must never dispatch APT single update")

                // 2. Single-pass APT check runs apt-get -s exactly once when updates > 0
                P5S.DataSourceRegistry.history = []
                env.main.refreshAll()
                wait(80)
                compare(P5S.DataSourceRegistry.countHistoryMatching("apt-get -s"), 1, "Single-pass APT check must invoke apt-get -s exactly once")
                compare(env.main.tApt, "2", "Single-pass APT check must commit exact count")
                verify(env.main.listApt.indexOf("curl 8.5-1 -> 8.5-2") !== -1 && env.main.listApt.indexOf("bash 5.2-1 -> 5.2-2") !== -1, "Single-pass APT check must commit full listApt")

                // Zero-update single-pass APT check sets tApt='0' and listApt=''
                aptOut = "\n"
                P5S.DataSourceRegistry.history = []
                env.main.refreshAll()
                wait(80)
                compare(P5S.DataSourceRegistry.countHistoryMatching("apt-get -s"), 1, "Zero-update single-pass APT check must run apt-get -s once")
                compare(env.main.tApt, "0")
                compare(env.main.listApt, "", "Zero-update single-pass APT check must normalize blank output to empty string")

                // 3. Same-repo single-package serialization across APT, Snap, Flatpak + non-canonical repo normalization
                aptOut = "curl 8.5-1 -> 8.5-2 Ubuntu:24.04/noble-updates amd64\nbash 5.2-1 -> 5.2-2 Ubuntu:24.04/noble-security amd64\n"
                env.main.refreshAll()
                wait(80)

                P5S.DataSourceRegistry.history = []
                env.main.updaterService.launchOneUpdate("curl", "apt", "curl")
                wait(30)
                compare(P5S.DataSourceRegistry.countHistoryMatching("install --only-upgrade"), 1, "First APT single-package update must launch")
                verify(env.main.isPackageBusy("apt", "curl", "curl"), "Active package row must report isPackageBusy=true")
                verify(!env.main.isPackageBusy("apt", "bash", "bash"), "Sibling package row must keep isPackageBusy=false for spinner specificity")
                verify(!env.main.canUpdate("apt"), "Active single APT package must disable canUpdate('apt')")
                verify(!env.main.canUpdatePackage("apt", "bash", "bash"), "Active single APT package must disable sibling canUpdatePackage('apt', 'bash')")
                verify(env.main.canUpdatePackage("snap", "firefox", "firefox"), "Active single APT package must keep Snap actionable")
                verify(env.main.canUpdatePackage("flatpak", "One", "org.app.One"), "Active single APT package must keep Flatpak actionable")

                // Attempting sibling APT package or non-canonical repo string (normalizing to apt) must NOT launch a second apt-get
                env.main.updaterService.launchOneUpdate("bash", "apt", "bash")
                env.main.updaterService.launchOneUpdate("bash", "deb-custom", "bash")
                wait(30)
                compare(P5S.DataSourceRegistry.countHistoryMatching("install --only-upgrade"), 1, "Sibling APT and non-canonical repo must be blocked while APT is busy")

                // Snap and Flatpak can still launch concurrently across repos, while blocking their own siblings
                env.main.updaterService.launchOneUpdate("firefox", "snap", "firefox")
                wait(30)
                compare(P5S.DataSourceRegistry.countHistoryMatching("snap refresh -- firefox"), 1, "Cross-repo Snap single update must launch while APT runs")
                verify(!env.main.canUpdatePackage("snap", "code", "code"), "Sibling Snap package must be blocked while Snap is busy")
                env.main.updaterService.launchOneUpdate("code", "snap", "code")
                wait(20)
                compare(P5S.DataSourceRegistry.countHistoryMatching("snap refresh -- code"), 0, "Second concurrent Snap single update must be blocked")

                env.main.updaterService.launchOneUpdate("One", "flatpak", "org.app.One", "stable")
                wait(30)
                compare(P5S.DataSourceRegistry.countHistoryMatching("flatpak update -y --noninteractive -- org.app.One//stable"), 1, "Cross-repo Flatpak single update must launch with --noninteractive before --")
                verify(!env.main.canUpdatePackage("flatpak", "Two", "org.app.Two"), "Sibling Flatpak package must be blocked while Flatpak is busy")
                env.main.updaterService.launchOneUpdate("Two", "flatpak", "org.app.Two", "stable")
                wait(20)
                compare(P5S.DataSourceRegistry.countHistoryMatching("org.app.Two"), 0, "Second concurrent Flatpak single update must be blocked")

                env.main.abortUpdate()
                wait(40)

                // External APT lock must also block non-canonical repo strings normalizing to apt
                env.main.isPkgManagerBusy = true
                P5S.DataSourceRegistry.history = []
                env.main.updaterService.launchOneUpdate("bash", "ubuntu-repo", "bash")
                wait(30)
                compare(P5S.DataSourceRegistry.countHistoryMatching("install --only-upgrade"), 0, "Non-canonical repo normalizing to apt must respect isPkgManagerBusy")
                verify(env.main.lockBlockedUpdate, "Blocked normalized apt update must set lockBlockedUpdate=true")
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function aptRefreshEnv(overrides, refreshReply, aptReply) {
            var opts = Object.assign({ startupCheckMode: 0, debugMode: true, hasFwupd: false, enableFwupdUpdates: false }, overrides || {})
            return createMain(opts, function(src) {
                if (src.indexOf("system-sources-refresh") !== -1) return refreshReply
                if (src.indexOf("apt-get -s") !== -1) return aptReply || { exitCode: 0, stdout: "curl 1.0 -> 2.0 Ubuntu:26.10/noble amd64\n" }
                return defaultOnlineHandler(src)
            })
        }

        function historyIndex(substr) {
            var h = P5S.DataSourceRegistry.history
            for (var i = 0; i < h.length; i++) {
                if (h[i].source.indexOf(substr) !== -1) return i
            }
            return -1
        }

        function test_24_apt_check_waits_for_list_refresh_and_reprobes_age() {
            var env = aptRefreshEnv({ aptListMaxAgeMinutes: 120 }, { hold: true }, { hold: true })
            try {
                wait(40)
                P5S.DataSourceRegistry.history = []
                env.main.triggerAutoCheck()
                wait(60)
                compare(P5S.DataSourceRegistry.countHistoryMatching("system-sources-refresh"), 1)
                var refreshSrc = P5S.DataSourceRegistry.history[historyIndex("system-sources-refresh")].source
                verify(refreshSrc.indexOf("max=7080;") !== -1, "Configured 120 min threshold must reach the command")
                verify(env.main.cacheDir !== "" && refreshSrc.indexOf(env.main.cacheDir) !== -1, "Attempt stamp must live in the persistent cache directory")
                compare(P5S.DataSourceRegistry.countHistoryMatching("apt-get -s"), 0, "Simulation must not read the lists while they are being refreshed")
                verify(env.main.isChecking, "Refresh must count as part of the check")
                compare(P5S.DataSourceRegistry.countHistoryMatching("cache.XXXXXX"), 0, "Cache must not be saved before APT was checked")

                var probesBefore = P5S.DataSourceRegistry.countHistoryMatching("update-success-stamp")
                compare(P5S.DataSourceRegistry.completeMatching("system-sources-refresh", 0, "started: pkgcli\nrefreshed: pkgcli\n", ""), 1)
                wait(60)
                verify(env.main.isChecking, "Cycle must stay open until the simulation ends")
                compare(P5S.DataSourceRegistry.countHistoryMatching("cache.XXXXXX"), 0, "Refresh exit must not save the cache before APT was checked")
                compare(P5S.DataSourceRegistry.completeMatching("apt-get -s", 0, "curl 1.0 -> 2.0 Ubuntu:26.10/noble amd64\n", ""), 1)
                wait(60)
                compare(P5S.DataSourceRegistry.countHistoryMatching("apt-get -s"), 1)
                compare(P5S.DataSourceRegistry.countHistoryMatching("update-success-stamp"), probesBefore + 1, "Successful refresh must re-probe the list age")
                compare(env.main.tApt, "1")
                verify(!env.main.isChecking)
                verify(P5S.DataSourceRegistry.countHistoryMatching("cache.XXXXXX") >= 1, "Finished check must be cached")
                verify(env.main.debugService.getFormattedLog().indexOf("APT list refresh refreshed: pkgcli") !== -1)
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_25_unsuccessful_list_refresh_never_blocks_the_check_data() {
            return [
                { tag: "fresh", reply: { exitCode: 0, stdout: "fresh: last refresh 60s ago\n" }, log: "[INFO] APTUPDATE", reason: "APT list refresh fresh: last refresh 60s ago" },
                { tag: "auth", reply: { exitCode: 0, stdout: "skipped: polkit requires authentication\n" }, log: "[ERROR] APTUPDATE", reason: "APT list refresh skipped: polkit requires authentication" },
                { tag: "failed", reply: { exitCode: 0, stdout: "started: pkgcli\nfailed: pkgcli exit 5: no network\n" }, log: "[ERROR] APTUPDATE", reason: "APT list refresh failed: pkgcli exit 5: no network" },
                { tag: "timeout", reply: { exitCode: 124, stdout: "started: pkgcli\n" }, log: "[ERROR] APTUPDATE", reason: "APT list refresh timed out; PackageKit may still finish it" },
                { tag: "early timeout", reply: { exitCode: 124, stdout: "" }, log: "[ERROR] APTUPDATE", reason: "APT list refresh timed out before PackageKit was asked" },
                { tag: "crash", reply: { exitCode: 2, stdout: "", stderr: "bash: syntax error" }, log: "[ERROR] APTUPDATE", reason: "APT list refresh failed: exit 2 bash: syntax error" }
            ]
        }

        function test_25_unsuccessful_list_refresh_never_blocks_the_check(data) {
            var env = aptRefreshEnv({ retryMode: true }, data.reply)
            try {
                wait(40)
                P5S.DataSourceRegistry.history = []
                env.main.triggerAutoCheck()
                wait(80)
                compare(P5S.DataSourceRegistry.countHistoryMatching("system-sources-refresh"), 1, "A failed refresh must not be retried within the check")
                compare(P5S.DataSourceRegistry.countHistoryMatching("apt-get -s"), 1)
                compare(P5S.DataSourceRegistry.countHistoryMatching("update-success-stamp"), 2, "Only a successful refresh may re-probe the list age")
                compare(env.main.tApt, "1")
                verify(!env.main.hasError, "Refresh trouble must stay out of the error banner: " + env.main.lastErrorMessage)
                verify(!env.main.isChecking)
                verify(!env.main.isRetrying)
                var line = env.main.debugService.getFormattedLog().split("\n").filter(function(l) { return l.indexOf(data.reason) !== -1 })
                compare(line.length, 1, "Reason must be in the debug log exactly once")
                verify(line[0].indexOf(data.log) !== -1, line[0])
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_26_list_refresh_can_be_disabled_and_hang_is_cleared_by_watchdog() {
            var env = aptRefreshEnv({ refreshAptLists: false }, { hold: true })
            try {
                wait(40)
                P5S.DataSourceRegistry.history = []
                env.main.triggerAutoCheck()
                wait(60)
                compare(P5S.DataSourceRegistry.countHistoryMatching("system-sources-refresh"), 0, "Disabled setting must never start a refresh")
                compare(P5S.DataSourceRegistry.countHistoryMatching("apt-get -s"), 1)
                compare(env.main.tApt, "1")

                env.cfg.refreshAptLists = true
                env.main.triggerAutoCheck()
                wait(60)
                verify(env.main.isChecking)
                findWatchdogTimer(env.main).triggered()
                verify(!env.main.isChecking, "Watchdog must clear a hung refresh")
                verify(env.main.checkErrors.apt, "APT was not checked in this cycle, so it must not look healthy")
                compare(env.main.tApt, "1", "Previous result must be preserved")
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_27_hung_refresh_next_to_hung_snap_marks_both_unchecked() {
            var env = createMain({ startupCheckMode: 0, hasSnap: true, enableSnapUpdates: true, hasFwupd: false, enableFwupdUpdates: false }, function(src) {
                if (src.indexOf("system-sources-refresh") !== -1 || src.indexOf("snap refresh --list") !== -1) return { hold: true }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                env.main.triggerAutoCheck()
                wait(60)
                findWatchdogTimer(env.main).triggered()
                verify(env.main.checkErrors.snap)
                verify(env.main.checkErrors.apt, "A hung refresh means APT was not checked, even if another source hangs too")
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_28_debug_off_still_reprobes_age_and_logs_nothing() {
            var env = aptRefreshEnv({ debugMode: false }, { exitCode: 0, stdout: "started: pkgcli\nrefreshed: pkgcli\n" })
            try {
                wait(40)
                P5S.DataSourceRegistry.history = []
                env.main.triggerAutoCheck()
                wait(80)
                compare(P5S.DataSourceRegistry.countHistoryMatching("update-success-stamp"), 3, "Provider probe, refresh gate and re-probe after the refresh")
                compare(env.main.tApt, "1")
                compare(env.main.debugService.getFormattedLog().indexOf("APT list refresh"), -1)
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        // The refresh command embeds the connectivity check, so handlers that hold "ip -o route get" hold the refresh too
        // and APT never succeeds. Here the refresh is answered, so the skip is caused by the connectivity timeout alone.
        function test_29_connectivity_timeout_skips_cache_although_apt_succeeded() {
            var env = createMain({ startupCheckMode: 0, hasSnap: false, hasFlatpak: false, hasFwupd: false, enableFwupdUpdates: false }, function(src) {
                if (src.indexOf("system-sources-refresh") !== -1) return { exitCode: 0, stdout: "fresh: last refresh 60s ago\n" }
                if (src.indexOf("ip -o route get") !== -1) return { hold: true }
                return defaultOnlineHandler(src)
            })
            try {
                wait(40)
                env.main.lastCheckIso = "2025-02-02T00:00:00.000Z"
                P5S.DataSourceRegistry.history = []
                env.main.refreshAll(true)
                wait(60)
                compare(P5S.DataSourceRegistry.countHistoryMatching("apt-get -s"), 1)
                verify(env.main.anyCheckSucceededThisCycle, "Premise: APT must have succeeded")
                findWatchdogTimer(env.main).triggered()
                wait(40)
                verify(env.main.connectivityError)
                compare(env.main.lastCheckIso, "2025-02-02T00:00:00.000Z")
                compare(P5S.DataSourceRegistry.countHistoryMatching("cache.XXXXXX"), 0)
            } finally {
                env.main.destroy()
                env.cfg.destroy()
                P5S.DataSourceRegistry.reset()
            }
        }

        function test_30_refresh_threshold_is_clamped() {
            verify(CmdBuilder.buildAptRefreshCmd({ maxAgeMinutes: 0 }).indexOf("max=480;") !== -1)
            verify(CmdBuilder.buildAptRefreshCmd({ maxAgeMinutes: 5 }).indexOf("max=480;") !== -1)
            verify(CmdBuilder.buildAptRefreshCmd({ maxAgeMinutes: "x; id" }).indexOf("max=3480;") !== -1)
        }
    }
}
