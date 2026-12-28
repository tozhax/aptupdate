import QtQuick

import org.kde.plasma.plasmoid

import "CommandBuilder.js" as CmdBuilder

Item {

    property string updateCommandOne: Plasmoid.configuration.updateCommandOne
    property string termCmd: Plasmoid.configuration.termCmd
    property string termNoCloseCmd: Plasmoid.configuration.termNoCloseCmd
    property bool notCloseCommand: Plasmoid.configuration.notCloseCommand
    property string termNoCloseSuffix: Plasmoid.configuration.termNoCloseSuffix
    property bool enableSnapUpdates: Plasmoid.configuration.enableSnapUpdates
    property bool enableFlatpakUpdates: Plasmoid.configuration.enableFlatpakUpdates
    property bool enableFwupdUpdates: Plasmoid.configuration.enableFwupdUpdates
    property bool silentUpdate: Plasmoid.configuration.silentUpdate
    property bool notifyOnSilentUpdate: Plasmoid.configuration.notifyOnSilentUpdate
    property bool includePhasedUpdates: Plasmoid.configuration.includePhasedUpdates
    property bool useNala: Plasmoid.configuration.useNala
    property bool refreshAptLists: Plasmoid.configuration.refreshAptLists
    property int aptListMaxAgeMinutes: Plasmoid.configuration.aptListMaxAgeMinutes
    property string connectivityCmd: CmdBuilder.buildConnectivityCmd()
    property bool isConnected: true

    property string lastListArchCmd: ""
    property string lastListSnapCmd: ""
    property string lastListFlatpakCmd: ""
    property string lastListFwupdCmd: ""
    property string lastUpdateCmd: ""
    property int jobSeq: 0

    function nextJobMeta(prefix) {
        jobSeq += 1
        var rawDir = (typeof main !== "undefined" && main.logDir) ? main.logDir : ""
        var dir = CmdBuilder.resolveSafeLogDir(rawDir)
        var useScope = (typeof main !== "undefined" && Boolean(main.hasSystemdScope))
        var instId = (typeof plasmoid !== "undefined" && plasmoid.id !== undefined) ? String(plasmoid.id).replace(/[^a-zA-Z0-9_-]/g, "") : "p"
        var nonce = instId + "_" + String(Date.now()) + "_" + jobSeq
        // "hold" terminals stay open after the update, so a restarted widget must not wait for them.
        var kind = silentUpdate ? "silent" : (notCloseCommand ? "hold" : "term")
        return {
            seq: jobSeq,
            unitName: useScope ? ("aptupdate-job-" + kind + "-" + nonce) : "",
            pgidFile: (!useScope && dir) ? (dir + "/aptupdate_pgid_" + nonce) : "",
            logFileName: "aptupdate_" + (prefix || "job") + "_" + nonce + ".log",
            rcFile: (dir ? (dir + "/aptupdate_rc_" + nonce) : "")
        }
    }

    function bashEscape(s) {
        return CmdBuilder.bashEscape(s)
    }

    function runCmd(c, role, repo, extra) {
        if (!c) return
        if (typeof main !== "undefined" && typeof main.execTaggedJob === "function") {
            main.execTaggedJob(c, role || "check", repo || "", extra)
        } else if (typeof cmd !== "undefined" && typeof cmd.exec === "function") {
            cmd.exec(c)
        }
    }

    function getListArchCmd() {
        return CmdBuilder.buildListArchCmd(includePhasedUpdates)
    }

    function getListSnapCmd() {
        if (!enableSnapUpdates || !plasmoid.configuration.hasSnap) return ""
        return CmdBuilder.buildListSnapCmd()
    }

    function getListFlatpakCmd() {
        if (!enableFlatpakUpdates || !plasmoid.configuration.hasFlatpak) return ""
        return CmdBuilder.buildListFlatpakCmd()
    }

    function getListFwupdCmd() {
        if (!plasmoid.configuration.enableFwupdUpdates || !plasmoid.configuration.hasFwupd) return ""
        return CmdBuilder.buildListFwupdCmd()
    }

    function buildSilentWrapper(logFileName, innerScript, inhibitReason, unitName, pgidFile) {
        var dir = (typeof main !== "undefined" && main.logDir) ? main.logDir : ""
        var useScope = (typeof main !== "undefined" && Boolean(main.hasSystemdScope))
        return CmdBuilder.buildSilentWrapper(dir, logFileName, innerScript, inhibitReason, unitName || "", useScope, pgidFile || "")
    }

    function buildTerminalCommand(innerCmd, rcFile, unitName, pgidFile) {
        var dir = (typeof main !== "undefined" && main.logDir) ? main.logDir : ""
        var useScope = (typeof main !== "undefined" && Boolean(main.hasSystemdScope))
        return CmdBuilder.buildTerminalCommand({
            innerCmd: innerCmd,
            notCloseCommand: notCloseCommand,
            termCmd: termCmd,
            termNoCloseCmd: termNoCloseCmd,
            termNoCloseSuffix: termNoCloseSuffix,
            errPrompt: i18n("An error occurred during update. Press Enter to close..."),
            logDir: dir,
            rcFile: rcFile || "",
            unitName: unitName || "",
            pgidFile: pgidFile || "",
            useScope: useScope
        })
    }

    function getTerminalAptUpgradeCommand() {
        return CmdBuilder.buildTerminalAptUpgradeCmd({
            useNala: useNala,
            hasNala: plasmoid.configuration.hasNala,
            includePhasedUpdates: includePhasedUpdates
        })
    }

    function isRepoCheckFailed(repo) {
        if (!repo || typeof main === "undefined" || !main) return false
        if (typeof main.isRepoCheckFailed === "function") return main.isRepoCheckFailed(repo)
        return Boolean(main.checkErrors && main.checkErrors[repo])
    }

    function runtimeHasSnap() {
        return (typeof main !== "undefined" && main && main.hasSnap !== undefined) ? Boolean(main.hasSnap) : Boolean(plasmoid.configuration.hasSnap)
    }

    function runtimeHasFlatpak() {
        return (typeof main !== "undefined" && main && main.hasFlatpak !== undefined) ? Boolean(main.hasFlatpak) : Boolean(plasmoid.configuration.hasFlatpak)
    }

    function effectiveHealthyCount(repo, rawCount) {
        return isRepoCheckFailed(repo) ? 0 : (parseInt(rawCount, 10) || 0)
    }

    function getHealthyUpdateTargets() {
        var hasSnapNow = runtimeHasSnap()
        var hasFlatpakNow = runtimeHasFlatpak()
        var aptCount = (typeof main !== "undefined" && main) ? effectiveHealthyCount("apt", main.tApt) : 0
        var snapCount = (typeof main !== "undefined" && main && enableSnapUpdates && hasSnapNow) ? effectiveHealthyCount("snap", main.tSnap) : 0
        var flatpakCount = (typeof main !== "undefined" && main && enableFlatpakUpdates && hasFlatpakNow) ? effectiveHealthyCount("flatpak", main.tFlatpak) : 0
        var aptFailed = isRepoCheckFailed("apt")
        var runApt = !aptFailed && (aptCount > 0 || (snapCount === 0 && flatpakCount === 0))
        var runSnap = snapCount > 0
        var runFlatpak = flatpakCount > 0
        var repos = []
        if (runApt) repos.push("apt")
        if (runSnap) repos.push("snap")
        if (runFlatpak) repos.push("flatpak")
        var skipped = []
        if (aptFailed) skipped.push("apt")
        if (enableSnapUpdates && hasSnapNow && isRepoCheckFailed("snap")) skipped.push("snap")
        if (enableFlatpakUpdates && hasFlatpakNow && isRepoCheckFailed("flatpak")) skipped.push("flatpak")
        return {
            hasSnap: hasSnapNow,
            hasFlatpak: hasFlatpakNow,
            aptCount: aptCount,
            snapCount: snapCount,
            flatpakCount: flatpakCount,
            aptFailed: aptFailed,
            runApt: runApt,
            runSnap: runSnap,
            runFlatpak: runFlatpak,
            repos: repos,
            skipped: skipped
        }
    }

    function getEffectiveUpdateCommand() {
        var t = getHealthyUpdateTargets()
        if (t.repos.length === 0) return ""
        return CmdBuilder.buildEffectiveUpdateCmd({
            aptCount: t.aptCount,
            snapCount: t.snapCount,
            flatpakCount: t.flatpakCount,
            enableSnapUpdates: enableSnapUpdates,
            hasSnap: t.hasSnap,
            enableFlatpakUpdates: enableFlatpakUpdates,
            hasFlatpak: t.hasFlatpak,
            useNala: useNala,
            hasNala: plasmoid.configuration.hasNala,
            includePhasedUpdates: includePhasedUpdates
        })
    }

    function getEffectiveSilentUpdateCommand(overrideApt, overrideSnap, overrideFlatpak, unitName, logFileName, pgidFile) {
        var t = getHealthyUpdateTargets()
        var hasOverrides = (typeof overrideApt === "boolean" || typeof overrideSnap === "boolean" || typeof overrideFlatpak === "boolean")
        if (!hasOverrides && t.repos.length === 0) return ""
        var opts = {
            aptCount: t.aptCount,
            snapCount: t.snapCount,
            flatpakCount: t.flatpakCount,
            enableSnapUpdates: enableSnapUpdates,
            hasSnap: t.hasSnap,
            enableFlatpakUpdates: enableFlatpakUpdates,
            hasFlatpak: t.hasFlatpak,
            includePhasedUpdates: includePhasedUpdates,
            logDir: (typeof main !== "undefined" && main.logDir) ? main.logDir : "",
            logFileName: logFileName || "aptupdate_last_error_all.log",
            unitName: unitName || "",
            pgidFile: pgidFile || "",
            inhibitReason: i18n("Installing system updates"),
            useScope: (typeof main !== "undefined" && Boolean(main.hasSystemdScope))
        }
        if (hasOverrides) {
            if (typeof overrideApt === "boolean") opts.runApt = overrideApt
            if (typeof overrideSnap === "boolean") opts.runSnap = overrideSnap
            if (typeof overrideFlatpak === "boolean") opts.runFlatpak = overrideFlatpak
        } else if (t.aptFailed) {
            opts.runApt = false
            opts.runSnap = t.runSnap
            opts.runFlatpak = t.runFlatpak
        }
        return CmdBuilder.buildEffectiveSilentUpdateCmd(opts)
    }

    function countArch() {
        listArch()
    }

    // main.qml calls countArch() when the "apt-refresh" job exits, whatever its result.
    function refreshListsThenCountArch() {
        if (!refreshAptLists) {
            countArch()
            return
        }
        runCmd(CmdBuilder.buildAptRefreshCmd({
            maxAgeMinutes: aptListMaxAgeMinutes,
            stampDir: main.cacheDir
        }), "check", "apt-refresh")
    }

    function countSnap() {
        if (!enableSnapUpdates || !plasmoid.configuration.hasSnap) {
            main.tSnap = "0"
            if (typeof cmd !== "undefined") cmd.totalSnap("0")
            main.listSnap = ""
            return
        }
        listSnap()
    }

    function countFlatpak() {
        if (!enableFlatpakUpdates || !plasmoid.configuration.hasFlatpak) {
            main.tFlatpak = "0"
            if (typeof cmd !== "undefined") cmd.totalFlatpak("0")
            main.listFlatpak = ""
            return
        }
        listFlatpak()
    }

    function countFwupd() {
        if (!plasmoid.configuration.enableFwupdUpdates || !plasmoid.configuration.hasFwupd) {
            if (main.tFwupd !== undefined) main.tFwupd = "0"
            if (typeof cmd !== "undefined" && typeof cmd.totalFwupd === "function") cmd.totalFwupd("0")
            if (main.listFwupd !== undefined) main.listFwupd = ""
            return
        }
        listFwupd()
    }

    function listArch() {
        var c = getListArchCmd()
        lastListArchCmd = c
        if (c !== "") runCmd(c, "check", "apt")
    }

    function listSnap() {
        if (!enableSnapUpdates || !plasmoid.configuration.hasSnap) {
            main.listSnap = ""
            return
        }
        var c = getListSnapCmd()
        lastListSnapCmd = c
        if (c !== "") runCmd(c, "check", "snap")
    }

    function listFlatpak() {
        if (!enableFlatpakUpdates || !plasmoid.configuration.hasFlatpak) {
            main.listFlatpak = ""
            return
        }
        var c = getListFlatpakCmd()
        lastListFlatpakCmd = c
        if (c !== "") runCmd(c, "check", "flatpak")
    }

    function listFwupd() {
        if (!plasmoid.configuration.enableFwupdUpdates || !plasmoid.configuration.hasFwupd) {
            if (main.listFwupd !== undefined) main.listFwupd = ""
            return
        }
        var c = getListFwupdCmd()
        lastListFwupdCmd = c
        if (c !== "") runCmd(c, "check", "fwupd")
    }

    function launchFwupdGuidance(preferTerminal) {
        var useTerm = Boolean(preferTerminal)
        var c = CmdBuilder.buildFwupdGuidanceCmd({
            preferTerminal: useTerm,
            termCmd: termCmd,
            guidancePrompt: i18n("Review available firmware updates above. To install interactively, run: sudo fwupdmgr update"),
            closePrompt: i18n("Press Enter to close...")
        })
        runCmd(c, "helper", "fwupd-guidance", { targetRepo: useTerm ? "terminal" : "discover" })
    }

    function launchReleaseUpgrade() {
        var meta = nextJobMeta("release")
        var c = CmdBuilder.buildTerminalCommand({
            innerCmd: "sudo do-release-upgrade",
            termCmd: termCmd,
            errPrompt: i18n("Press Enter to close..."),
            alwaysPause: true,
            logDir: (typeof main !== "undefined" && main.logDir) ? main.logDir : "",
            rcFile: meta.rcFile
        })
        if (!c) {
            sendNotify(i18n("Update Error"), i18n("No terminal command is configured."), "dialog-error", "critical")
            return
        }
        runCmd(c, "helper", "release-upgrade", { rcFile: meta.rcFile })
    }

    function checkReboot() {
        runCmd("test -f /var/run/reboot-required && echo 1 || echo 0", "helper", "reboot-check")
    }

    function checkReleaseUpgrade() {
        if (typeof main !== "undefined" && CmdBuilder.isDebianFamilyNonUbuntu(main.osId, main.osIdLike)) {
            main.releaseUpgradeAvailable = false
            main.releaseUpgradeVersion = ""
            return
        }
        runCmd("test -s /var/lib/ubuntu-release-upgrader/release-upgrade-available && cat /var/lib/ubuntu-release-upgrader/release-upgrade-available 2>/dev/null || true", "helper", "release-check")
    }

    function checkLock() {
        runCmd(CmdBuilder.buildCheckLockCmd(), "helper", "lock")
    }

    function checkConnectivity() {
        runCmd(connectivityCmd, "check", "connectivity")
    }

    function promptReboot() {
        var c = CmdBuilder.buildRebootPromptCmd()
        runCmd(c, "helper", "reboot-prompt")
    }

    function countAll() {
        if (main.isInstalling || main.isOnUpdate || main.isChecking) return
        if (main.startupDelayTimer && main.startupDelayTimer.running) {
            main.startupDelayTimer.stop()
        }
        if (typeof checker !== "undefined" && checker) {
            checker.checkProviders()
        }
        checkLock()
        checkConnectivity()
        refreshListsThenCountArch()
        checkReboot()
        checkReleaseUpgrade()
    }

    function sendNotify(title, message, icon, urgency) {
        var c = CmdBuilder.buildNotifyCmd(title, message, icon, urgency)
        runCmd(c, "helper", "notify")
    }

    function notifyUpdateBlocked(isAptTarget, blockedRepo) {
        if (main.lastCheckOffline || main.connectivityError) {
            sendNotify(i18n("Offline"), i18n("An active internet connection is required to install updates."), "network-offline", "normal")
        } else if (blockedRepo && (blockedRepo === "all" || isRepoCheckFailed(blockedRepo))) {
            sendNotify(i18n("Source Unavailable"), i18n("This package source failed its last check. Refresh before updating."), "dialog-warning", "normal")
        } else if (isAptTarget && main.isPkgManagerBusy) {
            main.lockBlockedUpdate = true
            sendNotify(i18n("Package Manager Busy"), i18n("Another package management process is currently running. Please wait for it to complete."), "dialog-warning", "normal")
        } else {
            sendNotify(i18n("Update Unavailable"), i18n("Please wait for the current check or update to finish."), "dialog-warning", "normal")
        }
    }

    function registerJobWithMeta(cmdStr, jobType, repo, pkg, appId, branch, meta) {
        var safeDir = (typeof main !== "undefined" && main.logDir) ? CmdBuilder.resolveSafeLogDir(main.logDir) : ""
        var extra = {
            silent: silentUpdate,
            unitName: meta ? meta.unitName : "",
            pgidFile: (meta && meta.pgidFile) ? meta.pgidFile : "",
            logFile: (silentUpdate && meta && safeDir) ? (safeDir + "/" + meta.logFileName) : "",
            rcFile: (!silentUpdate && meta) ? meta.rcFile : "",
            pollRc: !silentUpdate && notCloseCommand,
            targetedRepos: (meta && Array.isArray(meta.targetedRepos)) ? meta.targetedRepos : [],
            skippedRepos: (meta && Array.isArray(meta.skippedRepos)) ? meta.skippedRepos : []
        }
        if (main.registerUpdateJob.length >= 7) {
            main.registerUpdateJob(cmdStr, jobType, repo, pkg, appId, branch, extra)
        } else {
            main.registerUpdateJob(cmdStr, jobType, repo, pkg, appId, branch)
        }
    }

    function launchUpdate() {
        if (main.startupDelayTimer && main.startupDelayTimer.running) {
            main.startupDelayTimer.stop()
        }
        if (!main.canUpdateAll()) {
            var hasInst = (typeof main.hasInstallableUpdate === "function") ? main.hasInstallableUpdate() : main.hasUpdate()
            if (hasInst) {
                var hasHealthy = (typeof main.hasHealthyInstallableUpdate === "function") ? main.hasHealthyInstallableUpdate() : true
                var aptHealthy = !isRepoCheckFailed("apt") && (parseInt(main.tApt, 10) || 0) > 0
                var blockedByCheck = !hasHealthy && !main.isChecking && !main.isInstalling && !main.isOnUpdate && !main.lastCheckOffline && !main.connectivityError
                notifyUpdateBlocked(aptHealthy, blockedByCheck ? "all" : "")
            }
            return
        }
        var targets = getHealthyUpdateTargets()
        var meta = nextJobMeta("all")
        meta.targetedRepos = targets.repos
        meta.skippedRepos = targets.skipped
        var finalCmd = ""
        if (silentUpdate) {
            finalCmd = getEffectiveSilentUpdateCommand(undefined, undefined, undefined, meta.unitName, meta.logFileName, meta.pgidFile)
            if (!finalCmd) {
                notifyUpdateBlocked(false, "all")
                return
            }
        } else {
            var effCmd = getEffectiveUpdateCommand()
            if (!effCmd) {
                notifyUpdateBlocked(false, "all")
                return
            }
            finalCmd = buildTerminalCommand(effCmd, meta.rcFile, meta.unitName, meta.pgidFile)
            if (!finalCmd) {
                sendNotify(i18n("Update Error"), i18n("No terminal command is configured."), "dialog-error", "critical")
                return
            }
        }
        main.clearPendingRetries()
        if (typeof main.setUpdateErrorState === "function") {
            if (targets.repos.length > 0) {
                main.genericUpdateErrorMessage = ""
                main.setUpdateErrorState(false, "", targets.repos)
            } else {
                main.setUpdateErrorState(false, "")
            }
        }
        lastUpdateCmd = finalCmd
        registerJobWithMeta(finalCmd, "all", null, "", "", "", meta)
        cmd.exec(finalCmd)
    }

    function launchGroupUpdate(repo) {
        if (main.startupDelayTimer && main.startupDelayTimer.running) {
            main.startupDelayTimer.stop()
        }
        if (repo !== "apt" && repo !== "snap" && repo !== "flatpak") return
        if (!main.canUpdate(repo)) {
            notifyUpdateBlocked(repo === "apt", repo)
            return
        }
        main.clearPendingRetries()
        var cmdToRun = ""
        if (repo === "apt") {
            cmdToRun = getTerminalAptUpgradeCommand()
        } else if (repo === "snap") {
            if (!plasmoid.configuration.hasSnap) {
                sendNotify(i18n("Update Error"), i18n("Snap is not installed on this system."), "dialog-error", "critical")
                return
            }
            cmdToRun = "sudo snap refresh"
        } else if (repo === "flatpak") {
            if (!plasmoid.configuration.hasFlatpak) {
                sendNotify(i18n("Update Error"), i18n("Flatpak is not installed on this system."), "dialog-error", "critical")
                return
            }
            cmdToRun = "flatpak update -y"
        }
        if (!cmdToRun) return

        var meta = nextJobMeta("group_" + repo)
        if (silentUpdate) {
            var innerScript = ""
            if (repo === "flatpak") {
                innerScript = CmdBuilder.buildSilentFlatpakStep("")
            } else if (repo === "snap") {
                innerScript = CmdBuilder.buildPkexecStep("snap refresh", "snap")
            } else if (repo === "apt") {
                var aptCmd = CmdBuilder.buildSilentAptUpgradeCmd(includePhasedUpdates, "")
                innerScript = CmdBuilder.buildPkexecStep(aptCmd, "apt")
            }
            var silentGroupCmd = buildSilentWrapper(meta.logFileName, innerScript, i18n("Installing %1 updates", CmdBuilder.repoDisplayNames([repo])), meta.unitName, meta.pgidFile)
            lastUpdateCmd = silentGroupCmd
            registerJobWithMeta(silentGroupCmd, "group", repo, "", "", "", meta)
            cmd.exec(silentGroupCmd)
            return
        }

        var termFullCmd = buildTerminalCommand(cmdToRun, meta.rcFile, meta.unitName, meta.pgidFile)
        if (!termFullCmd) {
            sendNotify(i18n("Update Error"), i18n("No terminal command is configured."), "dialog-error", "critical")
            return
        }
        lastUpdateCmd = termFullCmd
        registerJobWithMeta(lastUpdateCmd, "group", repo, "", "", "", meta)
        cmd.exec(lastUpdateCmd)
    }

    function launchOneUpdate(packageName, repo, appId, branch) {
        if (main.startupDelayTimer && main.startupDelayTimer.running) {
            main.startupDelayTimer.stop()
        }
        if (!packageName && !appId) return
        var rawRepo = String(repo || "").trim()
        if (!rawRepo || rawRepo.toLowerCase() === "fwupd") return
        var targetRepo = (rawRepo === "flatpak" || rawRepo === "snap") ? rawRepo : "apt"
        if (!main.canUpdatePackage(targetRepo, packageName, appId)) {
            notifyUpdateBlocked(targetRepo === "apt", targetRepo)
            return
        }

        var safePackageName = ""
        if (targetRepo === "flatpak") {
            safePackageName = CmdBuilder.buildFlatpakTarget(appId || packageName, branch)
        } else {
            safePackageName = CmdBuilder.sanitizePackageToken(packageName)
        }
        if (!safePackageName) return
        main.clearPendingRetries()

        var meta = nextJobMeta("one_" + targetRepo)
        if (silentUpdate) {
            var innerScript = ""
            if (targetRepo === "flatpak") {
                if (!plasmoid.configuration.hasFlatpak) {
                    sendNotify(i18n("Update Error"), i18n("Flatpak is not installed on this system."), "dialog-error", "critical")
                    return
                }
                innerScript = CmdBuilder.buildSilentFlatpakStep(safePackageName)
            } else if (targetRepo === "snap") {
                if (!plasmoid.configuration.hasSnap) {
                    sendNotify(i18n("Update Error"), i18n("Snap is not installed on this system."), "dialog-error", "critical")
                    return
                }
                innerScript = CmdBuilder.buildPkexecStep("snap refresh -- " + safePackageName, "snap")
            } else {
                var aptCmd = CmdBuilder.buildSilentAptUpgradeCmd(includePhasedUpdates, safePackageName)
                innerScript = CmdBuilder.buildPkexecStep(aptCmd, "apt")
            }
            var silentSingleCmd = buildSilentWrapper(meta.logFileName, innerScript, i18n("Installing %1", safePackageName), meta.unitName, meta.pgidFile)
            lastUpdateCmd = silentSingleCmd
            registerJobWithMeta(silentSingleCmd, "single", targetRepo, packageName, appId, branch || "", meta)
            cmd.exec(silentSingleCmd)
            return
        }

        var cmdToRun = ""
        if (targetRepo === "snap") {
            if (!plasmoid.configuration.hasSnap) {
                sendNotify(i18n("Update Error"), i18n("Snap is not installed on this system."), "dialog-error", "critical")
                return
            }
            cmdToRun = "sudo snap refresh -- " + safePackageName
        } else if (targetRepo === "flatpak") {
            if (!plasmoid.configuration.hasFlatpak) {
                sendNotify(i18n("Update Error"), i18n("Flatpak is not installed on this system."), "dialog-error", "critical")
                return
            }
            cmdToRun = "flatpak update -y -- " + safePackageName
        } else {
            cmdToRun = CmdBuilder.buildTerminalSingleAptCmd({
                updateCommandOne: updateCommandOne,
                useNala: useNala,
                hasNala: plasmoid.configuration.hasNala,
                includePhasedUpdates: includePhasedUpdates
            }, safePackageName)
        }

        var termFullCmd = buildTerminalCommand(cmdToRun, meta.rcFile, meta.unitName, meta.pgidFile)
        if (!termFullCmd) {
            sendNotify(i18n("Update Error"), i18n("No terminal command is configured."), "dialog-error", "critical")
            return
        }
        lastUpdateCmd = termFullCmd
        registerJobWithMeta(lastUpdateCmd, "single", targetRepo, packageName, appId, branch || "", meta)
        cmd.exec(lastUpdateCmd)
    }
}
