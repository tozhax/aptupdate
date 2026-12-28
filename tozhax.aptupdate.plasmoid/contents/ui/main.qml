import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtCore
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami

import org.kde.plasma.plasmoid
import org.kde.plasma.plasma5support as Plasma5Support

import "../service" as Sv
import "../service/CommandBuilder.js" as CmdBuilder

PlasmoidItem {
    id: main

    readonly property alias debugService: debug
    readonly property alias updaterService: updater

    readonly property string cacheDir: {
        var base = StandardPaths.writableLocation(StandardPaths.GenericCacheLocation).toString().replace(/^file:\/\//, "")
        if (!base) {
            var home = StandardPaths.writableLocation(StandardPaths.HomeLocation).toString().replace(/^file:\/\//, "")
            base = home ? (home + "/.cache") : ""
        }
        return base ? (base + "/tozhax.aptupdate.plasmoid") : ""
    }
    // One file per widget: two widgets can have different sources enabled.
    readonly property string instanceId: String(plasmoid.id !== undefined ? plasmoid.id : "p").replace(/[^a-zA-Z0-9_-]/g, "")
    readonly property string cacheFilePath: cacheDir ? (cacheDir + "/" + instanceId + ".cache.json") : ""

    readonly property string logDir: {
        var runtime = StandardPaths.writableLocation(StandardPaths.RuntimeLocation).toString().replace(/^file:\/\//, "")
        var candidate = (runtime && runtime.length > 0) ? (runtime + "/aptupdate") : (cacheDir ? (cacheDir + "/logs") : "")
        var safe = CmdBuilder.resolveSafeLogDir(candidate)
        if (safe) return safe
        return cacheDir ? CmdBuilder.resolveSafeLogDir(cacheDir + "/logs") : ""
    }

    property int intervalConfig: plasmoid.configuration.updateInterval
    property int intervalUnitConfig: plasmoid.configuration.updateIntervalUnit !== undefined ? plasmoid.configuration.updateIntervalUnit : 0
    property bool isOnDebug: plasmoid.configuration.debugMode
    property bool isOnUpdate: false
    property bool hasError: false
    property bool updateError: false
    property bool connectivityError: false
    property bool helperError: false
    property string updateErrorMessage: ""
    property string genericUpdateErrorMessage: ""
    property string helperErrorMessage: ""
    property string lastErrorMessage: ""
    property bool isChecking: false
    property bool isInstalling: false
    property bool hasActiveSilentUpdate: false
    property bool hasActiveTerminalUpdate: false
    property bool hasPendingRcPollJobs: false
    property bool silentUpdateLongRunning: false
    property bool anyCheckSucceededThisCycle: false
    property var repoErrors: ({ "apt": false, "snap": false, "flatpak": false, "fwupd": false })
    property var checkErrors: ({ "apt": false, "snap": false, "flatpak": false, "fwupd": false })
    property var checkErrorMessages: ({ "apt": "", "snap": "", "flatpak": "", "fwupd": "" })
    property var updateErrors: ({ "apt": false, "snap": false, "flatpak": false })
    property var updateErrorMessages: ({ "apt": "", "snap": "", "flatpak": "" })
    property bool isPkgManagerBusy: false
    property bool lockBlockedUpdate: false

    property string osId: ""
    property string osIdLike: ""
    property bool hasSystemdScope: false
    property bool aptIndexStale: false
    property int aptIndexAgeDays: 0
    property bool lastCheckOffline: false
    property string lastCheckIso: ""

    property bool dismissedRebootMsg: false
    property bool dismissedReleaseUpgradeMsg: false
    property bool dismissedBusyLockMsg: false
    property bool dismissedOfflineMsg: false
    property bool dismissedStaleIndexMsg: false
    property bool dismissedErrorMsg: false
    property bool dismissedLongRunningMsg: false

    onHasActiveSilentUpdateChanged: {
        if (!hasActiveSilentUpdate) {
            main.silentUpdateLongRunning = false
            main.dismissedLongRunningMsg = false
        }
    }

    // On the desktop the widget is always expanded; only a popup is something the user has open for a while.
    readonly property bool popupOpen: main.expanded && plasmoid.formFactor !== PlasmaCore.Types.Planar

    readonly property bool isBusy: main.isInstalling || main.isOnUpdate || main.isChecking

    onIsPkgManagerBusyChanged: {
        if (!isPkgManagerBusy) {
            main.lockBlockedUpdate = false
            main.dismissedBusyLockMsg = false
        }
    }

    onRebootRequiredChanged: {
        if (!rebootRequired) {
            main.dismissedRebootMsg = false
        }
    }

    onReleaseUpgradeAvailableChanged: {
        if (!releaseUpgradeAvailable) {
            main.dismissedReleaseUpgradeMsg = false
        }
    }

    onLastCheckOfflineChanged: {
        if (!lastCheckOffline) {
            main.dismissedOfflineMsg = false
        }
    }

    onAptIndexStaleChanged: {
        if (!aptIndexStale) {
            main.dismissedStaleIndexMsg = false
        }
    }

    // Re-arm dismissal when the error state clears; new errors explicitly re-arm on write.
    onHasErrorChanged: {
        if (!hasError) {
            main.dismissedErrorMsg = false
        }
    }

    function recomputeErrorState() {
        var union = {
            "apt": Boolean(main.checkErrors["apt"] || main.updateErrors["apt"]),
            "snap": Boolean(main.checkErrors["snap"] || main.updateErrors["snap"]),
            "flatpak": Boolean(main.checkErrors["flatpak"] || main.updateErrors["flatpak"]),
            "fwupd": Boolean(main.checkErrors["fwupd"])
        }
        main.repoErrors = union
        var anyRepoUpdateErr = Boolean(main.updateErrors["apt"] || main.updateErrors["snap"] || main.updateErrors["flatpak"])
        var upMsgs = []
        if (main.genericUpdateErrorMessage) upMsgs.push(main.genericUpdateErrorMessage)
        var repos = ["apt", "snap", "flatpak"]
        for (var i = 0; i < repos.length; i++) {
            var r = repos[i]
            if (main.updateErrorMessages[r] && upMsgs.indexOf(main.updateErrorMessages[r]) === -1) {
                upMsgs.push(main.updateErrorMessages[r])
            }
        }
        main.updateErrorMessage = upMsgs.join("\n")
        main.updateError = Boolean(anyRepoUpdateErr || main.genericUpdateErrorMessage !== "")

        var anyRepoErr = Boolean(union["apt"] || union["snap"] || union["flatpak"] || union["fwupd"])
        main.hasError = Boolean(anyRepoErr || main.updateError || main.connectivityError || main.helperError)

        var msgs = []
        if (main.helperErrorMessage) msgs.push(main.helperErrorMessage)
        if (main.updateErrorMessage) msgs.push(main.updateErrorMessage)
        if (main.checkErrorMessages["apt"]) msgs.push("APT: " + main.checkErrorMessages["apt"])
        if (main.checkErrorMessages["snap"]) msgs.push("Snap: " + main.checkErrorMessages["snap"])
        if (main.checkErrorMessages["flatpak"]) msgs.push("Flatpak: " + main.checkErrorMessages["flatpak"])
        if (main.checkErrorMessages["fwupd"]) msgs.push(i18n("Firmware: %1", main.checkErrorMessages["fwupd"]))
        if (main.connectivityError) msgs.push(i18n("Connectivity check timed out or failed."))
        main.lastErrorMessage = msgs.join("\n")

        cmd.errorStatus(main.hasError)
    }

    function isSourceEnabled(repo) {
        if (repo === "snap") return main.enableSnapUpdates
        if (repo === "flatpak") return main.enableFlatpakUpdates
        if (repo === "fwupd") return main.enableFwupdUpdates
        return true
    }

    function setCheckError(repo, err, errMsg) {
        if (!repo || (repo !== "apt" && repo !== "snap" && repo !== "flatpak" && repo !== "fwupd")) return
        // A check can still fail after its source was turned off.
        if (err && !main.isSourceEnabled(repo)) return
        var cCopy = Object.assign({}, main.checkErrors)
        var mCopy = Object.assign({}, main.checkErrorMessages)
        cCopy[repo] = Boolean(err)
        mCopy[repo] = (err && errMsg) ? String(errMsg) : ""
        main.checkErrors = cCopy
        main.checkErrorMessages = mCopy
        if (err) {
            main.dismissedErrorMsg = false
        }
        main.recomputeErrorState()
    }

    function setRepoError(repo, err, errMsg) {
        setCheckError(repo, err, errMsg)
    }

    function setUpdateErrorState(err, errMsg, failedRepos) {
        var uCopy = Object.assign({}, main.updateErrors)
        var mCopy = Object.assign({}, main.updateErrorMessages)
        var msgStr = errMsg ? String(errMsg) : ""
        var hasList = Boolean(failedRepos && failedRepos.length > 0)

        if (!err) {
            if (hasList) {
                for (var i = 0; i < failedRepos.length; i++) {
                    var cr = String(failedRepos[i]).toLowerCase()
                    if (cr === "apt" || cr === "snap" || cr === "flatpak") {
                        uCopy[cr] = false
                        mCopy[cr] = ""
                    }
                }
            } else {
                uCopy = { "apt": false, "snap": false, "flatpak": false }
                mCopy = { "apt": "", "snap": "", "flatpak": "" }
                main.genericUpdateErrorMessage = ""
            }
        } else if (hasList) {
            main.genericUpdateErrorMessage = ""
            for (var j = 0; j < failedRepos.length; j++) {
                var rr = String(failedRepos[j]).toLowerCase()
                if (rr === "apt" || rr === "snap" || rr === "flatpak") {
                    uCopy[rr] = true
                    mCopy[rr] = msgStr
                }
            }
        } else {
            main.genericUpdateErrorMessage = msgStr
        }
        main.updateErrors = uCopy
        main.updateErrorMessages = mCopy
        if (err) {
            main.dismissedErrorMsg = false
        }
        main.recomputeErrorState()
    }

    function setHelperError(err, errMsg) {
        main.helperError = Boolean(err)
        main.helperErrorMessage = (err && errMsg) ? String(errMsg) : ""
        if (err) {
            main.dismissedErrorMsg = false
        }
        main.recomputeErrorState()
    }

    function clearRepoErrors() {
        main.checkErrors = { "apt": false, "snap": false, "flatpak": false, "fwupd": false }
        main.checkErrorMessages = { "apt": "", "snap": "", "flatpak": "", "fwupd": "" }
        main.updateErrors = { "apt": false, "snap": false, "flatpak": false }
        main.updateErrorMessages = { "apt": "", "snap": "", "flatpak": "" }
        main.genericUpdateErrorMessage = ""
        main.repoErrors = { "apt": false, "snap": false, "flatpak": false, "fwupd": false }
        main.updateError = false
        main.updateErrorMessage = ""
        main.connectivityError = false
        main.helperError = false
        main.helperErrorMessage = ""
        main.lastErrorMessage = ""
        main.hasError = false
        cmd.errorStatus(false)
    }

    function clearCheckErrorsOnly() {
        main.checkErrors = { "apt": false, "snap": false, "flatpak": false, "fwupd": false }
        main.checkErrorMessages = { "apt": "", "snap": "", "flatpak": "", "fwupd": "" }
        main.connectivityError = false
        main.helperError = false
        main.helperErrorMessage = ""
        main.recomputeErrorState()
    }

    // recordErrors: the retries will not run, so their sources must be shown as failed instead of healthy.
    function clearPendingRetries(recordErrors) {
        const dropped = retryTimer.pendingJobs
        retryTimer.stop()
        retryTimer.pendingJobs = []
        if (recordErrors) {
            for (const job of dropped) {
                main.setCheckError(job.repo, true, job.errDetail || i18n("Update check interrupted by installation."))
            }
        }
        main.retryCounts = ({})
        main.anyCheckSucceededThisCycle = false
    }

    function getCmdRepo(sourceCmd) {
        if (!sourceCmd) return ""
        var reg = main.activeJobsRegistry[sourceCmd]
        if (reg && (reg.repo === "apt" || reg.repo === "snap" || reg.repo === "flatpak" || reg.repo === "fwupd")) {
            return reg.repo
        }
        if (updater.lastListArchCmd !== "" && sourceCmd === updater.lastListArchCmd) {
            return "apt"
        }
        if (updater.lastListSnapCmd !== "" && sourceCmd === updater.lastListSnapCmd) {
            return "snap"
        }
        if (updater.lastListFlatpakCmd !== "" && sourceCmd === updater.lastListFlatpakCmd) {
            return "flatpak"
        }
        if (updater.lastListFwupdCmd !== "" && sourceCmd === updater.lastListFwupdCmd) {
            return "fwupd"
        }
        return ""
    }

    function abortUpdate() {
        if (main.isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - aborting update operations", true)
        var mayContinue = false
        var units = []
        var pgidFiles = []
        var tempFiles = []
        var preservedDetached = ({})
        for (var k in main.activeJobsRegistry) {
            var entry = main.activeJobsRegistry[k]
            if (entry) {
                if (entry.role === "helper" && (entry.repo === "detached-terminal" || entry.repo === "release-upgrade")) {
                    preservedDetached[k] = entry
                    continue
                }
                if (entry.role === "update" && entry.silent && (entry.adopted || entry.repo !== "flatpak")) {
                    mayContinue = true
                }
                if (entry.unitName && units.indexOf(entry.unitName) === -1) {
                    units.push(entry.unitName)
                }
                if (entry.pgidFile && pgidFiles.indexOf(entry.pgidFile) === -1) {
                    pgidFiles.push(entry.pgidFile)
                }
                if (entry.logFile && tempFiles.indexOf(entry.logFile) === -1) {
                    tempFiles.push(entry.logFile)
                }
                if (entry.rcFile && tempFiles.indexOf(entry.rcFile) === -1) {
                    tempFiles.push(entry.rcFile)
                }
            }
        }
        const sources = [].concat(cmd.connectedSources)
        for (let i = 0; i < sources.length; i++) {
            if (preservedDetached[sources[i]]) continue
            cmd.disconnectSource(sources[i])
        }
        main.isUpdatingAll = false
        main.updatingRepos = { "apt": false, "snap": false, "flatpak": false }
        main.updatingPackages = ({})
        main.activeUpdateJobs = ({})
        main.activeJobsRegistry = preservedDetached
        main.silentUpdateLongRunning = false
        main.dismissedLongRunningMsg = false
        main.connectivityProbePending = false
        main.providerProbePending = { "snap": false, "flatpak": false, "fwupd": false }
        main.countAllSnapArmed = false
        main.countAllFlatpakArmed = false
        main.countAllFwupdArmed = false
        main.anyCheckSucceededThisCycle = false
        main.updateAggregateStates()
        main.activeJobSources = ({})
        main.activeCheckSources = ({})
        main.activeJobs = 0
        main.activeCheckJobs = 0
        main.isChecking = false
        main.clearPendingRetries()
        cmd.isUpdating(false)
        cmd.checkingStatus(false)
        if (units.length > 0) {
            var stopParts = []
            for (var u = 0; u < units.length; u++) {
                stopParts.push("'" + CmdBuilder.bashEscape(units[u] + ".scope") + "'")
            }
            var stopCmd = "systemctl --user stop --no-block " + stopParts.join(" ") + " 2>/dev/null || true"
            execTaggedJob(stopCmd, "helper", "scope-stop")
        }
        if (pgidFiles.length > 0) {
            var killPgidCmd = CmdBuilder.buildSafeKillPgidAndRemoveCmd(pgidFiles)
            if (killPgidCmd) execTaggedJob(killPgidCmd, "helper", "pgid-stop")
        }
        for (var tf = 0; tf < tempFiles.length; tf++) {
            execTaggedJob(CmdBuilder.buildSafeRemoveCmd(tempFiles[tf]), "helper", "abort-clean")
        }
        updater.checkLock()
        recheckTimer.restart()
        sendNotify(i18n("Update Aborted"), mayContinue
            ? i18n("Update tracking was cancelled. A system package operation that has already started may still finish.")
            : i18n("Update operation was cancelled."), "dialog-warning", "normal")
    }

    function hasPendingProviderProbes() {
        return Boolean(main.providerProbePending.snap || main.providerProbePending.flatpak || main.providerProbePending.fwupd)
    }

    function isRepoCheckFailed(repo) {
        if (!repo || !main.checkErrors) return false
        return Boolean(main.checkErrors[repo])
    }

    function hasAnyRepoCheckError() {
        return Boolean(main.isRepoCheckFailed("apt") ||
            (main.enableSnapUpdates && main.hasSnap && main.isRepoCheckFailed("snap")) ||
            (main.enableFlatpakUpdates && main.hasFlatpak && main.isRepoCheckFailed("flatpak")) ||
            (main.enableFwupdUpdates && main.hasFwupd && main.isRepoCheckFailed("fwupd")))
    }

    function allEnabledReposCheckFailed() {
        if (main.connectivityError) return true
        if (!main.isRepoCheckFailed("apt")) return false
        if (main.enableSnapUpdates && main.hasSnap && !main.isRepoCheckFailed("snap")) return false
        if (main.enableFlatpakUpdates && main.hasFlatpak && !main.isRepoCheckFailed("flatpak")) return false
        if (main.enableFwupdUpdates && main.hasFwupd && !main.isRepoCheckFailed("fwupd")) return false
        return true
    }

    function maybeFinalizeCheckCycle() {
        if (!main.isChecking || main.activeCheckJobs > 0 || main.hasPendingProviderProbes()) return
        watchdogTimer.stop()
        cmd.isUpdating(false)
        main.isChecking = false
        main.finishedCheckErrors = main.checkErrors
        cmd.checkingStatus(false)
        updater.checkLock()
        if (!main.isRetrying && !main.connectivityProbePending &&
            !main.isInstalling && !main.isOnUpdate &&
            !main.lastCheckOffline) {
            const anyCheckErr = Boolean(main.hasAnyRepoCheckError() || main.connectivityError)
            const hasVerifiedSuccess = !anyCheckErr || (main.anyCheckSucceededThisCycle && !main.allEnabledReposCheckFailed())
            if (hasVerifiedSuccess) {
                main.saveCache()
                notifyDebounceTimer.restart()
            } else if (!main.connectivityError && main.lastCheckIso) {
                main.writeCachePayload(main.lastCheckIso)
            }
            main.anyCheckSucceededThisCycle = false
        } else if (!main.isRetrying && !main.connectivityProbePending) {
            main.anyCheckSucceededThisCycle = false
        }
        Qt.callLater(main.runPendingAutoCheck)
    }

    property bool isInitialized: false
    property var activeJobsRegistry: ({})
    property var activeJobSources: ({})
    property var activeCheckSources: ({})
    property int activeJobs: 0
    property int activeCheckJobs: 0
    property var providerProbePending: ({ "snap": false, "flatpak": false, "fwupd": false })
    property bool connectivityProbePending: false
    property bool countAllSnapArmed: false
    property bool countAllFlatpakArmed: false
    property bool countAllFwupdArmed: false

    function execTaggedJob(cmdStr, role, repo, extra) {
        if (!cmdStr) return
        var reg = Object.assign({}, main.activeJobsRegistry)
        reg[cmdStr] = {
            role: role || "check",
            repo: repo || "",
            targetRepo: (extra && extra.targetRepo) ? extra.targetRepo : "",
            stderrDetail: (extra && extra.stderrDetail) ? String(extra.stderrDetail) : "",
            jobSource: (extra && extra.jobSource) ? String(extra.jobSource) : "",
            silent: false,
            unitName: "",
            pgidFile: "",
            logFile: "",
            rcFile: (extra && extra.rcFile) ? String(extra.rcFile) : "",
            job: (extra && extra.job) ? extra.job : null,
            outerExitCode: (extra && extra.outerExitCode) ? extra.outerExitCode : 0
        }
        main.activeJobsRegistry = reg
        cmd.exec(cmdStr)
    }

    function trackJobConnected(source, isCheckJob) {
        if (!source) return
        if (!main.activeJobSources[source]) {
            var jobs = Object.assign({}, main.activeJobSources)
            jobs[source] = true
            main.activeJobSources = jobs
            main.activeJobs = Object.keys(jobs).length
        }
        if (isCheckJob && !main.activeCheckSources[source]) {
            var checks = Object.assign({}, main.activeCheckSources)
            checks[source] = true
            main.activeCheckSources = checks
            main.activeCheckJobs = Object.keys(checks).length
        }
    }

    function trackJobFinished(source) {
        if (!source) return
        if (main.activeJobSources[source]) {
            var jobs = Object.assign({}, main.activeJobSources)
            delete jobs[source]
            main.activeJobSources = jobs
            main.activeJobs = Object.keys(jobs).length
        }
        if (main.activeCheckSources[source]) {
            var checks = Object.assign({}, main.activeCheckSources)
            delete checks[source]
            main.activeCheckSources = checks
            main.activeCheckJobs = Object.keys(checks).length
        }
    }

    property string tApt: "0"
    property string tSnap: "0"
    property string tFlatpak: "0"
    property string tFwupd: "0"
    property string listSnap: ""
    property string listFlatpak: ""
    property string listApt: ""
    property string listFwupd: ""
    property bool rebootRequired: false
    property bool previousRebootRequired: false
    property bool releaseUpgradeAvailable: false
    property string releaseUpgradeVersion: ""
    property string lastNotifiedReleaseUpgradeVersion: ""
    readonly property bool lastNotifiedReleaseUpgrade: lastNotifiedReleaseUpgradeVersion !== ""

    property bool hasSnapRuntime: plasmoid.configuration.hasSnap
    property bool hasFlatpakRuntime: plasmoid.configuration.hasFlatpak
    property bool hasFwupdRuntime: plasmoid.configuration.hasFwupd
    property bool hasNalaRuntime: plasmoid.configuration.hasNala
    readonly property bool hasSnap: hasSnapRuntime
    readonly property bool hasFlatpak: hasFlatpakRuntime
    readonly property bool hasFwupd: hasFwupdRuntime
    readonly property bool hasNala: hasNalaRuntime
    property bool enableSnapUpdates: plasmoid.configuration.enableSnapUpdates
    property bool enableFlatpakUpdates: plasmoid.configuration.enableFlatpakUpdates
    property bool enableFwupdUpdates: plasmoid.configuration.enableFwupdUpdates

    function setProviderAvailability(provider, val) {
        var b = Boolean(val)
        if (provider === "snap") main.hasSnapRuntime = b
        else if (provider === "flatpak") main.hasFlatpakRuntime = b
        else if (provider === "fwupd") main.hasFwupdRuntime = b
        else if (provider === "nala") main.hasNalaRuntime = b
    }

    onEnableSnapUpdatesChanged: {
        if (!main.isInitialized) return
        if (!enableSnapUpdates) {
            main.tSnap = "0"
            main.listSnap = ""
            main.setCheckError("snap", false)
            cmd.totalSnap("0")
        } else if (main.isBusy) {
            main.pendingAutoCheck = true
        } else if (main.hasSnap) {
            updater.countSnap()
        }
    }

    onEnableFlatpakUpdatesChanged: {
        if (!main.isInitialized) return
        if (!enableFlatpakUpdates) {
            main.tFlatpak = "0"
            main.listFlatpak = ""
            main.setCheckError("flatpak", false)
            cmd.totalFlatpak("0")
        } else if (main.isBusy) {
            main.pendingAutoCheck = true
        } else if (main.hasFlatpak) {
            updater.countFlatpak()
        }
    }

    onEnableFwupdUpdatesChanged: {
        if (!main.isInitialized) return
        if (!enableFwupdUpdates) {
            main.tFwupd = "0"
            main.listFwupd = ""
            main.setCheckError("fwupd", false)
            cmd.totalFwupd("0")
        } else if (main.isBusy) {
            main.pendingAutoCheck = true
        } else if (main.hasFwupd) {
            updater.countFwupd()
        }
    }

    property int startupCheckMode: plasmoid.configuration.startupCheckMode !== undefined ? plasmoid.configuration.startupCheckMode : 2
    property int startupDelaySeconds: plasmoid.configuration.startupDelaySeconds !== undefined ? plasmoid.configuration.startupDelaySeconds : 30
    property string lastCheckTime: ""
    property bool hasCheckedOnce: false
    property bool hasScannedThisSession: false
    readonly property bool isStartupDelaying: startupDelayTimer.running
    readonly property alias startupDelayTimer: startupDelayTimer
    readonly property bool isRetrying: retryTimer.running || retryTimer.pendingJobs.length > 0
    property int previousTotal: -1
    property int lastNotifiedTotal: 0
    property bool lastNotifiedHasSecurity: false
    property var retryCounts: ({})
    // A full check that could not start yet. Only refreshAll() clears it, once a check has really started.
    property bool pendingAutoCheck: false
    property bool pendingIgnoresPopup: false
    property double startedMs: 0
    property double lastCheckAttemptMs: 0
    property double lastGoodCheckMs: 0
    property double deferredSinceMs: 0
    property bool isPrewarmed: false
    property var updatingRepos: ({ "apt": false, "snap": false, "flatpak": false })
    property var updatingPackages: ({})
    property bool isUpdatingAll: false
    property var activeUpdateJobs: ({})

    function isRepoBusy(repo) {
        if (!repo) return false
        if (main.isUpdatingAll) return true
        if (Boolean(main.updatingRepos[repo])) return true
        for (let key in main.updatingPackages) {
            if (main.updatingPackages[key] && key.startsWith(repo + ":")) {
                return true
            }
        }
        return false
    }

    function isPackageBusy(repo, name, appId) {
        if (!repo) return false
        if (main.isUpdatingAll) return true
        if (Boolean(main.updatingRepos[repo])) return true
        const key1 = repo + ":" + (name || "")
        const key2 = appId ? (repo + ":" + appId) : ""
        return Boolean((key1 && main.updatingPackages[key1]) || (key2 && main.updatingPackages[key2]))
    }

    function canUpdate(repo) {
        if (!repo || repo === "fwupd") return false
        if (main.isChecking || main.isUpdatingAll) return false
        if (main.lastCheckOffline || main.connectivityError) return false
        if (main.isRepoCheckFailed(repo)) return false
        if (isRepoBusy(repo)) return false
        if (repo === "apt" && main.isPkgManagerBusy) return false
        return true
    }

    function canUpdatePackage(repo, name, appId) {
        return canUpdate(repo)
    }

    function canUpdateAll() {
        if (main.isChecking) return false
        if (main.lastCheckOffline || main.connectivityError) return false
        if (!main.hasHealthyInstallableUpdate()) return false
        if (main.isUpdatingAll || main.isInstalling || main.isOnUpdate) return false
        if (main.isPkgManagerBusy && !main.isRepoCheckFailed("apt") && (parseInt(main.tApt, 10) || 0) > 0) return false
        return true
    }

    function setRepoUpdating(repo, isUpdating) {
        var copy = Object.assign({}, main.updatingRepos)
        copy[repo] = isUpdating
        main.updatingRepos = copy
        main.updateAggregateStates()
    }

    function setPackageUpdating(repo, name, appId, isUpdating) {
        var copy = Object.assign({}, main.updatingPackages)
        var key1 = repo + ":" + (name || "")
        var key2 = appId ? (repo + ":" + appId) : ""
        if (isUpdating) {
            if (key1) copy[key1] = true
            if (key2) copy[key2] = true
        } else {
            if (key1) delete copy[key1]
            if (key2) delete copy[key2]
        }
        main.updatingPackages = copy
        main.updateAggregateStates()
    }

    function updateAggregateStates() {
        var hasRepo = Boolean(main.updatingRepos["apt"] || main.updatingRepos["snap"] || main.updatingRepos["flatpak"])
        var hasPkg = Object.keys(main.updatingPackages).length > 0
        var busy = main.isUpdatingAll || hasRepo || hasPkg
        var anySilent = false
        var anyTerminal = false
        var anyRcPoll = false
        for (var k in main.activeUpdateJobs) {
            var jobEntry = main.activeUpdateJobs[k]
            if (jobEntry) {
                if (jobEntry.silent) {
                    anySilent = true
                } else {
                    anyTerminal = true
                    if (jobEntry.rcFile && jobEntry.pollRc) {
                        anyRcPoll = true
                    }
                }
                // After a restart it is not known what a cancel would interrupt, so it asks first like a terminal does.
                if (jobEntry.adopted) anyTerminal = true
            }
        }
        main.hasActiveSilentUpdate = busy && anySilent
        main.hasActiveTerminalUpdate = busy && anyTerminal
        main.hasPendingRcPollJobs = busy && anyRcPoll
        main.isInstalling = busy
        main.isOnUpdate = busy
        cmd.updateRunning(busy)
    }

    function triggerPostUpdateRefresh(job) {
        var jobType = (job && job.type) ? job.type : "all"
        var jobRepo = (job && job.repo) ? job.repo : null
        if (jobType === "all") {
            // Several updates can be found again after a restart; the last one to end releases the sources.
            if (!main.hasAdoptedJobs) {
                main.isUpdatingAll = false
                main.updatingRepos = { "apt": false, "snap": false, "flatpak": false }
                main.updateAggregateStates()
                main.requestCheck()
            }
        } else if (jobType === "group" || jobType === "single") {
            if (jobType === "group") {
                main.setRepoUpdating(jobRepo, false)
            } else {
                main.setPackageUpdating(jobRepo, job.name, job.appId, false)
            }
            if (jobRepo === "apt") {
                updater.checkLock()
                updater.countArch()
                updater.checkReboot()
                checker.execProbe(checker.aptIndexProbeCmd, "apt-index")
            } else if (jobRepo === "snap") updater.countSnap()
            else if (jobRepo === "flatpak") updater.countFlatpak()
        }
        main.updateAggregateStates()
    }

    function registerUpdateJob(sourceCmd, type, repo, name, appId, branch, extra) {
        if (!sourceCmd) return
        var info = {
            role: "update",
            type: type,
            repo: repo,
            name: name || "",
            appId: appId || "",
            branch: branch || "",
            silent: Boolean(extra && extra.silent),
            unitName: (extra && extra.unitName) ? extra.unitName : "",
            pgidFile: (extra && extra.pgidFile) ? extra.pgidFile : "",
            logFile: (extra && extra.logFile) ? extra.logFile : "",
            rcFile: (extra && extra.rcFile) ? extra.rcFile : "",
            pollRc: Boolean(extra && extra.pollRc),
            targetedRepos: (extra && Array.isArray(extra.targetedRepos)) ? extra.targetedRepos : [],
            skippedRepos: (extra && Array.isArray(extra.skippedRepos)) ? extra.skippedRepos : [],
            adopted: Boolean(extra && extra.adopted)
        }
        var jobs = Object.assign({}, main.activeUpdateJobs)
        jobs[sourceCmd] = info
        main.activeUpdateJobs = jobs

        var reg = Object.assign({}, main.activeJobsRegistry)
        reg[sourceCmd] = info
        main.activeJobsRegistry = reg

        if (type === "all") {
            main.isUpdatingAll = true
            main.setRepoUpdating("apt", true)
            main.setRepoUpdating("snap", true)
            main.setRepoUpdating("flatpak", true)
        } else if (type === "group") {
            main.setRepoUpdating(repo, true)
        } else if (type === "single") {
            main.setPackageUpdating(repo, name, appId, true)
        }
    }

    // Updates run in their own systemd scope and outlive plasmashell. After a restart they are tracked again until the
    // scope ends, so the widget neither offers a second update nor hides that one is running.
    readonly property string adoptScanCmd: "systemctl --user list-units --plain --no-legend --state=active,activating,deactivating 'aptupdate-job-*.scope' 2>/dev/null"

    function syncAdoptedJobs(unitList, adoptNew) {
        const alive = String(unitList).split("\n").map(function (l) { return l.trim().split(/\s+/)[0].replace(/\.scope$/, "") })
        if (adoptNew) {
            for (const unit of alive) {
                const match = unit.match(/^aptupdate-job-(silent|term)-(.+)$/)
                if (!match || !match[2].startsWith(main.instanceId + "_")) continue
                main.registerUpdateJob("adopted:" + unit, "all", null, "", "", "", {
                    silent: match[1] === "silent",
                    unitName: unit,
                    rcFile: (match[1] === "term" && main.logDir) ? (main.logDir + "/aptupdate_rc_" + match[2]) : "",
                    adopted: true
                })
            }
            return
        }
        for (const key in main.activeUpdateJobs) {
            const job = main.activeUpdateJobs[key]
            if (!job.adopted || alive.indexOf(job.unitName) !== -1) continue
            const jobs = Object.assign({}, main.activeUpdateJobs)
            delete jobs[key]
            main.activeUpdateJobs = jobs
            const reg = Object.assign({}, main.activeJobsRegistry)
            delete reg[key]
            main.activeJobsRegistry = reg
            if (job.rcFile) {
                execTaggedJob(CmdBuilder.buildSafeReadAndRemoveCmd(job.rcFile, "final"), "helper", "term-rc-read", { job: job })
            } else if (job.silent && main.logDir) {
                const nonce = job.unitName.replace("aptupdate-job-silent-", "")
                execTaggedJob(CmdBuilder.buildReadJobLogCmd(main.logDir, nonce), "helper", "adopted-log-read")
            }
            main.triggerPostUpdateRefresh(job)
        }
    }

    function isHelperCommand(source) {
        if (!source) return true
        var reg = main.activeJobsRegistry[source]
        if (reg && (reg.role === "helper" || reg.role === "probe")) return true
        if (reg && (reg.role === "check" || reg.role === "update")) return false
        if (source.indexOf("lock-frontend") !== -1) return true
        if (source.indexOf("do-release-upgrade") !== -1) return true
        if (source.indexOf("plasma-discover --mode update") !== -1) return true
        if (source.indexOf("fwupdmgr refresh") !== -1) return true
        if (source.indexOf("org.kde.LogoutPrompt") !== -1) return true
        if (source.indexOf("org.freedesktop.Notifications") !== -1) return true
        if (source.indexOf("systemctl --user stop") !== -1) return true
        if (source.startsWith("command -v ")) return true
        if (source.startsWith("notify-send ")) return true
        if (source.startsWith("kdialog ")) return true
        if (source.startsWith("test -f /var/run/reboot-required")) return true
        if (source.startsWith("test -s /var/lib/ubuntu-release-upgrader")) return true
        return false
    }

    function jobTargets(job) {
        if (!job) return []
        if (job.type === "all") return job.targetedRepos || []
        return job.repo ? [job.repo] : []
    }

    function clearJobErrors(job) {
        if (job.type === "all") main.genericUpdateErrorMessage = ""
        main.setUpdateErrorState(false, "", main.jobTargets(job))
    }

    // exitCode is the update command's own exit code, read from the job's rc file.
    function applyTerminalResult(job, exitCode) {
        if (exitCode === 0) {
            main.clearJobErrors(job)
            return
        }
        const targets = main.jobTargets(job)
        const failed = CmdBuilder.failedReposFromExitCode(exitCode, targets)
        // apt and sudo exit with 1 when the user answers "no" or gives no password; apt's own errors are 100.
        const declined = exitCode === 1 && targets.length === 1 && targets[0] === "apt"
        const msg = (targets.length > 1 && failed.length > 0)
            ? i18n("Update failed for: %1", CmdBuilder.repoDisplayNames(failed))
            : (declined ? i18n("The update was declined or did not start (exit code %1).", exitCode) : i18n("Update failed with exit code %1.", exitCode))
        main.setUpdateErrorState(true, msg, failed)
        sendNotify(declined ? i18n("Update Not Completed") : i18n("Update Failed"), msg, declined ? "dialog-warning" : "dialog-error", declined ? "normal" : "critical")
    }

    // The terminal closed without leaving a result, for example because its window was closed mid-update.
    function applyMissingTerminalResult(job, terminalExitCode) {
        const targets = main.jobTargets(job)
        let msg = ""
        if (job.pollRc && job.rcFile) {
            msg = i18n("Could not read terminal update exit status.")
        } else if (terminalExitCode !== 0) {
            msg = i18n("Update failed with exit code %1.", terminalExitCode)
        } else {
            // Some terminals hand the window to a running process and exit at once, so this is neither success nor failure.
            if (main.isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - terminal closed without an update result", true)
            return
        }
        main.setUpdateErrorState(true, msg, targets.length === 1 ? targets : [])
        sendNotify(i18n("Update Failed"), msg, "dialog-error", "critical")
    }

    function handleSilentUpdateError(output, failedReposHint, stderrFallback, targetedRepos) {
        var classified = CmdBuilder.classifySilentLog(output)
        if (classified.status === "cancelled") {
            if (main.isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - update cancelled by user", false)
            main.setUpdateErrorState(false, "", (failedReposHint && failedReposHint.length > 0) ? failedReposHint : undefined)
            return
        }

        var detail = classified.detail || CmdBuilder.sanitizeStderrSummary(stderrFallback || "")

        if (classified.status === "pkexec_failed") {
            var pkMsg = i18n("Authorization or elevation helper failed (pkexec exit code %1).", classified.code)
            // pkexec only runs APT and Snap; Flatpak failed only if the log says so.
            var pkTargets = (targetedRepos && targetedRepos.length > 0) ? targetedRepos : (failedReposHint || [])
            var pkRepos = ["apt", "snap", "flatpak"].filter(function (repo) {
                var logged = classified.failedRepos.some(function (name) { return name.toLowerCase() === repo })
                return logged || (repo !== "flatpak" && pkTargets.indexOf(repo) !== -1)
            })
            if (pkRepos.length > 0) {
                pkMsg += "\n" + i18n("Update failed for: %1", CmdBuilder.repoDisplayNames(pkRepos))
            }
            if (detail) {
                pkMsg += "\n" + detail
            }
            main.setUpdateErrorState(true, pkMsg, pkRepos)
            if (main.isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - " + pkMsg, true)
            sendNotify(i18n("Update Failed"), pkMsg, "dialog-error", "critical")
            return
        }

        var failed = classified.failedRepos
        if (failed.length === 0 && failedReposHint && failedReposHint.length > 0) {
            failed = failedReposHint
        }
        var msg = (failed.length > 0)
            ? i18n("Update failed for: %1", failed.join(", "))
            : i18n("An error occurred during the background update.")
        if (detail) {
            msg += "\n" + detail
        }

        main.setUpdateErrorState(true, msg, failed)
        if (main.isOnDebug) {
            debug.log("APTUPDATE - " + plasmoid.id + " - silent update error details: " + (failed.length > 0 ? failed.join(", ") : classified.raw || "unknown error") + (detail ? " | " + detail : ""), true)
        }
        sendNotify(i18n("Update Failed"), msg, "dialog-error", "critical")
    }

    property var finishedCheckErrors: ({})
    property string pendingCacheWriteJson: ""
    property bool cacheWriting: false
    property var cacheWriteQueue: []
    property string cacheWriteStageFile: ""
    property int cacheWriteSeq: 0

    function formatLastCheckDisplay(isoStr, nowDate) {
        const parsedDate = CmdBuilder.parseIsoDate(isoStr)
        if (!parsedDate) {
            return String(isoStr || "")
        }
        const refDate = (nowDate instanceof Date && !isNaN(nowDate.getTime())) ? nowDate : new Date()
        const dayDiff = CmdBuilder.localCalendarDayDiff(parsedDate, refDate)
        const locale = Qt.locale()
        const timeStr = parsedDate.toLocaleTimeString(locale, Locale.ShortFormat)
        if (dayDiff === 0) {
            return i18n("Today %1", timeStr)
        }
        if (dayDiff === 1) {
            return i18n("Yesterday %1", timeStr)
        }
        return parsedDate.toLocaleString(locale, Locale.ShortFormat)
    }

    function refreshLastCheckTime(nowDate) {
        if (!main.lastCheckIso) return
        main.lastCheckTime = main.formatLastCheckDisplay(main.lastCheckIso, nowDate)
    }

    function applyLoadedCache(rawJson) {
        var text = String(rawJson || "").trim()
        if (!text) return
        try {
            var data = JSON.parse(text)
            if (!data || typeof data !== "object") return
            if (!main.lastNotifiedReleaseUpgradeVersion && typeof data.lastNotifiedReleaseUpgradeVersion === "string") {
                main.lastNotifiedReleaseUpgradeVersion = data.lastNotifiedReleaseUpgradeVersion
            }
            if (main.hasScannedThisSession || main.isChecking) return
            var snapEnabled = Boolean(plasmoid.configuration.enableSnapUpdates && main.hasSnap)
            var flatpakEnabled = Boolean(plasmoid.configuration.enableFlatpakUpdates && main.hasFlatpak)
            var fwupdEnabled = Boolean(plasmoid.configuration.enableFwupdUpdates && main.hasFwupd)

            main.tApt = (data.tApt !== undefined && /^\d+$/.test(String(data.tApt))) ? String(data.tApt) : "0"
            main.tSnap = (snapEnabled && data.tSnap !== undefined && /^\d+$/.test(String(data.tSnap))) ? String(data.tSnap) : "0"
            main.tFlatpak = (flatpakEnabled && data.tFlatpak !== undefined && /^\d+$/.test(String(data.tFlatpak))) ? String(data.tFlatpak) : "0"
            main.tFwupd = (fwupdEnabled && data.tFwupd !== undefined && /^\d+$/.test(String(data.tFwupd))) ? String(data.tFwupd) : "0"
            main.listApt = String(data.listApt || "")
            main.listSnap = snapEnabled ? String(data.listSnap || "") : ""
            main.listFlatpak = flatpakEnabled ? String(data.listFlatpak || "") : ""
            main.listFwupd = fwupdEnabled ? String(data.listFwupd || "") : ""
            var rawIso = String(data.lastCheckIso || "")
            main.lastCheckIso = CmdBuilder.parseIsoDate(rawIso) ? rawIso : ""
            main.lastCheckOffline = Boolean(data.lastCheckOffline)
            if (main.lastCheckIso) {
                main.refreshLastCheckTime()
                main.hasCheckedOnce = !main.lastCheckOffline
                // lastCheckIso also moves when a single source is checked again, for example after its update.
                main.lastCheckAttemptMs = Number(data.lastFullCheckMs) || new Date(main.lastCheckIso).getTime()
                main.lastGoodCheckMs = main.lastCheckAttemptMs
            }
            for (const repo in (data.checkErrors || {})) {
                if (data.checkErrors[repo] === true) {
                    main.setCheckError(repo, true, i18n("Update check failed for this source. Refresh to retry."))
                }
            }
            main.finishedCheckErrors = main.checkErrors
            if (main.startupCheckMode !== 1 && main.startupCheckMode !== 2) {
                const cachedTotal = (parseInt(main.tApt, 10) || 0) +
                    (snapEnabled ? (parseInt(main.tSnap, 10) || 0) : 0) +
                    (flatpakEnabled ? (parseInt(main.tFlatpak, 10) || 0) : 0) +
                    (fwupdEnabled ? (parseInt(main.tFwupd, 10) || 0) : 0)
                main.previousTotal = cachedTotal
            }
            cmd.totalApt(main.tApt)
            cmd.totalSnap(main.tSnap)
            cmd.totalFlatpak(main.tFlatpak)
            cmd.totalFwupd(main.tFwupd)
        } catch (e) {
            if (main.isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - ignoring invalid cache.json: " + e, true)
        }
    }

    property bool initialCacheLoadComplete: false
    property bool deferredStartupRefresh: false

    Timer {
        id: startupCacheFallbackTimer
        interval: 1500
        repeat: false
        running: false
        onTriggered: main.finishInitialCacheLoad()
    }

    function finishInitialCacheLoad() {
        startupCacheFallbackTimer.stop()
        main.initialCacheLoadComplete = true
        if (main.deferredStartupRefresh) {
            main.deferredStartupRefresh = false
            main.refreshAll()
        }
    }

    function loadCache() {
        if (!main.cacheFilePath) {
            main.finishInitialCacheLoad()
            return
        }
        var readCmd = CmdBuilder.buildCacheReadCmd(main.cacheFilePath, main.cacheDir + "/cache.json")
        cacheSource.pendingOps[readCmd] = "read"
        cacheSource.connectSource(readCmd)
    }

    function dispatchNextCacheWriteStep() {
        if (!main.cacheWriteQueue || main.cacheWriteQueue.length === 0) {
            main.cacheWriting = false
            main.cacheWriteStageFile = ""
            if (main.pendingCacheWriteJson) {
                main.flushCacheWrite()
            }
            return
        }
        var nextCmd = main.cacheWriteQueue[0]
        main.cacheWriteQueue = main.cacheWriteQueue.slice(1)
        main.cacheWriting = true
        cacheSource.pendingOps[nextCmd] = "write"
        cacheSource.connectSource(nextCmd)
    }

    function flushCacheWrite() {
        if (main.cacheWriting || !main.pendingCacheWriteJson) return
        if (!main.cacheDir || !main.cacheFilePath) {
            main.pendingCacheWriteJson = ""
            return
        }
        var payloadJson = main.pendingCacheWriteJson
        main.pendingCacheWriteJson = ""
        main.cacheWriteSeq += 1
        var plan = CmdBuilder.buildCacheWriteCommands(
            main.cacheDir,
            main.cacheFilePath,
            payloadJson,
            main.instanceId + "_" + String(main.cacheWriteSeq) + "_" + String(Date.now())
        )
        if (!plan.commands || plan.commands.length === 0) return
        main.cacheWriteStageFile = plan.stageFile || ""
        main.cacheWriteQueue = plan.commands
        main.dispatchNextCacheWriteStep()
    }

    // Called with the previous check time when every source failed: that stores the failure and leaves the rest as it was.
    // Without a previous time nothing is known, perhaps because the cache could not be read yet, so it must not be called.
    function writeCachePayload(isoStr) {
        const snapEnabled = Boolean(main.enableSnapUpdates && main.hasSnap)
        const flatpakEnabled = Boolean(main.enableFlatpakUpdates && main.hasFlatpak)
        const fwupdEnabled = Boolean(main.enableFwupdUpdates && main.hasFwupd)
        var payload = {
            tApt: main.tApt,
            tSnap: snapEnabled ? main.tSnap : "0",
            tFlatpak: flatpakEnabled ? main.tFlatpak : "0",
            tFwupd: fwupdEnabled ? main.tFwupd : "0",
            listApt: main.listApt || "",
            listSnap: snapEnabled ? (main.listSnap || "") : "",
            listFlatpak: flatpakEnabled ? (main.listFlatpak || "") : "",
            listFwupd: fwupdEnabled ? (main.listFwupd || "") : "",
            lastCheckIso: String(isoStr || ""),
            lastCheckOffline: Boolean(main.lastCheckOffline),
            lastFullCheckMs: main.lastGoodCheckMs,
            // A running check has already cleared the errors of the previous one.
            checkErrors: main.isChecking ? main.finishedCheckErrors : main.checkErrors,
            lastNotifiedReleaseUpgradeVersion: main.lastNotifiedReleaseUpgradeVersion || ""
        }
        main.pendingCacheWriteJson = JSON.stringify(payload)
        flushCacheWrite()
    }

    function saveCache() {
        if (main.lastCheckOffline || !updater.isConnected) {
            return
        }
        const now = new Date()
        const isoStr = now.toISOString()

        main.lastCheckIso = isoStr
        main.lastGoodCheckMs = main.lastCheckAttemptMs
        main.refreshLastCheckTime(now)
        main.hasCheckedOnce = true
        main.hasScannedThisSession = true
        main.writeCachePayload(isoStr)
    }

    Plasma5Support.DataSource {
        id: cacheSource
        engine: "executable"
        connectedSources: []
        property var pendingOps: ({})
        onNewData: (sourceName, data) => {
            if (!data || data["exit code"] === undefined) return
            var op = pendingOps[sourceName] || ""
            delete pendingOps[sourceName]
            var exitCode = data["exit code"]
            var stdout = data["stdout"] || ""
            var stderr = data["stderr"] || ""
            disconnectSource(sourceName)
            if (op === "read") {
                if (exitCode === 0 && stdout) {
                    main.applyLoadedCache(stdout)
                } else if (exitCode !== 0 && main.isOnDebug) {
                    debug.log("APTUPDATE - " + plasmoid.id + " - cache.json read failed (exit " + exitCode + "): " + CmdBuilder.sanitizeStderrSummary(stderr), true)
                }
                main.finishInitialCacheLoad()
            } else if (op === "write") {
                if (exitCode !== 0) {
                    var writeErrDetail = CmdBuilder.sanitizeStderrSummary(stderr)
                    console.warn("APTUPDATE cache.json write failed (exit " + exitCode + ")" + (writeErrDetail ? (": " + writeErrDetail) : ""))
                    if (main.isOnDebug) {
                        debug.log("APTUPDATE - " + plasmoid.id + " - cache.json write failed (exit " + exitCode + ")" + (writeErrDetail ? (": " + writeErrDetail) : ""), true)
                    }
                    var failedStage = main.cacheWriteStageFile
                    main.cacheWriteQueue = []
                    main.cacheWriteStageFile = ""
                    main.cacheWriting = false
                    if (failedStage) {
                        var cleanCmd = CmdBuilder.buildSafeRemoveCmd(failedStage)
                        cacheSource.pendingOps[cleanCmd] = "clean"
                        cacheSource.connectSource(cleanCmd)
                    }
                    if (main.pendingCacheWriteJson) {
                        main.flushCacheWrite()
                    }
                } else {
                    main.dispatchNextCacheWriteStep()
                }
            }
        }
    }

    function refreshAll(preserveUpdateErrors) {
        if (main.isInstalling || main.isOnUpdate || main.isChecking) {
            if (main.isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - refreshAll skipped, check or update currently in progress", false)
            return
        }
        if (preserveUpdateErrors) {
            main.clearCheckErrorsOnly()
        } else {
            main.clearRepoErrors()
        }
        main.anyCheckSucceededThisCycle = false
        main.lockBlockedUpdate = false
        main.pendingAutoCheck = false
        main.pendingIgnoresPopup = false
        main.deferredSinceMs = 0
        recheckTimer.stop()
        main.lockHeldByOther = false
        main.lastCheckAttemptMs = Date.now()
        main.clearPendingRetries()
        if (startupDelayTimer.running) {
            startupDelayTimer.stop()
        }
        main.providerProbePending = { "snap": true, "flatpak": true, "fwupd": true }
        main.connectivityProbePending = true
        main.countAllSnapArmed = true
        main.countAllFlatpakArmed = true
        main.countAllFwupdArmed = true
        updater.countAll()
    }

    function handleAptRefreshResult(exitCode, outStr, errStr) {
        const refreshed = exitCode === 0 && /^refreshed:/m.test(outStr)
        if (refreshed) checker.execProbe(checker.aptIndexProbeCmd, "apt-index")
        if (!main.isOnDebug) return
        let status = CmdBuilder.sanitizeStderrSummary(outStr, 1)
        if (exitCode === 124 || exitCode === 137) {
            status = /^started:/m.test(outStr)
                ? "timed out; PackageKit may still finish it in the background"
                : "timed out before PackageKit was asked"
        } else if (exitCode !== 0 || !status) {
            status = "failed: exit " + exitCode + " " + CmdBuilder.sanitizeStderrSummary(errStr)
        }
        debug.log("APTUPDATE - " + plasmoid.id + " - APT list refresh " + status, !refreshed && !status.startsWith("fresh:"))
    }

    readonly property double checkIntervalMs: {
        const unit = main.intervalUnitConfig === 1 ? 3600000 : (main.intervalUnitConfig === 2 ? 86400000 : 60000)
        return Math.max(60000, (main.intervalConfig || 30) * unit)
    }

    // Automatic checks wait for the startup delay. Without a startup check, an overdue one still waits 10 minutes.
    function isStartupHold(nowMs) {
        if (main.startupCheckMode === 1) return false
        const hold = main.startupCheckMode === 2 ? main.startupDelaySeconds * 1000 : Math.min(main.checkIntervalMs, 600000)
        return nowMs >= main.startedMs && nowMs < main.startedMs + hold
    }

    // Wall-clock time, so that suspended and powered-off hours count. A clock that was set back makes a check due.
    function isCheckDue(nowMs) {
        const elapsed = nowMs - main.lastCheckAttemptMs
        return !main.isStartupHold(nowMs) && (elapsed < 0 || elapsed >= main.checkIntervalMs)
    }

    // Packages or the network changed, so an open popup shows wrong data: unlike the periodic check, this one does not
    // wait until it is closed.
    function requestCheck() {
        if (main.isBusy) {
            main.pendingAutoCheck = true
            main.pendingIgnoresPopup = true
        } else {
            main.refreshAll(true)
        }
    }

    function runPendingAutoCheck() {
        if (main.pendingAutoCheck && (!main.popupOpen || main.pendingIgnoresPopup) && !main.isBusy && !main.isRetrying) main.refreshAll(true)
    }

    // An open popup defers the check so the list does not change under the user, but for one interval at most.
    function triggerAutoCheck() {
        if (main.popupOpen) {
            const nowMs = Date.now()
            if (main.deferredSinceMs === 0) main.deferredSinceMs = nowMs
            main.pendingAutoCheck = true
            if (Math.abs(nowMs - main.deferredSinceMs) < main.checkIntervalMs) {
                if (main.isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - popup is expanded, deferring auto-check", false)
                return
            }
        }
        if (main.isBusy) {
            main.pendingAutoCheck = true
        } else {
            main.refreshAll(true)
        }
    }

    function sendNotify(title, message, icon, urgency) {
        updater.sendNotify(title, message, icon, urgency)
    }

    // For news about the system, which every widget finds out by itself, unlike the result of an update it ran.
    // newsKey says what the news is about. The text is not enough: "1 update available" can be about another package.
    function announce(title, message, icon, urgency, newsKey) {
        updater.runCmd(CmdBuilder.buildSharedNotifyCmd(title, message, icon, urgency, main.logDir, main.instanceId, Qt.md5(newsKey)), "helper", "notify")
    }

    function pendingUpdatesKey() {
        const lists = { "apt": main.listApt, "snap": main.listSnap, "flatpak": main.listFlatpak, "fwupd": main.listFwupd }
        return Object.keys(lists).map(function (repo) {
            return repo + ":" + (main.isSourceEnabled(repo) && !main.isRepoCheckFailed(repo) ? lists[repo] : "")
        }).join("\n")
    }

    function checkNotification() {
        if (main.connectivityError || main.lastCheckOffline || main.allEnabledReposCheckFailed()) return
        const res = CmdBuilder.evaluateNotification({
            notifyOnUpdates: plasmoid.configuration.notifyOnUpdates,
            busy: (main.activeJobs > 0 || main.isChecking || main.isRetrying || main.isInstalling || main.isOnUpdate),
            expanded: main.popupOpen,
            failed: main.checkErrors,
            numApt: main.tApt,
            numSnap: main.tSnap,
            numFlatpak: main.tFlatpak,
            numFwupd: main.tFwupd,
            enableSnap: main.enableSnapUpdates,
            hasSnap: main.hasSnap,
            enableFlatpak: main.enableFlatpakUpdates,
            hasFlatpak: main.hasFlatpak,
            enableFwupd: main.enableFwupdUpdates,
            hasFwupd: main.hasFwupd,
            threshold: plasmoid.configuration.notificationThreshold !== undefined ? plasmoid.configuration.notificationThreshold : 1,
            previousTotal: main.previousTotal,
            lastNotifiedTotal: main.lastNotifiedTotal,
            lastNotifiedHasSecurity: main.lastNotifiedHasSecurity,
            notifyOnStartup: plasmoid.configuration.notifyOnStartup,
            listApt: main.listApt
        })

        if (res.action === "skip") return
        if (res.action === "expanded_suppress") {
            if (main.isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - popup is expanded, suppressing notification", false)
            return
        }
        if (res.action === "reset" || res.action === "below_threshold") {
            main.lastNotifiedTotal = res.lastNotifiedTotal
            main.lastNotifiedHasSecurity = res.lastNotifiedHasSecurity
            main.previousTotal = res.previousTotal
            return
        }

        if (res.shouldNotify) {
            const numApt = res.verified.apt
            const numSnap = res.verified.snap
            const numFlatpak = res.verified.flatpak
            const numFwupd = res.verified.fwupd
            const parts = []
            if (numApt > 0) parts.push(numApt + " APT")
            if (numSnap > 0) parts.push(numSnap + " Snap")
            if (numFlatpak > 0) parts.push(numFlatpak + " Flatpak")
            if (numFwupd > 0) parts.push(i18n("%1 Firmware", numFwupd))

            let msg = ""
            if (parts.length > 0) {
                const breakdown = parts.join(", ")
                msg = i18np("%1 update available: %2", "%1 updates available: %2", res.verified.total, breakdown)
            } else {
                msg = i18np("%1 update available", "%1 updates available", res.verified.total)
            }

            if (res.isCritical) {
                announce(i18n("Critical System Updates"), msg, "security-high", "critical", main.pendingUpdatesKey())
            } else {
                announce(i18n("System Updates"), msg, "system-software-update", "normal", main.pendingUpdatesKey())
            }
        }

        main.lastNotifiedTotal = res.lastNotifiedTotal
        main.lastNotifiedHasSecurity = res.lastNotifiedHasSecurity
        main.previousTotal = res.previousTotal
    }

    Timer {
        id: notifyDebounceTimer
        interval: 500
        repeat: false
        onTriggered: checkNotification()
    }

    Timer {
        id: retryTimer
        interval: 5000
        repeat: false
        property var pendingJobs: []
        onTriggered: {
            const queue = [].concat(pendingJobs)
            pendingJobs = []
            if (main.isInstalling || main.isOnUpdate) {
                for (let j = 0; j < queue.length; j++) {
                    if (queue[j]) {
                        if (queue[j].cmd) delete main.retryCounts[queue[j].cmd]
                        if (queue[j].repo) {
                            main.setCheckError(queue[j].repo, true, queue[j].errDetail || i18n("Update check interrupted by installation."))
                        }
                    }
                }
                return
            }
            for (let i = 0; i < queue.length; i++) {
                if (queue[i] && queue[i].cmd) {
                    main.execTaggedJob(queue[i].cmd, "check", queue[i].repo || "")
                }
            }
        }
    }

    Timer {
        id: busyPollTimer
        objectName: "busyPollTimer"
        interval: 5000
        repeat: true
        running: (main.isPkgManagerBusy || main.popupOpen) && !main.isBusy
        onTriggered: {
            updater.checkLock()
        }
    }

    // Packages may have changed outside the widget: a cancelled update went on, or another package manager finished.
    property bool lockHeldByOther: false
    Timer {
        id: recheckTimer
        objectName: "recheckTimer"
        interval: 5000
        onTriggered: main.requestCheck()
    }

    Timer {
        id: offlinePollTimer
        objectName: "offlinePollTimer"
        interval: 30000
        repeat: true
        running: (main.lastCheckOffline || main.connectivityError) && !main.isBusy
        // The suffix keeps this command apart from the check's own probe: jobs are tracked by their command text.
        onTriggered: main.execTaggedJob(updater.connectivityCmd + " # offline-poll", "helper", "offline-poll")
    }

    readonly property bool hasAdoptedJobs: Object.keys(main.activeUpdateJobs).some(function (key) { return main.activeUpdateJobs[key].adopted })
    Timer {
        objectName: "adoptedPollTimer"
        interval: 5000
        repeat: true
        running: main.hasAdoptedJobs
        onTriggered: main.execTaggedJob(main.adoptScanCmd, "helper", "adopt-poll")
    }

    Timer {
        id: watchdogTimer
        interval: 45000
        repeat: false
        running: main.isChecking
        onTriggered: {
            if (main.isChecking) {
                if (main.isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - watchdog timeout: clearing hung checking jobs", true)
                const sources = [].concat(cmd.connectedSources)
                let timedOutApt = false
                let timedOutSnap = false
                let timedOutFlatpak = false
                let timedOutFwupd = false
                let timedOutConnectivity = false
                let clearedCount = 0
                for (let i = 0; i < sources.length; i++) {
                    const src = sources[i]
                    const reg = main.activeJobsRegistry[src]
                    if (reg && reg.role === "check") {
                        if (reg.repo === "connectivity" || src === updater.connectivityCmd) timedOutConnectivity = true
                        else if (reg.repo === "snap") timedOutSnap = true
                        else if (reg.repo === "flatpak") timedOutFlatpak = true
                        else if (reg.repo === "fwupd") timedOutFwupd = true
                        else if (reg.repo === "apt" || reg.repo === "apt-refresh") timedOutApt = true
                        main.trackJobFinished(src)
                        cmd.disconnectSource(src)
                        clearedCount++
                    } else if (reg && reg.role === "probe" && (reg.repo === "provider-snap" || reg.repo === "provider-flatpak" || reg.repo === "provider-fwupd")) {
                        if (reg.repo === "provider-snap" && main.enableSnapUpdates) { timedOutSnap = true; clearedCount++ }
                        else if (reg.repo === "provider-flatpak" && main.enableFlatpakUpdates) { timedOutFlatpak = true; clearedCount++ }
                        else if (reg.repo === "provider-fwupd" && main.enableFwupdUpdates) { timedOutFwupd = true; clearedCount++ }
                        cmd.disconnectSource(src)
                    }
                }
                const hadSuccess = main.anyCheckSucceededThisCycle
                main.anyCheckSucceededThisCycle = false
                main.clearPendingRetries(true)
                main.activeCheckSources = ({})
                main.activeCheckJobs = 0
                main.connectivityProbePending = false
                main.providerProbePending = { "snap": false, "flatpak": false, "fwupd": false }
                main.countAllSnapArmed = false
                main.countAllFlatpakArmed = false
                main.countAllFwupdArmed = false
                main.isChecking = false
                cmd.isUpdating(false)
                cmd.checkingStatus(false)
                const timeoutMsg = i18n("Update check timed out.")
                if (timedOutApt) main.setCheckError("apt", true, timeoutMsg)
                if (timedOutSnap) main.setCheckError("snap", true, timeoutMsg)
                if (timedOutFlatpak) main.setCheckError("flatpak", true, timeoutMsg)
                if (timedOutFwupd) main.setCheckError("fwupd", true, timeoutMsg)
                if (timedOutConnectivity) {
                    main.connectivityError = true
                    main.dismissedErrorMsg = false
                    main.recomputeErrorState()
                } else if (!timedOutApt && !timedOutSnap && !timedOutFlatpak && !timedOutFwupd && clearedCount > 0) {
                    main.setCheckError("apt", true, timeoutMsg)
                }
                main.finishedCheckErrors = main.checkErrors
                if (!main.lastCheckOffline && !main.connectivityError && !main.isInstalling && !main.isOnUpdate) {
                    if (hadSuccess && !main.allEnabledReposCheckFailed()) {
                        main.saveCache()
                        notifyDebounceTimer.restart()
                    } else if (main.lastCheckIso) {
                        main.writeCachePayload(main.lastCheckIso)
                    }
                }
                Qt.callLater(main.runPendingAutoCheck)
            }
        }
    }

    Timer {
        id: installWatchdogTimer
        interval: 600000
        repeat: false
        running: main.hasActiveSilentUpdate
        onTriggered: {
            if (main.hasActiveSilentUpdate) {
                if (main.isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - silent update still running after 10 minutes", false)
                main.silentUpdateLongRunning = true
                main.dismissedLongRunningMsg = false
                sendNotify(i18n("Update Still Running"), i18n("Background update has been running for over 10 minutes and is still in progress."), "dialog-warning", "normal")
            }
        }
    }

    Timer {
        id: rcPollTimer
        interval: 1500
        repeat: true
        running: main.hasPendingRcPollJobs
        onTriggered: {
            for (var srcKey in main.activeUpdateJobs) {
                var job = main.activeUpdateJobs[srcKey]
                if (job && !job.silent && job.rcFile && job.pollRc) {
                    main.execTaggedJob(
                        CmdBuilder.buildSafeReadCmd(job.rcFile, "poll"),
                        "helper",
                        "term-rc-poll",
                        { targetRepo: job.repo || "", jobSource: srcKey }
                    )
                }
            }
        }
    }

    Sv.Updater { id: updater }
    Sv.Checker { id: checker }
    Sv.Debug { id: debug }

    Plasma5Support.DataSource {
        id: cmd
        engine: "executable"
        connectedSources: []

        onNewData: function (sourceName, data) {
            var exitCode = data["exit code"]
            var exitStatus = data["exit status"]
            var stdout = data["stdout"]
            var stderr = data["stderr"]
            if (exitCode !== undefined) {
                exited(sourceName, exitCode, exitStatus, stdout, stderr)
                disconnectSource(sourceName)
            }
        }

        onSourceConnected: function (source) {
            if (isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - cmd connected: " + source, false)

            var reg = main.activeJobsRegistry[source]
            if ((reg && (reg.role === "helper" || reg.role === "probe")) || (!reg && isHelperCommand(source))) {
                return
            }

            const isUp = Boolean((reg && reg.role === "update") || main.activeUpdateJobs[source] !== undefined)
            main.trackJobConnected(source, !isUp)
            if (isUp) {
                var upInfo = (reg && reg.role === "update") ? reg : main.activeUpdateJobs[source]
                if (upInfo && upInfo.type === "all") {
                    if (upInfo.targetedRepos && upInfo.targetedRepos.length > 0) {
                        main.genericUpdateErrorMessage = ""
                        main.setUpdateErrorState(false, "", upInfo.targetedRepos)
                    } else {
                        main.setUpdateErrorState(false, "")
                    }
                } else if (upInfo && upInfo.repo) {
                    main.setUpdateErrorState(false, "", [upInfo.repo])
                }
                if (upInfo && upInfo.silent) {
                    main.silentUpdateLongRunning = false
                    main.dismissedLongRunningMsg = false
                    installWatchdogTimer.restart()
                }
            } else {
                main.isChecking = true
                checkingStatus(true)
                isUpdating(true)
                watchdogTimer.restart()
            }
        }

        onSourceDisconnected: function (source) {
            var reg = main.activeJobsRegistry[source]
            const wasCheck = Boolean(main.activeCheckSources[source])
            main.trackJobFinished(source)
            if (reg && reg.role !== "update" && retryTimer.pendingJobs.every(function (j) { return j.cmd !== source })) {
                var rCopy = Object.assign({}, main.activeJobsRegistry)
                delete rCopy[source]
                main.activeJobsRegistry = rCopy
            }
            if (wasCheck && main.activeCheckJobs === 0 && main.isChecking && !main.hasPendingProviderProbes()) {
                watchdogTimer.stop()
                isUpdating(false)
                main.isChecking = false
                checkingStatus(false)
                Qt.callLater(main.runPendingAutoCheck)
            }
        }

        onExited: function (sourceCmd, exitCode, exitStatus, stdout, stderr) {
            var reg = main.activeJobsRegistry[sourceCmd]
            var outStr = String(stdout || "")
            var errStr = String(stderr || "")

            if (isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - cmd exited (code " + exitCode + "): " + sourceCmd + (errStr ? " - err: " + errStr.trim() : ""), errStr !== "")

            if (reg && reg.role === "probe") {
                if (reg.repo === "provider-snap") {
                    checker.validateSnap(outStr)
                    main.providerProbePending = Object.assign({}, main.providerProbePending, { "snap": false })
                    if (!main.hasSnap) {
                        main.tSnap = "0"
                        main.listSnap = ""
                        main.setCheckError("snap", false)
                        totalSnap("0")
                        main.countAllSnapArmed = false
                    } else if (main.countAllSnapArmed && !main.connectivityProbePending && updater.isConnected && !main.isInstalling && !main.isOnUpdate) {
                        main.countAllSnapArmed = false
                        updater.countSnap()
                    }
                    main.maybeFinalizeCheckCycle()
                } else if (reg.repo === "provider-flatpak") {
                    checker.validateFlatpak(outStr)
                    main.providerProbePending = Object.assign({}, main.providerProbePending, { "flatpak": false })
                    if (!main.hasFlatpak) {
                        main.tFlatpak = "0"
                        main.listFlatpak = ""
                        main.setCheckError("flatpak", false)
                        totalFlatpak("0")
                        main.countAllFlatpakArmed = false
                    } else if (main.countAllFlatpakArmed && !main.connectivityProbePending && updater.isConnected && !main.isInstalling && !main.isOnUpdate) {
                        main.countAllFlatpakArmed = false
                        updater.countFlatpak()
                    }
                    main.maybeFinalizeCheckCycle()
                } else if (reg.repo === "provider-fwupd") {
                    checker.validateFwupd(outStr)
                    main.providerProbePending = Object.assign({}, main.providerProbePending, { "fwupd": false })
                    if (!main.hasFwupd) {
                        main.tFwupd = "0"
                        main.listFwupd = ""
                        main.setCheckError("fwupd", false)
                        totalFwupd("0")
                        main.countAllFwupdArmed = false
                    } else if (main.countAllFwupdArmed && !main.isInstalling && !main.isOnUpdate) {
                        main.countAllFwupdArmed = false
                        updater.countFwupd()
                    }
                    main.maybeFinalizeCheckCycle()
                } else if (reg.repo === "provider-nala") {
                    checker.validateNala(outStr)
                } else if (reg.repo === "provider-os") {
                    var osInfo = CmdBuilder.parseOsRelease(outStr)
                    main.osId = osInfo.id
                    main.osIdLike = osInfo.idLike
                    if (CmdBuilder.isDebianFamilyNonUbuntu(main.osId, main.osIdLike)) {
                        main.releaseUpgradeAvailable = false
                        main.releaseUpgradeVersion = ""
                    }
                } else if (reg.repo === "provider-systemd") {
                    main.hasSystemdScope = (outStr.trim() === "1")
                } else if (reg.repo === "apt-index") {
                    var tsTrim = outStr.trim()
                    if (/^\d+$/.test(tsTrim) && parseInt(tsTrim, 10) > 0) {
                        const ageSec = Math.max(0, Math.floor(Date.now() / 1000) - parseInt(tsTrim, 10))
                        // Lists younger than the configured refresh age are left alone on purpose, so they are not stale.
                        const refreshAgeSec = plasmoid.configuration.refreshAptLists ? plasmoid.configuration.aptListMaxAgeMinutes * 60 : 0
                        main.aptIndexAgeDays = Math.floor(ageSec / 86400)
                        main.aptIndexStale = ageSec > Math.max(3 * 86400, refreshAgeSec)
                    } else {
                        main.aptIndexAgeDays = 0
                        main.aptIndexStale = false
                    }
                }
                return
            }

            if (reg && reg.role === "helper") {
                if (reg.repo === "lock" || reg.repo === "lock-at-start") {
                    main.isPkgManagerBusy = (outStr.trim() === "1")
                    if (!main.isPkgManagerBusy) {
                        if (main.lockHeldByOther) recheckTimer.restart()
                        main.lockHeldByOther = false
                    } else if (!main.isBusy || reg.repo === "lock-at-start") {
                        // Later in a check the lock can be held by the check's own PackageKit refresh.
                        main.lockHeldByOther = true
                    }
                } else if (reg.repo === "offline-poll") {
                    if (outStr.trim() === "1" && !main.isStartupHold(Date.now())) main.requestCheck()
                } else if (reg.repo === "adopt-scan" || reg.repo === "adopt-poll") {
                    // A failed query says nothing about the updates.
                    if (exitCode === 0) main.syncAdoptedJobs(outStr, reg.repo === "adopt-scan")
                } else if (reg.repo === "adopted-log-read") {
                    if (outStr.trim() !== "") main.handleSilentUpdateError(outStr, [], "")
                } else if (reg.repo === "reboot-check") {
                    const isReboot = (outStr.trim() === "1")
                    if (isReboot && !main.previousRebootRequired && plasmoid.configuration.notifyOnRebootRequired && !main.popupOpen) {
                        announce(i18n("System Restart Required"), i18n("A system restart is required to complete updates."), "system-reboot", "normal", "restart")
                    }
                    // With the popup open the notification is only postponed to the next check.
                    main.previousRebootRequired = isReboot && (main.previousRebootRequired || !main.popupOpen)
                    main.rebootRequired = isReboot
                    rebootStatus(main.rebootRequired)
                } else if (reg.repo === "release-check") {
                    const match = outStr.match(/New release '([0-9A-Za-z.+~ _-]+)' available/)
                    var prevNotifiedVer = main.lastNotifiedReleaseUpgradeVersion
                    if (match && match[1]) {
                        main.releaseUpgradeAvailable = true
                        main.releaseUpgradeVersion = match[1].trim()
                        if (main.lastNotifiedReleaseUpgradeVersion !== main.releaseUpgradeVersion && plasmoid.configuration.notifyOnReleaseUpgrade && !main.popupOpen) {
                            announce(i18n("Distribution Upgrade Available"), i18n("Ubuntu %1 is now available for upgrade.", main.releaseUpgradeVersion), "system-software-update", "normal", main.releaseUpgradeVersion)
                            main.lastNotifiedReleaseUpgradeVersion = main.releaseUpgradeVersion
                        }
                    } else {
                        main.releaseUpgradeAvailable = false
                        main.releaseUpgradeVersion = ""
                        main.lastNotifiedReleaseUpgradeVersion = ""
                    }
                    if (main.lastNotifiedReleaseUpgradeVersion !== prevNotifiedVer) {
                        main.writeCachePayload(main.lastCheckIso)
                    }
                } else if (reg.repo === "detached-terminal") {
                    if (reg.pgidFile) {
                        execTaggedJob(CmdBuilder.buildSafeRemoveCmd(reg.pgidFile), "helper", "pgid-clean")
                    }
                } else if (reg.repo === "release-upgrade") {
                    if (exitCode !== 0) {
                        var ruMsg = CmdBuilder.isMissingTerminalExit(exitCode, errStr, false)
                            ? i18n("Failed to launch terminal (command not found: %1).", plasmoid.configuration.termCmd)
                            : i18n("Distribution upgrade launcher failed with exit code %1.", exitCode)
                        main.setHelperError(true, ruMsg)
                        sendNotify(i18n("Upgrade Error"), ruMsg, "dialog-error", "critical")
                    } else {
                        main.setHelperError(false, "")
                        if (reg.rcFile) execTaggedJob(CmdBuilder.buildSafeReadAndRemoveCmd(reg.rcFile, "release"), "helper", "release-rc-read")
                    }
                } else if (reg.repo === "release-rc-read") {
                    const upgradeRc = parseInt(outStr.trim(), 10)
                    if (upgradeRc > 0) {
                        const notDoneMsg = i18n("The distribution upgrade did not complete (exit code %1).", upgradeRc)
                        main.setHelperError(true, notDoneMsg)
                        sendNotify(i18n("Upgrade Error"), notDoneMsg, "dialog-warning", "normal")
                    }
                } else if (reg.repo === "reboot-prompt") {
                    if (exitCode !== 0) {
                        var rbMsg = i18n("Could not open the KDE logout prompt via session D-Bus.")
                        main.setHelperError(true, rbMsg)
                        sendNotify(i18n("Restart Failed"), rbMsg, "dialog-error", "critical")
                    } else {
                        main.setHelperError(false, "")
                    }
                } else if (reg.repo === "fwupd-guidance") {
                    if (exitCode !== 0) {
                        var fwMsg = (reg.targetRepo === "terminal")
                            ? i18n("Could not launch terminal (%1) for firmware updates.", plasmoid.configuration.termCmd)
                            : i18n("Could not launch KDE Discover or terminal (%1) for firmware updates.", plasmoid.configuration.termCmd)
                        main.setHelperError(true, fwMsg)
                        sendNotify(i18n("Firmware Update"), fwMsg, "dialog-error", "critical")
                    } else {
                        main.setHelperError(false, "")
                    }
                } else if (reg.repo === "silent-log-read") {
                    var hint = reg.targetRepo ? [reg.targetRepo] : []
                    main.handleSilentUpdateError(outStr, hint, reg.stderrDetail || "", main.jobTargets(reg.job))
                } else if (reg.repo === "term-rc-poll") {
                    var pollTrimmed = outStr.trim()
                    if (/^\d+$/.test(pollTrimmed) && reg.jobSource && main.activeUpdateJobs[reg.jobSource]) {
                        var pollJob = main.activeUpdateJobs[reg.jobSource]
                        var pollInnerRc = parseInt(pollTrimmed, 10)

                        var pJobsCopy = Object.assign({}, main.activeUpdateJobs)
                        delete pJobsCopy[reg.jobSource]
                        main.activeUpdateJobs = pJobsCopy

                        var pRegCopy = Object.assign({}, main.activeJobsRegistry)
                        pRegCopy[reg.jobSource] = {
                            role: "helper",
                            repo: "detached-terminal",
                            targetRepo: "",
                            stderrDetail: "",
                            jobSource: "",
                            silent: false,
                            unitName: "",
                            pgidFile: pollJob.pgidFile || "",
                            logFile: "",
                            rcFile: ""
                        }
                        main.activeJobsRegistry = pRegCopy
                        main.trackJobFinished(reg.jobSource)
                        if (pollJob.rcFile) {
                            execTaggedJob(CmdBuilder.buildSafeRemoveCmd(pollJob.rcFile), "helper", "rc-clean")
                        }

                        main.applyTerminalResult(pollJob, pollInnerRc)
                        main.triggerPostUpdateRefresh(pollJob)
                    }
                } else if (reg.repo === "term-rc-read") {
                    var trimmedRc = outStr.trim()
                    if (/^\d+$/.test(trimmedRc)) {
                        main.applyTerminalResult(reg.job, parseInt(trimmedRc, 10))
                    } else {
                        main.applyMissingTerminalResult(reg.job, reg.outerExitCode)
                    }
                }
                return
            }

            if (reg && reg.role === "check" && reg.repo === "connectivity") {
                main.connectivityProbePending = false
                const online = (outStr.trim() === "1")
                updater.isConnected = online
                main.lastCheckOffline = !online
                if (online) {
                    main.connectivityError = false
                    main.recomputeErrorState()
                    if (!main.isInstalling && !main.isOnUpdate) {
                        if (main.countAllSnapArmed && !main.providerProbePending.snap) {
                            main.countAllSnapArmed = false
                            updater.countSnap()
                        }
                        if (main.countAllFlatpakArmed && !main.providerProbePending.flatpak) {
                            main.countAllFlatpakArmed = false
                            updater.countFlatpak()
                        }
                    }
                } else {
                    main.countAllSnapArmed = false
                    main.countAllFlatpakArmed = false
                    if (isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - offline detected, preserving cached counts", false)
                }
            }

            if (reg && reg.role === "check" && reg.repo === "apt-refresh") {
                main.handleAptRefreshResult(exitCode, outStr, errStr)
                if (!main.isInstalling && !main.isOnUpdate) updater.countArch()
            }

            if (isHelperCommand(sourceCmd)) {
                return
            }

            const jobInfo = main.activeUpdateJobs[sourceCmd]
            const isUpdateCmd = Boolean(jobInfo !== undefined || (reg && reg.role === "update"))
            const cmdIsListFwupd = (updater.lastListFwupdCmd !== "" && sourceCmd === updater.lastListFwupdCmd)
            const isOnError = cmdIsListFwupd ? (exitCode !== 0 && exitCode !== 2) : (exitCode !== 0)

            const cmdIsListSnap = (updater.lastListSnapCmd !== "" && sourceCmd === updater.lastListSnapCmd)
            const cmdIsListFlatpak = (updater.lastListFlatpakCmd !== "" && sourceCmd === updater.lastListFlatpakCmd)
            const cmdIsListArch = (updater.lastListArchCmd !== "" && sourceCmd === updater.lastListArchCmd)

            if (cmdIsListArch && exitCode === 0) {
                const aptLines = outStr ? outStr.trim().split("\n").filter(function (l) { return l.trim() !== "" }) : []
                main.tApt = String(aptLines.length)
                totalApt(main.tApt)
                main.listApt = aptLines.length > 0 ? outStr : ""
                main.setCheckError("apt", false)
                main.anyCheckSucceededThisCycle = true
                notifyDebounceTimer.restart()
            }
            if (cmdIsListSnap && exitCode === 0) {
                const snapLines = outStr ? outStr.trim().split("\n").filter(function (l) { return l.trim() !== "" }) : []
                main.tSnap = String(snapLines.length)
                totalSnap(main.tSnap)
                main.listSnap = snapLines.length > 0 ? outStr : ""
                main.setCheckError("snap", false)
                main.anyCheckSucceededThisCycle = true
                notifyDebounceTimer.restart()
            }
            if (cmdIsListFlatpak && exitCode === 0) {
                const flatpakLines = outStr ? outStr.trim().split("\n").filter(function (l) { return l.trim() !== "" }) : []
                main.tFlatpak = String(flatpakLines.length)
                totalFlatpak(main.tFlatpak)
                main.listFlatpak = flatpakLines.length > 0 ? outStr : ""
                main.setCheckError("flatpak", false)
                main.anyCheckSucceededThisCycle = true
                notifyDebounceTimer.restart()
            }
            if (cmdIsListFwupd && (exitCode === 0 || exitCode === 2)) {
                if (exitCode === 2) {
                    main.tFwupd = "0"
                    totalFwupd("0")
                    main.listFwupd = ""
                    main.setCheckError("fwupd", false)
                    main.anyCheckSucceededThisCycle = true
                    notifyDebounceTimer.restart()
                } else {
                    const fwParsed = CmdBuilder.parseFwupdJson(outStr)
                    if (fwParsed.ok) {
                        main.tFwupd = String(fwParsed.items.length)
                        totalFwupd(main.tFwupd)
                        main.listFwupd = fwParsed.tsv
                        main.setCheckError("fwupd", false)
                        main.anyCheckSucceededThisCycle = true
                        notifyDebounceTimer.restart()
                    } else {
                        if (isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - fwupd JSON parse error: " + fwParsed.error, true)
                        main.setCheckError("fwupd", true, i18n("Invalid firmware metadata returned by fwupdmgr."))
                    }
                }
            }

            const cmdRepo = main.getCmdRepo(sourceCmd)
            const cleanErrLines = CmdBuilder.sanitizeStderrSummary(errStr, 8, 1024)
            const errDetail = (cleanErrLines !== "") ? cleanErrLines : ((exitCode === 124 || exitCode === 137) ? i18n("Update check timed out.") : i18n("Command failed with exit code %1", exitCode))
            if (isOnError && !isUpdateCmd) {
                if (plasmoid.configuration.retryMode && cmdRepo) {
                    const currentRetries = main.retryCounts[sourceCmd] || 0
                    if (currentRetries < 2) {
                        main.retryCounts[sourceCmd] = currentRetries + 1
                        if (isOnDebug) debug.log("APTUPDATE - " + plasmoid.id + " - scheduled retry (attempt " + (currentRetries + 1) + ") in 5s: " + cmdRepo, true)
                        var exists = retryTimer.pendingJobs.some(function (j) { return j.cmd === sourceCmd })
                        if (!exists) {
                            retryTimer.pendingJobs = retryTimer.pendingJobs.concat([{ cmd: sourceCmd, repo: cmdRepo, errDetail: errDetail }])
                        }
                        if (!retryTimer.running) {
                            retryTimer.start()
                        }
                    } else {
                        delete main.retryCounts[sourceCmd]
                        main.setCheckError(cmdRepo, true, errDetail)
                    }
                } else if (cmdRepo) {
                    main.setCheckError(cmdRepo, true, errDetail)
                }
            } else if (!isOnError && main.retryCounts[sourceCmd]) {
                delete main.retryCounts[sourceCmd]
            }

            if (isUpdateCmd) {
                if (isOnDebug) debug.log("APTUPDATE - an update ended (" + exitCode + "): " + sourceCmd, exitCode !== 0)
                var job = jobInfo || { type: "all", repo: null, silent: Boolean(plasmoid.configuration.silentUpdate), logFile: "", rcFile: "", pgidFile: "" }
                var jobType = job.type || "all"
                var jobRepo = job.repo || null
                var wasSilent = Boolean(job.silent)

                var jobsCopy = Object.assign({}, main.activeUpdateJobs)
                delete jobsCopy[sourceCmd]
                main.activeUpdateJobs = jobsCopy

                var regCopy = Object.assign({}, main.activeJobsRegistry)
                delete regCopy[sourceCmd]
                main.activeJobsRegistry = regCopy

                if (job.pgidFile) {
                    execTaggedJob(CmdBuilder.buildSafeRemoveCmd(job.pgidFile), "helper", "pgid-clean")
                }

                if (!wasSilent) {
                    if (CmdBuilder.isMissingTerminalExit(exitCode, errStr, Boolean(job.unitName))) {
                        var termName = plasmoid.configuration.notCloseCommand ? plasmoid.configuration.termNoCloseCmd : plasmoid.configuration.termCmd
                        var termErrMsg = i18n("Failed to launch terminal (command not found: %1).", termName)
                        main.setUpdateErrorState(true, termErrMsg, main.jobTargets(job))
                        sendNotify(i18n("Update Failed"), termErrMsg, "dialog-error", "critical")
                        if (job.rcFile) execTaggedJob(CmdBuilder.buildSafeRemoveCmd(job.rcFile), "helper", "rc-clean")
                    } else if (job.rcFile) {
                        execTaggedJob(CmdBuilder.buildSafeReadAndRemoveCmd(job.rcFile, "final"), "helper", "term-rc-read", { job: job, outerExitCode: exitCode })
                    } else {
                        main.applyMissingTerminalResult(job, exitCode)
                    }
                } else {
                    if (exitCode === 0 || exitCode === 126) {
                        main.clearJobErrors(job)
                        if (job.logFile) {
                            execTaggedJob(CmdBuilder.buildSafeRemoveCmd(job.logFile), "helper", "log-clean")
                        }
                        if (exitCode === 0 && plasmoid.configuration.notifyOnSilentUpdate) {
                            if (jobType === "all") {
                                const skipped = job.skippedRepos || []
                                sendNotify(i18n("System Updates"), skipped.length > 0
                                    ? i18n("Available updates were installed. Skipped because the last check failed: %1", CmdBuilder.repoDisplayNames(skipped))
                                    : i18n("All system updates were installed successfully."), "system-software-update", "normal")
                            } else if (jobType === "group") {
                                var repoDisplayName = (jobRepo === "apt" ? "APT" : (jobRepo === "snap" ? "Snap" : "Flatpak"))
                                sendNotify(i18n("System Updates"), i18n("%1 updates were installed successfully.", repoDisplayName), "system-software-update", "normal")
                            } else {
                                sendNotify(i18n("System Updates"), i18n("%1 was updated successfully.", (job.name || job.appId)), "system-software-update", "normal")
                            }
                        }
                    } else {
                        var silentStderrSummary = CmdBuilder.sanitizeStderrSummary(errStr)
                        if (job.logFile) {
                            var immediateMsg = i18n("An error occurred during the background update.") + (silentStderrSummary ? ("\n" + silentStderrSummary) : "")
                            main.setUpdateErrorState(true, immediateMsg, jobRepo ? [jobRepo] : [])
                            execTaggedJob(CmdBuilder.buildSafeReadAndRemoveCmd(job.logFile), "helper", "silent-log-read", { targetRepo: jobRepo || "", stderrDetail: silentStderrSummary, job: job })
                        } else {
                            main.handleSilentUpdateError("", jobRepo ? [jobRepo] : [], silentStderrSummary, main.jobTargets(job))
                        }
                    }
                }

                main.triggerPostUpdateRefresh(job)
            }

            const wasTrackedCheck = Boolean(main.activeCheckSources[sourceCmd])
            main.trackJobFinished(sourceCmd)
            if (!isUpdateCmd && wasTrackedCheck) {
                if (main.activeCheckJobs === 0) {
                    main.maybeFinalizeCheckCycle()
                } else {
                    watchdogTimer.restart()
                }
            }
        }

        function exec(cmdStr: string) {
            if (!cmdStr) return
            if (connectedSources.indexOf(cmdStr) !== -1) return
            connectSource(cmdStr)
        }

        signal isUpdating(bool status)
        signal updateRunning(bool running)
        signal checkingStatus(bool checking)
        signal errorStatus(bool error)
        signal totalApt(string total)
        signal totalSnap(string total)
        signal totalFlatpak(string total)
        signal totalFwupd(string total)
        signal rebootStatus(bool required)
        signal exited(string cmd, int exitCode, int exitStatus, string stdout, string stderr)
    }

    Timer {
        objectName: "checkTimer"
        interval: 60000
        running: true
        repeat: true
        onTriggered: {
            main.refreshLastCheckTime()
            if (main.isCheckDue(Date.now())) {
                main.triggerAutoCheck()
            } else {
                main.runPendingAutoCheck()
            }
        }
    }

    onExpandedChanged: {
        if (main.expanded) {
            main.refreshLastCheckTime()
            main.isPrewarmed = true
        }
    }

    onPopupOpenChanged: {
        if (!main.popupOpen) {
            main.runPendingAutoCheck()
        } else if (!main.isBusy) {
            updater.checkLock()
        }
    }

    Timer {
        id: startupDelayTimer
        interval: Math.max(1000, main.startupDelaySeconds * 1000)
        repeat: false
        running: false
        onTriggered: {
            main.isPrewarmed = true
            main.triggerAutoCheck()
        }
    }

    Timer {
        id: prewarmTimer
        interval: 1500
        repeat: false
        running: false
        onTriggered: {
            main.isPrewarmed = true
        }
    }

    function hasHealthyInstallableUpdate() {
        const numApt = main.isRepoCheckFailed("apt") ? 0 : (parseInt(main.tApt, 10) || 0)
        const numSnap = (main.enableSnapUpdates && main.hasSnap && !main.isRepoCheckFailed("snap")) ? (parseInt(main.tSnap, 10) || 0) : 0
        const numFlatpak = (main.enableFlatpakUpdates && main.hasFlatpak && !main.isRepoCheckFailed("flatpak")) ? (parseInt(main.tFlatpak, 10) || 0) : 0
        return (numApt + numSnap + numFlatpak) > 0
    }

    function hasInstallableUpdate() {
        const numApt = parseInt(main.tApt, 10) || 0
        const numSnap = (main.enableSnapUpdates && main.hasSnap) ? (parseInt(main.tSnap, 10) || 0) : 0
        const numFlatpak = (main.enableFlatpakUpdates && main.hasFlatpak) ? (parseInt(main.tFlatpak, 10) || 0) : 0
        return (numApt + numSnap + numFlatpak) > 0
    }

    function hasUpdate() {
        if (main.hasInstallableUpdate()) return true
        const numFwupd = (main.enableFwupdUpdates && main.hasFwupd) ? (parseInt(main.tFwupd, 10) || 0) : 0
        return numFwupd > 0
    }
    Plasmoid.status: (hasUpdate() || main.hasError || main.rebootRequired || main.releaseUpgradeAvailable) ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.PassiveStatus

    compactRepresentation: Compact {}
    // Plasma reads the size hints from this item; a Loader does not pass on those of the item it loads.
    fullRepresentation: Loader {
        id: fullLoader
        Layout.minimumWidth: Kirigami.Units.gridUnit * 18
        Layout.minimumHeight: Kirigami.Units.gridUnit * 12
        Layout.preferredWidth: Kirigami.Units.gridUnit * 24
        Layout.preferredHeight: Kirigami.Units.gridUnit * 24
        Layout.maximumWidth: Kirigami.Units.gridUnit * 35
        active: Boolean(main.expanded || main.isPrewarmed)
        source: "Full.qml"
    }

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Update")
            icon.name: "install-symbolic"
            enabled: main.canUpdateAll()
            onTriggered: {
                updater.launchUpdate()
            }
        },
        PlasmaCore.Action {
            text: i18n("Refresh")
            icon.name: "view-refresh-symbolic"
            enabled: !main.isInstalling && !main.isOnUpdate && !main.isChecking
            onTriggered: {
                main.refreshAll()
            }
        }
    ]

    toolTipItem: Loader {
        id: tooltipLoader
        Layout.minimumWidth: item ? item.implicitWidth : 0
        Layout.maximumWidth: item ? item.implicitWidth : 0
        Layout.minimumHeight: item ? item.implicitHeight : 0
        Layout.maximumHeight: item ? item.implicitHeight : 0
        source: "Tooltip.qml"
    }

    function _plasmaConfigTabTranslations() {
        i18nc("@action:button set keyboard shortcut for", "Activate widget as if clicked:")
    }

    Component.onCompleted: {
        main.isInitialized = true
        main.startedMs = Date.now()
        main.execTaggedJob(main.adoptScanCmd, "helper", "adopt-scan")
        if (main.logDir) main.execTaggedJob(CmdBuilder.buildCleanOldResultsCmd(main.logDir, main.instanceId), "helper", "old-results-clean")
        if (main.startupCheckMode === 1) {
            main.deferredStartupRefresh = true
            startupCacheFallbackTimer.start()
            prewarmTimer.start()
            main.loadCache()
        } else {
            main.loadCache()
            if (main.startupCheckMode === 2) {
                checker.checkProviders()
                startupDelayTimer.start()
            } else {
                checker.checkProviders()
                prewarmTimer.start()
            }
        }
    }
}
